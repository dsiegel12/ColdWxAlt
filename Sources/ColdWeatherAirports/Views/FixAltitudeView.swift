import SwiftUI

struct FixAltitudeView: View {
    let approach: Approach
    let airport: Airport

    @State private var oatCelsius: Double = -30
    @State private var useFahrenheit = false
    @State private var publishedDAText: String = ""
    @FocusState private var daFieldFocused: Bool

    // Persist the DA/MDA per approach so pilots only enter it once.
    private var daStorageKey: String { "da_\(approach.id.uuidString)" }

    private var correctionRequired: Bool {
        ColdWeatherCalculator.correctionRequired(
            airportElevationFeet: airport.elevationFeet,
            oatCelsius: oatCelsius
        )
    }

    private var publishedDA: Int? { Int(publishedDAText) }

    private var correctedDA: Int? {
        guard let da = publishedDA, correctionRequired else { return publishedDA }
        return ColdWeatherCalculator.correctedAltitudeFeet(
            publishedAltitudeFeet: da,
            airportElevationFeet: airport.elevationFeet,
            oatCelsius: oatCelsius
        )
    }

    private var shareText: String {
        var lines: [String] = []
        lines.append("Cold Wx Corrections — \(airport.id) \(approach.identifier)")
        lines.append("OAT: \(Int(oatCelsius))°C  Airport elev: \(airport.elevationFeet) ft MSL")
        lines.append("")
        if let da = publishedDA, let corrected = correctedDA {
            let delta = corrected - da
            lines.append("DA/MDA: \(da) → \(corrected) ft (+\(delta))")
        }
        for fix in approach.fixes.filter({ $0.role != .map }) {
            guard let published = fix.altitudeConstraint?.primaryAltitudeFeet else { continue }
            let corrected = ColdWeatherCalculator.correctedAltitudeFeet(
                publishedAltitudeFeet: published,
                airportElevationFeet: airport.elevationFeet,
                oatCelsius: oatCelsius
            )
            let delta = corrected - published
            lines.append("\(fix.identifier) [\(fix.role.rawValue)]: \(published) → \(corrected) ft (+\(delta))")
        }
        if !correctionRequired {
            lines.append("\n(No correction required — OAT above ISA)")
        }
        return lines.joined(separator: "\n")
    }

    var body: some View {
        List {
            temperatureSection
            if airport.elevationFeet == 0 { elevationWarningSection }
            if correctionRequired       { correctionNoteSection }
            daSection
            fixesSection
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle(approach.identifier)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                ShareLink(item: shareText) {
                    Label("Share Corrections", systemImage: "square.and.arrow.up")
                }
            }
        }
        .onAppear {
            publishedDAText = UserDefaults.standard.string(forKey: daStorageKey) ?? ""
        }
        .onChange(of: publishedDAText) { _, value in
            UserDefaults.standard.set(value, forKey: daStorageKey)
        }
    }

    // MARK: - Sections

    private var temperatureSection: some View {
        Section {
            VStack(spacing: 12) {
                HStack {
                    Text("OAT")
                        .font(.headline)
                    Spacer()
                    Text(useFahrenheit
                         ? "\(Int(oatCelsius * 9 / 5 + 32))°F"
                         : "\(Int(oatCelsius))°C")
                        .font(.title2.monospacedDigit())
                        .foregroundStyle(correctionRequired ? .red : .primary)
                }
                Slider(value: $oatCelsius, in: -60...20, step: 1)
                    .tint(correctionRequired ? .red : .blue)
                HStack {
                    Text("-60°").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Text("+20°").font(.caption).foregroundStyle(.secondary)
                }
                .padding(.top, -8)
                Toggle("Show in °F", isOn: $useFahrenheit)
                    .font(.subheadline)
            }
            .padding(.vertical, 4)
        } header: {
            Text("Outside Air Temperature")
        } footer: {
            let isa = ColdWeatherCalculator.isaTemperature(elevationFeet: airport.elevationFeet)
            Text("ISA at \(airport.id) (\(airport.elevationFeet) ft): \(String(format: "%.1f", isa))°C")
        }
    }

    private var elevationWarningSection: some View {
        Section {
            Label {
                Text("Airport elevation is unknown (0 ft). Corrections may be inaccurate. Verify elevation on the approach plate.")
                    .font(.subheadline)
            } icon: {
                Image(systemName: "exclamationmark.triangle")
                    .foregroundStyle(.yellow)
            }
        }
    }

    private var correctionNoteSection: some View {
        Section {
            Label {
                Text("Cold temperature corrections required. Fly the corrected MSL altitudes shown below.")
                    .font(.subheadline)
            } icon: {
                Image(systemName: "thermometer.snowflake")
                    .foregroundStyle(.blue)
            }
        }
    }

    private var daSection: some View {
        Section {
            // Single compact row: label | field | → corrected
            HStack(spacing: 8) {
                Text("DA/MDA")
                    .font(.headline)
                    .fixedSize()

                TextField("—", text: $publishedDAText)
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.center)
                    .focused($daFieldFocused)
                    .frame(width: 70)
                    .font(.subheadline.monospacedDigit())
                    .padding(.horizontal, 6)
                    .padding(.vertical, 4)
                    .background(Color(.secondarySystemFill), in: RoundedRectangle(cornerRadius: 6))

                Text("ft")
                    .foregroundStyle(.secondary)
                    .font(.subheadline)

                if let da = publishedDA, correctionRequired, let corrected = correctedDA {
                    Image(systemName: "arrow.right")
                        .font(.caption).foregroundStyle(.secondary)
                    Text("\(corrected) ft")
                        .font(.title3.monospacedDigit().bold())
                        .foregroundStyle(.red)
                    Spacer()
                    Text("+\(corrected - da) ft")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.orange)
                } else if publishedDA != nil && !correctionRequired {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                        .font(.subheadline)
                    Text("No correction")
                        .font(.caption).foregroundStyle(.secondary)
                    Spacer()
                } else {
                    Spacer()
                }
            }
            .padding(.vertical, 2)
        } header: {
            Text("Decision Altitude / MDA")
        } footer: {
            Text("Enter your published DA or MDA (LPV, LNAV/VNAV, or LNAV). Saved per approach.")
                .font(.caption)
        }
    }

    private var fixesSection: some View {
        Section("Fix Altitudes") {
            ForEach(approach.fixes.filter { $0.role != .map }) { fix in
                FixRow(
                    fix: fix,
                    airportElevation: airport.elevationFeet,
                    oatCelsius: oatCelsius,
                    correctionRequired: correctionRequired
                )
            }
        }
    }
}

