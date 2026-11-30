import Foundation

enum DevicePhysicalOrientation: Sendable, Equatable {
    case portrait
    case landscapeLeft
    case landscapeRight
    case other

    var isLandscape: Bool {
        self == .landscapeLeft || self == .landscapeRight
    }
}

enum FullscreenLandscapeTarget: Sendable, Equatable {
    case interfaceLandscapeRight
    case interfaceLandscapeLeft
}

enum RotationFullscreenAction: Sendable, Equatable {
    case none
    case enterFullscreen(FullscreenLandscapeTarget)
    case exitFullscreen
}

struct RotationFullscreenState: Sendable, Equatable {
    private(set) var suppressAutoExitUntilLandscape = false
    private(set) var suppressAutoEnterUntilPortrait = false

    mutating func handlePhysicalOrientation(
        _ orientation: DevicePhysicalOrientation,
        isFullscreen: Bool
    ) -> RotationFullscreenAction {
        switch orientation {
        case .other:
            return .none

        case .landscapeLeft:
            suppressAutoExitUntilLandscape = false
            guard !isFullscreen, !suppressAutoEnterUntilPortrait else { return .none }
            return .enterFullscreen(.interfaceLandscapeRight)

        case .landscapeRight:
            suppressAutoExitUntilLandscape = false
            guard !isFullscreen, !suppressAutoEnterUntilPortrait else { return .none }
            return .enterFullscreen(.interfaceLandscapeLeft)

        case .portrait:
            suppressAutoEnterUntilPortrait = false
            guard isFullscreen, !suppressAutoExitUntilLandscape else { return .none }
            return .exitFullscreen
        }
    }

    mutating func didManuallyEnterFullscreen(currentOrientation: DevicePhysicalOrientation) {
        suppressAutoEnterUntilPortrait = false
        suppressAutoExitUntilLandscape = !currentOrientation.isLandscape
    }

    mutating func didManuallyExitFullscreen(currentOrientation: DevicePhysicalOrientation) {
        suppressAutoExitUntilLandscape = false
        suppressAutoEnterUntilPortrait = currentOrientation.isLandscape
    }

    mutating func reset() {
        suppressAutoExitUntilLandscape = false
        suppressAutoEnterUntilPortrait = false
    }
}
