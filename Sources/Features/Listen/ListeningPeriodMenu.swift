import SwiftUI
import TonearmCore

/// Compact period menu shared by Most Played and Listening Stats' top lists.
/// It is deliberately caption-sized: it sits on the same baseline as the
/// section heading instead of competing with it.
struct ListeningPeriodMenu: View {
    @Binding var selection: ListeningPeriod
    var identifier: String = "listen.topSongs.period"

    var body: some View {
        Picker("Period", selection: $selection) {
            ForEach(ListeningPeriod.allCases) { period in
                Text(title(for: period)).tag(period)
            }
        }
        .pickerStyle(.menu)
        .font(Typography.caption)
        .tint(Palette.accent)
        .labelsHidden()
        .accessibilityLabel(Text("Period"))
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
