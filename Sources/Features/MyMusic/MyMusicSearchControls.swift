import SwiftUI
import TonearmCore

enum MyMusicSearchMode: String, CaseIterable, Identifiable {
    case all = "Name"
    case mix = "BPM/Key/Energy"

    var id: String { rawValue }

    var identifier: String {
        switch self {
        case .all: "find.mode.all"
        case .mix: "find.mode.mix"
        }
    }

    /// Accessibility identifiers and labels for Find's always-visible mode buttons.
    var icon: String {
        switch self {
        case .all: "textformat"
        case .mix: "metronome"
        }
    }
}

enum MixBPMPreset: String, CaseIterable, Identifiable {
    case ambient = "Ambient"
    case hipHop = "Hip-hop"
    case rAndB = "R&B"
    case house = "House"
    case techno = "Techno"
    case trance = "Trance"
    case drumAndBass = "Drum & Bass"

    var id: String { rawValue }

    var range: ClosedRange<Double> {
        switch self {
        case .ambient: 60...90
        case .hipHop: 80...110
        case .rAndB: 70...110
        case .house: 120...130
        case .techno: 125...140
        case .trance: 130...145
        case .drumAndBass: 160...180
        }
    }

    var label: String {
        "\(rawValue): \(Int(range.lowerBound))–\(Int(range.upperBound))"
    }
}

enum CamelotSelector {
    static let keys: [String] = (1...12).flatMap { number in
        ["\(number)A", "\(number)B"]
    }
}

enum MixEnergyPreset: String, CaseIterable, Identifiable {
    case low = "Low"
    case medium = "Medium"
    case high = "High"

    var id: String { rawValue }

    var range: ClosedRange<Double> {
        switch self {
        case .low: 0.0...0.4
        case .medium: 0.4...0.7
        case .high: 0.7...1.0
        }
    }

    var label: String {
        switch self {
        case .low: String(localized: "Low: 0–40%")
        case .medium: String(localized: "Medium: 40–70%")
        case .high: String(localized: "High: 70–100%")
        }
    }
}

struct MyMusicSearchControls: View {
    @EnvironmentObject private var appState: AppState
    @Binding var mode: MyMusicSearchMode
    @Binding var bpmPreset: MixBPMPreset?
    @Binding var mixKey: String?
    @Binding var energyPreset: MixEnergyPreset?
    /// Parent-owned keyboard focus for the query field (Name only). A
    /// `FocusState` binding survives the header moving between scroll hosts.
    var focus: FocusState<Bool>.Binding? = nil
    /// My Music places its own search field above these controls; Find uses
    /// the field embedded here. Both share the same mode/filter behavior.
    var showsSearchField: Bool = true
    /// Find swaps this while a discovery collection is active so the field
    /// names the catalog it will search instead of implying a library search.
    var placeholder: LocalizedStringKey = "Search all your music…"

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if mode == .all, showsSearchField { allSearchField }

            switch mode {
            case .all:
                EmptyView()
            case .mix:
                mixControls
            }
        }
        .padding(.vertical, 8)
        .foregroundStyle(Palette.ink)
        .onChange(of: mode) { _, newMode in
            // The single top text field exists in Name only; BPM/Key/Energy has
            // no free-text input, so a query left behind would filter with
            // nothing to clear it.
            if newMode == .mix {
                appState.searchText = ""
                focus?.wrappedValue = false
                return
            }
            bpmPreset = nil
            mixKey = nil
            energyPreset = nil
        }
    }

    @ViewBuilder
    private var allSearchField: some View {
        // Plain text search by title, artist, album and the other general fields. The
        // library list below doesn't show its own field inside My Music, so this is it.
        // On Mac the same search lives in the window toolbar (⌘F).
        #if os(iOS)
        SearchField(text: $appState.searchText, placeholder: placeholder,
                    focus: focus)
            .accessibilityIdentifier("mymusic.search.text")
        #else
        EmptyView()
        #endif
    }

    private var mixControls: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Track BPM")
                .font(Typography.caption)
                .foregroundStyle(Palette.inkTertiary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(MixBPMPreset.allCases) { preset in
                        chip(preset.label, selected: bpmPreset == preset) {
                            bpmPreset = bpmPreset == preset ? nil : preset
                        }
                    }
                }
            }
            .accessibilityIdentifier("mymusic.mix.bpm")

            Text("Camelot Key")
                .font(Typography.caption)
                .foregroundStyle(Palette.inkTertiary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(CamelotSelector.keys, id: \.self) { key in
                        chip(key, selected: mixKey == key) {
                            mixKey = mixKey == key ? nil : key
                        }
                    }
                }
            }
            .accessibilityIdentifier("mymusic.mix.key")

            Text("Energy")
                .font(Typography.caption)
                .foregroundStyle(Palette.inkTertiary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(MixEnergyPreset.allCases) { preset in
                        chip(preset.label, selected: energyPreset == preset) {
                            energyPreset = energyPreset == preset ? nil : preset
                        }
                    }
                }
            }
            .accessibilityIdentifier("mymusic.mix.energy")
        }
    }

    private func chip(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .modifier(FilterPillLabel(selected: selected))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
