import SwiftUI
import UIKit
import UniformTypeIdentifiers
import TonearmCore

struct AddServerSheet: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.dismiss) private var dismiss
    @StateObject private var oauthCoordinator = OAuthSignInCoordinator()

    /// When set, this sheet is scoped to exactly one provider — opened from that provider's own
    /// row in the Libraries tab (SourcesView.swift), not the global "+" menu. The provider picker
    /// is hidden and `selectedConnectorID` stays pinned to it: "the library connect dialog for
    /// that particular remote library," never the combined multi-provider picker this same sheet
    /// still serves when opened from the + menu with `fixedConnector` left nil.
    let fixedConnector: RemoteConnector?
    /// Called with the connected `Source` right before this sheet dismisses on a successful
    /// connect — lets the presenting view (SourcesView/ProviderInstancesView) push straight into
    /// that source's browse view instead of leaving the user back at the connector list. Real
    /// report: connecting Dropbox left the user back at Libraries instead of inside the new
    /// Dropbox library. For Google Drive this can be an existing source with newly merged Picker
    /// file IDs, not only a brand-new row. `nil` (the default) preserves the old dismiss-only
    /// behavior for the global "+" menu flow, which has no single navigation stack to push onto.
    var onConnected: ((Source) -> Void)? = nil

    let reconnectingSource: Source?

    @State private var selectedConnectorID: String
    @State private var urlText = ""
    @State private var username = ""
    @State private var password = ""
    @State private var token = ""
    @State private var error: String?
    @State private var isConnecting = false
    @State private var showSMBPicker = false
    @State private var showGuide = false
    @State private var showGenrePicker = false

    init(fixedConnector: RemoteConnector? = nil, reconnectingSource: Source? = nil, onConnected: ((Source) -> Void)? = nil) {
        self.reconnectingSource = reconnectingSource
        _urlText = State(initialValue: reconnectingSource?.originalURL ?? "")
        let storesUsername = reconnectingSource?.kind == .subsonic || reconnectingSource?.kind == .webDAV
        _username = State(initialValue: storesUsername ? reconnectingSource?.iaIdentifier ?? "" : "")
        self.fixedConnector = fixedConnector
        self.onConnected = onConnected
        _selectedConnectorID = State(initialValue: fixedConnector?.id
            ?? RemoteConnectorCatalog.connector(byID: "iaPublicList")?.id
            ?? RemoteConnectorCatalog.all.first?.id
            ?? "")
    }

    var body: some View {
        VStack(spacing: 0) {
            Capsule().fill(Palette.ink.opacity(0.35)).frame(width: 36, height: 5).padding(.top, 14)
            Text(reconnectingSource != nil ? "Reconnect \(connector.title)" : fixedConnector == nil ? "Add Remote Library" : "Connect \(connector.title)")
                .font(Typography.headline).padding(.top, 12)
            Text(connector.subtitle)
                .font(Typography.callout).foregroundStyle(Palette.inkSecondary)
                .multilineTextAlignment(.center).padding(.top, 5)

            if fixedConnector == nil {
                providerPicker.padding(.top, 16)
            }
            guideButton.padding(.top, 10)
            fields.padding(.top, 16)

            if let error {
                Text(error).font(Typography.callout).foregroundStyle(Palette.danger)
                    .multilineTextAlignment(.center).padding(.top, 14)
                    .accessibilityLabel(CatalogueAccountAccessibility.errorAnnouncement(error))
            }

            Spacer(minLength: 12)

            if isJamendoGenre {
                Button { showGenrePicker = true } label: {
                    actionLabel(title: "Choose Genres", icon: "music.note.list")
                }
            } else if connectorKind == .smb {
                Button { showSMBPicker = true } label: {
                    actionLabel(title: "Choose Folder", icon: "folder.badge.plus")
                }
            } else {
                Button {
                    Task { await connect() }
                } label: {
                    Group {
                        if isConnecting {
                            ProgressView().tint(Palette.accentOnFill)
                                .accessibilityLabel(CatalogueAccountAccessibility.connectingLabel)
                        }
                        else { actionLabel(title: LocalizedStringKey(actionTitle), icon: authKind == .oauth ? "person.crop.circle.badge.checkmark" : "checkmark") }
                    }
                }
                .disabled(!canSubmit || isConnecting)
                .opacity(canSubmit ? 1 : 0.5)
            }

            Text(footerText)
                .font(Typography.caption).foregroundStyle(Palette.inkTertiary)
                .multilineTextAlignment(.center).padding(.top, 11)
        }
        .padding(.horizontal, 20).padding(.bottom, 24)
        .foregroundStyle(Palette.ink)
        .presentationDetents([.height(560)])
        .presentationBackground(.ultraThinMaterial)
        .interactiveDismissDisabled(isConnecting)
        .onChange(of: selectedConnectorID) { _, newValue in
            error = nil
            // Picking the genre connector is choosing the genre picker — open it
            // directly so one tap on the pill leads straight to the genres
            // (§41.1a): no intermediate "Choose Genres" button to miss.
            if RemoteConnectorCatalog.connector(byID: newValue)?.sourceKind == .jamendoGenre {
                showGenrePicker = true
            }
        }
        .sheet(isPresented: $showGuide) {
            RemoteConnectorGuideView(guide: connector.guide)
        }
        .sheet(isPresented: $showGenrePicker) {
            GenrePickerSheet(context: .addSource) { genre in
                try await appState.addGenreLibrary(path: genre.path, name: genre.name)
            }
        }
        .fileImporter(isPresented: $showSMBPicker, allowedContentTypes: [.folder]) { result in
            guard case .success(let url) = result else { return }
            Task { await connectSMB(url) }
        }
    }

    private var connector: RemoteConnector {
        RemoteConnectorCatalog.connector(byID: selectedConnectorID) ?? RemoteConnectorCatalog.all[0]
    }

    private var connectorKind: SourceKind {
        connector.sourceKind
    }

    private var isJamendoGenre: Bool {
        connector.connectorID == "jamendoGenre"
    }

    private var authKind: RemoteConnectorAuthKind {
        connector.authKind
    }

    private var isIAPublicList: Bool {
        connector.connectorID == "iaPublicList"
    }

    private var isIAPrivateList: Bool {
        connector.connectorID == "iaPrivateList"
    }

    private var isIAConnector: Bool {
        isIAPublicList || isIAPrivateList
    }

    private var pickerOptions: [RemoteConnector] {
        RemoteConnectorCatalog.all.sorted { lhs, rhs in
            func rank(_ connector: RemoteConnector) -> Int {
                switch connector.connectorID {
                case "iaPublicList": return 0
                case "iaPrivateList": return 1
                default: return 2
                }
            }
            return rank(lhs) < rank(rhs)
        }
    }

    private var providerPicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(pickerOptions) { option in
                    Button { selectedConnectorID = option.id } label: {
                        HStack(spacing: 6) {
                            Image(systemName: option.icon)
                            Text(option.title)
                            if option.tier == .advanced {
                                Image(systemName: "wrench.and.screwdriver")
                                    .font(Typography.caption)
                            }
                        }
                        .font(Typography.caption)
                        .foregroundStyle(option.id == selectedConnectorID ? Palette.accentOnFill : Palette.inkSecondary)
                        .padding(.horizontal, 11)
                        .frame(height: 34)
                        .background(option.id == selectedConnectorID ? Palette.accent : Palette.ink.opacity(0.08),
                                    in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(CatalogueAccountAccessibility.connectorLabel(
                        title: option.title, isAdvanced: option.tier == .advanced))
                    .accessibilityValue(CatalogueAccountAccessibility.connectorValue(
                        isSelected: option.id == selectedConnectorID))
                    .accessibilityAddTraits(option.id == selectedConnectorID ? .isSelected : [])
                    .accessibilityIdentifier("Remote Library Connector \(option.id)")
                }
            }
        }
    }

    private var guideButton: some View {
        Button { showGuide = true } label: {
            HStack(spacing: 7) {
                Image(systemName: "questionmark.circle")
                Text("How To: \(connector.title)")
                Spacer()
                Text(connector.tier.title)
                    .font(Typography.caption)
                    .foregroundStyle(connector.tier == .advanced ? Palette.accent : Palette.inkTertiary)
            }
            .font(Typography.callout)
            .foregroundStyle(Palette.inkSecondary)
            .padding(.horizontal, 13)
            .frame(height: 38)
            .background(Palette.ink.opacity(0.07), in: RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)
    }

    private var fields: some View {
        VStack(spacing: 10) {
            if isJamendoGenre {
                HStack(spacing: 10) {
                    Image(systemName: "music.note.list")
                        .font(Typography.body).foregroundStyle(Palette.accent)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Free Creative-Commons music by genre")
                            .font(Typography.callout)
                        Text("Pick one or more genres. Each becomes its own library. No account needed.")
                            .font(Typography.caption).foregroundStyle(Palette.inkTertiary)
                    }
                    Spacer()
                }
                .padding(.horizontal, 14).padding(.vertical, 12)
                .background(Palette.ink.opacity(0.3), in: RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Palette.ink.opacity(0.12)))
            }
            if needsURL {
                textField(label: isIAConnector ? "ARCHIVE.ORG URL" : "SERVER URL",
                          identifier: isIAConnector ? "ARCHIVE.ORG URL" : "SERVER URL",
                          prompt: isIAConnector ? "https://archive.org/details/…" : connectorKind == .plex ? "https://plex.example.com:32400" : "https://music.example.com",
                          text: $urlText,
                          keyboardType: .url)
                    .disabled(reconnectingSource != nil)
            }
            if needsUsernamePassword {
                textField(label: "USERNAME", identifier: "USERNAME",
                          prompt: isIAConnector ? String(localized: "archive.org username") : String(localized: "user"),
                          text: $username,
                          keyboardType: .default)
                secureField(label: "PASSWORD", identifier: "PASSWORD", prompt: String(localized: "password"), text: $password)
            }
            if needsToken {
                secureField(label: "PLEX TOKEN", identifier: "PLEX TOKEN",
                            prompt: String(localized: "token"),
                            text: $token)
            }
            if authKind == .oauth {
                HStack(spacing: 10) {
                    Image(systemName: "person.crop.circle.badge.checkmark")
                        .font(Typography.body).foregroundStyle(Palette.accent)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Sign in with \(connector.title)")
                            .font(Typography.callout)
                        Text("Platterhead requests read-only access for browsing and streaming.")
                            .font(Typography.caption).foregroundStyle(Palette.inkTertiary)
                    }
                    Spacer()
                }
                .padding(.horizontal, 14).padding(.vertical, 12)
                .background(Palette.ink.opacity(0.3), in: RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Palette.ink.opacity(0.12)))
            }
            if connectorKind == .smb {
                HStack(spacing: 10) {
                    Image(systemName: "folder")
                        .font(Typography.body).foregroundStyle(Palette.accent)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Choose a shared music folder")
                            .font(Typography.callout)
                        Text("Platterhead saves folder access and streams files in place.")
                            .font(Typography.caption).foregroundStyle(Palette.inkTertiary)
                    }
                    Spacer()
                }
                .padding(.horizontal, 14).padding(.vertical, 12)
                .background(Palette.ink.opacity(0.3), in: RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Palette.ink.opacity(0.12)))
            }
        }
    }

    private func textField(label: LocalizedStringKey,
                           identifier: String,
                           prompt: String,
                           text: Binding<String>,
                           keyboardType: TextFieldKeyboardHint) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(Typography.caption).kerning(1)
                .foregroundStyle(Palette.inkTertiary)
            PasteCapableTextField(
                text: text,
                prompt: prompt,
                isSecure: false,
                keyboardType: keyboardType,
                accessibilityIdentifier: "Add Remote Library \(identifier)"
            )
                .frame(height: 28)
        }
        .padding(.horizontal, 14).padding(.vertical, 11)
        .background(Palette.ink.opacity(0.3), in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Palette.ink.opacity(0.12)))
    }

    private func secureField(label: LocalizedStringKey, identifier: String, prompt: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(Typography.caption).kerning(1)
                .foregroundStyle(Palette.inkTertiary)
            PasteCapableTextField(
                text: text,
                prompt: prompt,
                isSecure: true,
                keyboardType: .default,
                accessibilityIdentifier: "Add Remote Library \(identifier)"
            )
                .frame(height: 28)
        }
        .padding(.horizontal, 14).padding(.vertical, 11)
        .background(Palette.ink.opacity(0.3), in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Palette.ink.opacity(0.12)))
    }

    private func actionLabel(title: LocalizedStringKey, icon: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
            Text(title)
        }
        .font(Typography.body)
        .foregroundStyle(Palette.accentOnFill)
        .frame(maxWidth: .infinity).frame(height: 48)
        .background(LinearGradient(colors: [Palette.accent, Palette.accent],
                                   startPoint: .top, endPoint: .bottom),
                    in: Capsule())
    }

    private var canSubmit: Bool {
        if isIAPublicList {
            let trimmed = urlText.trimmingCharacters(in: .whitespacesAndNewlines)
            return !trimmed.isEmpty && trimmed.count > 12
        }
        if isIAPrivateList {
            let trimmedURL = urlText.trimmingCharacters(in: .whitespacesAndNewlines)
            let trimmedUser = username.trimmingCharacters(in: .whitespacesAndNewlines)
            return !trimmedURL.isEmpty && !trimmedUser.isEmpty && !password.isEmpty
        }
        switch connectorKind {
        case .subsonic:
            return SubsonicServerPolicy.canSubmit(url: urlText, username: username, password: password)
        case .webDAV:
            return WebDAVServerPolicy.canSubmit(url: urlText, username: username, password: password)
        case .jellyfin:
            return JellyfinServerPolicy.canSubmit(url: urlText, username: username, password: password)
        case .emby:
            return EmbyServerPolicy.canSubmit(url: urlText, username: username, password: password)
        case .plex:
            return PlexServerPolicy.canSubmit(url: urlText, token: token)
        case .dropbox, .googleDrive, .oneDrive, .pCloud, .box, .yandexDisk:
            return true
        case .smb:
            return true
        default:
            return false
        }
    }

    private var footerText: String {
        if isJamendoGenre {
            return String(localized: "No credentials needed. Platterhead reads the public Creative-Commons catalogue and keeps attribution with every track.")
        }
        if isIAPublicList {
            return String(localized: "Platterhead streams this music directly from archive.org. Nothing is stored permanently.")
        }
        if isIAPrivateList {
            return String(localized: "Credentials are stored locally in Apple Keychain. Platterhead uses them only to access your private list.")
        }
        switch connectorKind {
        case .smb:
            return String(localized: "Folder access is stored as a security-scoped bookmark. Files are not copied.")
        case .dropbox, .oneDrive, .pCloud, .box, .yandexDisk:
            return "OAuth tokens are stored locally in Apple Keychain. Platterhead lists audio files and resolves streams only on demand."
        case .googleDrive:
            return "Platterhead asks Google for drive.file and opens Google Picker. It can read only the audio files you select — not your whole Drive. Tokens stay in Keychain."
        default:
            return String(localized: "Credentials are stored locally in Apple Keychain. Platterhead requests a stream URL only when you play.")
        }
    }

    private var actionTitle: String {
        if authKind == .oauth { return String(localized: "Sign In to \(connector.title)") }
        if isIAConnector { return String(localized: "Add archive.org Library") }
        return String(localized: "Connect \(connector.title)")
    }

    private var needsURL: Bool {
        switch connectorKind {
        case .subsonic, .webDAV, .jellyfin, .emby, .plex: return true
        default: return isIAConnector
        }
    }

    private var needsUsernamePassword: Bool {
        if isIAPrivateList { return true }
        switch connectorKind {
        case .subsonic, .webDAV, .jellyfin, .emby: return true
        default: return false
        }
    }

    private var needsToken: Bool {
        connectorKind == .plex
    }

    private func connect() async {
        error = nil
        isConnecting = true
        defer { isConnecting = false }
        let existingIDs = Set(appState.sources.compactMap(\.id))
        do {
            if let source = reconnectingSource {
                if source.kind == .googleDrive {
                    let (oauthToken, fileIDs) = try await oauthCoordinator.signInWithPicker(
                        config: OAuthClientConfiguration.config(for: .googleDrive)
                    )
                    let updated = try await appState.reconnectGoogleDrivePicker(
                        source, oauthToken: oauthToken, fileIDs: fileIDs)
                    onConnected?(updated)
                    dismiss()
                    return
                }
                var oauthToken: OAuthToken?
                if let provider = CloudDriveAPI.Provider(sourceKind: source.kind) {
                    oauthToken = try await oauthCoordinator.signIn(config: OAuthClientConfiguration.config(for: provider))
                }
                try await appState.reconnectRemoteSource(source, username: username, password: password,
                                                        token: token, oauthToken: oauthToken)
                onConnected?(source)
                dismiss()
                return
            }
            if isIAConnector {
                try await appState.addIASource(url: urlText, username: isIAPrivateList ? username : nil, password: isIAPrivateList ? password : nil)
            } else {
                switch connectorKind {
                case .subsonic:
                    try await appState.addSubsonicServer(url: urlText, username: username, password: password)
                case .webDAV:
                    try await appState.addWebDAVServer(url: urlText, username: username, password: password)
                case .jellyfin:
                    try await appState.addJellyfinServer(url: urlText, username: username, password: password)
                case .emby:
                    try await appState.addEmbyServer(url: urlText, username: username, password: password)
                case .plex:
                    try await appState.addPlexServer(url: urlText, token: token)
                case .dropbox, .oneDrive, .pCloud, .box, .yandexDisk:
                    if let cloudProvider = CloudDriveAPI.Provider(sourceKind: connectorKind) {
                        let config = try OAuthClientConfiguration.config(for: cloudProvider)
                        let oauthToken = try await oauthCoordinator.signIn(config: config)
                        try await appState.addCloudDrive(provider: cloudProvider, oauthToken: oauthToken)
                    }
                case .googleDrive:
                    let (oauthToken, fileIDs) = try await oauthCoordinator.signInWithPicker(
                        config: OAuthClientConfiguration.config(for: .googleDrive)
                    )
                    let source = try await appState.addGoogleDrivePicker(
                        oauthToken: oauthToken, fileIDs: fileIDs)
                    appState.showAddRemoteLibrary = false
                    notifyConnected(source: source, newSinceIDs: existingIDs)
                    dismiss()
                    return
                case .smb:
                    return
                default:
                    return
                }
            }
            appState.showAddRemoteLibrary = false
            notifyConnected(newSinceIDs: existingIDs)
            dismiss()
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    /// `addXXXServer`/`addCloudDrive`/`addIASource` all end by switching to the My Music tab —
    /// correct for the global "+" menu flow (`onConnected` is nil there, no stack to push onto).
    /// This path (`onConnected` set) pushes a new source onto whatever stack presented this
    /// sheet, which since Libraries folded into My Music is always My Music's own stack — stay
    /// there so the push is actually visible. Prefer the exact source returned by the connect
    /// call (Google Picker can merge files into an existing row, so an ID diff would find
    /// nothing); otherwise identify the new source by diffing IDs rather than assuming "last in
    /// the array" — reload() order isn't a contract worth depending on.
    private func notifyConnected(source explicitSource: Source? = nil,
                                 newSinceIDs existingIDs: Set<Int64>) {
        let newSource = explicitSource ?? appState.sources.first(where: {
            $0.id.map { !existingIDs.contains($0) } ?? false
        })
        guard let newSource else { return }
        appState.tab = .myMusic
        if let onConnected {
            onConnected(newSource)
        } else {
            // The global "+" flow has no navigation stack to push onto. Hand
            // the new source to My Music so its own stack opens the new
            // library instead of dropping the user back on the Libraries list.
            appState.pendingSourceToOpen = newSource
        }
    }

    private func connectSMB(_ url: URL) async {
        error = nil
        isConnecting = true
        defer { isConnecting = false }
        let existingIDs = Set(appState.sources.compactMap(\.id))
        let accessed = url.startAccessingSecurityScopedResource()
        let bookmark = BookmarkVault.makeBookmark(for: url)
        if accessed { url.stopAccessingSecurityScopedResource() }
        do {
            if let source = reconnectingSource {
                guard let original = source.originalURL.flatMap(URL.init(string:)),
                      original.standardizedFileURL.path == url.standardizedFileURL.path else {
                    throw NSError(domain: "LibraryReconnect", code: 2, userInfo: [
                        NSLocalizedDescriptionKey: String(localized: "Choose the same folder to renew access to this library.")
                    ])
                }
                try await appState.reconnectRemoteSource(source, folderBookmark: bookmark)
                onConnected?(source)
                dismiss()
                return
            }
            try await appState.addSMBFolder(url, bookmark: bookmark)
            notifyConnected(newSinceIDs: existingIDs)
            dismiss()
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }
}

// This `UITextField` wrapper exists because a plain SwiftUI `TextField`
// didn't reliably support paste in some iOS sheet-presentation contexts (a
// real report this app already worked around). `TextFieldKeyboardHint`
// replaces `UIKeyboardType` in the call-site signature so call sites don't
// need to spell out a UIKit type directly.
public enum TextFieldKeyboardHint {
    case url
    case `default`
}

struct PasteCapableTextField: UIViewRepresentable {
    @Binding var text: String
    var prompt: String
    var isSecure: Bool
    var keyboardType: TextFieldKeyboardHint
    var accessibilityIdentifier: String? = nil

    func makeUIView(context: Context) -> PasteEnabledTextField {
        let textField = PasteEnabledTextField()
        textField.pasteCoordinator = context.coordinator
        textField.isSecureTextEntry = isSecure
        textField.textContentType = isSecure ? .password : nil
        textField.autocorrectionType = .no
        textField.autocapitalizationType = .none
        textField.keyboardType = keyboardType == .url ? .URL : .default
        textField.font = .monospacedSystemFont(ofSize: 12.5, weight: .regular)
        textField.textColor = UIColor.label.withAlphaComponent(0.92)
        textField.tintColor = UIColor(Palette.accent)
        textField.accessibilityIdentifier = accessibilityIdentifier
        textField.addTarget(
            context.coordinator,
            action: #selector(Coordinator.textDidChange),
            for: .editingChanged
        )
        return textField
    }

    func updateUIView(_ textField: PasteEnabledTextField, context: Context) {
        if textField.text != text {
            textField.text = text
        }
        textField.pasteCoordinator = context.coordinator
        textField.accessibilityIdentifier = accessibilityIdentifier
        textField.attributedPlaceholder = NSAttributedString(
            string: prompt,
            attributes: [.foregroundColor: UIColor.label.withAlphaComponent(0.35)]
        )
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(text: $text)
    }

    // UIKit delivers the text field's editing events on the main thread.
    @MainActor
    final class Coordinator: NSObject {
        @Binding var text: String

        init(text: Binding<String>) {
            _text = text
        }

        @objc func textDidChange(_ textField: UITextField) {
            text = textField.text ?? ""
        }
    }
}

final class PasteEnabledTextField: UITextField {
    weak var pasteCoordinator: PasteCapableTextField.Coordinator?

    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        if action == #selector(paste(_:)) {
            // hasStrings/hasURLs check availability without reading the
            // pasteboard, so no paste-permission prompt is triggered here.
            let pasteboard = UIPasteboard.general
            return pasteboard.hasStrings || pasteboard.hasURLs
        }
        return super.canPerformAction(action, withSender: sender)
    }

    override func paste(_ sender: Any?) {
        let pasteboard = UIPasteboard.general
        let pastedText = pasteboard.string ?? pasteboard.url?.absoluteString

        guard let pastedText, !pastedText.isEmpty else {
            super.paste(sender)
            pasteCoordinator?.textDidChange(self)
            return
        }

        if let range = selectedTextRange {
            replace(range, withText: pastedText)
        } else {
            text = (text ?? "") + pastedText
            let end = endOfDocument
            selectedTextRange = textRange(from: end, to: end)
        }
        sendActions(for: .editingChanged)
        pasteCoordinator?.textDidChange(self)
    }
}
