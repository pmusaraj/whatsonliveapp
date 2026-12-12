import Foundation
import Testing
@testable import WhatsOnLive

@Suite("AppStoreLinks")
struct AppStoreLinksTests {
    @Test("Builds valid App Store write-review URL")
    func buildsValidWriteReviewURL() throws {
        let url = try #require(AppStoreLinks.writeReviewURL)
        let components = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))

        #expect(components.scheme == "https")
        #expect(components.host == "apps.apple.com")
        #expect(components.path == "/app/id6840659608")
        #expect(components.queryItems?.contains(URLQueryItem(name: "action", value: "write-review")) == true)
    }

    @Test("Builds valid privacy and support URLs")
    func buildsValidAboutURLs() throws {
        let privacyURL = try #require(AppStoreLinks.privacyURL)
        let supportURL = try #require(AppStoreLinks.supportURL)

        #expect(privacyURL.scheme == "https")
        #expect(privacyURL.host() == "heywhatson.tv")
        #expect(privacyURL.path() == "/privacy/")

        #expect(supportURL.scheme == "https")
        #expect(supportURL.host() == "heywhatson.tv")
        #expect(supportURL.path() == "/support/")
    }

    @Test("Generates a square QR code CGImage for the write-review URL and nil for empty input")
    func generatesSquareQRCodeCGImage() throws {
        let image = try #require(QRCodeImageGenerator.makeCGImage(from: AppStoreLinks.writeReviewURLString))

        #expect(image.width > 0)
        #expect(image.width == image.height)
        #expect(QRCodeImageGenerator.makeCGImage(from: "") == nil)
    }
}
