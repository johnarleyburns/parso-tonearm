import SwiftUI
import TonearmCore

/// Owner request: every dismissable sheet should expose the same "<" in the
/// upper-left instead of hiding dismissal in a top-right "Done"/"Cancel" or
/// relying on the drag gesture alone. Applied at the sheet's presentation
/// site so each surface gets one consistent control without duplicating it in
/// every view body.
struct BackChevronButton: View {
    var identifier: String = "back"
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "chevron.left")
                .font(Typography.body)
                .foregroundStyle(Palette.accent)
                .frame(width: Metrics.minimumHitTarget, height: Metrics.minimumHitTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Back")
        .accessibilityIdentifier(identifier)
    }
}

/// App-wide Settings gear. Settings is one sheet owned by `AppState` and
/// presented by `AppPresentations`, so every root tab and pushed library
/// screen opens the same Settings instead of sending the listener back to
/// Listen's root.
struct SettingsToolbarButton: View {
    @EnvironmentObject var appState: AppState
    var identifier: String = "settings"

    var body: some View {
        Button {
            appState.showSettings = true
        } label: {
            Image(systemName: "gearshape.fill")
        }
        .accessibilityLabel("Settings")
        .accessibilityIdentifier(identifier)
    }
}

/// A single, borderless header action. HIG "Toolbars" asks for symbols
/// without borders; the bar already provides the visible container. Borders
/// are only for grouped controls, never a lone icon.
struct HeaderIconGroup<Content: View>: View {
    private let content: () -> Content

    init(@ViewBuilder content: @escaping () -> Content) {
        self.content = content
    }

    var body: some View {
        HStack(spacing: 0) { content() }
            .glassSurface(cornerRadius: Metrics.cornerPill)
    }
}

struct SheetDismissChrome: ViewModifier {
    @Environment(\.dismiss) private var dismiss

    func body(content: Content) -> some View {
        content.overlay(alignment: .topLeading) {
            BackChevronButton(identifier: "sheet.dismiss") { dismiss() }
                .padding(.leading, 12)
                .padding(.top, 8)
        }
    }
}

extension View {
    func sheetDismissChrome() -> some View {
        modifier(SheetDismissChrome())
    }
}

/// Hides the system back button and installs the same glass-chevron control
/// used by the sheet roots. Apply to pushed screens that would otherwise show
/// a second, differently styled system chevron.
struct BackChevronToolbar: ViewModifier {
    @Environment(\.dismiss) private var dismiss

    func body(content: Content) -> some View {
        content
            .navigationBarBackButtonHidden(true)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    BackChevronButton { dismiss() }
                }
            }
    }
}

extension View {
    func backChevronToolbar() -> some View {
        modifier(BackChevronToolbar())
    }
}

struct ScreenHeader: View {
    let title: LocalizedStringKey
    var showAdd = true
    var addAction: (() -> Void)? = nil
    var addAccessibilityIdentifier: String? = nil
    var actionIcon = "plus"
    var actionAccessibilityLabel = "Add"
    /// Optional explicit back affordance for screens pushed with the navigation
    /// bar hidden (e.g. My Music > Libraries). Callers that don't pass it are
    /// unchanged.
    var backAction: (() -> Void)? = nil
    /// Screens that replace the root tab's toolbar with this header (such as
    /// the pushed Libraries list) can keep the app-wide Settings gear in reach.
    var showsSettings = false
    @EnvironmentObject var appState: AppState

    var body: some View {
        HStack(spacing: 10) {
            if let backAction {
                BackChevronButton(identifier: "screen.back") { backAction() }
            }
            Text(title)
                .font(Typography.title)
                .kerning(-0.5)
            Spacer()
            if showAdd {
                Button {
                    if let addAction { addAction() } else { appState.showAddMenu = true }
                } label: {
                    Image(systemName: actionIcon)
                        .font(Typography.body)
                        .foregroundStyle(Palette.accent)
                        .frame(width: Metrics.minimumHitTarget, height: Metrics.minimumHitTarget)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(actionAccessibilityLabel)
                .accessibilityIdentifier(addAccessibilityIdentifier ?? "")
            }
            if showsSettings {
                SettingsToolbarButton(identifier: "screen.settings")
            }
        }
        .padding(.horizontal, 2)
        .padding(.top, 8)
    }
}

struct SearchField: View {
    @Binding var text: String
    var placeholder: LocalizedStringKey
    /// Optional parent-owned focus. Callers whose header moves between scroll
    /// hosts (My Music, Find) pass their own `@FocusState` so the first
    /// keystroke can hand the keyboard to the results list without a drop.
    var focus: FocusState<Bool>.Binding? = nil
    @FocusState private var fieldFocused: Bool

