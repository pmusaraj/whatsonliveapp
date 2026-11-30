import SwiftData
import SwiftUI

struct ServerDetailView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(ServerStore.self) private var serverStore

    let serverID: UUID

    @Query private var servers: [XtreamServer]

    @State private var showingEditSheet = false
    @State private var showingDeleteConfirm = false
    @State private var syncError: String?
    @State private var isShowingSyncError = false
    @State private var enabledCategoryCount = 0
    @State private var totalCategoryCount = 0
    @State private var totalChannelCount = 0
    @State private var storedEPGCount = 0

    private var server: XtreamServer? {
        servers.first { $0.id == serverID }
    }

    private var reloadKey: String {
        "\(serverStore.catalogRevision)|\(serverStore.matchingRevision)|\(serverStore.epgRevision)"
    }

    var body: some View {
        Group {
            if let server {
                List {
                    Section(server.sourceKind == .m3u ? "Playlist" : "Account") {
                        LabeledContent("Type", value: server.sourceKind.displayName)
                        if server.sourceKind == .xtream {
                            LabeledContent("Status", value: server.accountStatus)
                            LabeledContent("Username", value: server.username.isEmpty ? "None" : server.username)
                            LabeledContent("Server URL", value: server.baseURL)
                            LabeledContent("Connections", value: "\(server.activeConnections) / \(server.maxConnections)")
                            if let exp = server.expirationDate {
                                LabeledContent("Expires") {
                                    Text(exp, format: .dateTime.day().month().year())
                                }
                            }
                            if !server.serverTimezone.isEmpty {
                                LabeledContent("Server Timezone", value: server.serverTimezone)
                            }
                        } else {
                            LabeledContent("Playlist URL", value: server.baseURL)
                        }
                    }

                    Section("Sync & Categories") {
                        NavigationLink(value: SettingsRoute.categories(server.id)) {
                            LabeledContent(
                                "Categories",
                                value: "\(enabledCategoryCount) of \(totalCategoryCount) enabled"
                            )
                        }

                        NavigationLink(value: SettingsRoute.diagnostics) {
                            Label("Match Diagnostics", systemImage: "waveform.path.ecg")
                        }

                        LabeledContent("Live Channels", value: "\(totalChannelCount)")
                        LabeledContent("EPG Programs", value: "\(storedEPGCount)")

                        if let lastEPGSync = server.lastEPGSyncedAt {
                            LabeledContent("Last EPG Sync") {
                                Text(lastEPGSync, format: .relative(presentation: .named))
                                    .foregroundStyle(Theme.textSecondary)
                            }
                        }

                        Button {
                            syncNow(server)
                        } label: {
                            HStack {
                                Text("Sync Channels Now")
                                Spacer()
                                if serverStore.isSyncing(server.id) {
                                    ProgressView()
                                        .platformSmallControlSize()
                                }
                            }
                        }
                        .disabled(serverStore.isSyncing(server.id))

                        Button {
                            syncEPGNow(server)
                        } label: {
                            HStack {
                                Text("Sync EPG Now")
                                Spacer()
                                if serverStore.isSyncingEPG(server.id) {
                                    ProgressView()
                                        .platformSmallControlSize()
                                }
                            }
                        }
                        .disabled(serverStore.isSyncingEPG(server.id))
                    }

                    Section("Playback Settings") {
                        if server.sourceKind == .xtream {
                            LabeledContent("Stream Format", value: server.preferredFormat.displayName)
                        }
                        LabeledContent(
                            "User-Agent",
                            value: server.userAgent.isEmpty ? XtreamClient.defaultUserAgent : server.userAgent
                        )
                        if !server.customEPGURL.isEmpty {
                            LabeledContent("Custom EPG URL", value: server.customEPGURL)
                        }
                    }

                    Section {
                        Button("Delete Server", role: .destructive) {
                            showingDeleteConfirm = true
                        }
                        .confirmationDialog(
                            "Delete \(server.name)?",
                            isPresented: $showingDeleteConfirm,
                            titleVisibility: .visible
                        ) {
                            Button("Delete Server", role: .destructive) {
                                serverStore.deleteServer(server, modelContext: modelContext)
                                dismiss()
                            }
                            Button("Cancel", role: .cancel) {}
                        } message: {
                            Text("This removes the server and all synced channels from this device.")
                        }
                    }
                }
                .platformGroupedListStyle()
                .platformHideScrollBackground()
                .navigationTitle(server.name)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Edit") {
                            showingEditSheet = true
                        }
                    }
                }
                .sheet(isPresented: $showingEditSheet) {
                    AddXtreamServerView(editingServer: server)
                }
                .task(id: reloadKey) {
                    refreshCounts()
                }
            } else {
                ContentUnavailableView("Server Removed", systemImage: "server.rack")
            }
        }
        .background(Theme.canvasBackground)
        .platformVisibleNavigationBar()
        .alert("Sync Error", isPresented: $isShowingSyncError) {
        } message: {
            Text(syncError ?? "")
        }
    }

    private func refreshCounts() {
        let targetID = serverID
        let categories = (try? modelContext.fetch(
            FetchDescriptor<LiveCategory>(predicate: #Predicate { $0.serverID == targetID })
        )) ?? []
        totalCategoryCount = categories.count
        enabledCategoryCount = categories.count(where: \.isEnabled)

        totalChannelCount = (try? modelContext.fetchCount(
            FetchDescriptor<LiveChannel>(predicate: #Predicate { $0.serverID == targetID })
        )) ?? 0

        storedEPGCount = (try? modelContext.fetchCount(
            FetchDescriptor<EPGProgram>(predicate: #Predicate { $0.serverID == targetID })
        )) ?? 0
    }

    private func syncNow(_ server: XtreamServer) {
        Task {
            do {
                try await serverStore.syncServer(server, modelContext: modelContext)
            } catch {
                syncError = error.localizedDescription
                isShowingSyncError = true
            }
        }
    }

    private func syncEPGNow(_ server: XtreamServer) {
        Task {
            do {
                try await serverStore.syncEPG(for: server, modelContext: modelContext)
            } catch {
                syncError = error.localizedDescription
                isShowingSyncError = true
            }
        }
    }
}
