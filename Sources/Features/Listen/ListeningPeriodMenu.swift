import SwiftUI
import TonearmCore

/// Compact period menu shared by Most Played and Listening Stats' top lists.
/// It is deliberately caption-sized: it sits on the same baseline as the
/// section heading instead of competing with it.
///
/// Uses a `Menu` with an explicit caption-styled label instead of a
/// `.pickerStyle(.menu)` `Picker`: on iOS the menu-style picker renders its
/// selected value at the default body size and ignores the caption `.font`.
struct ListeningPeriodMenu: View {
    @Binding var selection: ListeningPeriod
    var identifier: String = "listen.topSongs.period"

    var body: some View {
        Menu {
            ForEach(ListeningPeriod.allCases) { period in
                Button {
                    selection = period
                } label: {
                    if period == selection {
                        Label(title(for: period), systemImage: "checkmark")
                    } else {
                        Text(title(for: period))
                    }
                }
            }
        } label: {
            Text(title(for: selection))
                .font(Typography.caption)
                .foregroundStyle(Palette.accent)
        }
        .accessibilityLabel(Text("Period"))
        .accessibilityValue(Text(title(for: selection)))
        .accessibilityIdentifier(identifier)
    }

    private func title(for period: ListeningPeriod) -> LocalizedStringKey {
        switch period {
        case .week: return "This Week"
        case .month: return "This Month"
        case .year: return "This Year"
        case .allTime: return "All Time"
        }
    }
}
