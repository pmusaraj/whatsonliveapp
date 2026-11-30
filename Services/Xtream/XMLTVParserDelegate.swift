import Foundation

final class XMLTVParserDelegate: NSObject, XMLParserDelegate {
    private let serverID: UUID
    private let allowedChannelIDs: Set<String>
    private let windowStart: Date
    private let windowEnd: Date
    private let offsetSeconds: TimeInterval

    private let zonedFormatter: DateFormatter
    private let compactZonedFormatter: DateFormatter
    private let utcFallbackFormatter: DateFormatter

    private(set) var programs: [EPGProgramSnapshot] = []
    private var seenIDs = Set<String>()

    private var activeChannelEPGID: String?
    private var activeStartAt: Date?
    private var activeEndAt: Date?
    private var currentTitle = ""
    private var currentSubtitle = ""
    private var currentDescription = ""
    private var capturingElement: String?
    private var currentBuffer = ""

    init(
        serverID: UUID,
        allowedChannelIDs: Set<String>,
        windowStart: Date,
        windowEnd: Date,
        offsetMinutes: Int
    ) {
        self.serverID = serverID
        self.allowedChannelIDs = allowedChannelIDs
        self.windowStart = windowStart
        self.windowEnd = windowEnd
        self.offsetSeconds = TimeInterval(offsetMinutes * 60)

        let posix = Locale(identifier: "en_US_POSIX")
        let zoned = DateFormatter()
        zoned.locale = posix
        zoned.dateFormat = "yyyyMMddHHmmss Z"
        self.zonedFormatter = zoned

        let compact = DateFormatter()
        compact.locale = posix
        compact.dateFormat = "yyyyMMddHHmmssZ"
        self.compactZonedFormatter = compact

        let fallback = DateFormatter()
        fallback.locale = posix
        fallback.timeZone = .gmt
        fallback.dateFormat = "yyyyMMddHHmmss"
        self.utcFallbackFormatter = fallback
    }

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        if elementName == "programme" {
            resetProgrammeState()
            guard let rawChannel = attributeDict["channel"],
                  let rawStart = attributeDict["start"],
                  let rawStop = attributeDict["stop"] else {
                return
            }

            let strippedID = HeyWhatsOnClient.stripProviderPrefix(from: rawChannel)
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
            guard !strippedID.isEmpty else { return }
            if !allowedChannelIDs.isEmpty && !allowedChannelIDs.contains(strippedID) {
                return
            }

            guard let startAt = parseXMLTVDate(rawStart),
                  let endAt = parseXMLTVDate(rawStop),
                  endAt > startAt,
                  endAt > windowStart,
                  startAt < windowEnd else {
                return
            }

            activeChannelEPGID = strippedID
            activeStartAt = startAt
            activeEndAt = endAt
        } else if activeChannelEPGID != nil,
                  elementName == "title" || elementName == "sub-title" || elementName == "desc" {
            capturingElement = elementName
            currentBuffer = ""
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        guard capturingElement != nil else { return }
        currentBuffer.append(string)
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        if elementName == capturingElement {
            let trimmed = currentBuffer.trimmingCharacters(in: .whitespacesAndNewlines)
            switch elementName {
            case "title":
                if currentTitle.isEmpty { currentTitle = trimmed }
            case "sub-title":
                if currentSubtitle.isEmpty { currentSubtitle = trimmed }
            case "desc":
                if currentDescription.isEmpty { currentDescription = trimmed }
            default:
                break
            }
            capturingElement = nil
            currentBuffer = ""
        } else if elementName == "programme" {
            if let channelEPGID = activeChannelEPGID,
               let startAt = activeStartAt,
               let endAt = activeEndAt,
               !currentTitle.isEmpty {
                let programID = "\(serverID.uuidString):\(channelEPGID):\(Int(startAt.timeIntervalSince1970))"
                if seenIDs.insert(programID).inserted {
                    programs.append(
                        EPGProgramSnapshot(
                            id: programID,
                            serverID: serverID,
                            channelEPGID: channelEPGID,
                            title: currentTitle,
                            subtitle: currentSubtitle.isEmpty ? nil : currentSubtitle,
                            descriptionText: currentDescription.isEmpty ? nil : currentDescription,
                            startAt: startAt,
                            endAt: endAt
                        )
                    )
                }
            }
            resetProgrammeState()
        }
    }

    private func resetProgrammeState() {
        activeChannelEPGID = nil
        activeStartAt = nil
        activeEndAt = nil
        currentTitle = ""
        currentSubtitle = ""
        currentDescription = ""
        capturingElement = nil
        currentBuffer = ""
    }

    private func parseXMLTVDate(_ raw: String) -> Date? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let parsed: Date?
        if let exactZoned = zonedFormatter.date(from: trimmed) {
            parsed = exactZoned
        } else if let compact = compactZonedFormatter.date(from: trimmed) {
            parsed = compact
        } else {
            let digitsOnly = String(trimmed.prefix(14))
            parsed = utcFallbackFormatter.date(from: digitsOnly)
        }

        guard let parsed else { return nil }
        return offsetSeconds == 0 ? parsed : parsed.addingTimeInterval(offsetSeconds)
    }
}
