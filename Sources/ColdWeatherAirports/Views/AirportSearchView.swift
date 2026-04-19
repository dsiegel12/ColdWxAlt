import SwiftUI

struct AirportSearchView: View {
    @EnvironmentObject private var store: DataStore
    @State private var query = ""
    @State private var showReadyBanner = false

    var body: some View {
        Group {
            switch store.downloadState {
            case .notDownloaded:
                downloadPromptView
            case .downloading(let progress, let label):
                downloadProgressView(progress: progress, label: label)
            case .ready(let count):
                searchResultsView(airportCount: count)
            }
        }
        .onChange(of: store.downloadState) { _, state in
            if case .ready = state {
                showReadyBanner = true
                Task {
                    try? await Task.sleep(for: .seconds(3))
                    withAnimation { showReadyBanner = false }
                }
            }
        }
        .overlay(alignment: .top) {
            if showReadyBanner, case .ready(let count) = store.downloadState {
                ReadyBanner(airportCount: count)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .padding(.top, 8)
            }
        }
        .animation(.easeInOut, value: showReadyBanner)
    }

    // MARK: - Download prompt

    private var downloadPromptView: some View {
        ScrollView {
            VStack(spacing: 20) {

                // Header
                VStack(spacing: 8) {
                    Image(systemName: "thermometer.snowflake")
                        .font(.system(size: 60))
                        .foregroundStyle(.blue)
                    Text("Welcome to ColdWx Alt")
                        .font(.title2.bold())
                    Text("Cold temperature altitude corrections for IFR pilots at FAA-designated cold weather airports.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)
                }
                .padding(.top, 8)

                // Step 1 — Download
                GroupBox {
                    VStack(alignment: .leading, spacing: 10) {
                        Label("Step 1 — Download the FAA database", systemImage: "1.circle.fill")
                            .font(.headline)
                            .foregroundStyle(.blue)
                        Text("Tap the **⋯ button in the top-right corner** and choose **Download Current CIFP**, or tap the button below. This downloads ~50 MB of coded approach data and only needs to be repeated every 28 days.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)

                        // Visual arrow pointing toward top-right
                        HStack {
                            Spacer()
                            Label("Tap ⋯ up there →", systemImage: "arrow.up.right")
                                .font(.caption.bold())
                                .foregroundStyle(.blue)
                        }

                        Button {
                            store.downloadCIFP()
                        } label: {
                            Label("Download Current CIFP", systemImage: "arrow.down.to.line")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    .padding(4)
                }
                .padding(.horizontal)

                // Step 2 — Search
                GroupBox {
                    VStack(alignment: .leading, spacing: 8) {
                        Label("Step 2 — Search for an airport", systemImage: "2.circle.fill")
                            .font(.headline)
                            .foregroundStyle(.blue)
                        Text("Type an ICAO identifier (e.g. KBTV) or airport name. Only FAA-designated cold weather airports are included.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .padding(4)
                }
                .padding(.horizontal)

                // Step 3 — Get corrections
                GroupBox {
                    VStack(alignment: .leading, spacing: 8) {
                        Label("Step 3 — Get corrected altitudes", systemImage: "3.circle.fill")
                            .font(.headline)
                            .foregroundStyle(.blue)
                        Text("Select an approach, set the OAT, and the app shows corrected MSL altitudes for each fix. For chart-only approaches, enter the published altitudes from your plate in ForeFlight, Garmin Pilot, or AeroNav.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .padding(4)
                }
                .padding(.horizontal)

                // What is NOT included
                GroupBox {
                    VStack(alignment: .leading, spacing: 8) {
                        Label("Approach plates are NOT included", systemImage: "xmark.circle.fill")
                            .font(.subheadline.bold())
                            .foregroundStyle(.red)
                        Text("PDF approach plates are not downloaded. Use ForeFlight, Garmin Pilot, Jeppesen, or the FAA AeroNav app to view the actual charts.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(4)
                }
                .padding(.horizontal)

                Button("Try Sample Data (6 airports)") {
                    store.loadBundledSampleData()
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .padding(.bottom, 8)
            }
            .padding(.vertical)
        }
    }

    // MARK: - Progress

    private func downloadProgressView(progress: Double, label: String) -> some View {
        VStack(spacing: 20) {
            Image(systemName: "arrow.down.circle.dotted")
                .font(.system(size: 48))
                .foregroundStyle(.blue)
                .symbolEffect(.pulse)

            Text(label)
                .font(.headline)

            ProgressView(value: progress)
                .progressViewStyle(.linear)
                .padding(.horizontal, 40)

            Text("\(Int(progress * 100))%")
                .font(.title3.monospacedDigit().bold())
                .foregroundStyle(.secondary)

            Text("Don't close the app — this only happens once.")
                .font(.caption)
                .foregroundStyle(.tertiary)
                .multilineTextAlignment(.center)
                .padding(.horizontal)
        }
        .padding()
    }

    // MARK: - Search results

    private func searchResultsView(airportCount: Int) -> some View {
        List {
            // Stale data warning — shown at the top whenever the AIRAC cycle has expired
            if store.isCycleStale {
                StaleBanner { store.downloadCIFP() }
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 4, trailing: 16))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }

            if !store.searchResults.isEmpty {
                ForEach(store.searchResults) { airport in
                    NavigationLink(value: airport) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(airport.id).font(.headline)
                            Text(airport.name).font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                }
            } else if !query.isEmpty && !store.isSearching {
                ContentUnavailableView.search(text: query)
            } else if query.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.title2)
                        .foregroundStyle(.tertiary)
                    Text("Search \(airportCount.formatted()) airports")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Text("ICAO code or airport name")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 40)
                .listRowBackground(Color.clear)
            }
        }
        .searchable(text: $query, prompt: "ICAO or airport name")
        .onChange(of: query) { _, newQuery in store.search(query: newQuery) }
        .overlay(alignment: .center) {
            if store.isSearching { ProgressView() }
        }
        .navigationDestination(for: Airport.self) { airport in
            ApproachListView(airport: airport).environmentObject(store)
        }
    }
}

// MARK: - Stale data banner

private struct StaleBanner: View {
    let onUpdate: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .font(.title3)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Database Expired")
                        .font(.subheadline.bold())
                        .foregroundStyle(.primary)
                    Text("Your AIRAC data is more than 28 days old. Approach altitudes may have changed.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Button(action: onUpdate) {
                Label("Update Now", systemImage: "arrow.clockwise.circle.fill")
                    .font(.subheadline.bold())
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(.orange)
        }
        .padding(12)
        .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(Color.orange.opacity(0.4), lineWidth: 1)
        )
    }
}

// MARK: - Ready banner

private struct ReadyBanner: View {
    let airportCount: Int

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(.green)
            VStack(alignment: .leading, spacing: 1) {
                Text("Database Ready")
                    .font(.subheadline.bold())
                Text("\(airportCount.formatted()) airports loaded")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
        .padding(.horizontal)
        .shadow(color: .black.opacity(0.1), radius: 6, y: 3)
    }
}
