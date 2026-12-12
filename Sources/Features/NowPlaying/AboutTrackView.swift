import Foundation
import SwiftUI
import TonearmCore

/// Everything Platterhead knows about the current track, surfaced by tapping
/// the title/artist block in Now Playing. Owner request: the sheet must name
/// the library it came from and the rights/recording facts we actually have,
/// not just title and artist.
struct AboutTrackView: View {
    let row: TrackRow
    @Environment(\.dismiss) private var dismiss

    private struct Fact: Identifiable {
        let label: String
        let value: String
        var id: String { label }
    }

    private var facts: [Fact] {
        var facts: [Fact] = []
        if let album = row.album.flatMap({ $0.title.nilIfBlank }) {
            facts.append(Fact(label: "Album", value: album))
        }
        if let artist = TrackArtistDisplayPolicy.artistName(for: row)?.nilIfBlank {
            facts.append(Fact(label: "Artist", value: artist))
        }
        if let year = row.album?.year {
            facts.append(Fact(label: "Recording date", value: String(year)))
        }
        if let duration = row.track.durationSec, duration > 0 {
            facts.append(Fact(label: "Duration", value: TimeFmt.mmss(duration)))
        }
        if let genre = row.track.genre.flatMap({ $0.nilIfBlank }) {
            facts.append(Fact(label: "Genre", value: genre))
        }
        if let composer = row.track.composer.flatMap({ $0.nilIfBlank }) {
            facts.append(Fact(label: "Composer", value: composer))
        }
        if let trackNo = row.track.trackNo {
            let value = row.track.discNo.map { "Disc \($0), track \(trackNo)" }
                ?? "Track \(trackNo)"
            facts.append(Fact(label: "Position", value: value))
        }
        if let codec = row.track.codec.flatMap({ $0.nilIfBlank }) {
            var detail = codec.uppercased()
            if let rate = row.track.sampleRate {
                detail += " · \(rate / 1000) kHz"
            }
            if let bit = row.track.bitDepthOrBitrate.flatMap({ $0.nilIfBlank }) {
                detail += " · \(bit)"
            }
            facts.append(Fact(label: "Format", value: detail))
        }
        if let license = row.source.flatMap({ $0.licenseText.flatMap({ $0.nilIfBlank }) }) {
            facts.append(Fact(label: "License", value: license))
        } else {
            facts.append(Fact(label: "License", value: String(localized: "Not published")))
        }
        if let asset = row.asset {
            facts.append(Fact(
                label: "File",
                value: asset.kind == .remote
                    ? String(localized: "Streamed from the source library")
                    : String(localized: "Local file on this device")))
        }
        if let identifier = row.asset.flatMap({ $0.remoteNodeID.flatMap({ $0.nilIfBlank }) }) {
            facts.append(Fact(label: "Source ID", value: identifier))
        }
        return facts
    }

    private var libraryName: String {
        row.source.flatMap({ $0.title.nilIfBlank }) ?? String(localized: "On-device library")
    }

    private var providerName: String {
        PlaybackDisplayPolicy.providerName(for: row.source)
    }

    private var sourceURL: URL? {
        guard let raw = row.source.flatMap({ $0.originalURL.flatMap({ $0.nilIfBlank }) }),
              let url = URL(string: raw),
              let scheme = url.scheme?.lowercased(),
              scheme == "https" || scheme == "http"
        else { return nil }
        return url
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    header
                    libraryCard
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(facts) { fact in
                            HStack(alignment: .firstTextBaseline, spacing: 16) {
                                Text(fact.label)
                                    .font(Typography.caption)
                                    .foregroundStyle(Palette.inkTertiary)
                                    .frame(width: 112, alignment: .leading)
                                Text(fact.value)
                                    .font(Typography.callout)
                                    .foregroundStyle(Palette.ink)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .textSelection(.enabled)
                            }
                            .padding(.vertical, 9)
                            Divider().overlay(Palette.hairline)
                        }
                    }
                    if let sourceURL {
                        Link(destination: sourceURL) {
                            Label("Open source page", systemImage: "safari")
                                .font(Typography.callout)
                                .foregroundStyle(Palette.accent)
                        }
                    }
                }
                .padding(20)
                .padding(.bottom, 24)
            }
            .background(Palette.libraryBackground.ignoresSafeArea())
            .navigationTitle("About Track")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .accessibilityIdentifier("aboutTrack.done")
                }
            }
        }
        .presentationDetents([.medium, .large])
        .accessibilityIdentifier("aboutTrack")
    }

    private var header: some View {
        HStack(spacing: 14) {
            ArtworkView(trackRow: row, seed: row.track.title, cornerRadius: Metrics.cornerCompact)
                .frame(width: 76, height: 76)
            VStack(alignment: .leading, spacing: 3) {
                Text(row.track.title)
                    .font(Typography.headline)
                    .lineLimit(3)
                Text(TrackArtistDisplayPolicy.artistName(for: row)
                     ?? String(localized: "Unknown Artist"))
                    .font(Typography.callout)
                    .foregroundStyle(Palette.inkSecondary)
                    .lineLimit(2)
            }
            Spacer(minLength: 0)
        }
    }

    private var libraryCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Library")
                .font(Typography.caption)
                .foregroundStyle(Palette.inkTertiary)
            Text(libraryName)
                .font(Typography.callout)
                .foregroundStyle(Palette.ink)
            Text(providerName)
                .font(Typography.caption)
                .foregroundStyle(Palette.inkSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .glassSurface(cornerRadius: Metrics.cornerCompact)
    }
}

private extension String {
    var nilIfBlank: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
