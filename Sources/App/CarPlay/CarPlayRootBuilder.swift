#if !targetEnvironment(macCatalyst)
import CarPlay
import Intents
import TonearmCore

/// Builds the CarPlay template hierarchy: a tab bar mirroring the phone
/// app's most-used browse surfaces (Playlists/Library/More), each a
/// `CPListTemplate` reading directly from `LibraryStore.shared`. Selecting a
/// track starts playback on the shared `AudioPlayer` — the same engine phone
/// playback uses — then pushes the system `CPNowPlayingTemplate`.
///
/// Every list starts empty and fills in via `updateSections` once its
/// `LibraryStore` (an actor) read completes — CarPlay needs a template
/// synchronously for `setRootTemplate`/`pushTemplate`, and there is no
/// blocking-read escape hatch from an actor.
///
/// Real report: "currently I have to scroll by artist only and I have no
/// way to search for songs / albums or even list them in carplay." Before
/// this, the tab bar only had Playlists/Artists/Recently Played/Favorites —
/// no way to browse by Album or Song. Replaces the standalone Artists tab
/// with a "Library" tab (Artists/Albums/Songs sub-menu, reusing
/// `LibraryBrowse.sections(for:rows:)` — the exact same grouping logic
/// `MyMusicView`/`LibraryView` already use, not a second implementation) —
/// its "Songs" mode is a full alphabetical list, which is the "list them"
/// half of the original report.
///
/// The "search" half crashed on real hardware (iOS 18) three times
/// (`feda4bf`, `e3ae1a5`): Apple's CarPlay Developer Guide (June 2026,
/// "Templates" table) allows the Search template for the Audio/video
/// category **only on iOS 27 or later**, and pushing it earlier raises
/// `CPAssertAllowedClasses`. It is back as a "Search" row at the top of the
/// Library tab, present only where `CarPlaySearchAvailability` says the
/// template is supported (`CarPlaySearchController`). A row, not a tab: the
/// tab bar may only hold List/Grid/Information/POI templates, and a row keeps
/// the tab bar the same shape on every iOS version. On iOS 18, voice is the
/// search path: the Siri App Intents in `Sources/Intents/TonearmAppIntents
/// .swift`.
///
/// Separately, `CPTabBarTemplate.maximumTabCount` (Apple's
/// `CPTabBarTemplate.h`) is NOT a fixed "5" either — it depends on the app's
/// CarPlay entitlement category — so `rootTemplate` still caps defensively
/// at that real, queried value even though only 3 tabs are built today.
@MainActor
enum CarPlayRootBuilder {
    /// CarPlay enforces a per-template item cap (Apple's guidelines: a
    /// `CPListTemplate` should stay well under it) — a large playlist or a
    /// heavily-favorited library could otherwise silently fail to display
    /// past the cap, or push more work than a car's slower hardware should
    /// take on.
    fileprivate static let maxItemsPerList = 300

    // CPAssistantCellConfiguration history: added in 3457a7a, removed in
    // 3e34979 because CarPlay stopped opening at all (no crash log, a silent
    // scene-setup failure). Apple's CPAssistantCellConfiguration docs require
    // an Intents Extension that handles INPlayMediaIntent; the modern
    // `AppIntents` used by TonearmPlaySongIntent are not a substitute. It is
    // back only because that extension now exists (SiriIntentsExtension/),
    // and only while Siri is authorized for the app (`assistantCell`
    // below). scripts/check-ci-guards.sh pins both conditions.
    //
    // Correction to the original note here: a one-sentence "Hey Siri, play
    // Hotel California in Platterhead" does NOT work with the App Intents
    // alone. App Shortcut phrases can't carry a free-text String parameter,
    // so the registered phrase is "Play a song in Platterhead" and Siri asks
    // for the title in a second turn. One-sentence media requests need
    // INPlayMediaIntent (or the iOS 27 App Intents `.audio` schema).

    /// `search` is non-nil only where `CPSearchTemplate` is supported for this
    /// app category (iOS 27+); it contributes the Library tab's "Search" row.
    static func rootTemplate(
        interfaceController: CPInterfaceController,
        search: CarPlaySearchController?
    ) -> CPTabBarTemplate {
        let tabs = [
            playlistsTemplate(interfaceController: interfaceController),
            libraryTemplate(interfaceController: interfaceController, search: search),
            moreTemplate(interfaceController: interfaceController)
        ]
        // Real, repeated crash (4 TestFlight reports, confirmed via Apple's
        // own CPTabBarTemplate.h): `initWithTemplates:` throws when the
        // array exceeds `maximumTabCount` — which is NOT the fixed "5" this
        // file used to assume, but depends on the app's CarPlay entitlement
        // category and can change per-OS/per-device. `tabs.count` above (4)
        // was chosen to fit comfortably under what a plain CarPlay-audio
        // entitlement grants, but trim defensively rather than ever crash
        // again if a future change (more tabs added, a stricter OS) pushes
        // past whatever the real limit turns out to be on a given device.
        let capped = Array(tabs.prefix(CPTabBarTemplate.maximumTabCount))
        if let cell = assistantCell() {
            for tab in capped {
                tab.assistantCellConfiguration = cell
            }
        }
        return CPTabBarTemplate(templates: capped)
    }

