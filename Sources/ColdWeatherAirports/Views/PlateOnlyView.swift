import SwiftUI

// MARK: - Manual fix model

struct ManualFix: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var label: String = ""      // e.g. "TURBO", "Step-down 1"
    var altText: String = ""    // published altitude as typed string
}

// MARK: - PlateOnlyView

/// Shown for approaches that exist in d-TPP but have no CIFP-coded fix data.
/// Lets the pilot enter their DA/MDA and any step-down altitudes from the plate.
struct PlateOnlyView: View {
    let chartName: String
    let airport: Airport

    @State private var oatCelsius: Double = -30
    @State private var useFahrenheit = false
    @State private var publishedDAText: String = ""
    @State private var manualFixes: [ManualFix] = []

    private var daStorageKey: String    { "da_plate_\(airport.id)_\(chartName)" }
    private var fixesStorageKey: String { "fixes_plate_\(airport.id)_\(chartName)" }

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
        lines.append("Cold Wx Corrections — \(airport.id) \(chartName)")
        lines.append("OAT: \(Int(oatCelsius))°C  Airport elev: \(airport.elevationFeet) ft MSL")
        lines.append("")
        if let da = publishedDA, let corrected = correctedDA {
            lines.append("DA/MDA: \(da) → \(corrected) ft (+\(corrected - da))")
        }
        for fix in manualFixes {
            guard let pub = Int(fix.altText) else { continue }
            let corrected = correctionRequired
                ? ColdWeatherCalculator.correctedAltitudeFeet(
                    publishedAltitudeFeet: pub,
                    airportElevationFeet: airport.elevationFeet,
                    oatCelsius: oatCelsius)
                : pub
            let label = fix.label.isEmpty ? "Fix" : fix.label
            lines.append("\(label): \(pub) → \(corrected) ft (+\(corrected - pub))")
        }
        if !correctionRequired { lines.append("\n(No correction required — OAT above ISA)") }
        return lines.joined(separator: "\n")
    }

    // MARK: - Body

    var body: some View {
        List {
            chartOnlyInfoSection
            temperatureSection
            if airport.elevationFeet == 0 { elevationWarningSection }
            if correctionRequired         { correctionNoteSection }
            daSection
            fixesSection
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle(chartName)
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
            if let data = UserDefaults.standard.data(forKey: fixesStorageKey),
               let decoded = try? JSONDecoder().decode([ManualFix].self, from: data) {
                manualFixes = decoded
            }
        }
        .onChange(of: publishedDAText) { _, v in
            UserDefaults.standard.set(v, forKey: daStorageKey)
        }
        .onChange(of: manualFixes) { _, fixes in
            if let data = try? JSONEncoder().encode(fixes) {
                UserDefaults.standard.set(data, forKey: fixesStorageKey)
            }
        }
    }

    // MARK: - Sections

    private var chartOnlyInfoSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 8) {
                Label("Chart Only Approach", systemImage: "doc.text.magnifyingglass")
                    .font(.headline)
                Text("This approach has no coded fix data in the FAA CIFP database. The app cannot auto-populate altitudes for it.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Divider()
                Text("How to use this screen:")
                    .font(.subheadline.bold())
                VStack(alignment: .leading, spacing: 4) {
                    Label("Open the plate in ForeFlight, Garmin Pilot, or AeroNav", systemImage: "1.circle.fill")
                    Label("Read the published DA/MDA and any step-down fix altitudes from the plate", systemImage: "2.circle.fill")
                    Label("Enter them below to get cold temperature corrected altitudes", systemImage: "3.circle.fill")
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
            }
            .padding(.vertical, 4)
        }
    }

    private var temperatureSection: some View {
        Section {
            VStack(spacing: 12) {
                HStack {
                    Text("OAT").font(.headline)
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
                Toggle("Show in °F", isOn: $useFahrenheit).font(.subheadline)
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
                Text("Airport elevation is unknown (0 ft). Corrections may be inaccurate.")
                    .font(.subheadline)
            } icon: {
                Image(systemName: "exclamationmark.triangle").foregroundStyle(.yellow)
            }
        }
    }

    private var correctionNoteSection: some View {
        Section {
            Label {
                Text("Cold temperature corrections required. Fly the corrected MSL altitudes shown below.")
                    .font(.subheadline)
            } icon: {
                Image(systemName: "thermometer.snowflake").foregroundStyle(.blue)
            }
        }
    }

    private var daSection: some View {
        Section {
            altitudeRow(label: "DA/MDA", altText: $publishedDAText)
        } header: {
            Text("Decision Altitude / MDA")
        } footer: {
            Text("Enter your published DA or MDA from the approach plate. Saved per approach.")
                .font(.caption)
        }
    }

    private var fixesSection: some View {
        Section {
            ForEach($manualFixes) { $fix in
                ManualFixRow(
                    fix: $fix,
                    airportElevation: airport.elevationFeet,
                    oatCelsius: oatCelsius,
                    correctionRequired: correctionRequired
                )
            }
            .onDelete { manualFixes.remove(atOffsets: $0) }

            Button {
                manualFixes.append(ManualFix())
            } label: {
                Label("Add Fix Altitude", systemImage: "plus.circle.fill")
                    .foregroundStyle(.blue)
            }
        } header: {
            Text("Step-Down Fix Altitudes")
        } footer: {
            Text("Add fixes from the approach plate. Tap a row to edit the name and altitude. Swipe to delete.")
                .font(.caption)
        }
    }

    // MARK: - Reusable altitude row (DA/MDA)

    @ViewBuilder
    private func altitudeRow(label: String, altText: Binding<String>) -> some View {
        let pub = Int(altText.wrappedValue)
        let corr: Int? = pub.map { p in
            correctionRequired
                ? ColdWeatherCalculator.correctedAltitudeFeet(
                    publishedAltitudeFeet: p,
                    airportElevationFeet: airport.elevationFeet,
                    oatCelsius: oatCelsius)
                : p
        }
        HStack(spacing: 8) {
            Text(label).font(.headline).fixedSize()
            TextField("—", text: altText)
                .keyboardType(.numberPad)
                .multilineTextAlignment(.center)
                .frame(width: 70)
                .font(.subheadline.monospacedDigit())
                .padding(.horizontal, 6).padding(.vertical, 4)
                .background(Color(.secondarySystemFill), in: RoundedRectangle(cornerRadius: 6))
            Text("ft").foregroundStyle(.secondary).font(.subheadline)
            if let p = pub, correctionRequired, let c = corr {
                Image(systemName: "arrow.right").font(.caption).foregroundStyle(.secondary)
                Text("\(c) ft").font(.title3.monospacedDigit().bold()).foregroundStyle(.red)
                Spacer()
                Text("+\(c - p) ft").font(.caption.monospacedDigit()).foregroundStyle(.orange)
            } else if pub != nil && !correctionRequired {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).font(.subheadline)
                Text("No correction").font(.caption).foregroundStyle(.secondary)
                Spacer()
            } else {
                Spacer()
            }
        }
        .padding(.vertical, 2)
    }
}

