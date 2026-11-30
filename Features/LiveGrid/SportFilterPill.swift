import SwiftUI

enum SportFilterPillAccent {
    case standard
    case editorial
}

struct SportFilterPill: View {
    let title: String
    var systemImage: String? = nil
    let count: Int?
    let isSelected: Bool
    var accent: SportFilterPillAccent = .standard
    let action: () -> Void

    private var foregroundColor: Color {
        switch (accent, isSelected) {
        case (_, true):
            Theme.canvasBackground
        case (.editorial, false):
            Theme.editorialInkWarm
        case (.standard, false):
            Theme.textPrimary
        }
    }

    private var countForegroundColor: Color {
        switch (accent, isSelected) {
        case (_, true):
            Theme.canvasBackground.opacity(0.65)
        case (.editorial, false):
            Theme.textSecondary
        case (.standard, false):
            Theme.textTertiary
        }
    }

    private var backgroundColor: Color {
        switch (accent, isSelected) {
        case (_, true):
            Theme.editorialInkWarm
        case (.editorial, false):
            Theme.surfaceElevated
        case (.standard, false):
            Theme.surfacePrimary
        }
    }

    private var borderColor: Color {
        switch (accent, isSelected) {
        case (_, true):
            Color.clear
        case (.editorial, false):
            Theme.editorialRule
        case (.standard, false):
            Theme.borderHairline
        }
    }

    private var borderWidth: Double {
        isSelected ? 0 : 0.75
    }

    private var contentSpacing: Double {
        #if os(tvOS)
        6
        #else
        5
        #endif
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: contentSpacing) {
                if let systemImage {
                    Image(systemName: systemImage)
                        #if os(tvOS)
                        .font(.caption)
                        #else
                        .font(.system(size: 10.5, weight: .semibold))
                        #endif
                }

                Text(title)
                    #if os(tvOS)
                    .font(.subheadline)
                    .bold(isSelected)
                    #else
                    .font(.system(size: 12.5, weight: isSelected ? .semibold : .medium))
                    #endif

                if let count {
                    Text(count, format: .number)
                        #if os(tvOS)
                        .font(.caption.monospacedDigit())
                        #else
                        .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                        #endif
                        .foregroundStyle(countForegroundColor)
                }
            }
            .foregroundStyle(foregroundColor)
            #if os(tvOS)
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
            .frame(minHeight: 48)
            .background(backgroundColor, in: Capsule())
            .overlay {
                Capsule()
                    .strokeBorder(borderColor, lineWidth: borderWidth)
            }
            #else
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .frame(minHeight: Theme.filterPillMinHeight)
            .background(backgroundColor, in: RoundedRectangle(cornerRadius: 8))
            .overlay {
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(borderColor, lineWidth: borderWidth)
            }
            #endif
        }
        #if os(tvOS)
        .buttonStyle(TVPillFocusButtonStyle())
        #else
        .buttonStyle(.plain)
        #endif
    }
}
