import SwiftUI
import TonearmCore

/// One quiet line under the search results. It never pushes results down the screen; the sheet
/// behind it says what happened and offers the fix.
struct RemoteSearchNotice: View {
    let report: RemoteSearchReport
    let identifier: String
    let showStatus: () -> Void

    var body: some View {
        Button(action: showStatus) {
            HStack(spacing: Metrics.spacingS) {
                Image(systemName: report.failureCount > 0
                      ? "exclamationmark.circle" : "arrow.triangle.2.circlepath")
                    .foregroundStyle(Palette.accent)
                    .accessibilityHidden(true)
                Group {
                    if report.failureCount > 0 {
                        Text("\(report.failureCount) libraries not searched")
                    } else {
                        Text("Signed in to a library again")
                    }
                }
                .foregroundStyle(Palette.inkSecondary)
                Spacer(minLength: Metrics.spacingS)
                Text("Details").foregroundStyle(Palette.accent)
            }
            .font(Typography.caption)
            .frame(minHeight: Metrics.minimumHitTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("\(identifier).remoteStatus")
    }
}

/// Every remote library in the latest search, failures first, with one fix each.
struct RemoteSearchStatusSheet: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var reconnecting: Source?

    var body: some View {
        VStack(spacing: Metrics.spacingL) {
            SheetHeader(title: Text("Search status"))
            if appState.isUnifiedSearching {
                ProgressView("Searching your libraries…")
                    .font(Typography.callout)
                    .tint(Palette.accent)
                    .accessibilityIdentifier("searchStatus.searching")
                Spacer()
            } else {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(appState.remoteSearchReport.entries) { entry in
                            row(entry)
                            Divider().overlay(Palette.hairline)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, Metrics.spacingL)
        .foregroundStyle(Palette.ink)
        .presentationDetents([.medium, .large])
        .presentationBackground(.ultraThinMaterial)
        .sheet(item: $reconnecting) { source in
            if let connector = RemoteConnectorCatalog.connector(for: source.kind) {
                AddServerSheet(fixedConnector: connector, reconnectingSource: source) { _ in
                    searchAgain()
                }
                .sheetDismissChrome()
            }
        }
    }

    @ViewBuilder
    private func row(_ entry: RemoteSearchReport.Entry) -> some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Metrics.spacingS))
            : AnyLayout(HStackLayout(spacing: Metrics.spacingM))
        layout {
            if let connector = RemoteConnectorCatalog.connector(for: entry.source.kind) {
                RemoteProviderIconView(connector: connector, cornerRadius: Metrics.cornerS)
                    .frame(width: Metrics.artworkCard, height: Metrics.artworkCard)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: Metrics.spacingXXS) {
                Text(verbatim: entry.source.title).font(Typography.body)
                Text(verbatim: detail(entry))
                    .font(Typography.caption)
                    .foregroundStyle(Palette.inkSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            if let failure = entry.failure {
                fixButton(RemoteSearchFix(for: entry.source, reason: failure.reason), source: entry.source)
            }
        }
        .padding(.vertical, Metrics.spacingS)
        .accessibilityIdentifier("searchStatus.row.\(entry.id)")
    }

    private func fixButton(_ fix: RemoteSearchFix, source: Source) -> some View {
        Button {
            switch fix {
            case .reconnect, .signInAgain: reconnecting = source
            case .retry: searchAgain()
            }
        } label: {
            switch fix {
            case .reconnect: Text("Reconnect")
            case .signInAgain: Text("Sign in again")
            case .retry: Text("Retry")
            }
        }
        .buttonStyle(.secondaryActionCompact)
        .accessibilityIdentifier("searchStatus.fix.\(source.id ?? -1)")
    }

    private func detail(_ entry: RemoteSearchReport.Entry) -> String {
        let provider = RemoteConnectorCatalog.connector(for: entry.source.kind)?.title
        let status: String
        switch entry.status {
        case .failed(let failure):
            status = failure.message
        case .searched(let results, let signedInAgain):
            let count = String(localized: "\(results) results")
            status = signedInAgain
                ? [String(localized: "Signed in again"), count].joined(separator: " · ")
                : count
        }
        return [provider, status].compactMap { $0 }.joined(separator: " · ")
    }

    private func searchAgain() {
        Task { await appState.runUnifiedSearch() }
    }
}
