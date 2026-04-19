import Foundation

/// Parses FAA CIFP (Coded Instrument Flight Procedures) files in ARINC 424-18 format.
///
/// To obtain CIFP data: https://www.faa.gov/air_traffic/flight_info/aeronav/digital_products/cifp/
/// Updated every 28 days (AIRAC cycle). Download the zip and extract FAACIFP18.
struct CIFPParser {

    struct ParseResult {
        let airports: [String: Airport]
        let approaches: [Approach]
        let airacCycle: String?
    }

    // MARK: - URL entry points

    func parse(cifpURL: URL) throws -> ParseResult {
        try parse(cifpURL: cifpURL, onProgress: nil)
    }

    /// Streaming parse with optional progress callback (passes bytes read).
    func parse(cifpURL: URL, onProgress: ((Int) -> Void)?) throws -> ParseResult {
        let fh = try FileHandle(forReadingFrom: cifpURL)
        defer { fh.closeFile() }

        var airportInfo: [String: (name: String, elevation: Int)] = [:]
        var byAirport:   [String: [String: ApproachBuilder]] = [:]
        var airacCycle:  String?
        var bytesRead = 0

        for line in LineReader(fileHandle: fh) {
            bytesRead += line.utf8.count + 1
            guard line.count >= ARINC424.recordLength else { continue }
            guard line.arincChar(ARINC424.sectionCode) == "P" else { continue }

            if airacCycle == nil {
                let c = line.arinc(ARINC424.cycleDate).trimmingCharacters(in: .whitespaces)
                if c.count == 4, Int(c) != nil { airacCycle = c }
            }

            // Approach ident at pos 12-13 always starts with 'F' (fixed-wing) or 'H' (helicopter)
            // for PF records.  PA records have blank or non-F/H chars there.
            let typeCode   = line.arinc(ARINC424.PF.approachType)   // pos 12-13
            let isApproach = typeCode.first == "F" || typeCode.first == "H"

            // Airport Reference Point (PA): pos 12 = 'A' (FAA CIFP uses 2-char ICAO region
            // at pos 10-11, so subsection is at pos 12, not pos 5).
            if typeCode.first == "A" {
                let icao = line.arinc(ARINC424.PA.airportID).trimmingCharacters(in: .whitespaces)
                guard !icao.isEmpty else { continue }
                guard ColdWeatherAirportList.identifiers.contains(icao) else { continue }
                let name = line.arinc(ARINC424.PA.name).trimmingCharacters(in: .whitespaces)
                let elev = line.arinc(ARINC424.PA.elevation).parseAltitudeFeet() ?? 0
                if elev > 0 || airportInfo[icao] == nil {
                    airportInfo[icao] = (name.isEmpty ? icao : name, elev)
                }

            } else if isApproach {
                // Approach record (PF): all route types including transitions (pos11='A')
                // and numbered approach/missed approach segments (pos11='1'-'7').
                let airportID = line.arinc(ARINC424.PF.airportID).trimmingCharacters(in: .whitespaces)
                guard !airportID.isEmpty else { continue }
                guard ColdWeatherAirportList.identifiers.contains(airportID) else { continue }

                let suffix    = line.arincChar(17)          // multiple indicator (Z, Y, X, …)
                let suffixStr = suffix == " " ? "" : "-\(suffix)"
                let runway    = line.arinc(ARINC424.PF.approachRunway)
                                    .trimmingCharacters(in: .whitespaces) + suffixStr
                let key       = "\(typeCode)_\(runway)"

                let seqNum    = Int(line.arinc(ARINC424.PF.sequenceNum)   // pos 25-28
                                       .trimmingCharacters(in: .whitespaces)) ?? 0
                let fixID     = line.arinc(ARINC424.PF.fixIdentifier).trimmingCharacters(in: .whitespaces)
                guard !fixID.isEmpty else { continue }

                let wptDesc  = line.arinc(ARINC424.PF.wptDesc)
                let altDesc  = line.arincChar(ARINC424.altDescIndex)
                let wptFunc  = wptDescChar(wptDesc, 2)  // index 2 = pos 42 (FAA CIFP fix function)

                let alt1 = line.arinc(ARINC424.PF.altitude1).parseAltitudeFeet()
                let alt2 = line.arinc(ARINC424.PF.altitude2).parseAltitudeFeet()

                let fix = ApproachFix(
                    identifier: fixID,
                    role: fixRole(wptFuncChar: wptFunc),
                    altitudeConstraint: altitudeConstraint(altDesc, alt1, alt2),
                    sequenceNumber: seqNum
                )

                // pos 19: 'A' = approach transition, 'R' = final approach, 'Z'/'M' = missed approach
                let routeType = line.arincChar(19)
                let isTransition = routeType == "A"

                if byAirport[airportID] == nil { byAirport[airportID] = [:] }
                if byAirport[airportID]![key] == nil {
                    byAirport[airportID]![key] = ApproachBuilder(airportID: airportID, typeCode: typeCode, runway: runway)
                }
                byAirport[airportID]![key]!.addFix(fix, isTransition: isTransition)
            }

            if bytesRead % (1024 * 1024) == 0 { onProgress?(bytesRead) }
        }
        onProgress?(bytesRead)

        var airports: [String: Airport] = [:]
        for icao in Set(airportInfo.keys).union(byAirport.keys) {
            let info = airportInfo[icao]
            airports[icao] = Airport(id: icao, name: info?.name ?? icao,
                                     elevationFeet: info?.elevation ?? 0,
                                     latitude: 0, longitude: 0)
        }

        var approaches: [Approach] = []
        for approachMap in byAirport.values {
            for builder in approachMap.values {
                if let a = builder.build() { approaches.append(a) }
            }
        }

        return ParseResult(
            airports: airports,
            approaches: approaches.sorted { $0.identifier < $1.identifier },
            airacCycle: airacCycle
        )
    }

