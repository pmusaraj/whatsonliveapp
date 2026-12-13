import AVFoundation
import Foundation

enum AudioSessionEvent: Equatable, Sendable {
    case interruptionBegan
    case interruptionEnded(shouldResume: Bool)
    case oldDeviceUnavailable
    case routeChanged
    case mediaServicesWereReset

    static func fromInterruption(userInfo: [AnyHashable: Any]?) -> AudioSessionEvent? {
        guard let rawType = userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: rawType) else {
            return nil
        }

        switch type {
        case .began:
            return .interruptionBegan
        case .ended:
            let rawOptions = userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
            let options = AVAudioSession.InterruptionOptions(rawValue: rawOptions)
            return .interruptionEnded(shouldResume: options.contains(.shouldResume))
        @unknown default:
            return nil
        }
    }

    static func fromRouteChange(userInfo: [AnyHashable: Any]?) -> AudioSessionEvent? {
        guard let rawReason = userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
              let reason = AVAudioSession.RouteChangeReason(rawValue: rawReason) else {
            return nil
        }

        switch reason {
        case .oldDeviceUnavailable:
            return .oldDeviceUnavailable
        case .newDeviceAvailable, .categoryChange, .override, .routeConfigurationChange:
            return .routeChanged
        default:
            return nil
        }
    }
}