    private func requestFocus() {
        if focus != nil {
            focus?.wrappedValue = true
        } else {
            fieldFocused = true
        }
    }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(Palette.inkTertiary)
            TextField("", text: $text, prompt: Text(placeholder).foregroundStyle(Palette.inkTertiary))
                .foregroundStyle(Palette.ink)
                .autocorrectionDisabled()
                .platformAutocapitalization(.never)
                .modifier(SearchFieldFocus(binding: focus ?? $fieldFocused))
            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(Palette.inkTertiary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            }
        }
        .font(Typography.body)
        .padding(.horizontal, Metrics.cornerMedium)
        .frame(minHeight: Metrics.fieldHeight)
        .glassSurface(cornerRadius: Metrics.cornerPill)
        // The whole pill is tappable and focuses the field, even when the text is empty.
        .contentShape(Rectangle())
        .onTapGesture { requestFocus() }
    }
}

private struct SearchFieldFocus: ViewModifier {
    let binding: FocusState<Bool>.Binding

    func body(content: Content) -> some View {
        content.focused(binding)
    }
}

/// One two-line text stack for track, album, artist, search, queue, and
/// library rows. Titles are the body size and secondary lines are footnote;
/// no row invents its own type scale.
struct MediaRowText: View {
    let title: String
    var subtitle: String? = nil
    var detail: String? = nil
    var titleColor: Color = Palette.ink
    var subtitleColor: Color = Palette.inkSecondary
    var titleLineLimit: Int = 1
    var subtitleLineLimit: Int = 1
    var detailLineLimit: Int = 1
    var detailColor: Color = Palette.inkTertiary
    var detailAccessibilityIdentifier: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.spacingXXS) {
            Text(title)
                .font(Typography.body)
                .foregroundStyle(titleColor)
                .lineLimit(titleLineLimit)
            if let subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .font(Typography.footnote)
                    .foregroundStyle(subtitleColor)
                    .lineLimit(subtitleLineLimit)
            }
            if let detail, !detail.isEmpty {
                detailText(detail)
            }
        }
    }

    @ViewBuilder
    private func detailText(_ detail: String) -> some View {
        let text = Text(detail)
            .font(Typography.footnote)
            .foregroundStyle(detailColor)
            .lineLimit(detailLineLimit)
        if let detailAccessibilityIdentifier {
            text.accessibilityIdentifier(detailAccessibilityIdentifier)
        } else {
            text
        }
    }
}

/// The shared row thumbnail: one artwork size, one corner radius, and a
/// persistent small thumbnail cache for the thousands of rows that can appear
/// in a library or search list.
struct TrackRowThumbnail: View {
    var trackRow: TrackRow?
    let seed: String
    var fallbackIcon: String? = nil
    var size: CGFloat = Metrics.artworkSmall
    /// Song lists use `.listRow` (no speculative network, analysis, or
    /// duotone); album/artist group rows opt into `.groupedListRow`.
    var presentation: ArtworkPresentation = .listRow

    var body: some View {
        ArtworkView(trackRow: trackRow,
                    seed: seed,
                    cornerRadius: Metrics.cornerTiny,
                    fallbackIcon: fallbackIcon,
                    thumbnailMaxDimension: size,
                    presentation: presentation)
            .frame(width: size, height: size)
    }
}

/// One sheet title treatment: grabber, optional icon, headline title, and an
/// optional body-size subtitle. The title is exposed as a VoiceOver header.
struct SheetGrabber: View {
    var body: some View {
        Capsule()
            .fill(Palette.ink.opacity(0.35))
            .frame(width: 36, height: 5)
            .accessibilityHidden(true)
    }
}

