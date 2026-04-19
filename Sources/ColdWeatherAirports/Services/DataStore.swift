import Foundation
import Combine

@MainActor
final class DataStore: ObservableObject {

    // MARK: - Published state

    @Published private(set) var downloadState: DownloadUIState = .notDownloaded
    @Published private(set) var searchResults: [Airport] = []
    @Published private(set) var isSearching = false
    @Published private(set) var airacCycleLabel: String?
    @Published private(set) var isCycleStale = false
    @Published private(set) var errorMessage: String?

    enum DownloadUIState: Equatable {
        case notDownloaded
        case downloading(progress: Double, label: String)
        case ready(airportCount: Int)
    }

    // MARK: - Private

    private let db       = ApproachDatabase.shared
    private let downloader = CIFPDownloadService()
    private var searchTask: Task<Void, Never>?

    // MARK: - Init

    init() {
        if db.hasData {
            // If the DB has far more airports than the cold-weather list, it was built
            // without the filter. Wipe it so the user re-downloads the trimmed version.
            if db.totalAirportCount > ColdWeatherAirportList.identifiers.count * 2 {
                db.clearAll()
                downloadState = .notDownloaded
                return
            }
            refreshReadyState()
            if db.hasStaleOrMissingPlates {
                db.clearPlates()
                fetchPlatesInBackground()
            }
        }
    }

    // MARK: - Public API

    func downloadCIFP() {
        let cycle = AIRACCycle.current
        Task {
            await downloader.download(cycle: cycle) { [weak self] state in
                Task { @MainActor [weak self] in
                    self?.handleDownloadState(state, cycle: cycle)
                }
            }
        }
    }

    func search(query: String) {
        searchTask?.cancel()
        guard !query.isEmpty else { searchResults = []; return }
        isSearching = true
        searchTask = Task {
            let q = query.uppercased()
            let results = await Task.detached { [db] in db.searchAirports(query: q) }.value
            guard !Task.isCancelled else { return }
            searchResults = results
            isSearching = false
        }
    }

    func approaches(for airport: Airport) -> [Approach] {
        db.approaches(for: airport.id)
    }

    /// IAP chart names from d-TPP that are NOT already covered by a CIFP-coded approach.
    func plateOnlyNames(for icao: String) -> [String] {
        db.plateOnlyNames(for: icao)
    }


    func loadBundledSampleData() {
        guard let url = Bundle.main.url(forResource: "SampleApproaches", withExtension: "json") else {
            errorMessage = "Sample data not found."
            return
        }
        do {
            let decoded = try JSONDecoder().decode(SampleDataFile.self, from: Data(contentsOf: url))
            try db.replaceAll(airports: decoded.airports, approaches: decoded.approaches)
            db.storedCycle = ""
            refreshReadyState()
        } catch {
            errorMessage = "Sample data error: \(error.localizedDescription)"
        }
    }

    func importCIFP(from url: URL) async {
        downloadState = .downloading(progress: 0, label: "Parsing…")
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        do {
            let parser = CIFPParser()
            let result = try await Task.detached(priority: .userInitiated) { try parser.parse(cifpURL: url) }.value
            try await Task.detached(priority: .userInitiated) { [db, result] in
                try db.replaceAll(airports: Array(result.airports.values), approaches: result.approaches)
            }.value
            if let c = result.airacCycle { db.storedCycle = c }
            refreshReadyState()
        } catch {
            errorMessage = "Parse failed: \(error.localizedDescription)"
            if db.hasData { refreshReadyState() } else { downloadState = .notDownloaded }
        }
    }

    // MARK: - Private helpers

    /// Silently fetches d-TPP plate names in the background when CIFP data exists
    /// but the plates table is empty (e.g. after an app update that added plate support).
    private func fetchPlatesInBackground() {
        let cycle = AIRACCycle.current
        Task {
            do {
                try await downloader.downloadPlatesOnly(cycle: cycle)
                objectWillChange.send()
            } catch {
                errorMessage = "Plate index: \(error.localizedDescription)"
            }
        }
    }

    private func handleDownloadState(_ state: CIFPDownloadService.State, cycle: AIRACCycle) {
        switch state {
        case .idle:
            break
        case .downloading(let p):
            let mb = Int(p * 50)
            downloadState = .downloading(progress: p, label: "Downloading… \(mb) MB")
        case .extracting:
            downloadState = .downloading(progress: 0.6, label: "Extracting…")
        case .parsing(let p):
            downloadState = .downloading(progress: 0.6 + p * 0.35, label: "Parsing procedures…")
        case .loadingPlates:
            downloadState = .downloading(progress: 0.95, label: "Loading approach plates…")
        case .done:
            refreshReadyState()
        case .failed(let msg):
            errorMessage = "Download failed: \(msg)"
            if db.hasData { refreshReadyState() } else { downloadState = .notDownloaded }
        }
    }

    private func refreshReadyState() {
        let cycle = db.storedCycle
        let count = countAirports()
        downloadState = .ready(airportCount: count)
        airacCycleLabel = cycle.isEmpty ? nil : formatCycle(cycle)
        isCycleStale = !cycle.isEmpty && isStale(cycle)
    }

    private func countAirports() -> Int {
        db.hasData ? db.totalAirportCount : 0
    }

    private func formatCycle(_ code: String) -> String {
        guard code.count == 4 else { return code }
        return "20\(code.prefix(2)) / \(code.suffix(2))"
    }

    private func isStale(_ code: String) -> Bool {
        guard code.count == 4,
              let yy = Int(code.prefix(2)), let nn = Int(code.suffix(2)) else { return false }
        var comps = DateComponents(); comps.year = 2000 + yy; comps.month = 1; comps.day = 23
        // Approximate: cycle start = anchor + (nn-1) * 28 days within the year
        guard let anchor = Calendar.current.date(from: comps) else { return false }
        let cycleStart = anchor.addingTimeInterval(TimeInterval((nn - 1) * 28 * 86400))
        return Date() > cycleStart.addingTimeInterval(28 * 86400)
    }
}

private struct SampleDataFile: Codable {
    let airports: [Airport]
    let approaches: [Approach]
}
