import Foundation

/// Computes AIRAC cycle identifiers and FAA CIFP download URLs.
/// Anchor: AIRAC 2501 effective January 23, 2025.
struct AIRACCycle: Equatable {
    let year: Int
    let number: Int     // 1–13 (or 14 in rare years)
    let effectiveDate: Date

    /// Zero-padded 4-char code, e.g. "2604"
    var code: String { String(format: "%02d%02d", year % 100, number) }

    /// FAA names files CIFP_YYMMDD.zip using the cycle effective date.
    var downloadURL: URL {
        let cal = Calendar(identifier: .gregorian)
        let y = cal.component(.year, from: effectiveDate) % 100
        let m = cal.component(.month, from: effectiveDate)
        let d = cal.component(.day, from: effectiveDate)
        let datePart = String(format: "%02d%02d%02d", y, m, d)
        return URL(string: "https://aeronav.faa.gov/Upload_313-d/cifp/CIFP_\(datePart).zip")!
    }

    /// FAA d-TPP metafile — lists every published instrument approach plate.
    /// Published every 56 days; the same file covers two AIRAC cycles.
    var dtppURL: URL {
        URL(string: "https://aeronav.faa.gov/d-tpp/\(code)/xml_data/d-TPP_Metafile.xml")!
    }

    /// The cycle immediately before this one (fallback if current hasn't been published yet).
    var previous: AIRACCycle {
        AIRACCycle.cycle(for: effectiveDate.addingTimeInterval(-1))
    }

    static var current: AIRACCycle { cycle(for: Date()) }

    static func cycle(for date: Date) -> AIRACCycle {
        var comps = DateComponents()
        comps.year = 2025; comps.month = 1; comps.day = 23
        let anchor = Calendar.current.date(from: comps)!

        let days = max(0, Calendar.current.dateComponents([.day], from: anchor, to: date).day ?? 0)
        let n = days / 28  // complete cycles since AIRAC 2501

        let cycleStart = anchor.addingTimeInterval(TimeInterval(n * 28 * 86400))
        let year = Calendar.current.component(.year, from: cycleStart)

        // Walk back to find the first cycle that starts in this calendar year
        var m = n
        while m > 0 {
            let prev = anchor.addingTimeInterval(TimeInterval((m - 1) * 28 * 86400))
            if Calendar.current.component(.year, from: prev) < year { break }
            m -= 1
        }

        return AIRACCycle(year: year, number: n - m + 1, effectiveDate: cycleStart)
    }
}
