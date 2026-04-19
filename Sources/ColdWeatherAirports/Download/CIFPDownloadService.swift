import Foundation

/// Downloads the current FAA CIFP zip, extracts it, parses it, and writes to ApproachDatabase.
actor CIFPDownloadService {

    enum State {
        case idle
        case downloading(progress: Double)
        case extracting
        case parsing(progress: Double)
        case loadingPlates
        case done
        case failed(String)
    }

    enum DownloadError: LocalizedError {
        case httpError(Int, URL)
        case notAZipFile(URL)

        var errorDescription: String? {
            switch self {
            case .httpError(let code, let url):
                return "FAA server returned HTTP \(code) for \(url.lastPathComponent). The cycle may not be published yet — try again tomorrow or import a CIFP file manually."
            case .notAZipFile(let url):
                return "Downloaded file from \(url.lastPathComponent) is not a valid ZIP archive. The FAA URL may have changed."
            }
        }
    }

    private(set) var state: State = .idle

    private let database = ApproachDatabase.shared
    private let parser   = CIFPParser()
    private let tempZip  = FileManager.default.temporaryDirectory.appendingPathComponent("CIFP.zip")
    private let tempTxt  = FileManager.default.temporaryDirectory.appendingPathComponent("FAACIFP18")

    // MARK: - Public

    func download(cycle: AIRACCycle, onStateChange: @escaping (State) -> Void) async {
        state = .downloading(progress: 0)
        onStateChange(state)

        do {
            // 1. Download zip — try current cycle, fall back one cycle if 404
            let downloadURL = try await resolveURL(preferredCycle: cycle)
            try await downloadFile(url: downloadURL, to: tempZip) { progress in
                Task { [weak self] in
                    await self?.updateState(.downloading(progress: progress), notify: onStateChange)
                }
            }

            // 2. Validate it's actually a zip
            try validateZip(at: tempZip, sourceURL: downloadURL)

            // 3. Extract — try name match first, then fall back to first entry
            await updateState(.extracting, notify: onStateChange)
            try ZipExtractor.extract(nameFragment: "FAACIFP18", from: tempZip, to: tempTxt)

            // 4. Parse + store
            await updateState(.parsing(progress: 0), notify: onStateChange)
            try await parseAndStore(cycle: cycle, onProgress: { p in
                Task { [weak self] in
                    await self?.updateState(.parsing(progress: p), notify: onStateChange)
                }
            })

            // 5. Download d-TPP plates (best-effort during full CIFP download)
            await updateState(.loadingPlates, notify: onStateChange)
            try? await downloadAndStorePlates(cycle: cycle)

            database.storedCycle = cycle.code
            await updateState(.done, notify: onStateChange)

        } catch {
            await updateState(.failed(error.localizedDescription), notify: onStateChange)
        }

        try? FileManager.default.removeItem(at: tempZip)
        try? FileManager.default.removeItem(at: tempTxt)
    }

    /// Downloads only the d-TPP plate index (no CIFP re-download).
    /// Throws a descriptive error so the caller can surface it to the user.
    func downloadPlatesOnly(cycle: AIRACCycle) async throws {
        try await downloadAndStorePlates(cycle: cycle)
    }

    // MARK: - URL resolution

    /// Try the current cycle URL; if 404, try the previous cycle (FAA sometimes publishes a day late).
    /// Uses a HEAD request so we don't download 50 MB just to check availability.
    private func resolveURL(preferredCycle: AIRACCycle) async throws -> URL {
        let urls = [preferredCycle.downloadURL, preferredCycle.previous.downloadURL]
        for url in urls {
            var req = URLRequest(url: url)
            req.httpMethod = "HEAD"
            let (_, response) = try await URLSession.shared.data(for: req)
            if let http = response as? HTTPURLResponse, http.statusCode == 200 {
                return url
            }
        }
        // Both 404 — throw with the primary URL for a clear error message
        throw DownloadError.httpError(404, preferredCycle.downloadURL)
    }

    // MARK: - Validation

    private func validateZip(at url: URL, sourceURL: URL) throws {
        let fh = try FileHandle(forReadingFrom: url)
        defer { fh.closeFile() }
        let magic = fh.readData(ofLength: 4)
        // ZIP local file header signature: PK\x03\x04
        guard magic.count == 4,
              magic[0] == 0x50, magic[1] == 0x4B,
              magic[2] == 0x03, magic[3] == 0x04 else {
            throw DownloadError.notAZipFile(sourceURL)
        }
    }

    // MARK: - Private helpers

    private func updateState(_ s: State, notify: @escaping (State) -> Void) async {
        state = s
        notify(s)
    }

    private func downloadFile(url: URL, to dest: URL,
                              onProgress: @escaping (Double) -> Void) async throws {
        let (asyncBytes, response) = try await URLSession.shared.bytes(from: url)
        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            throw DownloadError.httpError(http.statusCode, url)
        }
        let total = response.expectedContentLength

        FileManager.default.createFile(atPath: dest.path, contents: nil)
        let fh = try FileHandle(forWritingTo: dest)
        defer { fh.closeFile() }

        var received: Int64 = 0
        var chunk = Data()
        chunk.reserveCapacity(65536)

        for try await byte in asyncBytes {
            chunk.append(byte)
            received += 1
            if chunk.count >= 65536 {
                fh.write(chunk)
                chunk.removeAll(keepingCapacity: true)
                if total > 0 { onProgress(Double(received) / Double(total)) }
            }
        }
        if !chunk.isEmpty { fh.write(chunk) }
    }

    /// Downloads the FAA d-TPP Metafile XML and stores IAP plate names.
    /// Tries the current cycle URL, then falls back to the previous cycle.
    /// Throws a descriptive error so problems are visible rather than silently lost.
    private func downloadAndStorePlates(cycle: AIRACCycle) async throws {
        var lastError = "No d-TPP URLs succeeded"
        let candidateURLs = [cycle.dtppURL, cycle.previous.dtppURL]
        for url in candidateURLs {
            do {
                let (data, response) = try await URLSession.shared.data(from: url)
                if let http = response as? HTTPURLResponse, http.statusCode != 200 {
                    lastError = "HTTP \(http.statusCode) — \(url.absoluteString)"
                    continue
                }
                guard !data.isEmpty else {
                    lastError = "Empty response — \(url.absoluteString)"
                    continue
                }
                let dtppParser = DTPPParser()
                dtppParser.parse(data: data)
                guard !dtppParser.procedures.isEmpty else {
                    lastError = "No IAP records parsed — \(url.absoluteString)"
                    continue
                }
                let filtered = dtppParser.procedures.filter {
                    ColdWeatherAirportList.identifiers.contains($0.key)
                }
                try database.replacePlates(filtered)
                return   // success
            } catch {
                lastError = "\(url.absoluteString): \(error.localizedDescription)"
            }
        }
        throw NSError(domain: "DTPPDownload", code: 0,
                      userInfo: [NSLocalizedDescriptionKey: lastError])
    }

    private func parseAndStore(cycle: AIRACCycle,
                               onProgress: @escaping (Double) -> Void) async throws {
        let fileSize = (try? FileManager.default.attributesOfItem(atPath: tempTxt.path)[.size] as? Int64) ?? 1
        let result = try await Task.detached(priority: .userInitiated) { [parser, tempTxt] in
            try parser.parse(cifpURL: tempTxt, onProgress: { bytesRead in
                onProgress(Double(bytesRead) / Double(fileSize))
            })
        }.value

        try await Task.detached(priority: .userInitiated) { [database, result] in
            try database.replaceAll(airports: Array(result.airports.values), approaches: result.approaches)
        }.value
    }
}
