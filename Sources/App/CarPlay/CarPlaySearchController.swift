#if !targetEnvironment(macCatalyst)
import CarPlay
import TonearmCore

/// Library search in CarPlay — iOS 27+ only (`CarPlaySearchAvailability`).
///
/// One instance per CarPlay connection, owned by `CarPlaySceneDelegate` (and
/// only created where the template is supported). It owns:
/// - the `CPSearchTemplate` delegate (`CPSearchTemplate.delegate` is weak);
/// - the Library tab's "Search" row, which it disables in place while the car
///   limits the keyboard (`CPSessionConfiguration.limitedUserInterfaces`) —
///   Apple's guidance is that the app adjusts its own entry points, and a
///   disabled row doesn't reshuffle the list under the driver's finger.
///
/// Search runs on `LibraryStore.search(_:)`, the FTS5 matcher the phone and
/// watch already use — never a second matcher. A result tap is handled only in
/// `searchTemplate(_:selectedResult:)`, the documented callback; result items
/// deliberately get no `handler` (the removed `e3ae1a5` version relied on
/// item handlers and made `selectedResult` a no-op).
@MainActor
final class CarPlaySearchController: NSObject, CPSearchTemplateDelegate {
    /// CarPlay calls `updatedSearchText` per keystroke.
    private static let debounce: Duration = .milliseconds(250)
    private static let enabledDetail = String(localized: "Songs, artists, albums")
    private static let voiceDetail = String(localized: "Hands-free library search")
    private static let limitedDetail = String(localized: "Available when parked")

    private let interfaceController: CPInterfaceController
    private var hitsByItem: [ObjectIdentifier: (rows: [TrackRow], index: Int)] = [:]
    private var searchTask: Task<Void, Never>?
    private var sessionConfiguration: CPSessionConfiguration?
    private lazy var voice = CarPlayVoiceSearchController(interfaceController: interfaceController, search: self)

    /// The row `CarPlayRootBuilder` puts at the top of the Library tab.
    private(set) lazy var entryItem: CPListItem = {
        let item = CPListItem(
            text: String(localized: "Search"),
            detailText: Self.enabledDetail,
            image: UIImage(systemName: "magnifyingglass")
        )
        item.handler = { [weak self] _, completion in
            self?.present()
            completion()
        }
        return item
    }()

    /// A separate row keeps voice search discoverable without hiding the
    /// keyboard path behind a secondary gesture on the car's display.
    private(set) lazy var voiceEntryItem: CPListItem = {
        let item = CPListItem(
            text: String(localized: "Voice Search"),
            detailText: Self.voiceDetail,
            image: UIImage(systemName: "mic.fill")
        )
        item.handler = { [weak self] item, completion in
            (item as? CPListItem)?.setDetailText(Self.voiceDetail)
            self?.voice.present()
            completion()
        }
        return item
    }()

    init(interfaceController: CPInterfaceController) {
        self.interfaceController = interfaceController
        super.init()
        let configuration = CPSessionConfiguration(delegate: self)
        sessionConfiguration = configuration
        applyKeyboardLimit(configuration.limitedUserInterfaces.contains(.keyboard))
    }

    func present() {
        guard CarPlaySearchAvailability.templateSupported else { return } // never remove
        let template = CPSearchTemplate()
        template.delegate = self
        let interfaceController = interfaceController
        Task { @MainActor in
            // Only CPListTemplate may sit on top of Now Playing, and Search is
            // not a list: return to the tab bar first if Now Playing is stacked.
            if interfaceController.templates.contains(where: { $0 is CPNowPlayingTemplate }) {
                _ = try? await interfaceController.popToRootTemplate(animated: false)
            }
            _ = try? await interfaceController.pushTemplate(template, animated: true)
        }
    }

    func disconnect() { voice.stop() }

    /// Shown on the Voice Search row itself when CarPlay won't open the voice screen.
    func showVoiceProblem(_ message: String) {
        voiceEntryItem.setDetailText(message)
    }

