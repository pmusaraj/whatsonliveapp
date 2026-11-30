import SwiftUI

enum Theme {
    static let canvasBackground = Color(red: 0.047, green: 0.055, blue: 0.071)
    static let surfacePrimary = Color(red: 0.086, green: 0.098, blue: 0.122)
    static let surfaceSecondary = Color(red: 0.114, green: 0.129, blue: 0.161)
    static let surfaceElevated = Color(red: 0.135, green: 0.153, blue: 0.192)
    static let borderHairline = Color(red: 0.153, green: 0.169, blue: 0.208)
    static let subtleDivider = Color.white.opacity(0.08)
    static let guideAccentSurface = Color(red: 0.137, green: 0.212, blue: 0.341)

    static let textPrimary = Color.white
    static let textSecondary = Color(red: 0.604, green: 0.639, blue: 0.698)
    static let textTertiary = Color(red: 0.420, green: 0.455, blue: 0.522)

    static let liveRed = Color(red: 0.898, green: 0.282, blue: 0.302)
    static let statusGreen = Color(red: 0.188, green: 0.643, blue: 0.424)
    static let accentBlue = Color(red: 0.231, green: 0.510, blue: 0.965)
    static let warningAmber = Color(red: 0.918, green: 0.635, blue: 0.208)

    static let editorialInkWarm = Color(red: 0.965, green: 0.961, blue: 0.945)
    static let editorialRule = Color.white.opacity(0.18)
    static let editorialRuleSubtle = Color.white.opacity(0.08)

    #if os(tvOS)
    static let cardCornerRadius: Double = 18
    static let pillCornerRadius: Double = 10
    static let gridSpacing: Double = 32
    static let screenPadding: Double = 48
    #else
    static let cardCornerRadius: Double = 14
    static let pillCornerRadius: Double = 8
    static let gridSpacing: Double = 12
    static let screenPadding: Double = 16
    static let headerTitleSize: Double = 22
    static let headerBarMinHeight: Double = 34
    static let filterPillMinHeight: Double = 28
    static let listTopContentMargin: Double = 8
    #endif
}
