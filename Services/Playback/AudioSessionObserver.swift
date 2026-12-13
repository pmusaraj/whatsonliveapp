import AVFoundation
import Foundation

@MainActor
final class AudioSessionObserver {
    private let notificationCenter: NotificationCenter
    nonisolated(unsafe) private var tokens: [NSObjectProtocol] = []

    init(notificationCenter: NotificationCenter = .default) {
        self.notificationCenter = notificationCenter
    }

    deinit {
        for token in tokens {
            notificationCenter.removeObserver(token)
        }
    }

    func start(onEvent: @escaping @MainActor (AudioSessionEvent) -> Void) {
        stop()

        let interruptionToken = notificationCenter.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: nil,
            queue: .main
        ) { notification in
            guard let event = AudioSessionEvent.fromInterruption(userInfo: notification.userInfo) else { return }
            MainActor.assumeIsolated {
                onEvent(event)
            }
        }

        let routeToken = notificationCenter.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: nil,
            queue: .main
        ) { notification in
            guard let event = AudioSessionEvent.fromRouteChange(userInfo: notification.userInfo) else { return }
            MainActor.assumeIsolated {
                onEvent(event)
            }
        }

        let resetToken = notificationCenter.addObserver(
            forName: AVAudioSession.mediaServicesWereResetNotification,
            object: nil,
            queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                onEvent(.mediaServicesWereReset)
            }
        }

        tokens = [interruptionToken, routeToken, resetToken]
    }

    func stop() {
        for token in tokens {
            notificationCenter.removeObserver(token)
        }
        tokens.removeAll()
    }
}