    /// My Music first, then songs on connected libraries. The title repeats what was heard, and a
    /// library that couldn't be searched is named instead of looking empty.
    func voiceResults(for phrase: String) async -> CPListTemplate {
        async let local = LibraryStore.shared.search(phrase)
        let appState = AppState.shared
        async let connected = appState?.remoteSongHits(matching: phrase)
        let cap = max(1, min(CPListTemplate.maximumItemCount, 24))
        let rows = Array(((try? await local) ?? []).prefix(cap))
        let remote = await connected
        let interfaceController = interfaceController

        var sections: [CPListSection] = []
        if !rows.isEmpty {
            sections.append(CPListSection(
                items: rows.enumerated().map { index, row -> CPListItem in
                    let item = CPListItem(text: row.track.title,
                                          detailText: TrackArtistDisplayPolicy.artistName(for: row))
                    item.handler = { _, completion in
                        AudioPlayer.shared.play(tracks: rows, startAt: index, source: .library)
                        CarPlayRootBuilder.showNowPlaying(on: interfaceController)
                        completion()
                    }
                    return item
                },
                header: String(localized: "My Music"), sectionIndexTitle: nil))
        }
        let songs = (remote?.songs ?? []).prefix(max(0, cap - rows.count))
        if !songs.isEmpty {
            sections.append(CPListSection(
                items: songs.map { song -> CPListItem in
                    let source = song.remoteSource?.title ?? ""
                    let item = CPListItem(text: song.title, detailText: source)
                    item.handler = { [weak item] _, completion in
                        let item = item
                        Task { @MainActor in
                            if await AppState.shared?.playRemoteSong(song) == true {
                                CarPlayRootBuilder.showNowPlaying(on: interfaceController)
                            } else {
                                item?.setDetailText(String(localized: "Couldn't start this track"))
                            }
                            completion()
                        }
                    }
                    return item
                },
                header: String(localized: "Connected libraries"), sectionIndexTitle: nil))
        }
        let failures = (remote?.report.entries ?? []).compactMap { entry in
            entry.failure.map { (title: entry.source.title, reason: $0.message) }
        }
        if !sections.isEmpty, !failures.isEmpty, rows.count + songs.count + failures.count <= CPListTemplate.maximumItemCount {
            sections.append(CPListSection(
                items: failures.map { failure -> CPListItem in
                    let item = CPListItem(text: failure.title, detailText: failure.reason)
                    item.isEnabled = false
                    return item
                },
                header: String(localized: "Couldn’t be searched"), sectionIndexTitle: nil))
        }
        let results = CPListTemplate(title: "“\(phrase)”", sections: sections)
        results.emptyViewTitleVariants = [String(localized: "No songs found")]
        results.emptyViewSubtitleVariants = failures.map { "\($0.title): \($0.reason)" }
        return results
    }

    // MARK: - CPSearchTemplateDelegate

    func searchTemplate(
        _ searchTemplate: CPSearchTemplate,
        updatedSearchText searchText: String,
        completionHandler: @escaping ([CPListItem]) -> Void
    ) {
        searchTask?.cancel()
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard query.count >= 2 else {
            hitsByItem.removeAll()
            completionHandler([])
            return
        }
        // Every call completes exactly once — including superseded ones.
        searchTask = Task {
            try? await Task.sleep(for: Self.debounce)
            guard !Task.isCancelled else { completionHandler([]); return }
            let cap = max(1, min(CPListTemplate.maximumItemCount, 24))
            let rows = Array(((try? await LibraryStore.shared.search(query)) ?? []).prefix(cap))
            guard !Task.isCancelled else { completionHandler([]); return }
            hitsByItem.removeAll()
            let items = rows.enumerated().map { index, row -> CPListItem in
                let item = CPListItem(text: row.track.title, detailText: TrackArtistDisplayPolicy.artistName(for: row))
                hitsByItem[ObjectIdentifier(item)] = (rows, index)
                return item
            }
            completionHandler(items)
        }
    }

    func searchTemplate(
        _ searchTemplate: CPSearchTemplate,
        selectedResult item: CPListItem,
        completionHandler: @escaping () -> Void
    ) {
        if let hit = hitsByItem[ObjectIdentifier(item)] {
            // The result list becomes the queue, so the car's Next/Previous
            // walk the same results the driver just saw.
            AudioPlayer.shared.play(tracks: hit.rows, startAt: hit.index, source: .library)
            CarPlayRootBuilder.showNowPlaying(on: interfaceController)
        }
        completionHandler()
    }

    // MARK: - Keyboard lockout

    fileprivate func applyKeyboardLimit(_ limited: Bool) {
        entryItem.isEnabled = !limited
        entryItem.setDetailText(limited ? Self.limitedDetail : Self.enabledDetail)
    }
}

extension CarPlaySearchController: CPSessionConfigurationDelegate {
    nonisolated func sessionConfiguration(
        _ sessionConfiguration: CPSessionConfiguration,
        limitedUserInterfacesChanged limitedUserInterfaces: CPLimitableUserInterface
    ) {
        let limited = limitedUserInterfaces.contains(.keyboard)
        Task { @MainActor in
            self.applyKeyboardLimit(limited)
        }
    }
}
#endif
