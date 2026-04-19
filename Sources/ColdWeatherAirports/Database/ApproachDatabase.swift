import Foundation
import SQLite3

/// Persistent SQLite store for parsed CIFP approach data.
final class ApproachDatabase {

    enum DBError: Error { case open(Int32), exec(String) }

    private var db: OpaquePointer?

    static let shared: ApproachDatabase = {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return try! ApproachDatabase(url: docs.appendingPathComponent("approaches.sqlite"))
    }()

    // Stored AIRAC cycle code ("2604"), empty string if unknown
    var storedCycle: String {
        get { UserDefaults.standard.string(forKey: "storedAiracCycle") ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: "storedAiracCycle") }
    }

    var hasData: Bool { totalAirportCount > 0 }

    var hasPlateData: Bool {
        var stmt: OpaquePointer?
        sqlite3_prepare_v2(db, "SELECT COUNT(*) FROM plates", -1, &stmt, nil)
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_step(stmt) == SQLITE_ROW else { return false }
        return sqlite3_column_int(stmt, 0) > 0
    }

    /// True when plates are missing OR were stored with airport names instead of identifiers.
    /// A plate row is stale if airport_icao contains a space (e.g. "ABILENE MUNI" instead of "KABI").
    var hasStaleOrMissingPlates: Bool {
        var stmt: OpaquePointer?
        // If no rows, definitely missing
        sqlite3_prepare_v2(db, "SELECT COUNT(*) FROM plates", -1, &stmt, nil)
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_step(stmt) == SQLITE_ROW else { return true }
        let count = sqlite3_column_int(stmt, 0)
        if count == 0 { return true }
        sqlite3_finalize(stmt)
        // Check for stale data: any airport_icao with a space = was stored as a name
        sqlite3_prepare_v2(db,
            "SELECT COUNT(*) FROM plates WHERE airport_icao LIKE '% %' LIMIT 1",
            -1, &stmt, nil)
        guard sqlite3_step(stmt) == SQLITE_ROW else { return false }
        return sqlite3_column_int(stmt, 0) > 0
    }

    func clearPlates() {
        sqlite3_exec(db, "DELETE FROM plates", nil, nil, nil)
    }

    func clearAll() {
        sqlite3_exec(db, "DELETE FROM fixes; DELETE FROM approaches; DELETE FROM airports; DELETE FROM plates", nil, nil, nil)
        storedCycle = ""
    }

    var totalAirportCount: Int {
        var stmt: OpaquePointer?
        sqlite3_prepare_v2(db, "SELECT COUNT(*) FROM airports", -1, &stmt, nil)
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_step(stmt) == SQLITE_ROW else { return 0 }
        return Int(sqlite3_column_int(stmt, 0))
    }

    init(url: URL) throws {
        let rc = sqlite3_open(url.path, &db)
        guard rc == SQLITE_OK else { throw DBError.open(rc) }
        sqlite3_exec(db, "PRAGMA journal_mode=WAL", nil, nil, nil)
        sqlite3_exec(db, "PRAGMA synchronous=NORMAL", nil, nil, nil)
        try createSchema()
    }

    deinit { sqlite3_close(db) }

    // MARK: - Schema

    private func createSchema() throws {
        let sql = """
        CREATE TABLE IF NOT EXISTS airports (
            icao TEXT PRIMARY KEY, name TEXT, elevation_ft INTEGER
        );
        CREATE TABLE IF NOT EXISTS approaches (
            id TEXT PRIMARY KEY, airport_icao TEXT, type TEXT, runway TEXT
        );
        CREATE TABLE IF NOT EXISTS fixes (
            id TEXT PRIMARY KEY, approach_id TEXT, identifier TEXT,
            role TEXT, alt_type TEXT, alt_v1 INTEGER, alt_v2 INTEGER, seq INTEGER
        );
        CREATE TABLE IF NOT EXISTS plates (
            airport_icao TEXT, chart_name TEXT,
            PRIMARY KEY (airport_icao, chart_name)
        );
        CREATE INDEX IF NOT EXISTS idx_app_airport  ON approaches(airport_icao);
        CREATE INDEX IF NOT EXISTS idx_fix_app      ON fixes(approach_id);
        CREATE INDEX IF NOT EXISTS idx_plates_airport ON plates(airport_icao);
        """
        try exec(sql)
    }

    // MARK: - Write

    func replaceAll(airports: [Airport], approaches: [Approach]) throws {
        try exec("BEGIN TRANSACTION")
        try exec("DELETE FROM fixes; DELETE FROM approaches; DELETE FROM airports")

        var stmt: OpaquePointer?

        // Airports
        sqlite3_prepare_v2(db,
            "INSERT OR REPLACE INTO airports VALUES (?,?,?)", -1, &stmt, nil)
        for a in airports {
            bind(stmt, 1, a.id); bind(stmt, 2, a.name); bind(stmt, 3, a.elevationFeet)
            sqlite3_step(stmt); sqlite3_reset(stmt)
        }
        sqlite3_finalize(stmt)

        // Approaches + fixes
        var aStmt: OpaquePointer?
        var fStmt: OpaquePointer?
        sqlite3_prepare_v2(db,
            "INSERT OR REPLACE INTO approaches VALUES (?,?,?,?)", -1, &aStmt, nil)
        sqlite3_prepare_v2(db,
            "INSERT OR REPLACE INTO fixes VALUES (?,?,?,?,?,?,?,?)", -1, &fStmt, nil)

        for approach in approaches {
            let aid = approach.id.uuidString
            bind(aStmt, 1, aid); bind(aStmt, 2, approach.airportIdentifier)
            bind(aStmt, 3, approach.type.rawValue); bind(aStmt, 4, approach.runway)
            sqlite3_step(aStmt); sqlite3_reset(aStmt)

            // Store array index as seq so ORDER BY seq preserves the
            // role-priority order assigned by ApproachBuilder.build().
            for (displayOrder, fix) in approach.fixes.enumerated() {
                let (t, v1, v2) = encodeConstraint(fix.altitudeConstraint)
                bind(fStmt, 1, fix.id.uuidString); bind(fStmt, 2, aid)
                bind(fStmt, 3, fix.identifier); bind(fStmt, 4, fix.role.rawValue)
                bindNullable(fStmt, 5, t); bindNullable(fStmt, 6, v1); bindNullable(fStmt, 7, v2)
                bind(fStmt, 8, displayOrder)
                sqlite3_step(fStmt); sqlite3_reset(fStmt)
            }
        }
        sqlite3_finalize(aStmt); sqlite3_finalize(fStmt)
        try exec("COMMIT")
    }

    // MARK: - Plates write

    /// Replaces all plate records and inserts new ones from d-TPP.
    func replacePlates(_ procedures: [String: [String]]) throws {
        try exec("BEGIN TRANSACTION")
        try exec("DELETE FROM plates")
        var stmt: OpaquePointer?
        sqlite3_prepare_v2(db, "INSERT OR IGNORE INTO plates VALUES (?,?)", -1, &stmt, nil)
        for (airport, names) in procedures {
            for name in names {
                bind(stmt, 1, airport)
                bind(stmt, 2, name)
                sqlite3_step(stmt); sqlite3_reset(stmt)
            }
        }
        sqlite3_finalize(stmt)
        try exec("COMMIT")
    }

    /// Chart names from d-TPP for an airport that are NOT already covered
    /// by a CIFP-coded approach (matched by normalised approach name).
    func plateOnlyNames(for icao: String) -> [String] {
        // Gather coded approach identifiers for this airport
        let coded = approaches(for: icao).map { $0.identifier.lowercased() }

        var stmt: OpaquePointer?
        sqlite3_prepare_v2(db,
            "SELECT chart_name FROM plates WHERE airport_icao = ? ORDER BY chart_name",
            -1, &stmt, nil)
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, (icao as NSString).utf8String, -1, nil)

        var results: [String] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let name = str(stmt, 0)
            // Exclude if a CIFP approach covers it (simple substring check)
            let nameLower = name.lowercased()
            let alreadyCoded = coded.contains { codedName in
                nameLower.contains(codedName) || codedName.contains(nameLower)
            }
            if !alreadyCoded { results.append(name) }
        }
        return results
    }

    // MARK: - Read

    func airport(icao: String) -> Airport? {
        var stmt: OpaquePointer?
        sqlite3_prepare_v2(db,
            "SELECT icao, name, elevation_ft FROM airports WHERE icao = ?", -1, &stmt, nil)
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, (icao as NSString).utf8String, -1, nil)
        guard sqlite3_step(stmt) == SQLITE_ROW else { return nil }
        return Airport(id: str(stmt,0), name: str(stmt,1), elevationFeet: Int(sqlite3_column_int(stmt,2)),
                       latitude: 0, longitude: 0)
    }

    func searchAirports(query: String) -> [Airport] {
        let pattern = query.uppercased() + "%"
        var stmt: OpaquePointer?
        sqlite3_prepare_v2(db,
            "SELECT icao, name, elevation_ft FROM airports WHERE icao LIKE ? OR UPPER(name) LIKE ? ORDER BY icao LIMIT 50",
            -1, &stmt, nil)
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, (pattern as NSString).utf8String, -1, nil)
        sqlite3_bind_text(stmt, 2, ("%" + pattern as NSString).utf8String, -1, nil)

        var results: [Airport] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            results.append(Airport(id: str(stmt,0), name: str(stmt,1),
                                   elevationFeet: Int(sqlite3_column_int(stmt,2)),
                                   latitude: 0, longitude: 0))
        }
        return results
    }

    func approaches(for icao: String) -> [Approach] {
        var aStmt: OpaquePointer?
        sqlite3_prepare_v2(db,
            "SELECT id, type, runway FROM approaches WHERE airport_icao = ? ORDER BY type, runway",
            -1, &aStmt, nil)
        defer { sqlite3_finalize(aStmt) }
        sqlite3_bind_text(aStmt, 1, (icao as NSString).utf8String, -1, nil)

        var results: [Approach] = []
        while sqlite3_step(aStmt) == SQLITE_ROW {
            let aid  = str(aStmt, 0)
            let type = ApproachType(rawValue: str(aStmt, 1)) ?? .unknown
            let rwy  = str(aStmt, 2)
            let fixes = self.fixes(forApproachID: aid)
            var a = Approach(airportIdentifier: icao, type: type, runway: rwy, fixes: fixes)
            // Restore the original UUID from DB
            a = Approach(id: UUID(uuidString: aid) ?? UUID(),
                         airportIdentifier: icao, type: type, runway: rwy, fixes: fixes)
            results.append(a)
        }
        return results
    }

    private func fixes(forApproachID aid: String) -> [ApproachFix] {
        var stmt: OpaquePointer?
        sqlite3_prepare_v2(db,
            "SELECT id, identifier, role, alt_type, alt_v1, alt_v2, seq FROM fixes WHERE approach_id = ? ORDER BY seq",
            -1, &stmt, nil)
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, (aid as NSString).utf8String, -1, nil)

        var results: [ApproachFix] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let fid  = UUID(uuidString: str(stmt, 0)) ?? UUID()
            let ident = str(stmt, 1)
            let role  = FixRole(rawValue: str(stmt, 2)) ?? .other
            let constraint = decodeConstraint(type: nullableStr(stmt, 3),
                                              v1: nullableInt(stmt, 4),
                                              v2: nullableInt(stmt, 5))
            let seq = Int(sqlite3_column_int(stmt, 6))
            results.append(ApproachFix(id: fid, identifier: ident, role: role,
                                       altitudeConstraint: constraint, sequenceNumber: seq))
        }
        return results
    }

    // MARK: - Encoding helpers

    private func encodeConstraint(_ c: AltitudeConstraint?) -> (String?, Int?, Int?) {
        guard let c else { return (nil, nil, nil) }
        switch c {
        case .at(let v):           return ("at", v, nil)
        case .atOrAbove(let v):    return ("atOrAbove", v, nil)
        case .atOrBelow(let v):    return ("atOrBelow", v, nil)
        case .between(let a, let b): return ("between", a, b)
        }
    }

    private func decodeConstraint(type: String?, v1: Int?, v2: Int?) -> AltitudeConstraint? {
        guard let t = type, let a = v1 else { return nil }
        switch t {
        case "at":        return .at(a)
        case "atOrAbove": return .atOrAbove(a)
        case "atOrBelow": return .atOrBelow(a)
        case "between":   return v2.map { .between(a, $0) }
        default:          return nil
        }
    }

    // MARK: - SQLite helpers

    private func exec(_ sql: String) throws {
        var err: UnsafeMutablePointer<CChar>?
        let rc = sqlite3_exec(db, sql, nil, nil, &err)
        if rc != SQLITE_OK {
            let msg = err.map { String(cString: $0) } ?? "unknown"
            sqlite3_free(err)
            throw DBError.exec(msg)
        }
    }

    private func bind(_ s: OpaquePointer?, _ i: Int32, _ v: String) {
        sqlite3_bind_text(s, i, (v as NSString).utf8String, -1, nil)
    }
    private func bind(_ s: OpaquePointer?, _ i: Int32, _ v: Int) {
        sqlite3_bind_int(s, i, Int32(v))
    }
    private func bindNullable(_ s: OpaquePointer?, _ i: Int32, _ v: String?) {
        if let v { sqlite3_bind_text(s, i, (v as NSString).utf8String, -1, nil) }
        else { sqlite3_bind_null(s, i) }
    }
    private func bindNullable(_ s: OpaquePointer?, _ i: Int32, _ v: Int?) {
        if let v { sqlite3_bind_int(s, i, Int32(v)) } else { sqlite3_bind_null(s, i) }
    }
    private func str(_ s: OpaquePointer?, _ col: Int32) -> String {
        sqlite3_column_text(s, col).map { String(cString: $0) } ?? ""
    }
    private func nullableStr(_ s: OpaquePointer?, _ col: Int32) -> String? {
        sqlite3_column_type(s, col) == SQLITE_NULL ? nil : str(s, col)
    }
    private func nullableInt(_ s: OpaquePointer?, _ col: Int32) -> Int? {
        sqlite3_column_type(s, col) == SQLITE_NULL ? nil : Int(sqlite3_column_int(s, col))
    }
}