// MARK: - FixRow

private struct FixRow: View {
    let fix: ApproachFix
    let airportElevation: Int
    let oatCelsius: Double
    let correctionRequired: Bool

    private var published: Int? { fix.altitudeConstraint?.primaryAltitudeFeet }

    private var corrected: Int? {
        guard let p = published, correctionRequired else { return published }
        return ColdWeatherCalculator.correctedAltitudeFeet(
            publishedAltitudeFeet: p,
            airportElevationFeet: airportElevation,
            oatCelsius: oatCelsius
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(fix.identifier)
                    .font(.headline)
                Spacer()
                Text(fix.role.rawValue)
                    .font(.caption)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(roleColor(fix.role).opacity(0.15), in: Capsule())
                    .foregroundStyle(roleColor(fix.role))
            }

            if let p = published {
                if correctionRequired, let c = corrected {
                    HStack(spacing: 8) {
                        VStack(alignment: .leading) {
                            Text("Published").font(.caption).foregroundStyle(.secondary)
                            Text(altLabel(fix.altitudeConstraint!, value: p))
                                .font(.subheadline.monospacedDigit())
                                .strikethrough()
                                .foregroundStyle(.secondary)
                        }
                        Image(systemName: "arrow.right")
                            .font(.caption).foregroundStyle(.secondary)
                        VStack(alignment: .leading) {
                            Text("Corrected").font(.caption).foregroundStyle(.secondary)
                            Text("\(c) ft")
                                .font(.subheadline.monospacedDigit())
                                .foregroundStyle(.red)
                        }
                        Spacer()
                        Text("+\(c - p) ft")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.orange)
                    }
                } else {
                    Text(altLabel(fix.altitudeConstraint!, value: p))
                        .font(.subheadline.monospacedDigit())
                }
            } else {
                Text("No altitude constraint")
                    .font(.subheadline)
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.vertical, 4)
    }

    private func altLabel(_ c: AltitudeConstraint, value: Int) -> String {
        switch c {
        case .at:                    return "\(value) ft"
        case .atOrAbove:             return "≥ \(value) ft"
        case .atOrBelow:             return "≤ \(value) ft"
        case .between(let l, let h): return "\(l)–\(h) ft"
        }
    }

    private func roleColor(_ role: FixRole) -> Color {
        switch role {
        case .faf:    return .red
        case .iaf:    return .blue
        case .map:    return .purple
        case .missed: return .orange
        default:      return .gray
        }
    }
}
