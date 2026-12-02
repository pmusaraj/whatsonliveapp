import SwiftData
import SwiftUI

struct AddXtreamServerView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(ServerStore.self) private var serverStore

    let editingServer: XtreamServer?

    @State private var sourceKind: ServerSourceKind
    @State private var name: String
    @State private var baseURL: String
    @State private var username: String
    @State private var password: String
    @State private var colorToken: ServerColorToken
    @State private var userAgent: String
    @State private var preferredFormat: StreamOutputFormat
    @State private var customEPGURL: String
    @State private var showAdvanced = false
    @State private var isTesting = false
    @State private var errorMessage: String?
    @State private var isShowingError = false

    init(editingServer: XtreamServer?) {
        self.editingServer = editingServer
        _sourceKind = State(initialValue: editingServer?.sourceKind ?? .xtream)
        _name = State(initialValue: editingServer?.name ?? "")
        _baseURL = State(initialValue: editingServer?.baseURL ?? "")
        _username = State(initialValue: editingServer?.username ?? "")
        _password = State(initialValue: editingServer?.password ?? "")
        _colorToken = State(initialValue: editingServer?.colorToken ?? .blue)
        _userAgent = State(initialValue: editingServer?.userAgent ?? "")
        _preferredFormat = State(initialValue: editingServer?.preferredFormat ?? .auto)
        _customEPGURL = State(initialValue: editingServer?.customEPGURL ?? "")
    }

    private var canSubmit: Bool {
        !baseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !isTesting
    }

    var body: some View {
        #if os(tvOS)
        TVAddXtreamServerView(
            isEditing: editingServer != nil,
            sourceKind: $sourceKind,
            name: $name,
            baseURL: $baseURL,
            username: $username,
            password: $password,
            colorToken: $colorToken,
            userAgent: $userAgent,
            preferredFormat: $preferredFormat,
            customEPGURL: $customEPGURL,
            showAdvanced: $showAdvanced,
            isTesting: isTesting,
            canSubmit: canSubmit,
            onCancel: { dismiss() },
            onSave: saveServer
        )
        .interactiveDismissDisabled(isTesting)
        .alert("Connection Failed", isPresented: $isShowingError) {
        } message: {
            Text(errorMessage ?? "Unable to connect.")
        }
        #else
        NavigationStack {
            Form {
                Section("Server Identity") {
                    Picker("Type", selection: $sourceKind) {
                        ForEach(ServerSourceKind.allCases) { kind in
                            Text(kind.displayName).tag(kind)
                        }
                    }
                    .pickerStyle(.segmented)

                    TextField(sourceKind == .m3u ? "Playlist Name (e.g. Sports M3U)" : "Server Name (e.g. Main IPTV)", text: $name)
                        .textInputAutocapitalization(.words)

                    LabeledContent("Color Tag") {
                        HStack(spacing: 12) {
                            ForEach(ServerColorToken.allCases) { token in
                                Button(token.displayName) {
                                    colorToken = token
                                }
                                .buttonStyle(.plain)
                                .labelStyle(.iconOnly)
                                .frame(width: 26, height: 26)
                                .background(token.color, in: Circle())
                                .overlay {
                                    if colorToken == token {
                                        Circle()
                                            .strokeBorder(.white, lineWidth: 2)
                                    }
                                }
                                .accessibilityLabel("\(token.displayName) color tag")
                                .accessibilityAddTraits(colorToken == token ? .isSelected : [])
                            }
                        }
                    }
                }

                Section {
                    if sourceKind == .xtream {
                        TextField("Server URL (http://host:port)", text: $baseURL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .keyboardType(.URL)

                        TextField("Username (optional)", text: $username)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()

                        SecureField("Password (optional)", text: $password)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    } else {
                        TextField("Playlist URL (https://.../playlist.m3u8)", text: $baseURL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .keyboardType(.URL)
                    }
                } header: {
                    Text(sourceKind == .m3u ? "M3U Playlist URL" : "Xtream Codes Connection")
                } footer: {
                    if sourceKind == .m3u {
                        Text("Supports .m3u, .m3u8, and .m3u.gz URLs. EPG URLs declared in #EXTM3U (url-tvg) are detected automatically.")
                    } else {
                        Text("Leave username and password blank if your server does not require authentication. Saved details are stored locally in the app database.")
                    }
                }

                Section {
                    DisclosureGroup("Advanced", isExpanded: $showAdvanced) {
                        advancedFields
                    }
                }

                Section {
                    Button(action: saveServer) {
                        HStack {
                            Spacer()
                            if isTesting {
                                ProgressView()
                                    .padding(.trailing, 8)
                                Text("Testing & Syncing...")
                                    .bold()
                            } else {
                                Text(editingServer == nil ? "Test Connection & Save" : "Test & Update Server")
                                    .bold()
                            }
                            Spacer()
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!canSubmit)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0))
                }
            }
            .platformHideScrollBackground()
            .background(Theme.canvasBackground)
            .navigationTitle(editingServer == nil ? "Add Server" : "Edit Server")
            .platformInlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") {
                        dismiss()
                    }
                    .disabled(isTesting)
                }
            }
            .alert("Connection Failed", isPresented: $isShowingError) {
            } message: {
                Text(errorMessage ?? "Unable to connect.")
            }
        }
        #endif
    }

    #if !os(tvOS)
    @ViewBuilder
    private var advancedFields: some View {
        if sourceKind == .xtream {
            Picker("Stream Format", selection: $preferredFormat) {
                ForEach(StreamOutputFormat.allCases) { format in
                    Text(format.displayName).tag(format)
                }
            }
        }

        VStack(alignment: .leading, spacing: 6) {
            TextField("User-Agent (optional)", text: $userAgent)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()

            Button("Use VLC Preset (\(XtreamClient.defaultUserAgent))") {
                userAgent = XtreamClient.defaultUserAgent
            }
            .font(.caption)
        }

        VStack(alignment: .leading, spacing: 6) {
            TextField("Custom EPG URL (optional)", text: $customEPGURL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)

            Button("Use heywhatson.tv Sports EPG (Slim)") {
                customEPGURL = HeyWhatsOnClient.sportsEPGURLString
            }
            .font(.caption)

            Button("Use heywhatson.tv Full Stable XMLTV") {
                customEPGURL = HeyWhatsOnClient.stableEPGURLString
            }
            .font(.caption)
        }
    }
    #endif

    private func saveServer() {
        isTesting = true
        Task {
            defer { isTesting = false }
            do {
                if let editingServer {
                    try await serverStore.updateServer(
                        editingServer,
                        modelContext: modelContext,
                        sourceKind: sourceKind,
                        name: name,
                        baseURL: baseURL,
                        username: username,
                        password: password,
                        colorToken: colorToken,
                        userAgent: userAgent,
                        preferredFormat: preferredFormat,
                        customEPGURL: customEPGURL
                    )
                } else {
                    _ = try await serverStore.testAndSaveNewServer(
                        modelContext: modelContext,
                        sourceKind: sourceKind,
                        name: name,
                        baseURL: baseURL,
                        username: username,
                        password: password,
                        colorToken: colorToken,
                        userAgent: userAgent,
                        preferredFormat: preferredFormat,
                        customEPGURL: customEPGURL
                    )
                }
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
                isShowingError = true
            }
        }
    }
}