    // MARK: - Helpers

    private func wptDescChar(_ s: String, _ i: Int) -> Character {
        s.count > i ? s[s.index(s.startIndex, offsetBy: i)] : " "
    }

    private func altitudeConstraint(_ desc: Character, _ alt1: Int?, _ alt2: Int?) -> AltitudeConstraint? {
        guard let a = alt1 else { return nil }
        switch desc {
        case "+": return .atOrAbove(a)
        case "-": return .atOrBelow(a)
        case "B": return alt2.map { .between(a, $0) } ?? .atOrAbove(a)
        default:  return .at(a)
        }
    }

    private func fixRole(wptFuncChar: Character) -> FixRole {
        // Waypoint Description Code byte 2 (pos 42) — FAA CIFP fix function codes.
        // Confirmed from raw FAACIFP18 file: 'A'=IAF, 'I'=IF, 'F'=FAF, 'M'=MAP.
        switch wptFuncChar {
        case "A":  return .iaf
        case "I":  return .intermediaryFix
        case "F":  return .faf
        case "M":  return .map
        default:   return .stepdown
        }
    }
}

// MARK: - ApproachBuilder

private class ApproachBuilder {
    let airportID: String; let typeCode: String; let runway: String
    var fixes: [ApproachFix] = []

    init(airportID: String, typeCode: String, runway: String) {
        self.airportID = airportID; self.typeCode = typeCode; self.runway = runway
    }
    func addFix(_ f: ApproachFix, isTransition: Bool) {
        fixes.append(f)
    }
    func build() -> Approach? {
        let priority: [FixRole: Int] = [.iaf: 0, .intermediaryFix: 1, .faf: 2, .map: 3, .stepdown: 4, .missed: 5, .other: 6]

        // Deduplicate by identifier: keep fix with best (lowest-priority) role;
        // tie-break on having an altitude constraint.
        var best: [String: ApproachFix] = [:]
        for fix in fixes {
            if let existing = best[fix.identifier] {
                let ep = priority[existing.role] ?? 6
                let fp = priority[fix.role] ?? 6
                if fp < ep {
                    best[fix.identifier] = fix
                } else if fp == ep && existing.altitudeConstraint == nil && fix.altitudeConstraint != nil {
                    best[fix.identifier] = fix
                }
            } else {
                best[fix.identifier] = fix
            }
        }

        // FAF altitude: any stepdown ABOVE this is a missed-approach hold or
        // transition fix (e.g. CTR at 4000 ft > WESIE FAF at 2200 ft).
        // Any stepdown AT OR BELOW it is on the final approach course (e.g. PETGE).
        let fafAlt = best.values
            .first(where: { $0.role == .faf })?
            .altitudeConstraint?.primaryAltitudeFeet ?? Int.max

        // Keep IAF/IF/FAF always.
        // Exclude MAP (CIFP stores threshold elevation, not DA/MDA).
        // Stepdowns: keep only if altitude is below the FAF (final approach course).
        let filtered = best.values.filter { fix in
            switch fix.role {
            case .iaf, .intermediaryFix, .faf: return true
            case .map, .missed, .other: return false
            case .stepdown:
                guard let alt = fix.altitudeConstraint?.primaryAltitudeFeet else { return false }
                return alt < fafAlt
            }
        }

        // Fallback for conventional approaches (VOR, VOR/DME, NDB) where CIFP
        // codes all fixes as "stepdown" with no wptFunc role codes: if the primary
        // filter found nothing, accept any fix that has an altitude constraint.
        let finalList: [ApproachFix]
        if filtered.isEmpty {
            finalList = best.values.filter { $0.altitudeConstraint != nil }
        } else {
            finalList = Array(filtered)
        }

        // Sort by role priority, then altitude descending within the same role.
        let sorted = finalList.sorted {
            let pa = priority[$0.role] ?? 6
            let pb = priority[$1.role] ?? 6
            if pa != pb { return pa < pb }
            let aa = $0.altitudeConstraint?.primaryAltitudeFeet ?? 0
            let ab = $1.altitudeConstraint?.primaryAltitudeFeet ?? 0
            return aa > ab
        }

        guard !sorted.isEmpty else { return nil }
        return Approach(airportIdentifier: airportID,
                        type: ApproachType.from(cifpCode: typeCode),
                        runway: runway,
                        fixes: sorted)
    }
}

// MARK: - Line reader (streams file without loading it all into RAM)

private struct LineReader: Sequence, IteratorProtocol {
    private let fh: FileHandle
    private var buffer = Data()
    private let chunkSize = 131072

    init(fileHandle: FileHandle) { fh = fileHandle }

    mutating func next() -> String? {
        while true {
            if let nl = buffer.firstIndex(of: 0x0A) {
                // Strip trailing \r if present (Windows line endings)
                let end = nl > buffer.startIndex && buffer[buffer.index(before: nl)] == 0x0D
                    ? buffer.index(before: nl) : nl
                let line = String(data: buffer[buffer.startIndex..<end], encoding: .ascii)
                buffer.removeSubrange(buffer.startIndex...nl)
                return line
            }
            let chunk = fh.readData(ofLength: chunkSize)
            if chunk.isEmpty {
                guard !buffer.isEmpty else { return nil }
                let line = String(data: buffer, encoding: .ascii)
                buffer.removeAll()
                return line
            }
            buffer.append(chunk)
        }
    }
}