    /// The CarPlay "Ask Siri" row: only when the TonearmSiriIntents extension
    /// can actually receive the request, i.e. Siri is authorized for the app.
    /// Unauthorized (including every build without the Siri entitlement),
    /// the tabs render exactly as they did after 3e34979.
    private static func assistantCell() -> CPAssistantCellConfiguration? {
        guard INPreferences.siriAuthorizationStatus() == .authorized else { return nil }
        return CPAssistantCellConfiguration(position: .top, visibility: .always, assistantAction: .playMedia)
    }

    // MARK: - Navigation

    /// With no completion closure CarPlay throws an exception when a push fails, for example past
    /// the five-template limit for audio apps. A refused push must leave the car usable instead.
    static func push(_ template: CPTemplate, on interfaceController: CPInterfaceController) {
        interfaceController.pushTemplate(template, animated: true) { @Sendable _, _ in }
    }

    /// There is one shared Now Playing template, and it can be on the stack only once.
    static func showNowPlaying(on interfaceController: CPInterfaceController) {
        let nowPlaying = CPNowPlayingTemplate.shared
        if interfaceController.templates.contains(where: { $0 === nowPlaying }) {
            interfaceController.pop(to: nowPlaying, animated: true) { @Sendable _, _ in }
        } else {
            push(nowPlaying, on: interfaceController)
        }
    }

    /// Last row of a page that couldn't show everything.
    private static func showMoreItem(_ hidden: Int, _ showNext: @escaping @MainActor () -> Void) -> CPListItem {
        let item = CPListItem(text: String(localized: "Show \(hidden) more"), detailText: nil,
                              image: UIImage(systemName: "chevron.down"))
        item.handler = { _, completion in
            showNext()
            completion()
        }
        return item
    }

    // MARK: - Playlists

    private static func playlistsTemplate(interfaceController: CPInterfaceController) -> CPListTemplate {
        let template = CPListTemplate(title: String(localized: "Playlists"), sections: [])
        template.tabImage = UIImage(systemName: "music.note.list")
        Task {
            let playlists = ((try? await LibraryStore.shared.allPlaylists()) ?? []).prefix(maxItemsPerList)
            let items = playlists.map { playlist -> CPListItem in
                let item = CPListItem(text: playlist.title, detailText: nil)
                item.handler = { _, completion in
                    Task {
                        let rows = ((try? await LibraryStore.shared.playlistItems(playlistId: playlist.id ?? -1)) ?? [])
                            .filter { $0.asset?.kind != .appleMusic }
                        let leaf = trackListTemplate(
                            title: playlist.title, rows: rows, source: .playlist(playlist),
                            interfaceController: interfaceController)
                        push(leaf, on: interfaceController)
                        completion()
                    }
                }
                return item
            }
            template.updateSections([CPListSection(items: items)])
        }
        return template
    }

    // MARK: - Library (Artists / Albums / Songs)

    /// One tab, three browse modes — mirrors the phone app's own My Music
    /// unification (one entry point, a mode picker) rather than spending a
    /// separate tab slot per mode, which the real, entitlement-dependent tab
    /// cap can't afford alongside Playlists/More.
    private static func libraryTemplate(
        interfaceController: CPInterfaceController,
        search: CarPlaySearchController?
    ) -> CPListTemplate {
        let template = CPListTemplate(title: String(localized: "Library"), sections: [])
        template.tabImage = UIImage(systemName: "square.grid.2x2")
        let modes: [(LibraryBrowseMode, String)] = [
            (.artists, "person.wave.2"), (.albums, "square.stack"), (.songs, "music.note")
        ]
        let items = modes.map { mode, icon -> CPListItem in
            let item = CPListItem(text: mode.title, detailText: nil, image: UIImage(systemName: icon))
            item.handler = { _, completion in
                Task {
                    let rows = (try? await LibraryStore.shared.allTrackRows()) ?? []
                    let sections = LibraryBrowse.sections(for: mode, rows: rows)
                    let groups = CarPlayBrowseIndex.groups(sections)
                    let leaf: CPTemplate = groups.isEmpty
                        ? browseModeTemplate(mode: mode, title: mode.title, sections: sections, of: sections,
                                             interfaceController: interfaceController)
                        : letterTemplate(mode: mode, groups: groups, of: sections,
                                         interfaceController: interfaceController)
                    push(leaf, on: interfaceController)
                    completion()
                }
            }
            return item
        }
        // iOS 27+ only: the controller exists only where the template is allowed.
        let searchRow: [CPListItem] = search.map { [$0.entryItem, $0.voiceEntryItem] } ?? []
        template.updateSections([CPListSection(items: searchRow + items)])
        return template
    }

