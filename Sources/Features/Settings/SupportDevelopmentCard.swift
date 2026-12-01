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
    @State private var showPurchaseConfirmation = false

    var body: some View {
        VStack(spacing: 0) {
            Button {
                showPurchaseConfirmation = true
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
        .task {
            await store.loadProduct()
            #if DEBUG
            if ScreenshotAutomation.supportPurchaseRequested,
               !store.isSupporter {
                try? await Task.sleep(for: .seconds(1))
                showPurchaseConfirmation = true
            }
            #endif
        }
        .sheet(isPresented: $showPurchaseConfirmation) {
            PurchaseConfirmationSheet(
                isPurchasing: store.purchasing,
                displayPrice: confirmationPrice
            ) {
                await purchase()
            }
        }
    }

    /// The local StoreKit configuration supplies the real product price. If
    /// the product cannot load at all (offline capture), show the configured
    /// price instead of the store's em-dash placeholder.
    private var confirmationPrice: String {
        let price = store.displayPrice
        return price == "—" ? "$9.99" : price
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

    private func purchase() async {
        guard !store.isSupporter, !store.purchasing else { return }
        if !store.isPurchaseAvailable { await store.loadProduct() }
        if store.isPurchaseAvailable { await store.purchase() }
    }
}

/// The app-owned confirmation captured for the attempted-purchase screenshot.
/// StoreKit's own sheet (and its Apple Account prompt) starts only after the
/// listener explicitly taps Continue.
private struct PurchaseConfirmationSheet: View {
    @Environment(\.dismiss) private var dismiss
    let isPurchasing: Bool
    let displayPrice: String
    let onConfirm: () async -> Void

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                Image(systemName: "heart.fill")
                    .font(Typography.display)
                    .foregroundStyle(Palette.accent)
                    .padding(.top, 10)

                Text("Contribute to Development")
                    .font(Typography.title)
                    .foregroundStyle(Palette.ink)
                    .multilineTextAlignment(.center)

                Text("A one-time, optional \(displayPrice) — every feature is already free")
                    .font(Typography.callout)
                    .foregroundStyle(Palette.inkSecondary)
                    .multilineTextAlignment(.center)

                Spacer(minLength: 0)

                Button {
                    Task {
                        await onConfirm()
                        dismiss()
                    }
                } label: {
                    HStack(spacing: 8) {
                        if isPurchasing {
                            ProgressView().tint(Palette.accentOnFill)
                        }
                        Text("Continue")
                    }
                    .font(Typography.headline)
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                    .foregroundStyle(Palette.accentOnFill)
                    .background(Palette.accent, in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(isPurchasing)
                .accessibilityIdentifier("purchase.continue")

                Button("Cancel", role: .cancel) { dismiss() }
                    .font(Typography.callout)
                    .foregroundStyle(Palette.inkSecondary)
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("purchase.cancel")
            }
            .padding(24)
            .background(Palette.libraryBackground.ignoresSafeArea())
            .navigationTitle("Support")
            .compactNavigationTitle()
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .accessibilityIdentifier("purchase.confirmation")
    }
}
