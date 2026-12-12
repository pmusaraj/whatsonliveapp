import Foundation

enum AppStoreLinks {
    static let appID = "6840659608"
    static let writeReviewURLString = "https://apps.apple.com/app/id\(appID)?action=write-review"
    static let writeReviewURL = URL(string: writeReviewURLString)
    static let privacyURL = URL(string: "https://heywhatson.tv/privacy/")
    static let supportURL = URL(string: "https://heywhatson.tv/support/")
}