    /// Eight big letter buttons ("A–C", "D–F" …) in front of a long list. iOS 27 no longer draws
    /// the A–Z rail beside it, which left only the scroll arrows.
    private static func letterTemplate(
        mode: LibraryBrowseMode, groups: [CarPlayBrowseIndex.Group], of all: [LibraryBrowse.Section],
        interfaceController: CPInterfaceController
    ) -> CPGridTemplate {
        let buttons = groups.map { group -> CPGridButton in
            let symbol = group.firstLetter == "#" ? "number.circle.fill" : "\(group.firstLetter.lowercased()).circle.fill"
            let image = UIImage(systemName: symbol) ?? UIImage(systemName: "music.note.list") ?? UIImage()
            return CPGridButton(titleVariants: [group.title], image: image) { _ in
                push(browseModeTemplate(mode: mode, title: "\(mode.title) · \(group.title)",
                                        sections: group.sections, of: all,
                                        interfaceController: interfaceController),
                     on: interfaceController)
            }
        }
        return CPGridTemplate(title: mode.title, gridButtons: buttons)
    }

    /// One `LibraryBrowse.Entry` per row. A `.song` entry's `rows` is
    /// already exactly the one track it represents (`LibraryBrowse
    /// .songSections`) — tapping it plays directly, using every song in the
    /// library as the queue (so Next/Previous on the car's controls carries
    /// on past this page), rather than pushing a redundant single-item list
    /// the way an Artist/Album entry's multi-track group does.
    private static func browseModeTemplate(
        mode: LibraryBrowseMode, title: String, sections: [LibraryBrowse.Section],
        of all: [LibraryBrowse.Section], interfaceController: CPInterfaceController
    ) -> CPListTemplate {
        let queue = mode == .songs ? all.flatMap(\.entries).compactMap { $0.rows.first } : []
        let template = CPListTemplate(title: title, sections: [])
        showBrowsePage(on: template, sections: sections, of: all, queue: queue, skipping: 0,
                       interfaceController: interfaceController)
        return template
    }

    private static func showBrowsePage(
        on template: CPListTemplate, sections: [LibraryBrowse.Section], of all: [LibraryBrowse.Section],
        queue: [TrackRow], skipping: Int, interfaceController: CPInterfaceController
    ) {
        // One section is kept for the "Show more" row.
        let page = CarPlayBrowseIndex.page(
            sections, of: all, limit: CPListTemplate.maximumItemCount,
            maximumSections: CPListTemplate.maximumSectionCount - 1, skipping: skipping)
        var cpSections = page.sections.map { section -> CPListSection in
            let items = section.rows.map { row -> CPListItem in
                let entry = row.entry
                let item = CPListItem(text: entry.title, detailText: entry.subtitle)
                item.handler = { _, completion in
                    if entry.kind == .song {
                        AudioPlayer.shared.play(tracks: queue, startAt: row.queueIndex, source: .library)
                        showNowPlaying(on: interfaceController)
                    } else {
                        push(entryTemplate(entry, interfaceController: interfaceController),
                             on: interfaceController)
                    }
                    completion()
                }
                return item
            }
            return CPListSection(items: items, header: section.indexTitle, sectionIndexTitle: section.indexTitle)
        }
        if page.hidden > 0 {
            let next = skipping + page.sections.reduce(0) { $0 + $1.rows.count }
            cpSections.append(CPListSection(items: [showMoreItem(page.hidden) { [weak template] in
                guard let template else { return }
                showBrowsePage(on: template, sections: sections, of: all, queue: queue, skipping: next,
                               interfaceController: interfaceController)
            }]))
        }
        template.updateSections(cpSections)
    }

    // MARK: - More (Recently Played / Favorites)

