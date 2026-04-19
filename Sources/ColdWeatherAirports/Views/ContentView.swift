import SwiftUI

struct ContentView: View {
    @StateObject private var store = DataStore()
    @State private var showFilePicker = false
    @State private var showAbout = false

    var body: some View {
        NavigationStack {
            AirportSearchView()
                .environmentObject(store)
                .navigationTitle("Cold Weather Altitudes")
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        if let label = store.airacCycleLabel {
                            AiracBadge(label: label, isStale: store.isCycleStale)
                        }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu {
                            Button("Download Current CIFP", systemImage: "arrow.down.to.line") {
                                store.downloadCIFP()
                            }
                            Divider()
                            Button("Import CIFP File…", systemImage: "doc.badge.arrow.up") {
                                showFilePicker = true
                            }
                            Button("Load Sample Data (6 airports)", systemImage: "tray.and.arrow.down") {
                                store.loadBundledSampleData()
                            }
                            Divider()
                            Button("About & How to Use…", systemImage: "info.circle") {
                                showAbout = true
                            }
                        } label: {
                            Label("Data", systemImage: "ellipsis.circle")
                        }
                    }
                }
        }
        .fileImporter(
            isPresented: $showFilePicker,
            allowedContentTypes: [.plainText, .data],
            allowsMultipleSelection: false
        ) { result in
            if case .success(let urls) = result, let url = urls.first {
                Task { await store.importCIFP(from: url) }
            }
        }
        .sheet(isPresented: $showAbout) { AboutView() }
        .alert("Error", isPresented: Binding(
            get: { store.errorMessage != nil },
            set: { _ in }
        )) {
            Button("OK") { }
        } message: {
            Text(store.errorMessage ?? "")
        }
    }
}

// MARK: - About / How to Use sheet

private struct AboutView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("What this app does") {
                    Label("Calculates FAA cold temperature altitude corrections for the 195 designated cold weather airports in the US", systemImage: "thermometer.snowflake")
                    Label("Corrections apply when OAT is below the ISA temperature at airport elevation", systemImage: "info.circle")
                }

                Section("What gets downloaded") {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("FAA CIFP — coded approach fix data").bold()
                            Text("Altitudes for each fix are read automatically from this database (~50 MB, updated every 28 days).")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    } icon: {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                    }
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("FAA d-TPP plate index").bold()
                            Text("A small index of chart names so the app knows which approaches exist, even when fix data isn't coded.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    } icon: {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                    }
                }

                Section("What is NOT downloaded") {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Actual PDF approach plates").bold()
                            Text("Use ForeFlight, Garmin Pilot, Jeppesen, or the FAA AeroNav app to view charts. For \"Chart Only\" approaches, read the published altitudes from your plate and enter them in the app to get corrected values.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    } icon: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.red)
                    }
                }

                Section("Keeping data current") {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Update every AIRAC cycle (28 days)").bold()
                            Text("Tap the ⋯ menu (top-right) → Download Current CIFP. The AIRAC badge in the top-left corner turns orange when your data is stale.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    } icon: {
                        Image(systemName: "calendar.badge.clock").foregroundStyle(.blue)
                    }
                }

                Section("Disclaimer") {
                    Text("This app is a pilot aid only. Always verify corrections against official FAA guidance (AC 91-116) and your aircraft's operating procedures. Not for sole navigational use.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("About & How to Use")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}

// MARK: - AIRAC cycle badge

private struct AiracBadge: View {
    let label: String
    let isStale: Bool

    var body: some View {
        HStack(spacing: 4) {
            if isStale {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.caption2)
                    .foregroundStyle(.orange)
            }
            Text("AIRAC \(label)")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(isStale ? .orange : .secondary)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .background(isStale ? Color.orange.opacity(0.12) : Color.secondary.opacity(0.1),
                    in: Capsule())
    }
}
