#if !os(tvOS)
import SwiftUI

struct EditorialSearchBar: View {
    @Binding var text: String
    let prompt: String
    @Binding var isPresented: Bool

    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(Theme.textTertiary)

                TextField(prompt, text: $text)
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.textPrimary)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                    .focused($isFocused)

                if !text.isEmpty {
                    Button("Clear Search", systemImage: "xmark.circle.fill") {
                        text = ""
                    }
                    .labelStyle(.iconOnly)
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.textTertiary)
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 32)
            .background(Theme.surfacePrimary, in: RoundedRectangle(cornerRadius: 8))
            .overlay {
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(Theme.editorialRule, lineWidth: 0.75)
            }

            Button("Cancel", action: dismissSearch)
                .font(.system(size: 13.5, weight: .medium))
                .foregroundStyle(Theme.editorialInkWarm)
                .buttonStyle(.plain)
        }
        .padding(.horizontal, Theme.screenPadding)
        .padding(.bottom, 8)
        .onAppear {
            isFocused = true
        }
    }

    private func dismissSearch() {
        text = ""
        isFocused = false
        isPresented = false
    }
}
#endif
