import Foundation

/// Implements ICAO Doc 8168 / FAA AC 91-116 cold temperature altitude corrections.
///
/// When OAT is below ISA temperature, the true altitude is lower than indicated.
/// Pilots must add a correction to published MSL altitudes to maintain true altitude.
struct ColdWeatherCalculator {

    /// ISA temperature at a given elevation (°C).
    /// Standard lapse rate: 1.98°C per 1000 ft (6.5°C per 1000 m).
    static func isaTemperature(elevationFeet: Int) -> Double {
        15.0 - (Double(elevationFeet) / 1000.0 * 1.98)
    }

    /// Altitude correction (feet) to add to a published MSL altitude.
    ///
    /// Returns 0 if OAT ≥ ISA (warm conditions require no correction).
    /// - Parameters:
    ///   - publishedAltitudeFeet: Published MSL altitude (feet)
    ///   - airportElevationFeet: Airport reference elevation (feet MSL)
    ///   - oatCelsius: Outside air temperature at the airport (°C)
    static func correctionFeet(
        publishedAltitudeFeet: Int,
        airportElevationFeet: Int,
        oatCelsius: Double
    ) -> Int {
        let isa = isaTemperature(elevationFeet: airportElevationFeet)
        guard oatCelsius < isa else { return 0 }

        let heightAboveAirport = Double(publishedAltitudeFeet - airportElevationFeet)
        guard heightAboveAirport > 0 else { return 0 }

        // ICAO formula: ΔH = H × (ISA − OAT) / (273 + OAT)
        let delta = heightAboveAirport * (isa - oatCelsius) / (273.0 + oatCelsius)

        // Round up to nearest 10 ft (conservative)
        return Int((delta / 10.0).rounded(.up)) * 10
    }

    static func correctedAltitudeFeet(
        publishedAltitudeFeet: Int,
        airportElevationFeet: Int,
        oatCelsius: Double
    ) -> Int {
        publishedAltitudeFeet + correctionFeet(
            publishedAltitudeFeet: publishedAltitudeFeet,
            airportElevationFeet: airportElevationFeet,
            oatCelsius: oatCelsius
        )
    }

    /// Whether temperature correction is required (OAT < ISA at airport elevation).
    static func correctionRequired(airportElevationFeet: Int, oatCelsius: Double) -> Bool {
        oatCelsius < isaTemperature(elevationFeet: airportElevationFeet)
    }
}
