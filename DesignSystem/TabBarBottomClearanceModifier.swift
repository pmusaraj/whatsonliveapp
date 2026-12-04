import SwiftUI

extension EnvironmentValues {
    @Entry var tabBarBottomClearance: CGFloat = 0
}

struct TabBarBottomClearanceModifier: ViewModifier {
    @Environment(\.tabBarBottomClearance) private var bottomClearance

    func body(content: Content) -> some View {
        #if os(tvOS)
        content
        #else
        let clearance: CGFloat? = bottomClearance > 0 ? bottomClearance : nil
        content
            .contentMargins(.bottom, clearance, for: .scrollContent)
            .contentMargins(.bottom, clearance, for: .scrollIndicators)
        #endif
    }
}
