import Foundation

struct StreamFailureDiagnosis: Equatable, Sendable {
    let kind: PlaybackFailureKind
    let message: String
    let isRecoverable: Bool
}
