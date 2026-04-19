import Foundation

/// Parses the FAA d-TPP Metafile XML to extract IAP (instrument approach procedure)
/// names for every US airport.  Uses SAX so the ~6 MB file is never fully in memory.
///
/// URL: https://aeronav.faa.gov/d-tpp/{cycle}/d-TPP_Metafile.xml
/// Updated every 56 days (every 2 AIRAC cycles).
final class DTPPParser: NSObject {

    /// airport_id → [chart_name] for IAP records only.
    private(set) var procedures: [String: [String]] = [:]

    // SAX state
    private var currentAirportID: String?
    private var currentChartCode = ""
    private var currentChartName = ""
    private var inChartCode = false
    private var inChartName = false

    func parse(data: Data) {
        let parser = XMLParser(data: data)
        parser.delegate = self
        parser.parse()
    }

    // MARK: - Airport ID normalisation
    // d-TPP uses FAA location identifiers (e.g. "BAF", "7B2").
    // CIFP uses ICAO identifiers (e.g. "KBAF", "7B2").
    // Rule: 3-letter all-alpha FAA IDs get a "K" prefix for CONUS airports.
    //       IDs that start with a digit (e.g. "7B2") are already in ICAO form.
    static func normalise(_ dtppID: String) -> String {
        let trimmed = dtppID.trimmingCharacters(in: .whitespaces)
        if trimmed.count == 3, trimmed.first?.isLetter == true {
            return "K\(trimmed)"
        }
        return trimmed
    }
}

// MARK: - XMLParserDelegate

extension DTPPParser: XMLParserDelegate {

    func parser(_ parser: XMLParser,
                didStartElement elementName: String,
                namespaceURI: String?,
                qualifiedName _: String?,
                attributes attrs: [String: String]) {
        switch elementName {
        case "airport_name":
            currentAirportID = attrs["apt_ident"].map { DTPPParser.normalise($0) }
            currentChartCode = ""
            currentChartName = ""
        case "record":
            currentChartCode = ""
            currentChartName = ""
        case "chart_code":  inChartCode = true
        case "chart_name":  inChartName = true
        default: break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        let s = string  // may arrive in fragments
        if inChartCode { currentChartCode += s }
        if inChartName { currentChartName += s }
    }

    func parser(_ parser: XMLParser,
                didEndElement elementName: String,
                namespaceURI: String?,
                qualifiedName _: String?) {
        switch elementName {
        case "chart_code":
            inChartCode = false
            currentChartCode = currentChartCode.trimmingCharacters(in: .whitespacesAndNewlines)
        case "chart_name":
            inChartName = false
            currentChartName = currentChartName.trimmingCharacters(in: .whitespacesAndNewlines)
        case "record":
            if currentChartCode == "IAP",
               let airport = currentAirportID,
               !currentChartName.isEmpty {
                procedures[airport, default: []].append(currentChartName)
            }
            currentChartCode = ""
            currentChartName = ""
        case "airport_name":
            currentAirportID = nil
        default: break
        }
    }
}
