import Foundation
import SwiftUI
import TonearmCore

struct RadioTalkShow: Identifiable, Equatable, Sendable {
    let id: String
    let title: String
    let subtitle: String
    let query: String
    let sourceURL: String
    let systemImage: String

    static let all: [RadioTalkShow] = [
        .init(
            id: "radio-ecoshock",
            title: "Radio Ecoshock",
            subtitle: "Climate and environment · CC BY",
            query: "collection:radio4all_net AND mediatype:audio"
                + " AND (creator:\"Radio Ecoshock\" OR title:\"Radio Ecoshock\")",
            sourceURL: "https://archive.org/details/radio4all_net",
            systemImage: "leaf"),
        .init(
            id: "michael-slate",
            title: "Michael Slate",
            subtitle: "Politics and culture · CC BY",
            query: "collection:radio4all_net AND mediatype:audio"
                + " AND (creator:\"Michael Slate\" OR title:\"Michael Slate\")",
            sourceURL: "https://archive.org/details/radio4all_net",
            systemImage: "person.wave.2"),
        .init(
            id: "all-things-cage",
            title: "All Things Cage",
            subtitle: "Experimental music · CC BY only",
            query: "collection:radio4all_net AND mediatype:audio"
                + " AND (creator:\"All Things Cage\" OR title:\"All Things Cage\")",
            sourceURL: "https://archive.org/details/radio4all_net",
            systemImage: "waveform.path"),
        .init(
            id: "art-waves",
            title: "Art Waves",
            subtitle: "Arts interviews · public domain / CC0 / CC BY",
            query: "collection:artwaves AND mediatype:audio",
            sourceURL: "https://archive.org/details/artwaves",
            systemImage: "paintpalette"),
    ]
}

/// Radio & Talk discovery shelf. Every episode is filtered to public domain,
/// CC0, or plain CC BY; non-commercial and no-derivatives episodes are dropped
/// before they reach the list.
struct RadioTalkFindView: View {
    let query: String

    @EnvironmentObject private var appState: AppState
    @State private var shows: [LoadedRadioShow] = []
    @State private var detail: TrackDetail?
    @State private var state: LoadState = .idle

    private enum LoadState: Equatable {
        case idle, loading, loaded, empty, failed
    }

    private struct LoadedRadioShow: Identifiable {
        let show: RadioTalkShow
        let members: [IAMember]
        var id: String { show.id }
    }

