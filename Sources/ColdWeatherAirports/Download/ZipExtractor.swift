import Foundation

/// Minimal ZIP reader — memory-maps the archive and streams the extracted entry to disk.
enum ZipExtractor {

    enum Error: Swift.Error {
        case fileNotFound(String)
        case decompressionFailed(Int32)
        case invalidArchive
    }

    /// Extract the first entry whose filename contains `nameFragment` to `destinationURL`.
    /// Pass `nameFragment: ""` to extract the very first entry regardless of name.
    static func extract(nameFragment: String, from zipURL: URL, to destinationURL: URL) throws {
        // Memory-map the archive so byte-offset arithmetic is trivial and there are no
        // FileHandle seek issues.
        let zip = try Data(contentsOf: zipURL, options: .alwaysMapped)

        // Create / truncate destination before writing.
        FileManager.default.createFile(atPath: destinationURL.path, contents: Data())
        let output = try FileHandle(forWritingTo: destinationURL)
        defer { output.closeFile() }

        var pos = 0
        while pos + 30 <= zip.count {
            // Local file header signature PK\x03\x04
            guard zip[pos] == 0x50, zip[pos+1] == 0x4B,
                  zip[pos+2] == 0x03, zip[pos+3] == 0x04 else {
                pos += 1
                continue
            }

            let gpFlag           = le16(zip, pos + 6)
            let method           = Int(le16(zip, pos + 8))
            var compressedSize   = Int64(le32(zip, pos + 18))
            var uncompressedSize = Int64(le32(zip, pos + 22))
            let nameLen          = Int(le16(zip, pos + 26))
            let extraLen         = Int(le16(zip, pos + 28))
            let hasDataDesc      = (gpFlag & 0x0008) != 0

            let nameStart = pos + 30
            guard nameStart + nameLen <= zip.count else { break }

            let filename = String(data: zip[nameStart ..< nameStart + nameLen], encoding: .utf8)
                        ?? String(data: zip[nameStart ..< nameStart + nameLen], encoding: .ascii)
                        ?? ""

            let extraStart = nameStart + nameLen
            let dataStart  = extraStart + extraLen
            guard dataStart <= zip.count else { break }

            // Parse ZIP64 extended info from extra field if sizes are 0xFFFFFFFF.
            if extraLen >= 4 && (compressedSize == 0xFFFF_FFFF || uncompressedSize == 0xFFFF_FFFF) {
                var ep = extraStart
                while ep + 4 <= extraStart + extraLen {
                    let tag  = Int(le16(zip, ep))
                    let size = Int(le16(zip, ep + 2))
                    if tag == 0x0001 {
                        var vp = ep + 4
                        if uncompressedSize == 0xFFFF_FFFF, vp + 8 <= zip.count {
                            uncompressedSize = Int64(bitPattern: le64(zip, vp)); vp += 8
                        }
                        if compressedSize == 0xFFFF_FFFF, vp + 8 <= zip.count {
                            compressedSize = Int64(bitPattern: le64(zip, vp))
                        }
                        break
                    }
                    ep += 4 + size
                }
            }

            let sizeKnown = !hasDataDesc && compressedSize > 0

            if filename.contains(nameFragment) {
                // Determine compressed data slice.  If size is unknown (data-descriptor flag),
                // pass the rest of the file — inflate stops at Z_STREAM_END automatically.
                let dataEnd = sizeKnown ? dataStart + Int(compressedSize) : zip.count
                guard dataEnd <= zip.count else { break }

                switch method {
                case 0:
                    output.write(zip[dataStart ..< dataEnd])
                case 8:
                    try inflateSlice(zip[dataStart ..< dataEnd], to: output)
                default:
                    throw Error.invalidArchive
                }
                return
            }

            // Skip to next entry.
            if sizeKnown {
                pos = dataStart + Int(compressedSize)
            } else {
                break  // can't skip an entry with unknown compressed size
            }
        }

        throw Error.fileNotFound("zip_bytes=\(zip.count)_frag=\(nameFragment)")
    }

    // MARK: - Raw DEFLATE inflate (zip uses -15 window bits = no zlib header)

    private static func inflateSlice(_ input: Data, to output: FileHandle) throws {
        let outBufSize = 131072
        let outBuf = UnsafeMutablePointer<UInt8>.allocate(capacity: outBufSize)
        defer { outBuf.deallocate() }

        var z = z_stream()
        let rc = inflateInit2_(&z, -15, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size))
        guard rc == Z_OK else { throw Error.decompressionFailed(rc) }
        defer { inflateEnd(&z) }

        try input.withUnsafeBytes { (raw: UnsafeRawBufferPointer) throws in
            guard let base = raw.baseAddress else { return }
            z.next_in  = UnsafeMutablePointer(mutating: base.assumingMemoryBound(to: UInt8.self))
            z.avail_in = uInt(raw.count)

            while true {
                z.next_out  = outBuf
                z.avail_out = uInt(outBufSize)
                let ret = inflate(&z, Z_NO_FLUSH)

                let produced = outBufSize - Int(z.avail_out)
                if produced > 0 { output.write(Data(bytes: outBuf, count: produced)) }

                if ret == Z_STREAM_END { break }
                guard ret == Z_OK else { throw Error.decompressionFailed(ret) }
                if z.avail_in == 0 { break }
            }
        }
    }

    // MARK: - Little-endian helpers (direct Data subscript — safe since we bounds-check above)

    private static func le16(_ d: Data, _ o: Int) -> UInt16 {
        UInt16(d[o]) | UInt16(d[o + 1]) << 8
    }
    private static func le32(_ d: Data, _ o: Int) -> UInt32 {
        UInt32(d[o]) | UInt32(d[o+1]) << 8 | UInt32(d[o+2]) << 16 | UInt32(d[o+3]) << 24
    }
    private static func le64(_ d: Data, _ o: Int) -> UInt64 {
        UInt64(d[o])   | UInt64(d[o+1]) << 8  | UInt64(d[o+2]) << 16 | UInt64(d[o+3]) << 24 |
        UInt64(d[o+4]) << 32 | UInt64(d[o+5]) << 40 | UInt64(d[o+6]) << 48 | UInt64(d[o+7]) << 56
    }
}
