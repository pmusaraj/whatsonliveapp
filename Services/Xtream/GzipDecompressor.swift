import Foundation
import zlib

enum GzipDecompressor {
    enum DecompressionError: Error {
        case failed
        case outputLimitExceeded
    }

    static func isGzipped(_ data: Data) -> Bool {
        data.count >= 2 &&
            data[data.startIndex] == 0x1F &&
            data[data.index(after: data.startIndex)] == 0x8B
    }

    static func decompressIfNeeded(
        _ data: Data,
        maxOutputBytes: Int = 120 * 1024 * 1024
    ) throws -> Data {
        guard isGzipped(data) else { return data }
        guard !data.isEmpty else { return Data() }

        var stream = z_stream()
        let initStatus = inflateInit2_(
            &stream,
            MAX_WBITS + 32,
            ZLIB_VERSION,
            Int32(MemoryLayout<z_stream>.size)
        )
        guard initStatus == Z_OK else {
            throw DecompressionError.failed
        }
        defer { inflateEnd(&stream) }

        let chunkSize = 65_536
        var output = Data()
        var chunk = [UInt8](repeating: 0, count: chunkSize)

        let status: Int32 = try data.withUnsafeBytes { rawBuffer in
            guard let baseAddress = rawBuffer.bindMemory(to: Bytef.self).baseAddress else {
                return Z_DATA_ERROR
            }
            stream.next_in = UnsafeMutablePointer<Bytef>(mutating: baseAddress)
            stream.avail_in = uInt(data.count)

            var rc: Int32 = Z_OK
            while true {
                let produced: Int = chunk.withUnsafeMutableBufferPointer { bufferPointer in
                    stream.next_out = bufferPointer.baseAddress
                    stream.avail_out = uInt(chunkSize)
                    rc = inflate(&stream, Z_NO_FLUSH)
                    return chunkSize - Int(stream.avail_out)
                }

                if produced > 0 {
                    if output.count + produced > maxOutputBytes {
                        throw DecompressionError.outputLimitExceeded
                    }
                    output.append(chunk, count: produced)
                }

                if rc == Z_STREAM_END {
                    break
                }
                if rc != Z_OK {
                    throw DecompressionError.failed
                }
            }
            return rc
        }

        guard status == Z_STREAM_END else {
            throw DecompressionError.failed
        }
        return output
    }

    static func decompressFileIfNeeded(
        at sourceURL: URL,
        maxOutputBytes: Int = 250 * 1024 * 1024
    ) throws -> URL {
        let inputHandle = try FileHandle(forReadingFrom: sourceURL)
        defer { try? inputHandle.close() }

        let magic = try inputHandle.read(upToCount: 2) ?? Data()
        guard isGzipped(magic) else {
            return sourceURL
        }
        try inputHandle.seek(toOffset: 0)

        let destinationURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("epg-unpacked-\(UUID().uuidString).xml")
        FileManager.default.createFile(atPath: destinationURL.path, contents: nil)
        let outputHandle = try FileHandle(forWritingTo: destinationURL)
        var succeeded = false
        defer {
            try? outputHandle.close()
            if !succeeded {
                try? FileManager.default.removeItem(at: destinationURL)
            }
        }

        var stream = z_stream()
        let initStatus = inflateInit2_(
            &stream,
            MAX_WBITS + 32,
            ZLIB_VERSION,
            Int32(MemoryLayout<z_stream>.size)
        )
        guard initStatus == Z_OK else {
            throw DecompressionError.failed
        }
        defer { inflateEnd(&stream) }

        let chunkSize = 65_536
        var outChunk = [UInt8](repeating: 0, count: chunkSize)
        var totalWritten = 0

        while true {
            let inData = try inputHandle.read(upToCount: chunkSize) ?? Data()
            if inData.isEmpty {
                break
            }

            let finished = try inData.withUnsafeBytes { rawBuffer -> Bool in
                guard let baseAddress = rawBuffer.bindMemory(to: Bytef.self).baseAddress else {
                    return true
                }
                stream.next_in = UnsafeMutablePointer<Bytef>(mutating: baseAddress)
                stream.avail_in = uInt(inData.count)

                while stream.avail_in > 0 {
                    var rc: Int32 = Z_OK
                    let produced = outChunk.withUnsafeMutableBufferPointer { bufferPointer in
                        stream.next_out = bufferPointer.baseAddress
                        stream.avail_out = uInt(chunkSize)
                        rc = inflate(&stream, Z_NO_FLUSH)
                        return chunkSize - Int(stream.avail_out)
                    }

                    if produced > 0 {
                        totalWritten += produced
                        if totalWritten > maxOutputBytes {
                            throw DecompressionError.outputLimitExceeded
                        }
                        try outputHandle.write(contentsOf: outChunk[..<produced])
                    }

                    if rc == Z_STREAM_END {
                        return true
                    }
                    if rc != Z_OK {
                        throw DecompressionError.failed
                    }
                }
                return false
            }

            if finished {
                succeeded = true
                return destinationURL
            }
        }

        throw DecompressionError.failed
    }
}
