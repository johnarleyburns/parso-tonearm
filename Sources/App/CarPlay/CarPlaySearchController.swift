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
    private enum Hit {
        case song(rows: [TrackRow], index: Int)
        /// An artist or album, which opens.
        case entry(LibraryBrowse.Entry)
    }
    private var hitsByItem: [ObjectIdentifier: Hit] = [:]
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

    /// Artists, albums and songs in My Music. Voice and keyboard search share it.
    private func localResults(for query: String, limit: Int) async -> CarPlaySearchResults {
        let matched = (try? await LibraryStore.shared.search(query)) ?? []
        guard !matched.isEmpty else { return CarPlaySearchResults() }
        let all = (try? await LibraryStore.shared.allTrackRows()) ?? []
        return await Task.detached(priority: .userInitiated) {
            CarPlaySearchResults.make(query: query, matched: matched, all: all, limit: limit)
        }.value
    }

    private static var resultLimit: Int { max(1, min(CPListTemplate.maximumItemCount, 24)) }

    /// My Music's artists, albums and songs first, then connected libraries. The title repeats what
    /// was heard, and a library that couldn't be searched is named instead of looking empty.
    func voiceResults(for phrase: String) async -> CPListTemplate {
        let appState = AppState.shared
        async let connected = appState?.remoteSongHits(matching: phrase)
        async let found = localResults(for: phrase, limit: Self.resultLimit)
        let remote = await connected
        let remoteHits: [UnifiedSearchResult] = Array((remote?.albums ?? []).prefix(4)) + (remote?.songs ?? [])
        // Leave connected libraries some room, however much My Music matches.
        let reserved = min(remoteHits.count, Self.resultLimit / 3)
        var local = await found
        local.songs = Array(local.songs.prefix(max(0, Self.resultLimit - reserved - local.artists.count - local.albums.count)))
        let rows = local.songs
        let interfaceController = interfaceController

        var sections: [CPListSection] = []
        for (header, entries) in [(String(localized: "Artists"), local.artists), (String(localized: "Albums"), local.albums)]
        where !entries.isEmpty {
            sections.append(CPListSection(
                items: entries.map { entry -> CPListItem in
                    let item = CPListItem(text: entry.title, detailText: entry.subtitle)
                    item.handler = { _, completion in
                        CarPlayRootBuilder.push(
                            CarPlayRootBuilder.entryTemplate(entry, interfaceController: interfaceController),
                            on: interfaceController)
                        completion()
                    }
                    return item
                },
                header: header, sectionIndexTitle: nil))
        }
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
                header: String(localized: "Songs"), sectionIndexTitle: nil))
        }
        let connectedHits = remoteHits.prefix(max(0, Self.resultLimit - local.count))
        if !connectedHits.isEmpty {
            sections.append(CPListSection(
                items: connectedHits.map { remoteItem($0) },
                header: String(localized: "Connected libraries"), sectionIndexTitle: nil))
        }
        let failures = (remote?.report.entries ?? []).compactMap { entry in
            entry.failure.map { (title: entry.source.title, reason: $0.message) }
        }
        if !sections.isEmpty, !failures.isEmpty, local.count + connectedHits.count + failures.count <= CPListTemplate.maximumItemCount {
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

    /// A song plays; an album opens with its songs and its Play rows.
    private func remoteItem(_ hit: UnifiedSearchResult) -> CPListItem {
        let interfaceController = interfaceController
        // The subtitle already starts with the kind and the library's name.
        let item = CPListItem(text: hit.title, detailText: hit.subtitle)
        item.handler = { [weak item] _, completion in
            let item = item
            Task { @MainActor in
                if hit.kind == .song {
                    if await AppState.shared?.playRemoteSong(hit) == true {
                        CarPlayRootBuilder.showNowPlaying(on: interfaceController)
                    } else {
                        item?.setDetailText(String(localized: "Couldn't start this track"))
                    }
                } else if let source = hit.remoteSource,
                          let rows = await AppState.shared?.remoteAlbumRows(hit), !rows.isEmpty {
                    CarPlayRootBuilder.push(
                        CarPlayRootBuilder.trackListTemplate(
                            title: hit.title, rows: rows, source: .source(source), playsWhole: true,
                            interfaceController: interfaceController),
                        on: interfaceController)
                } else {
                    item?.setDetailText(String(localized: "Couldn’t open this album"))
                }
                completion()
            }
        }
        return item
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
            let found = await localResults(for: query, limit: Self.resultLimit)
            guard !Task.isCancelled else { completionHandler([]); return }
            hitsByItem.removeAll()
            // One flat list here, so each artist and album says what it is.
            var items = (found.artists + found.albums).map { entry -> CPListItem in
                let item = CPListItem(text: entry.title, detailText: UnifiedSearchBuilder.subtitle(for: entry))
                hitsByItem[ObjectIdentifier(item)] = .entry(entry)
                return item
            }
            items += found.songs.enumerated().map { index, row -> CPListItem in
                let item = CPListItem(text: row.track.title, detailText: TrackArtistDisplayPolicy.artistName(for: row))
                hitsByItem[ObjectIdentifier(item)] = .song(rows: found.songs, index: index)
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
        switch hitsByItem[ObjectIdentifier(item)] {
        case .song(let rows, let index):
            // The songs found become the queue, so the car's Next/Previous
            // walk the same results the driver just saw.
            AudioPlayer.shared.play(tracks: rows, startAt: index, source: .library)
            CarPlayRootBuilder.showNowPlaying(on: interfaceController)
        case .entry(let entry):
            CarPlayRootBuilder.push(
                CarPlayRootBuilder.entryTemplate(entry, interfaceController: interfaceController),
                on: interfaceController)
        case nil: break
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