    private struct VisibleShow: Identifiable {
        let loaded: LoadedRadioShow
        let members: [IAMember]
        var id: String { loaded.id }
    }

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var visibleShows: [VisibleShow] {
        shows.compactMap { loaded in
            let members = matchingMembers(in: loaded)
            return members.isEmpty ? nil : VisibleShow(loaded: loaded, members: members)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            content
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .task { await reload() }
        .trackDetailSheet(for: $detail)
    }

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: "radio")
                .font(Typography.title)
                .foregroundStyle(Palette.accent)
                .frame(width: 54, height: 54)
                .background(Palette.accent.opacity(0.12),
                            in: RoundedRectangle(cornerRadius: Metrics.cornerSmall, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text("Radio & Talk")
                    .font(Typography.callout)
                Text("Public domain · CC0 · CC BY only")
                    .font(Typography.caption)
                    .foregroundStyle(Palette.inkTertiary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
        }
        .padding(.horizontal, 16)
        .padding(.top, 4)
    }

    @ViewBuilder
    private var content: some View {
        switch state {
        case .idle, .loading:
            VStack(spacing: 10) {
                ProgressView().tint(Palette.accent)
                Text("Loading radio and talks…")
                    .font(Typography.caption)
                    .foregroundStyle(Palette.inkTertiary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed:
            VStack(spacing: 10) {
                Text("Couldn't load Radio & Talk.")
                    .font(Typography.callout)
                    .foregroundStyle(Palette.inkSecondary)
                    .multilineTextAlignment(.center)
                Button("Retry") { Task { await reload() } }
                    .font(Typography.callout)
                    .foregroundStyle(Palette.accent)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(24)
        case .empty:
            Text("No cleared episodes are available right now.")
                .font(Typography.callout)
                .foregroundStyle(Palette.inkTertiary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(24)
        case .loaded:
            if visibleShows.isEmpty {
                Text("No radio or talk episodes match your search.")
                    .font(Typography.callout)
                    .foregroundStyle(Palette.inkTertiary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(24)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(visibleShows) { visible in
                            showHeader(visible.loaded.show)
                            ForEach(visible.members, id: \.identifier) { member in
                                Button {
                                    showDetail(member, show: visible.loaded.show)
                                } label: {
                                    row(member)
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier(
                                    "find.radio.\(visible.loaded.show.id).item.\(member.identifier)")
                                Divider().overlay(Palette.hairline)
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 160)
                }
                .accessibilityIdentifier("find.radio.results")
            }
        }
    }

    private func showHeader(_ show: RadioTalkShow) -> some View {
        HStack(spacing: 8) {
            Image(systemName: show.systemImage)
                .font(Typography.caption)
                .foregroundStyle(Palette.accent)
            Text(show.title)
                .font(Typography.callout)
                .foregroundStyle(Palette.ink)
            Spacer(minLength: 8)
            Text(show.subtitle)
                .font(Typography.caption)
                .foregroundStyle(Palette.inkTertiary)
                .lineLimit(1)
        }
        .padding(.top, 14)
        .padding(.bottom, 4)
        .accessibilityElement(children: .combine)
    }

    private func row(_ member: IAMember) -> some View {
        HStack(spacing: 10) {
            RemoteArtworkImageView(
                artwork: RemoteArtwork(
                    id: member.identifier,
                    url: URL(string: "https://archive.org/services/img/\(member.identifier)")),
                seed: member.title ?? member.identifier,
                cornerRadius: Metrics.cornerTiny)
                .frame(width: 36, height: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(member.title ?? SourceService.prettify(member.identifier))
                    .font(Typography.footnote)
                    .foregroundStyle(Palette.ink)
                    .lineLimit(2)
                Text([member.creator, member.year]
                    .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }
                    .joined(separator: " · "))
                    .font(Typography.caption)
                    .foregroundStyle(Palette.inkTertiary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Image(systemName: "chevron.right")
                .font(Typography.caption)
                .foregroundStyle(Palette.inkTertiary)
                .accessibilityHidden(true)
        }
        .padding(.vertical, 6)
        .frame(minHeight: 48, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(verbatim:
            "\(member.title ?? member.identifier), \(member.creator ?? "")"))
        .accessibilityHint(Text("Opens track details"))
    }

    private func matchingMembers(in loaded: LoadedRadioShow) -> [IAMember] {
        guard !trimmedQuery.isEmpty else { return loaded.members }
        return loaded.members.filter { member in
            (member.title?.localizedCaseInsensitiveContains(trimmedQuery) ?? false)
                || (member.creator?.localizedCaseInsensitiveContains(trimmedQuery) ?? false)
                || loaded.show.title.localizedCaseInsensitiveContains(trimmedQuery)
        }
    }

    private func showDetail(_ member: IAMember, show: RadioTalkShow) {
        let artwork = Self.artwork(member)
        detail = TrackDetail(
            id: "radio-\(show.id)-\(member.identifier)",
            title: member.title ?? SourceService.prettify(member.identifier),
            artist: member.creator ?? show.title,
            duration: nil,
            location: "archive.org",
            artwork: .remote(artwork),
            source: .actions(TrackDetailActions { action in
                await perform(action, member: member, show: show)
            }))
    }

    private static func artwork(_ member: IAMember) -> RemoteArtwork {
        RemoteArtwork(
            id: member.identifier,
            url: URL(string: "https://archive.org/services/img/\(member.identifier)"))
    }

    private func perform(
        _ action: TrackDetailAction,
        member: IAMember,
        show: RadioTalkShow
    ) async {
        guard let item = await resolvedItem(member, show: show) else {
            ToastCenter.shared.info(String(localized: "Couldn't start this episode"))
            return
        }
        switch action {
        case .playNow:
            _ = await RemoteFindActions.play(
                item, appState: appState, playlistName: show.title)
        case .playNext:
            _ = await RemoteFindActions.playNext(
                item, appState: appState, playlistName: show.title)
        case .addToQueue:
            _ = await RemoteFindActions.addToQueue(
                item, appState: appState, playlistName: show.title)
        }
    }

    private func resolvedItem(
        _ member: IAMember,
        show: RadioTalkShow
    ) async -> RemoteFindItem? {
        guard let preview = try? await SourceService(preferFLAC: false)
            .preview(from: "https://archive.org/details/\(member.identifier)"),
            let item = preview.resolvedItem,
            let track = item.tracks.first
        else { return nil }
        let artwork = Self.artwork(member)
        let source = Source(
            id: nil, kind: .iaItem, iaIdentifier: show.id,
            originalURL: show.sourceURL,
            title: show.title, addedAt: Date(), lastResolvedAt: Date(),
            followUpdates: false, licenseText: preview.licenseText,
            memberCapHit: false)
        let node = RemoteNode(
            id: track.remoteURL.absoluteString,
            title: track.title,
            path: track.remoteURL.absoluteString,
            kind: .audio,
            sizeBytes: track.sizeBytes,
            durationSec: track.durationSec,
            metadata: RemoteTrackMetadata(
                title: track.title,
                artist: track.artist ?? item.artist,
                album: track.albumTitle ?? item.title,
                albumArtist: track.albumArtist ?? item.artist,
                trackNumber: track.trackNo,
                discNumber: track.discNo,
                durationSec: track.durationSec,
                codec: track.codec,
                sampleRate: track.sampleRate,
                genre: track.genre,
                year: track.year ?? item.year,
                artwork: artwork))
        return RemoteFindItem(source: source, node: node)
    }

    private func reload() async {
        state = .loading
        shows = []
        for show in RadioTalkShow.all {
            guard let members = await load(show), !members.isEmpty else { continue }
            shows.append(LoadedRadioShow(show: show, members: members))
        }
        state = shows.isEmpty ? .empty : .loaded
    }

    private func load(_ show: RadioTalkShow) async -> [IAMember]? {
        guard let page = try? await CollectionResolver().resolvePopular(
            query: show.query,
            limit: 100,
            rights: .publicDomainOrAttribution)
        else { return nil }
        return page.members
    }
}