// MARK: - ManualFixRow

private struct ManualFixRow: View {
    @Binding var fix: ManualFix
    let airportElevation: Int
    let oatCelsius: Double
    let correctionRequired: Bool

    private var published: Int? { Int(fix.altText) }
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
            // Fix name field
            TextField("Fix name (e.g. TURBO)", text: $fix.label)
                .font(.headline)
                .submitLabel(.next)

            // Altitude row
            HStack(spacing: 8) {
                TextField("Alt", text: $fix.altText)
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.center)
                    .frame(width: 70)
                    .font(.subheadline.monospacedDigit())
                    .padding(.horizontal, 6).padding(.vertical, 4)
                    .background(Color(.secondarySystemFill), in: RoundedRectangle(cornerRadius: 6))

                Text("ft").foregroundStyle(.secondary).font(.subheadline)

                if let p = published, correctionRequired, let c = corrected {
                    Image(systemName: "arrow.right").font(.caption).foregroundStyle(.secondary)
                    Text("\(c) ft")
                        .font(.subheadline.monospacedDigit().bold())
                        .foregroundStyle(.red)
                    Spacer()
                    Text("+\(c - p) ft")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.orange)
                } else if published != nil && !correctionRequired {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                    Text("No correction").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                } else {
                    Spacer()
                }
            }
        }
        .padding(.vertical, 4)
    }
}