struct SheetHeader<Icon: View>: View {
    let title: Text
    var subtitle: Text?
    var showsGrabber: Bool
    private let icon: Icon

    init(title: Text,
         subtitle: Text? = nil,
         showsGrabber: Bool = true,
         @ViewBuilder icon: () -> Icon) {
        self.title = title
        self.subtitle = subtitle
        self.showsGrabber = showsGrabber
        self.icon = icon()
    }

    var body: some View {
        VStack(spacing: Metrics.spacingS) {
            if showsGrabber {
                SheetGrabber()
                    .padding(.top, Metrics.cornerMedium)
            }
            icon
            VStack(spacing: Metrics.spacingXS) {
                title
                    .font(Typography.headline)
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                if let subtitle {
                    subtitle
                        .font(Typography.body)
                        .foregroundStyle(Palette.inkSecondary)
                        .multilineTextAlignment(.center)
                }
            }
        }
    }
}

extension SheetHeader where Icon == EmptyView {
    init(title: Text, subtitle: Text? = nil, showsGrabber: Bool = true) {
        self.init(title: title, subtitle: subtitle, showsGrabber: showsGrabber) {
            EmptyView()
        }
    }
}

struct AddRemoteLibraryButton: View {
    @EnvironmentObject var appState: AppState
    var compact = false

    var body: some View {
        Button {
            appState.requestAddRemoteLibrary()
        } label: {
            HStack(spacing: 11) {
                Image(systemName: "server.rack")
                    .font(Typography.callout)
                    .foregroundStyle(Palette.accent)
                    .frame(width: compact ? 30 : 36, height: compact ? 30 : 36)
                    .glassSurface(cornerRadius: compact ? 15 : 18)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Add Remote Library")
                        .font(Typography.calloutStrong)
                        .foregroundStyle(Palette.ink)
                    Text(RemoteConnectorCatalog.proDisplayList)
                        .font(Typography.caption)
                        .foregroundStyle(Palette.inkTertiary)
                        .lineLimit(1)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(Typography.caption)
                    .foregroundStyle(Palette.inkTertiary)
            }
            .padding(.horizontal, compact ? 12 : 14)
            .padding(.vertical, compact ? 10 : 12)
            .background(Palette.ink.opacity(0.07), in: RoundedRectangle(cornerRadius: Metrics.cornerMedium))
            .overlay(RoundedRectangle(cornerRadius: Metrics.cornerMedium).strokeBorder(Palette.ink.opacity(0.1)))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Add Remote Library")
        .accessibilityIdentifier("Add Remote Library")
    }
}

/// Renders a source's representative artwork: real cover art for IA sources,
/// embedded art for local sources, falling back to a per-kind icon over the
/// seed gradient when no artwork is available.
struct SourceArtworkView: View {
    let source: Source
    var cornerRadius: CGFloat = 12
    @EnvironmentObject var appState: AppState
    @ObservedObject private var invalidation = ArtworkInvalidation.shared
    @State private var resolved: AppState.ResolvedSourceArtwork?

    var body: some View {
        ArtworkView(image: resolved?.image,
                    identifier: resolved?.identifier,
                    trackRow: resolved?.trackRow,
                    seed: source.title,
                    cornerRadius: cornerRadius,
                    fallbackIcon: resolved?.fallbackIcon ?? source.fallbackIcon)
            .task(id: "\(source.id ?? -1)-v\(invalidation.version)") {
                resolved = await appState.resolvedArtwork(for: source)
            }
    }
}

/// Official provider artwork for a connected remote library. Prefers the
/// provider mark bundled in the asset catalog (so the Libraries list is
/// branded offline), then the provider's website/app icon, with a branded SF
/// Symbol fallback when neither is available (notably WebDAV, which has no
/// single product website).
struct RemoteProviderIconView: View {
    let logoAsset: String?
    let fallbackIcon: String
    let artworkURL: String?
    var cornerRadius: CGFloat = 9

    init(connector: RemoteConnector, cornerRadius: CGFloat = 9) {
        self.logoAsset = connector.logoAsset
        self.fallbackIcon = connector.icon
        self.artworkURL = connector.artworkURL
        self.cornerRadius = cornerRadius
    }

