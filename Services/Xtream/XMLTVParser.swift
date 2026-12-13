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
        try parseWithMatching(
            data: data,
            serverID: serverID,
            allowedChannelIDs: allowedChannelIDs,
            channelTargets: [],
            windowStart: windowStart,
            windowEnd: windowEnd,
            offsetMinutes: offsetMinutes
        ).programs
    }

    func parse(
        fileURL: URL,
        serverID: UUID,
        allowedChannelIDs: Set<String>,
        windowStart: Date,
        windowEnd: Date,
        offsetMinutes: Int = 0
    ) throws -> [EPGProgramSnapshot] {
        try parseWithMatching(
            fileURL: fileURL,
            serverID: serverID,
            allowedChannelIDs: allowedChannelIDs,
            channelTargets: [],
            windowStart: windowStart,
            windowEnd: windowEnd,
            offsetMinutes: offsetMinutes
        ).programs
    }

    func parseWithMatching(
        data: Data,
        serverID: UUID,
        allowedChannelIDs: Set<String>,
        channelTargets: [XMLTVChannelTarget],
        windowStart: Date,
        windowEnd: Date,
        offsetMinutes: Int = 0
    ) throws -> XMLTVParseResult {
        let xmlData = try GzipDecompressor.decompressIfNeeded(data)
        let parser = XMLParser(data: xmlData)
        return try runParser(
            parser,
            serverID: serverID,
            allowedChannelIDs: allowedChannelIDs,
            channelTargets: channelTargets,
            windowStart: windowStart,
            windowEnd: windowEnd,
            offsetMinutes: offsetMinutes
        )
    }

    func parseWithMatching(
        fileURL: URL,
        serverID: UUID,
        allowedChannelIDs: Set<String>,
        channelTargets: [XMLTVChannelTarget],
        windowStart: Date,
        windowEnd: Date,
        offsetMinutes: Int = 0
    ) throws -> XMLTVParseResult {
        let unpackedURL = try GzipDecompressor.decompressFileIfNeeded(at: fileURL)
        defer {
            if unpackedURL != fileURL {
                try? FileManager.default.removeItem(at: unpackedURL)
            }
        }

        guard let inputStream = InputStream(url: unpackedURL) else {
            throw XtreamError.decodingFailed("xmltv file")
        }
        let parser = XMLParser(stream: inputStream)
        return try runParser(
            parser,
            serverID: serverID,
            allowedChannelIDs: allowedChannelIDs,
            channelTargets: channelTargets,
            windowStart: windowStart,
            windowEnd: windowEnd,
            offsetMinutes: offsetMinutes
        )
    }

    private func runParser(
        _ parser: XMLParser,
        serverID: UUID,
        allowedChannelIDs: Set<String>,
        channelTargets: [XMLTVChannelTarget],
        windowStart: Date,
        windowEnd: Date,
        offsetMinutes: Int
    ) throws -> XMLTVParseResult {
        let delegate = XMLTVParserDelegate(
            serverID: serverID,
            allowedChannelIDs: allowedChannelIDs,
            channelTargets: channelTargets,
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
        return XMLTVParseResult(
            programs: delegate.programs.sorted { $0.startAt < $1.startAt },
            matchedEPGIDByChannelID: delegate.matchedEPGIDByChannelID
        )
    }
}
