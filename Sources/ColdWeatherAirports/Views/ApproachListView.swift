import SwiftUI

struct ApproachListView: View {
    let airport: Airport
    @EnvironmentObject private var store: DataStore

    private var codedApproaches: [Approach] { store.approaches(for: airport) }
    private var plateOnlyNames: [String]    { store.plateOnlyNames(for: airport.id) }

    var body: some View {
        List {
            // CIFP-coded approaches — full fix altitude data available
            if !codedApproaches.isEmpty {
                Section {
                    ForEach(codedApproaches) { approach in
                        NavigationLink(value: approach) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(approach.identifier).font(.headline)
                                Text("\(approach.fixes.count) fix\(approach.fixes.count == 1 ? "" : "es")")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }

            // d-TPP plate-only procedures — DA/MDA correction only
            if !plateOnlyNames.isEmpty {
                Section("Chart Only") {
                    ForEach(plateOnlyNames, id: \.self) { name in
                        NavigationLink {
                            PlateOnlyView(chartName: name, airport: airport)
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(name).font(.headline)
                                Text("No coded fix data")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("\(airport.id) — \(airport.name)")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(for: Approach.self) { approach in
            FixAltitudeView(approach: approach, airport: airport)
        }
        .overlay {
            if codedApproaches.isEmpty && plateOnlyNames.isEmpty {
                ContentUnavailableView(
                    "No Approaches",
                    systemImage: "arrow.down.to.line",
                    description: Text("No published approaches found for \(airport.id).")
                )
            }
        }
    }
}