    init(assetName: String?, fallbackIcon: String, cornerRadius: CGFloat = 9) {
        self.logoAsset = assetName
        self.fallbackIcon = fallbackIcon
        self.artworkURL = nil
        self.cornerRadius = cornerRadius
    }

    var body: some View {
        ZStack {
            if let logoAsset {
                Image(logoAsset)
                    .resizable()
                    .scaledToFit()
                    .padding(7)
            } else if let raw = artworkURL, let url = URL(string: raw) {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image
                            .resizable()
                            .scaledToFit()
                            .padding(8)
                    case .failure:
                        fallback
                    case .empty:
                        fallback
                    @unknown default:
                        fallback
                    }
                }
            } else {
                fallback
            }
        }
        // A light tile keeps brand marks legible in both appearances; several
        // official marks (archive.org, Jamendo, pCloud) disappear on a dark
        // surface.
        .background(Color(red: 0.97, green: 0.97, blue: 0.98))
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
        .overlay(RoundedRectangle(cornerRadius: cornerRadius)
            .strokeBorder(Palette.hairline))
        .accessibilityHidden(true)
    }

    private var fallback: some View {
        ZStack {
            LinearGradient(
                colors: [Palette.accent.opacity(0.32), Palette.accent.opacity(0.12)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing)
            Image(systemName: fallbackIcon)
                .font(Typography.headline)
                .foregroundStyle(Palette.accent)
        }
    }
}

struct TrackRowView: View {
    let row: TrackRow
    var showCacheGlyph = true
    /// A small artwork thumbnail to the left of the title — off by default
    /// (this is also used for Library and Source rows, which don't need
    /// it), opted into specifically by `PlaylistsView` per the user's
    /// request ("in playlists, I'd like to show a small artwork icon to the
    /// left of the track name").
    var showArtwork = false
    /// Tappable rows open the shared Play Now / Play Next detail sheet; the
    /// chevron says so, so a row can never look like it starts playback.
    /// Resume-only rows (Jump Back In) leave it off.
    var showsDetailChevron = false

    var body: some View {
        HStack(spacing: Metrics.spacingS) {
            if showArtwork {
                TrackRowThumbnail(trackRow: row,
                                  seed: row.album?.title ?? row.track.title)
            }
            TrackRowText(row: row,
                         titleLine: titleLine,
                         titleColor: row.asset?.unsupportedReason != nil
                             ? Palette.inkTertiary : Palette.ink)
            Spacer(minLength: Metrics.spacingS)
            TrackRowAccessories(row: row, showCacheGlyph: showCacheGlyph)
            if showsDetailChevron {
                Image(systemName: "chevron.right")
                    .font(Typography.caption)
                    .foregroundStyle(Palette.inkTertiary)
                    .accessibilityHidden(true)
            }
        }
        .padding(.vertical, Metrics.rowVerticalPadding)
        .frame(minHeight: Metrics.minimumHitTarget, alignment: .leading)
        .contentShape(Rectangle())
    }

    private var titleLine: String {
        if let n = row.track.trackNo { return "\(n) · \(row.track.title)" }
        return row.track.title
    }
}

/// The text half of a track row. Kept separate so an AppState publish (BPM/key analysis, watch
/// state, a favorite toggle) re-evaluates a two-line label, never the row's artwork, buttons or
/// layout. The owner report was a large My Music library whose scroll stuttered; the old row
/// subscribed to all of AppState in its own body.
private struct TrackRowText: View {
    let row: TrackRow
    let titleLine: String
    let titleColor: Color
    @EnvironmentObject var appState: AppState

    var body: some View {
        MediaRowText(title: titleLine,
                     subtitle: subtitle,
                     titleColor: titleColor)
    }

    private var subtitle: String {
        var parts: [String] = []
        if let d = row.track.durationSec { parts.append(TimeFmt.mmss(d)) }
        if let codec = row.track.codec { parts.append(codec) }
        let musical = appState.musicalInfo[row.id] ?? DJLoadTrackInfo()
        parts.append(musical.bpmLabel)
        parts.append(musical.keyLabel)
        if let reason = row.asset?.unsupportedReason { parts.append(reason) }
        return parts.joined(separator: " · ")
    }
}

