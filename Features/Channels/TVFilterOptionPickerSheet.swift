#if os(tvOS)
import SwiftUI

struct TVFilterPickerOption: Identifiable, Hashable {
    let id: String
    let title: String
    let count: Int?
    var colorToken: ServerColorToken? = nil
}

struct TVFilterOptionPickerSheet: View {
    let title: String
    let options: [TVFilterPickerOption]
    let selectedID: String
    let onSelect: (String) -> Void
    let onDismiss: () -> Void

    @FocusState private var focusedOptionID: String?

    private var initialTargetID: String {
        if options.contains(where: { $0.id == selectedID }) {
            return selectedID
        }
        return options.first?.id ?? ""
    }

    var body: some View {
        ZStack {
            cardContent
                .frame(maxWidth: 680, maxHeight: 820)
                .glassEffect(.regular.tint(.black.opacity(0.22)), in: .rect(cornerRadius: 28))
                .focusSection()
                .defaultFocus($focusedOptionID, initialTargetID)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onExitCommand(perform: onDismiss)
    }

    private var cardContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Text(title)
                    .font(.headline)
                    .foregroundStyle(.white)

                Text("\(options.count)")
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.75))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(.white.opacity(0.12), in: Capsule())

                Spacer()

                PickerCloseButton(action: onDismiss)
            }
            .padding(.horizontal, 24)
            .padding(.top, 24)

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 10) {
                        ForEach(options) { option in
                            let isSelected = option.id == selectedID
                            PickerOptionRow(
                                option: option,
                                isSelected: isSelected,
                                onSelect: {
                                    onSelect(option.id)
                                    onDismiss()
                                }
                            )
                            .id(option.id)
                            .focused($focusedOptionID, equals: option.id)
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 4)
                    .padding(.bottom, 22)
                }
                .task {
                    let target = initialTargetID
                    guard !target.isEmpty else { return }
                    proxy.scrollTo(target, anchor: .center)
                    focusedOptionID = target
                    await Task.yield()
                    guard !Task.isCancelled else { return }
                    proxy.scrollTo(target, anchor: .center)
                    focusedOptionID = target
                }
            }
        }
    }
}

private struct PickerOptionRow: View {
    let option: TVFilterPickerOption
    let isSelected: Bool
    let onSelect: () -> Void

    var body: some View {
        Button(action: onSelect) {
            OptionRowLabel(option: option, isSelected: isSelected)
        }
        .buttonStyle(PickerOptionButtonStyle(isSelected: isSelected))
    }

    private struct OptionRowLabel: View {
        @Environment(\.isFocused) private var isFocused
        let option: TVFilterPickerOption
        let isSelected: Bool

        var body: some View {
            HStack(spacing: 12) {
                if let colorToken = option.colorToken {
                    ServerColorDot(token: colorToken, serverName: option.title)
                }

                Text(option.title)
                    .font(.callout)
                    .fontWeight(isSelected || isFocused ? .semibold : .medium)
                    .foregroundStyle(.white)
                    .lineLimit(1)

                Spacer(minLength: 8)

                if let count = option.count {
                    Text(count, format: .number)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.white.opacity(isFocused ? 0.88 : 0.72))
                }

                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(.white)
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(.rect(cornerRadius: 16))
        }
    }
}

private struct PickerOptionButtonStyle: ButtonStyle {
    let isSelected: Bool

    func makeBody(configuration: Configuration) -> some View {
        OptionButtonContainer(configuration: configuration, isSelected: isSelected)
    }

    private struct OptionButtonContainer: View {
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @Environment(\.isFocused) private var isFocused
        let configuration: Configuration
        let isSelected: Bool

        var body: some View {
            let fillOpacity: Double = if isFocused {
                0.26
            } else if isSelected {
                0.15
            } else {
                0.05
            }

            let scale: Double = if reduceMotion {
                1.0
            } else if configuration.isPressed {
                0.98
            } else if isFocused {
                1.025
            } else {
                1.0
            }

            configuration.label
                .background(
                    Color.white.opacity(fillOpacity),
                    in: .rect(cornerRadius: 16)
                )
                .scaleEffect(scale)
                .shadow(color: isFocused ? .black.opacity(0.28) : .clear, radius: 14, y: 6)
                .animation(reduceMotion ? nil : .snappy(duration: 0.16), value: isFocused)
                .animation(reduceMotion ? nil : .snappy(duration: 0.12), value: configuration.isPressed)
        }
    }
}

private struct PickerCloseButton: View {
    let action: () -> Void

    var body: some View {
        Button("Close", systemImage: "xmark", action: action)
            .labelStyle(.iconOnly)
            .buttonStyle(PickerCloseButtonStyle())
    }
}

private struct PickerCloseButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        CloseContainer(configuration: configuration)
    }

    private struct CloseContainer: View {
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @Environment(\.isFocused) private var isFocused
        let configuration: Configuration

        var body: some View {
            let scale: Double = if reduceMotion {
                1.0
            } else if configuration.isPressed {
                0.94
            } else if isFocused {
                1.08
            } else {
                1.0
            }

            configuration.label
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(isFocused ? Color.white : Color.white.opacity(0.85))
                .frame(width: 44, height: 44)
                .background(
                    Circle().fill(Color.white.opacity(isFocused ? 0.30 : 0.12))
                )
                .scaleEffect(scale)
                .shadow(color: isFocused ? .black.opacity(0.28) : .clear, radius: 10, y: 4)
                .animation(reduceMotion ? nil : .snappy(duration: 0.15), value: isFocused)
                .animation(reduceMotion ? nil : .snappy(duration: 0.12), value: configuration.isPressed)
        }
    }
}
#endif
