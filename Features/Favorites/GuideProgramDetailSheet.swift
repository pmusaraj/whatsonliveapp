import SwiftUI

struct GuideProgramDetailSheet: View {
    @Environment(\.dismiss) private var dismiss

    let program: GuideProgram
    let channel: ChannelBrowserItem
    let onWatchNow: () -> Void

    private var durationMinutes: Int {
        max(Int((program.endAt.timeIntervalSince(program.startAt) / 60).rounded()), 1)
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 12) {
                    ChannelLogoBadge(
                        iconURL: channel.iconURL,
                        channelName: channel.name,
                        serverColorToken: channel.serverColorToken,
                        size: 44
                    )

                    VStack(alignment: .leading, spacing: 2) {
                        Text(channel.name)
                            .font(.subheadline)
                            .fontWeight(.semibold)
                            .foregroundStyle(Theme.textPrimary)

                        Text(channel.serverName)
                            .font(.caption)
                            .foregroundStyle(Theme.textSecondary)
                    }

                    Spacer()
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text(program.title)
                        .font(.title3)
                        .bold()
                        .foregroundStyle(Theme.textPrimary)

                    HStack(spacing: 8) {
                        Text("\(program.startAt.formatted(.dateTime.weekday(.abbreviated).hour().minute())) – \(program.endAt.formatted(.dateTime.hour().minute()))")
                            .font(.subheadline)
                            .foregroundStyle(Theme.textSecondary)

                        TagPillView(title: "\(durationMinutes) min")
                    }

                    if let subtitle = program.subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.subheadline)
                            .foregroundStyle(Theme.accentBlue)
                    }

                    if let description = program.descriptionText, !description.isEmpty {
                        Text(description)
                            .font(.subheadline)
                            .foregroundStyle(Theme.textSecondary)
                            .padding(.top, 4)
                    }
                }

                Spacer(minLength: 8)

                Button {
                    dismiss()
                    onWatchNow()
                } label: {
                    Label("Watch Channel Now", systemImage: "play.fill")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
            }
            .padding(Theme.screenPadding)
            .background(Theme.canvasBackground)
            .navigationTitle("Program Info")
            .platformInlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }
        }
        .platformMediumSheetDetent()
        .platformPagePresentationSizing()
    }
}
