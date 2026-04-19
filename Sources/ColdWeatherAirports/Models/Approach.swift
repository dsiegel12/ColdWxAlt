import Foundation

enum ApproachType: String, Codable, CaseIterable {
    case ils     = "ILS"
    case rnav    = "RNAV"
    case vor     = "VOR"
    case ndb     = "NDB"
    case lda     = "LDA"
    case loc     = "LOC"
    case sdf     = "SDF"
    case vordme  = "VOR/DME"
    case tacan   = "VOR/TACAN"
    case unknown = "Unknown"

    static func from(cifpCode: String) -> ApproachType {
        // cifpCode is 2 chars: pos12 = 'F' (fixed-wing) or 'H' (helicopter),
        // pos13 = approach type character per ARINC 424-18 / FAA CIFP.
        let chars = Array(cifpCode)
        let typeChar: Character = chars.count >= 2 ? chars[1] : (chars.first ?? " ")
        switch typeChar {
        case "I":            return .ils       // ILS
        case "R", "P", "G":  return .rnav      // RNAV/GPS, GPS, GLS
        case "H":            return .rnav      // RNP AR (RNAV-based)
        case "V":            return .vor
        case "N", "Q":       return .ndb       // NDB, NDB/DME
        case "B", "L":       return .loc       // LOC, LOC Back-Course
        case "X":            return .lda       // LDA
        case "U":            return .sdf       // SDF (Simplified Directional Facility)
        case "S", "T":       return .tacan     // VOR/DME-TACAN, TACAN (ARINC 424: 'S'=VOR/DME or TACAN, 'T'=TACAN)
        case "D":            return .vordme    // VOR/DME
        default:             return .unknown
        }
    }
}

// MARK: - AltitudeConstraint

enum AltitudeConstraint: Equatable {
    case at(Int)
    case atOrAbove(Int)
    case atOrBelow(Int)
    case between(Int, Int)

    var primaryAltitudeFeet: Int {
        switch self {
        case .at(let a), .atOrAbove(let a), .atOrBelow(let a): return a
        case .between(let a, _): return a
        }
    }
}

extension AltitudeConstraint: Codable {
    private enum CodingKeys: String, CodingKey { case at, atOrAbove, atOrBelow, between }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if let v = try c.decodeIfPresent(Int.self, forKey: .at)        { self = .at(v) }
        else if let v = try c.decodeIfPresent(Int.self, forKey: .atOrAbove) { self = .atOrAbove(v) }
        else if let v = try c.decodeIfPresent(Int.self, forKey: .atOrBelow) { self = .atOrBelow(v) }
        else if let pair = try c.decodeIfPresent([Int].self, forKey: .between), pair.count == 2 {
            self = .between(pair[0], pair[1])
        } else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Unknown AltitudeConstraint"))
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .at(let v):           try c.encode(v, forKey: .at)
        case .atOrAbove(let v):    try c.encode(v, forKey: .atOrAbove)
        case .atOrBelow(let v):    try c.encode(v, forKey: .atOrBelow)
        case .between(let a, let b): try c.encode([a, b], forKey: .between)
        }
    }
}

// MARK: - Fix

enum FixRole: String, Codable {
    case iaf             = "IAF"
    case intermediaryFix = "IF"
    case faf             = "FAF"
    case map             = "MAP"
    case stepdown        = "Stepdown"
    case missed          = "Missed"
    case other           = "Other"
}

struct ApproachFix: Identifiable, Codable {
    let id: UUID
    let identifier: String
    let role: FixRole
    let altitudeConstraint: AltitudeConstraint?
    let sequenceNumber: Int

    init(identifier: String, role: FixRole, altitudeConstraint: AltitudeConstraint?, sequenceNumber: Int) {
        self.id = UUID()
        self.identifier = identifier
        self.role = role
        self.altitudeConstraint = altitudeConstraint
        self.sequenceNumber = sequenceNumber
    }

    init(id: UUID, identifier: String, role: FixRole, altitudeConstraint: AltitudeConstraint?, sequenceNumber: Int) {
        self.id = id
        self.identifier = identifier
        self.role = role
        self.altitudeConstraint = altitudeConstraint
        self.sequenceNumber = sequenceNumber
    }
}

// MARK: - Approach

struct Approach: Identifiable, Codable, Hashable {
    static func == (lhs: Approach, rhs: Approach) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
    let id: UUID
    let airportIdentifier: String
    let type: ApproachType
    let runway: String
    let fixes: [ApproachFix]

    var identifier: String { "\(type.rawValue) \(runway)".trimmingCharacters(in: .whitespaces) }

    init(airportIdentifier: String, type: ApproachType, runway: String, fixes: [ApproachFix]) {
        self.id = UUID()
        self.airportIdentifier = airportIdentifier
        self.type = type
        self.runway = runway
        self.fixes = fixes
    }

    init(id: UUID, airportIdentifier: String, type: ApproachType, runway: String, fixes: [ApproachFix]) {
        self.id = id
        self.airportIdentifier = airportIdentifier
        self.type = type
        self.runway = runway
        self.fixes = fixes
    }
}
