import Foundation

enum StreamHealthStatus: Equatable, Sendable {
    case unknown
    case healthy
    case failed(Date, String)
}
