import Foundation

actor XMLTVParser {
    func parse(
        data: Data,
        serverID: UUID,
        allowedChannelIDs: Set<String>,
        windowStart: Date,
        windowEnd: Date,
        offsetMinutes: Int = 0
    ) throws -> [EPGProgramSnapshot] {
        let xmlData = try GzipDecompressor.decompressIfNeeded(data)
        let parser = XMLParser(data: xmlData)
        return try runParser(
            parser,
            serverID: serverID,
            allowedChannelIDs: allowedChannelIDs,
            windowStart: windowStart,
            windowEnd: windowEnd,
            offsetMinutes: offsetMinutes
        )
    }

    func parse(
        fileURL: URL,
        serverID: UUID,
        allowedChannelIDs: Set<String>,
        windowStart: Date,
        windowEnd: Date,
        offsetMinutes: Int = 0
    ) throws -> [EPGProgramSnapshot] {
        let unpackedURL = try GzipDecompressor.decompressFileIfNeeded(at: fileURL)
        defer {
            if unpackedURL != fileURL {
                try? FileManager.default.removeItem(at: unpackedURL)
            }
        }

        guard let parser = XMLParser(contentsOf: unpackedURL) else {
            throw XtreamError.decodingFailed("xmltv file")
        }
        return try runParser(
            parser,
            serverID: serverID,
            allowedChannelIDs: allowedChannelIDs,
            windowStart: windowStart,
            windowEnd: windowEnd,
            offsetMinutes: offsetMinutes
        )
    }

    private func runParser(
        _ parser: XMLParser,
        serverID: UUID,
        allowedChannelIDs: Set<String>,
        windowStart: Date,
        windowEnd: Date,
        offsetMinutes: Int
    ) throws -> [EPGProgramSnapshot] {
        let delegate = XMLTVParserDelegate(
            serverID: serverID,
            allowedChannelIDs: allowedChannelIDs,
            windowStart: windowStart,
            windowEnd: windowEnd,
            offsetMinutes: offsetMinutes
        )
        parser.delegate = delegate
        parser.shouldResolveExternalEntities = false

        let ok = parser.parse()
        if !ok && delegate.programs.isEmpty {
            throw XtreamError.decodingFailed("xmltv")
        }
        return delegate.programs.sorted { $0.startAt < $1.startAt }
    }
}
