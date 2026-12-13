import Foundation
import Testing
import zlib
@testable import WhatsOnLive

@Suite("XMLTVParser")
struct XMLTVParserTests {
    @Test("Parses gzipped XMLTV streams, applies channel and window filters, and respects minute offset")
    func parsesFilteredXMLTVAndGzip() async throws {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <tv>
          <programme start="20261128120000 +0000" stop="20261128140000 +0000" channel="uk:SkySportsPL.uk">
            <title>Old Match</title>
          </programme>
          <programme start="20261128180000 +0000" stop="20261128200000 +0000" channel="uk:SkySportsPL.uk">
            <title>Premier League Live</title>
            <sub-title>Arsenal vs Chelsea</sub-title>
            <desc>Live coverage from Emirates Stadium.</desc>
          </programme>
          <programme start="20261128180000 +0000" stop="20261128200000 +0000" channel="IgnoredChannel.uk">
            <title>Cooking Show</title>
          </programme>
          <programme start="20261130220000 +0000" stop="20261130235900 +0000" channel="SkySportsPL.uk">
            <title>Far Future Show</title>
          </programme>
        </tv>
        """
        let rawData = try #require(xml.data(using: .utf8))
        let gzippedData = try gzipCompress(rawData)
        #expect(GzipDecompressor.isGzipped(gzippedData))

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(secondsFromGMT: 0))
        let windowStart = try #require(calendar.date(from: DateComponents(year: 2026, month: 11, day: 28, hour: 17, minute: 0)))
        let windowEnd = try #require(calendar.date(from: DateComponents(year: 2026, month: 11, day: 29, hour: 12, minute: 0)))
        let expectedStart = try #require(calendar.date(from: DateComponents(year: 2026, month: 11, day: 28, hour: 19, minute: 0)))

        let serverID = UUID()
        let parser = XMLTVParser()
        let parsed = try await parser.parse(
            data: gzippedData,
            serverID: serverID,
            allowedChannelIDs: ["skysportspl.uk"],
            windowStart: windowStart,
            windowEnd: windowEnd,
            offsetMinutes: 60
        )

        #expect(parsed.count == 1)
        let first = try #require(parsed.first)
        #expect(first.channelEPGID == "skysportspl.uk")
        #expect(first.title == "Premier League Live")
        #expect(first.subtitle == "Arsenal vs Chelsea")
        #expect(first.descriptionText == "Live coverage from Emirates Stadium.")
        #expect(first.startAt == expectedStart)

        let tempFileURL = FileManager.default.temporaryDirectory.appendingPathComponent("test-\(UUID().uuidString).xml.gz")
        try gzippedData.write(to: tempFileURL)
        defer { try? FileManager.default.removeItem(at: tempFileURL) }

        let parsedFromFile = try await parser.parse(
            fileURL: tempFileURL,
            serverID: serverID,
            allowedChannelIDs: ["skysportspl.uk"],
            windowStart: windowStart,
            windowEnd: windowEnd,
            offsetMinutes: 0
        )
        #expect(parsedFromFile.count == 1)
        #expect(parsedFromFile.first?.title == "Premier League Live")
    }

    @Test("Fast ASCII XMLTV date parser handles offsets, leap days, UTC fallback, and invalid strings")
    func parsesASCIIXMLTVDatesAccurately() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(secondsFromGMT: 0))

        #expect(
            XMLTVParserDelegate.parseASCIIXMLTVDate("20261128180000 +0000")
                == calendar.date(from: DateComponents(year: 2026, month: 11, day: 28, hour: 18, minute: 0, second: 0))
        )
        #expect(
            XMLTVParserDelegate.parseASCIIXMLTVDate("  20261128180000+0200  ")
                == calendar.date(from: DateComponents(year: 2026, month: 11, day: 28, hour: 16, minute: 0, second: 0))
        )
        #expect(
            XMLTVParserDelegate.parseASCIIXMLTVDate("20261128180000 -0500")
                == calendar.date(from: DateComponents(year: 2026, month: 11, day: 28, hour: 23, minute: 0, second: 0))
        )
        #expect(
            XMLTVParserDelegate.parseASCIIXMLTVDate("20261128180000")
                == calendar.date(from: DateComponents(year: 2026, month: 11, day: 28, hour: 18, minute: 0, second: 0))
        )
        #expect(
            XMLTVParserDelegate.parseASCIIXMLTVDate("20240229120000 +0000")
                == calendar.date(from: DateComponents(year: 2024, month: 2, day: 29, hour: 12, minute: 0, second: 0))
        )

        #expect(XMLTVParserDelegate.parseASCIIXMLTVDate("20230229120000 +0000") == nil)
        #expect(XMLTVParserDelegate.parseASCIIXMLTVDate("20261301120000 +0000") == nil)
        #expect(XMLTVParserDelegate.parseASCIIXMLTVDate("20261128180000 +9900") == nil)
        #expect(XMLTVParserDelegate.parseASCIIXMLTVDate("not-a-date") == nil)
        #expect(XMLTVParserDelegate.parseASCIIXMLTVDate("20261128180000 extra") == nil)
    }

    private func gzipCompress(_ input: Data) throws -> Data {
        var stream = z_stream()
        let initStatus = deflateInit2_(
            &stream,
            Z_DEFAULT_COMPRESSION,
            Z_DEFLATED,
            MAX_WBITS + 16,
            8,
            Z_DEFAULT_STRATEGY,
            ZLIB_VERSION,
            Int32(MemoryLayout<z_stream>.size)
        )
        guard initStatus == Z_OK else {
            throw GzipDecompressor.DecompressionError.failed
        }
        defer { deflateEnd(&stream) }

        let chunkSize = 16_384
        var output = Data()
        var chunk = [UInt8](repeating: 0, count: chunkSize)

        input.withUnsafeBytes { rawBuffer in
            guard let base = rawBuffer.bindMemory(to: Bytef.self).baseAddress else { return }
            stream.next_in = UnsafeMutablePointer<Bytef>(mutating: base)
            stream.avail_in = uInt(input.count)

            var rc: Int32 = Z_OK
            repeat {
                let produced = chunk.withUnsafeMutableBufferPointer { buffer -> Int in
                    stream.next_out = buffer.baseAddress
                    stream.avail_out = uInt(chunkSize)
                    rc = deflate(&stream, Z_FINISH)
                    return chunkSize - Int(stream.avail_out)
                }
                if produced > 0 {
                    output.append(chunk, count: produced)
                }
            } while rc == Z_OK
        }

        return output
    }
}