    /// One tab, two picks — same reasoning as `libraryTemplate`'s mode
    /// picker: keeps Recently Played and Favorites off Playlists/Library's
    /// own tab budget rather than spending a slot each.
    private static func moreTemplate(interfaceController: CPInterfaceController) -> CPListTemplate {
        let template = CPListTemplate(title: String(localized: "More"), sections: [])
        template.tabImage = UIImage(systemName: "ellipsis")
        let picks: [(title: String, icon: String, loadRows: @Sendable () async throws -> [TrackRow])] = [
            (String(localized: "Recently Played"), "clock", { try await LibraryStore.shared.recentlyPlayedRows() }),
            (String(localized: "Favorites"), "heart", { try await LibraryStore.shared.favoriteRows() })
        ]
        let items = picks.map { pick -> CPListItem in
            let item = CPListItem(text: pick.title, detailText: nil, image: UIImage(systemName: pick.icon))
            item.handler = { _, completion in
                Task {
                    let rows = (try? await pick.loadRows()) ?? []
                    let leaf = trackListTemplate(
                        title: pick.title, rows: rows, source: .library,
                        interfaceController: interfaceController)
                    push(leaf, on: interfaceController)
                    completion()
                }
            }
            return item
        }
        template.updateSections([CPListSection(items: items)])
        return template
    }

    // MARK: - Track list (shared leaf template)

    static func trackListTemplate(
        title: String, rows: [TrackRow], source: QueueSource, playsWhole: Bool = false,
        interfaceController: CPInterfaceController
    ) -> CPListTemplate {
        let template = CPListTemplate(title: title, sections: [])
        showTracks(on: template, rows: rows, source: source, playsWhole: playsWhole, skipping: 0,
                   interfaceController: interfaceController)
        return template
    }

    /// An album or artist, from a browse list or a search result.
    static func entryTemplate(_ entry: LibraryBrowse.Entry, interfaceController: CPInterfaceController) -> CPListTemplate {
        trackListTemplate(title: entry.title, rows: entry.rows, source: .library,
                          playsWhole: entry.kind == .album, interfaceController: interfaceController)
    }

    /// Plays every song of an album from the first, once or until the driver stops it.
    private static func playWholeItem(
        _ title: String, symbol: String, repeatMode: RepeatMode, rows: [TrackRow], source: QueueSource,
        interfaceController: CPInterfaceController
    ) -> CPListItem {
        let item = CPListItem(text: title, detailText: nil, image: UIImage(systemName: symbol))
        item.handler = { _, completion in
            AudioPlayer.shared.repeatMode = repeatMode
            AudioPlayer.shared.play(tracks: rows, startAt: 0, source: source)
            showNowPlaying(on: interfaceController)
            completion()
        }
        return item
    }

    /// Pushes the system `CPNowPlayingTemplate` right after starting
    /// playback — real gap found auditing the first draft: this file's own
    /// doc comment claimed selecting a track "pushes the system
    /// CPNowPlayingTemplate," but nothing here actually did, leaving the
    /// driver with no visual confirmation their selection registered.
    private static func showTracks(
        on template: CPListTemplate, rows: [TrackRow], source: QueueSource, playsWhole: Bool, skipping: Int,
        interfaceController: CPInterfaceController
    ) {
        let wholeItems = playsWhole && skipping == 0 && !rows.isEmpty ? [
            playWholeItem(String(localized: "Play Album"), symbol: "play.fill", repeatMode: .off,
                          rows: rows, source: source, interfaceController: interfaceController),
            playWholeItem(String(localized: "Play Album on Repeat"), symbol: "repeat", repeatMode: .all,
                          rows: rows, source: source, interfaceController: interfaceController)
        ] : []
        let limit = min(maxItemsPerList, CPListTemplate.maximumItemCount) - wholeItems.count
        let window = CarPlayBrowseIndex.window(count: rows.count, limit: limit, skipping: skipping)
        var items = window.map { index -> CPListItem in
            let row = rows[index]
            let subtitle = TrackArtistDisplayPolicy.artistName(for: row)
            let item = CPListItem(text: row.track.title, detailText: subtitle)
            item.handler = { _, completion in
                AudioPlayer.shared.play(tracks: rows, startAt: index, source: source)
                showNowPlaying(on: interfaceController)
                completion()
            }
            Task {
                guard let image = await ArtworkService.shared.thumbnail(forTrackRow: row, maxDimension: 128)
                else { return }
                item.setImage(image)
            }
            return item
        }
        if window.upperBound < rows.count {
            items.append(showMoreItem(rows.count - window.upperBound) { [weak template] in
                guard let template else { return }
                showTracks(on: template, rows: rows, source: source, playsWhole: playsWhole,
                           skipping: window.upperBound,
                           interfaceController: interfaceController)
            })
        }
        let songs = CPListSection(items: items)
        template.updateSections(wholeItems.isEmpty ? [songs] : [CPListSection(items: wholeItems), songs])
    }
}
#endif
