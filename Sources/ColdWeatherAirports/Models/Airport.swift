import Foundation

struct Airport: Identifiable, Hashable, Codable {
    let id: String  // ICAO identifier
    let name: String
    let elevationFeet: Int
    let latitude: Double
    let longitude: Double

    var icaoIdentifier: String { id }
}
