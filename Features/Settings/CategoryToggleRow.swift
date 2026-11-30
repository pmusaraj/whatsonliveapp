import SwiftData
import SwiftUI

struct CategoryToggleRow: View {
    @Environment(\.modelContext) private var modelContext
    @Bindable var category: LiveCategory

    var body: some View {
        Toggle(isOn: $category.isEnabled) {
            HStack(spacing: 8) {
                Text(category.name)
                    .foregroundStyle(Theme.textPrimary)

                if category.isSportsDetected {
                    TagPillView(title: "Sports", tint: Theme.statusGreen)
                }
            }
        }
        .tint(Theme.accentBlue)
        .onChange(of: category.isEnabled) {
            try? modelContext.save()
        }
    }
}
