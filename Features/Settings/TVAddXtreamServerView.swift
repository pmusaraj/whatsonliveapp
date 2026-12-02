#if os(tvOS)
import SwiftUI

struct TVAddXtreamServerView: View {
    let isEditing: Bool
    @Binding var sourceKind: ServerSourceKind
    @Binding var name: String
    @Binding var baseURL: String
    @Binding var username: String
    @Binding var password: String
    @Binding var colorToken: ServerColorToken
    @Binding var userAgent: String
    @Binding var preferredFormat: StreamOutputFormat
    @Binding var customEPGURL: String
    @Binding var showAdvanced: Bool
    let isTesting: Bool
    let canSubmit: Bool
    let onCancel: () -> Void
    let onSave: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                headerBar
                    .focusSection()

                sourceTypeSection
                    .focusSection()

                identitySection
                    .focusSection()

                connectionSection
                    .focusSection()

                advancedSection
                    .focusSection()

                saveButtonSection
                    .focusSection()
            }
            .frame(maxWidth: 920, alignment: .leading)
            .padding(.horizontal, 24)
            .padding(.top, 36)
            .padding(.bottom, 56)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .background(Theme.canvasBackground)
    }

    private var headerBar: some View {
        HStack(spacing: 16) {
            Text(isEditing ? "Edit Server" : "Add Server")
                .font(.title2)
                .bold()
                .foregroundStyle(Theme.textPrimary)

            Spacer(minLength: 16)

            Button("Cancel", action: onCancel)
                .font(.subheadline)
                .bold()
                .foregroundStyle(Theme.textPrimary)
                .padding(.horizontal, 22)
                .padding(.vertical, 10)
                .frame(minHeight: 46)
                .background(Theme.surfacePrimary, in: Capsule())
                .overlay {
                    Capsule()
                        .strokeBorder(Color.white.opacity(0.09), lineWidth: 0.75)
                }
                .buttonStyle(TVPillFocusButtonStyle())
                .disabled(isTesting)
        }
        .padding(.horizontal, 4)
    }

    private var sourceTypeSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHeader("Source Type")

            HStack(spacing: 12) {
                ForEach(ServerSourceKind.allCases) { kind in
                    let isSelected = sourceKind == kind

                    Button {
                        sourceKind = kind
                    } label: {
                        HStack(spacing: 12) {
                            Text(kind.displayName)
                                .font(.callout)
                                .fontWeight(.semibold)
                                .foregroundStyle(isSelected ? Theme.textPrimary : Theme.textSecondary)

                            Spacer(minLength: 12)

                            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                .font(.title3)
                                .foregroundStyle(isSelected ? Theme.accentBlue : Theme.textTertiary.opacity(0.6))
                        }
                        .padding(.horizontal, 22)
                        .padding(.vertical, 16)
                        .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
                        .background {
                            RoundedRectangle(cornerRadius: 15)
                                .fill(Theme.surfacePrimary)
                            if isSelected {
                                RoundedRectangle(cornerRadius: 15)
                                    .fill(Theme.accentBlue.opacity(0.14))
                            }
                        }
                        .overlay {
                            RoundedRectangle(cornerRadius: 15)
                                .strokeBorder(
                                    isSelected ? Theme.accentBlue.opacity(0.55) : Color.white.opacity(0.07),
                                    lineWidth: isSelected ? 1 : 0.75
                                )
                        }
                    }
                    .buttonStyle(CardPressButtonStyle(focusedScale: 1.018, cornerRadius: 15))
                }
            }
        }
    }

    private var identitySection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader("Server Identity")

            TextField(
                sourceKind == .m3u ? "Playlist Name (e.g. Sports M3U)" : "Server Name (e.g. Main IPTV)",
                text: $name
            )
            .textInputAutocapitalization(.words)

            HStack(spacing: 12) {
                ForEach(ServerColorToken.allCases) { token in
                    let isSelected = colorToken == token

                    Button {
                        colorToken = token
                    } label: {
                        HStack(spacing: 10) {
                            Circle()
                                .fill(token.color)
                                .frame(width: 14, height: 14)

                            Text(token.displayName)
                                .font(.callout)
                                .fontWeight(isSelected ? .semibold : .regular)
                                .foregroundStyle(isSelected ? Theme.textPrimary : Theme.textSecondary)
                        }
                        .padding(.horizontal, 18)
                        .padding(.vertical, 10)
                        .frame(minHeight: 46)
                        .background(
                            isSelected ? Theme.surfaceElevated : Theme.surfacePrimary,
                            in: Capsule()
                        )
                        .overlay {
                            Capsule()
                                .strokeBorder(
                                    isSelected ? token.color.opacity(0.75) : Color.white.opacity(0.08),
                                    lineWidth: isSelected ? 1.5 : 0.75
                                )
                        }
                    }
                    .buttonStyle(TVPillFocusButtonStyle())
                    .accessibilityLabel("\(token.displayName) color tag")
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }

                Spacer(minLength: 0)
            }
            .focusSection()
        }
    }

    private var connectionSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader(sourceKind == .m3u ? "M3U Playlist URL" : "Xtream Codes Connection")

            if sourceKind == .xtream {
                TextField("Server URL (http://host:port)", text: $baseURL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)

                HStack(spacing: 16) {
                    TextField("Username (optional)", text: $username)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                    SecureField("Password (optional)", text: $password)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }

                Text("Leave username and password blank if your server does not require authentication.")
                    .font(.caption)
                    .foregroundStyle(Theme.textTertiary)
                    .padding(.horizontal, 6)
            } else {
                TextField("Playlist URL (https://.../playlist.m3u8)", text: $baseURL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)

                Text("Supports .m3u, .m3u8, and .m3u.gz URLs. EPG URLs declared in #EXTM3U (url-tvg) are detected automatically.")
                    .font(.caption)
                    .foregroundStyle(Theme.textTertiary)
                    .padding(.horizontal, 6)
            }
        }
    }

    private var advancedSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader("Advanced")

            TVSettingsActionRow(
                title: "Advanced Options",
                trailingText: showAdvanced ? "Hide" : "Show",
                trailingColor: Theme.textSecondary,
                action: { showAdvanced.toggle() }
            )

            if showAdvanced {
                if sourceKind == .xtream {
                    TVSettingsActionRow(
                        title: "Stream Format",
                        trailingText: preferredFormat.displayName,
                        action: cyclePreferredFormat
                    )
                }

                TextField("User-Agent (optional)", text: $userAgent)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()

                HStack(spacing: 12) {
                    presetPill("Use VLC Preset") {
                        userAgent = XtreamClient.defaultUserAgent
                    }
                    Spacer(minLength: 0)
                }
                .focusSection()

                TextField("Custom EPG URL (optional)", text: $customEPGURL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)

                HStack(spacing: 12) {
                    presetPill("heywhatson.tv Sports EPG") {
                        customEPGURL = HeyWhatsOnClient.sportsEPGURLString
                    }

                    presetPill("heywhatson.tv Full XMLTV") {
                        customEPGURL = HeyWhatsOnClient.stableEPGURLString
                    }

                    Spacer(minLength: 0)
                }
                .focusSection()
            }
        }
    }

    private var saveButtonSection: some View {
        Button(action: onSave) {
            HStack(spacing: 12) {
                if isTesting {
                    ProgressView()
                        .tint(.white)

                    Text("Testing & Syncing...")
                        .font(.callout)
                        .bold()
                        .foregroundStyle(.white)
                } else {
                    Text(isEditing ? "Test & Update Server" : "Test Connection & Save")
                        .font(.callout)
                        .bold()
                        .foregroundStyle(canSubmit ? .white : Theme.textTertiary)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 68)
            .background(
                canSubmit ? Theme.accentBlue : Theme.surfaceElevated,
                in: .rect(cornerRadius: 15)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 15)
                    .strokeBorder(
                        canSubmit ? Color.clear : Color.white.opacity(0.07),
                        lineWidth: 0.75
                    )
            }
        }
        .buttonStyle(CardPressButtonStyle(focusedScale: 1.018, cornerRadius: 15))
        .disabled(!canSubmit)
    }

    private func presetPill(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption)
                .bold()
                .foregroundStyle(Theme.accentBlue)
                .padding(.horizontal, 16)
                .padding(.vertical, 9)
                .frame(minHeight: 42)
                .background(Theme.accentBlue.opacity(0.14), in: Capsule())
                .overlay {
                    Capsule()
                        .strokeBorder(Theme.accentBlue.opacity(0.32), lineWidth: 0.75)
                }
        }
        .buttonStyle(TVPillFocusButtonStyle())
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title.uppercased())
            .font(.caption)
            .bold()
            .tracking(1.4)
            .foregroundStyle(Theme.textTertiary)
            .padding(.horizontal, 6)
    }

    private func cyclePreferredFormat() {
        let all = StreamOutputFormat.allCases
        guard let currentIndex = all.firstIndex(of: preferredFormat) else {
            preferredFormat = .auto
            return
        }
        preferredFormat = all[(currentIndex + 1) % all.count]
    }
}
#endif
