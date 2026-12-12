import SwiftUI
import TonearmCore

struct AddSourceSheet: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var urlText = ""
    @State private var followUpdates = true
    @State private var preview: SourcePreview?
    @State private var error: String?
    @State private var isResolving = false
    @State private var isAdding = false

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(
                title: Text("Add archive.org Library"),
                subtitle: Text("Paste a link to an item, a public list or\nfavorites page, or a collection."))

            urlField.padding(.top, Metrics.spacingL)

            if isResolving {
                ProgressView().tint(Palette.accent).padding(.top, 20)
            } else if let error {
                Text(error).font(Typography.callout).foregroundStyle(Palette.danger)
                    .multilineTextAlignment(.center).padding(.top, 14)
            } else if let preview {
                previewCard(preview).padding(.top, 13)
                if preview.kind != .iaItem {
                    followToggle.padding(.top, 13)
                }
            }

            Spacer(minLength: 12)

            Button {
                Task { await add() }
            } label: {
                Group {
                        if isAdding { ProgressView().tint(Palette.accentOnFill) }
                        else { Text("Add to Music") }
                }
            }
            .buttonStyle(.primaryAction)
            .disabled(preview == nil || isAdding)

            Text("Platterhead streams this music and keeps a temporary cache.\nNothing is stored permanently and nothing is searched for you.")
                .font(Typography.caption).foregroundStyle(Palette.inkTertiary)
                .multilineTextAlignment(.center).padding(.top, 11)
        }
        .padding(.horizontal, 20).padding(.bottom, 24)
        .foregroundStyle(Palette.ink)
        .presentationDetents([.large])
        .presentationBackground(.ultraThinMaterial)
    }

    private var urlField: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("URL").font(Typography.caption).kerning(1)
                .foregroundStyle(Palette.inkTertiary)
            PasteCapableTextField(text: $urlText, prompt: "https://archive.org/details/…", isSecure: false, keyboardType: .url)
                .frame(minHeight: 28)
                .onChange(of: urlText) { _, _ in
                    Task { await resolve() }
                }
        }
        .padding(.horizontal, 14).padding(.vertical, 11)
        .background(Palette.ink.opacity(0.3), in: RoundedRectangle(cornerRadius: Metrics.cornerMedium))
        .overlay(RoundedRectangle(cornerRadius: Metrics.cornerMedium).strokeBorder(Palette.ink.opacity(0.12)))
    }

    private func previewCard(_ p: SourcePreview) -> some View {
        HStack(spacing: 12) {
            ArtworkView(seed: p.title, cornerRadius: Metrics.cornerCompact).frame(width: Metrics.artworkSheet, height: Metrics.artworkSheet)
            VStack(alignment: .leading, spacing: 3) {
                Text(p.title).font(Typography.callout).lineLimit(2)
                Text(p.subtitle).font(Typography.caption).foregroundStyle(Palette.inkSecondary)
                if let lic = p.licenseText {
                    Text("✓ \(lic)").font(Typography.caption).foregroundStyle(Palette.success)
                } else if p.licensePermitsStreaming {
                    Text("✓ streams permitted").font(Typography.caption).foregroundStyle(Palette.success)
                }
                if p.capHit, let total = p.totalCount {
                    Text("Adds first \(p.memberCount ?? 0) of \(total)")
                        .font(Typography.caption).foregroundStyle(Palette.inkTertiary)
                }
            }
            Spacer()
        }
        .padding(Metrics.spacingM)
        .glassSurface(cornerRadius: Metrics.cornerCard)
    }

    private var followToggle: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Follow list updates").font(Typography.callout)
                Text("Re-check on pull-to-refresh only").font(Typography.caption).foregroundStyle(Palette.inkTertiary)
            }
            Spacer()
            Toggle("", isOn: $followUpdates).labelsHidden().tint(Palette.accent)
                .accessibilityLabel("Follow list updates")
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .glassSurface(cornerRadius: Metrics.cornerMedium)
    }

    private func resolve() async {
        let text = urlText.trimmingCharacters(in: .whitespacesAndNewlines)
        preview = nil; error = nil
        guard text.count > 12 else { return }
        // Validate grammar first for instant feedback without network.
        switch URLGrammar.parse(text) {
        case .failure(let e):
            error = e.errorDescription
            return
        case .success:
            break
        }
        isResolving = true
        defer { isResolving = false }
        do {
            let service = SourceService(preferFLAC: appState.preferFLAC)
            preview = try await service.preview(from: text)
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    private func add() async {
        guard let preview else { return }
        isAdding = true
        let pr = preview
        let upd = followUpdates
        dismiss()
        appState.addSourceInBackground(preview: pr, followUpdates: upd)
    }
}
