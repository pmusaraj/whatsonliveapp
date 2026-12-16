import SwiftData
import SwiftUI

struct CategoryToggleRow: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(ServerStore.self) private var serverStore

    let category: LiveCategory

    @State private var isEnabled: Bool

    init(category: LiveCategory) {
        self.category = category
        _isEnabled = State(initialValue: category.isEnabled)
    }

    var body: some View {
        Toggle(isOn: $isEnabled) {
            HStack(spacing: 8) {
                Text(category.name)
                    .foregroundStyle(Theme.textPrimary)

                if category.isSportsDetected {
                    TagPillView(title: "Sports", tint: Theme.statusGreen)
                }
            }
        }
        .tint(Theme.accentBlue)
        .onChange(of: category.isEnabled, initial: true) { _, newValue in
            if isEnabled != newValue {
                isEnabled = newValue
            }
        }
        .onChange(of: isEnabled) { _, newValue in
            guard newValue != category.isEnabled else { return }
            serverStore.setCategoryEnabled(category, isEnabled: newValue, modelContext: modelContext)
        }
    }
}
