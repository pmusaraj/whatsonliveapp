import Foundation
import Testing
@testable import WhatsOnLive

@Suite("ServerURLNormalizer")
struct ServerURLNormalizerTests {
    @Test("Prepends http scheme when omitted and strips trailing slash")
    func prependsHTTPAndTrimsSlash() throws {
        let normalized = try ServerURLNormalizer.normalize("panel.example.com:8080/")
        #expect(normalized == "http://panel.example.com:8080")
    }

    @Test("Preserves https scheme and strips player_api.php suffix")
    func stripsAPISuffix() throws {
        let normalized = try ServerURLNormalizer.normalize("https://tv.example.net:25462/player_api.php")
        #expect(normalized == "https://tv.example.net:25462")
    }

    @Test("Rejects empty or invalid hosts")
    func rejectsInvalidInput() {
        #expect(throws: XtreamError.invalidURL) {
            try ServerURLNormalizer.normalize("   ")
        }
        #expect(throws: XtreamError.invalidURL) {
            try ServerURLNormalizer.normalize("ftp://example.com")
        }
    }
}
