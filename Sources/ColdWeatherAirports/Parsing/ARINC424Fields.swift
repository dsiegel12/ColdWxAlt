import Foundation

/// Field positions (0-indexed) for ARINC 424-18 records.
/// Records are 132 characters wide.
enum ARINC424 {

    static let recordLength = 132

    // Common header
    static let recordType     = 0           // 'S' = Standard
    static let areaCode       = 1..<4       // 'USA' for FAA CIFP
    static let sectionCode    = 4           // 'P' = Airport
    static let cycleDate      = 124..<128   // YYNN — e.g. "2505" = 2025 cycle 05

    // FAA CIFP layout note:
    //   pos 10-11: ICAO Region code (2 chars, e.g. "K6")  ← NOT 1 char
    //   pos 12:    Subsection / Record type ('A'=PA, 'F'/'H'=PF approach, etc.)
    //   pos 13-18: Procedure Identifier (6 chars)
    //   pos 19:    Route type ('A'=transition, 'R'=regular approach)
    //   pos 20-24: Transition Identifier (5 chars)
    //   pos 25-28: Sequence Number (4 chars)
    //   pos 29-33: Fix Identifier (5 chars)

    // Airport Reference Point (PA): pos 12 = 'A' (confirmed by raw file inspection)
    enum PA {
        static let subsection  = 12         // 'A' — pos 10-11 is 2-char ICAO region
        static let airportID   = 6..<10     // ICAO ID, 4 chars
        static let icaoRegion  = 10..<12    // 2-char region, e.g. "K6"
        static let name        = 93..<123   // Airport name, 30 chars
        static let elevation   = 57..<62    // Feet MSL, 5 chars (e.g. "0270 " = 270)
    }

    // Approach Procedure (PF): pos 12 = 'F' (fixed-wing) or 'H' (helicopter)
    enum PF {
        static let airportID       = 6..<10
        static let icaoRegion      = 10..<12
        static let approachType    = 12..<14    // "FR" = RNAV, "FI" = ILS, "FL" = LOC …
        static let approachRunway  = 14..<17    // 3-char runway, e.g. "02 " → "02"
        static let sequenceNum     = 25..<29    // 4-char sequence number
        static let fixIdentifier   = 29..<34    // 5-char fix ID
        static let wptDesc         = 40..<44    // 4-char waypoint description code
        static let altitude1       = 84..<89    // 5 chars, feet MSL
        static let altitude2       = 89..<94
    }

    // Altitude descriptor at pos 82 ('+', '-', 'B', or ' ')
    static let altDescIndex = 82
    // wptDesc[2] (index 2 within the 4-char field = absolute pos 42) = fix function
    // FAA CIFP codes: 'A'=IAF, 'I'=IF, 'F'=FAF, 'M'=MAP
    static let wptFuncIndex = 42
}

extension String {
    /// Extract a fixed-width field from a CIFP record line.
    func arinc(_ range: Range<Int>) -> String {
        guard range.upperBound <= count else { return "" }
        let start = index(startIndex, offsetBy: range.lowerBound)
        let end   = index(startIndex, offsetBy: range.upperBound)
        return String(self[start..<end])
    }

    func arincChar(_ idx: Int) -> Character {
        guard idx < count else { return " " }
        return self[self.index(startIndex, offsetBy: idx)]
    }

    /// Parse a 5-char ARINC altitude field (feet MSL) or "FL" prefix for flight levels.
    func parseAltitudeFeet() -> Int? {
        let s = trimmingCharacters(in: .whitespaces)
        guard !s.isEmpty else { return nil }
        if s.hasPrefix("FL"), let fl = Int(s.dropFirst(2)) { return fl * 100 }
        return Int(s)
    }
}