/// Favorite, watch-transfer and phone-download controls for one row. This is the only part of a
/// track row that observes AppState (plus the text label above). The phone glyph resolves through
/// its own async lookup; it must not republish `phoneDownloadResolvedTick` for every screenful
/// during a scroll, because every visible row would then re-render.
private struct TrackRowAccessories: View {
    let row: TrackRow
    var showCacheGlyph: Bool
    @EnvironmentObject var appState: AppState
    @State private var phoneDownloadState: PhoneDownloadState? = nil

    var body: some View {
        HStack(spacing: Metrics.spacingS) {
            Button {
                Task { await appState.toggleFavorite(row) }
            } label: {
                Image(systemName: appState.isFavorite(row) ? "heart.fill" : "heart")
                    .font(Typography.caption)
                    .foregroundStyle(appState.isFavorite(row) ? Color.red : Palette.inkTertiary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(appState.isFavorite(row) ? "Remove from Favorites" : "Add to Favorites")

            let watchState = appState.watchGlyphState(for: row)
            if watchState != .notOnWatch {
                WatchGlyphView(state: watchState)
            }
            if showCacheGlyph {
                phoneDownloadGlyph
            }
        }
        .task(id: "\(row.id)-\(appState.downloadRevision)") {
            guard showCacheGlyph else { return }
            // A fling should not start one off-actor cache read per track it
            // passes. Rows that are still visible after the pause resolve;
            // local rows already paint their glyph from the initial state.
            try? await Task.sleep(for: .milliseconds(90))
            guard !Task.isCancelled else { return }
            let resolved = await appState.phoneDownloadStateAsync(for: row)
            guard !Task.isCancelled else { return }
            phoneDownloadState = resolved
        }
    }

    @ViewBuilder private var phoneDownloadGlyph: some View {
        let state = phoneDownloadState ?? Self.initialPhoneDownloadState(for: row)
        if state == .downloaded {
            CacheGlyph(state: .cached)
        }
    }

    /// Local rows are already on the phone, so their glyph can paint on the first frame without
    /// waiting for the async lookup. Remote rows start hidden and resolve through `phoneDownloadState`.
    private static func initialPhoneDownloadState(for row: TrackRow) -> PhoneDownloadState {
        guard let asset = row.asset else { return .notDownloaded }
        if asset.kind == .localRef || asset.kind == .managedCopy || asset.kind == .builtIn {
            return .downloaded
        }
        return .notDownloaded
    }
}

enum TimeFmt {
    static func mmss(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "0:00" }
        let s = Int(seconds.rounded())
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    static func megabytes(_ bytes: Int64) -> String {
        let mb = Double(bytes) / (1024 * 1024)
        if mb >= 1024 { return String(format: "%.1f GB", mb / 1024) }
        return String(format: "%.0f MB", mb)
    }
}

/// The context menu is deliberately not an `@EnvironmentObject` reader.
/// Real report: long-pressing a My Music row made the popup flash and
/// redisplay. The player publishes `currentTime` several times a second while
/// music plays, and `AppState`'s watch-transfer tick publishes every few
/// seconds for the app's whole lifetime; observing either rebuilt the open
/// menu's hosting row on every tick. The actions below read the stable
/// singletons instead, so opening the menu does not subscribe to that churn.
struct TrackContextMenu: ViewModifier {
    let row: TrackRow
    var showRemoveFromJumpBackIn: Bool = false
    var showNeverRecommend: Bool = false
    @State private var watchConfirmation: WatchTransferConfirmation?
    @State private var showWatchConfirmation = false

    private var appState: AppState? { AppState.shared }

    func body(content: Content) -> some View {
        content.contextMenu {
            Button { AudioPlayer.shared.playSingle(row) } label: {
                Label("Play", systemImage: "play.fill")
            }
            Button { AudioPlayer.shared.insertNext(row) } label: {
                Label("Play Next", systemImage: "arrowshape.turn.up.right.fill")
            }
            Button { AudioPlayer.shared.appendToQueue(row) } label: {
                Label("Add to Queue", systemImage: "text.badge.plus")
            }
            Divider()
            Button {
                appState?.artworkChangeTrackRow = row
            } label: {
                Label("Change Artwork", systemImage: "photo.badge.plus")
            }
            Button {
                appState?.metadataEditTrackRow = row
            } label: {
                Label("Edit Track Info", systemImage: "pencil")
            }
            phoneMenuItems
            Divider()
            Button {
                Task {
                    if let appState { await appState.toggleFavorite(row) }
                }
            } label: {
                let fav = appState?.isFavorite(row) ?? false
                Label(fav ? "Remove from Favorites" : "Add to Favorites",
                      systemImage: fav ? "heart.slash" : "heart")
            }
            if showRemoveFromJumpBackIn {
                Button {
                    Task {
                        if let appState { await appState.dismissFromJumpBackIn(row) }
                    }
                } label: {
                    Label("Remove from Jump Back In", systemImage: "xmark.circle")
                }
                .accessibilityIdentifier("listen.recent.removeRow")
            }
            if showNeverRecommend, row.source != nil, row.asset?.remoteNodeID != nil {
                Button {
                    Task {
                        if let appState { await appState.excludeFromRecommendations(row) }
                    }
                } label: {
                    Label("Never Recommend This Track", systemImage: "hand.thumbsdown")
                }
                .accessibilityIdentifier("listen.favorites.neverRecommend")
            }
            watchMenuItems
        }
        .confirmationDialog(watchConfirmation?.title ?? "Apple Watch", isPresented: $showWatchConfirmation,
                            titleVisibility: .visible) {
            Button(watchConfirmation?.confirmTitle ?? "Confirm") {
                Task {
                    guard let action = watchConfirmation, let appState else { return }
                    switch action {
                    case .download: await appState.downloadToWatch(rows: [row])
                    case .remove: await appState.removeFromWatch(rows: [row])
                    }
                }
            }
            Button("No", role: .cancel) {}
        } message: {
            Text(watchConfirmation?.message ?? "")
        }
    }

    @ViewBuilder
    private var watchMenuItems: some View {
        let state = appState?.watchGlyphState(for: row) ?? .notOnWatch
        switch state {
        case .notOnWatch:
            Button { watchConfirmation = .download; showWatchConfirmation = true } label: {
                Label("Download to Apple Watch", systemImage: "applewatch")
            }
        case .onWatch:
            Button { watchConfirmation = .remove; showWatchConfirmation = true } label: {
                Label("Remove from Apple Watch", systemImage: "applewatch.slash")
            }
        case .failed:
            Button { watchConfirmation = .download; showWatchConfirmation = true } label: {
                Label("Retry Download to Apple Watch", systemImage: "applewatch.radiowaves.left.and.right")
            }
        case .transferring:
            Label("Downloading to Apple Watch", systemImage: "applewatch")
        }
    }

    @ViewBuilder
    private var phoneMenuItems: some View {
        let state = appState?.phoneDownloadState(for: row) ?? .notDownloaded
        switch state {
        case .notDownloaded:
            Button {
                Task {
                    if let appState { await appState.download(rows: [row]) }
                }
            } label: {
                Label("Download to Phone", systemImage: "arrow.down.circle")
            }
        case .downloaded:
            Button {
                Task {
                    if let appState { await appState.removeDownloadFromPhone(rows: [row]) }
                }
            } label: {
                Label("Remove from Phone", systemImage: "arrow.down.circle.fill")
            }
        case .downloading:
            EmptyView()
        }
    }
}

enum WatchTransferConfirmation: String, Identifiable {
    case download, remove
    var id: String { rawValue }
    var title: String { self == .download ? String(localized: "Download to Apple Watch") : String(localized: "Remove from Apple Watch") }
    var confirmTitle: String { self == .download ? String(localized: "Yes, Download") : String(localized: "Yes, Remove") }
    var message: String {
        self == .download
            ? String(localized: "Download this track to the Apple Watch for offline playback?")
            : String(localized: "Remove this track from the Apple Watch?")
    }
}

extension View {
    func trackContextMenu(_ row: TrackRow, showRemoveFromJumpBackIn: Bool = false,
                          showNeverRecommend: Bool = false) -> some View {
        modifier(TrackContextMenu(row: row, showRemoveFromJumpBackIn: showRemoveFromJumpBackIn,
                                  showNeverRecommend: showNeverRecommend))
    }
}
