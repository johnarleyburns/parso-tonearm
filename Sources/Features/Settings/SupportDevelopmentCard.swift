import SwiftUI
import TonearmCore

/// Tonearm's one optional purchase: a compact raised disclosure row matching
/// `../parso-voxglass`'s Support row. It never unlocks anything — a successful
/// contribution only sets the permanent Supporter flag the Listen badge reads.
/// It never imports StoreKit itself; that stays behind `SupportDevelopmentStore`.
struct SupportDevelopmentCard: View {
    @ObservedObject private var store = SupportDevelopmentStore.shared
    /// The supporter badge is cosmetic; this lets a supporter keep the
    /// acknowledgement off without changing the purchase or its status.
    @AppStorage("showSupporterHeartOnListen") private var showSupporterHeartOnListen = true

    var body: some View {
        VStack(spacing: 0) {
            Button {
                Task { await activate() }
            } label: {
                SettingsRow(icon: "heart.fill", title: titleKey, detail: Text(detailText),
                            trailingIcon: nil)
            }
            .buttonStyle(.plain)
            .disabled(store.purchasing)
            .accessibilityIdentifier("settings.support")

            if store.isSupporter {
                Divider().overlay(Palette.hairline).padding(.vertical, 10)
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Show supporter heart on Listen")
                            .font(Typography.callout)
                        Text("Show the heart and Supporter badge on the Listen tab")
                            .font(Typography.caption)
                            .foregroundStyle(Palette.inkTertiary)
                    }
                    Spacer(minLength: 10)
                    Toggle("Show supporter heart on Listen",
                           isOn: $showSupporterHeartOnListen)
                        .labelsHidden()
                        .tint(Palette.accent)
                        .accessibilityIdentifier("settings.support.showHeart")
                }
            }
        }
        .task { await store.loadProduct() }
    }

    private var titleKey: LocalizedStringKey {
        store.isSupporter ? "Thanks for supporting Platterhead" : "Contribute to Development"
    }

    private var detailText: String {
        if store.isSupporter { return String(localized: "You have the Supporter badge") }
        if let message = store.purchaseErrorMessage { return message }
        if let reason = store.unavailableReason { return reason }
        return String(localized: "A one-time, optional \(store.displayPrice) — every feature is already free")
    }

    private func activate() async {
        guard !store.isSupporter, !store.purchasing else { return }
        if store.isPurchaseAvailable {
            await store.purchase()
        } else {
            await store.loadProduct()
        }
    }
}
