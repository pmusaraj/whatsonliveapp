import SwiftUI

struct ChannelInspectorSheet: View {
    @Environment(\.dismiss) private var dismiss

    let channel: LiveChannel
    let serverName: String

    var body: some View {
        NavigationStack {
            List {
                Section("Provider Details") {
                    LabeledContent("Raw Name", value: channel.name)
                    LabeledContent("Server", value: serverName)
                    LabeledContent("Category", value: channel.categoryName.isEmpty ? "Uncategorized" : channel.categoryName)
                    LabeledContent("Stream ID", value: String(channel.streamID))
                    LabeledContent("EPG ID", value: channel.epgChannelID.isEmpty ? "None" : channel.epgChannelID)
                }

                Section("Normalized Matching Metadata") {
                    LabeledContent("Cleaned Name", value: channel.normalizedName)
                    LabeledContent("Detected Region", value: channel.region.displayName)
                    LabeledContent("Canonical Network", value: channel.canonicalNetworkID ?? "Unmapped")
                    if !channel.resolvedEPGChannelID.isEmpty {
                        LabeledContent("Resolved EPG ID", value: channel.resolvedEPGChannelID)
                    }
                    LabeledContent("Quality Tier", value: channel.resolutionTier.badgeLabel ?? "Unknown")
                    if let fps = channel.fpsHint {
                        LabeledContent("FPS Hint", value: "\(fps) fps")
                    }
                    LabeledContent("Event / PPV Feed", value: channel.isEventChannel ? "Yes" : "No")
                }
            }
            .platformHideScrollBackground()
            .background(Theme.canvasBackground)
            .navigationTitle("Channel Details")
            .platformInlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }
        }
        .platformMediumAndLargeSheetDetents()
    }
}
