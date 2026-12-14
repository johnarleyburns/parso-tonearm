import SwiftUI

/// Type-erased page chrome carried through the environment. The view is only
/// ever created and rendered on the main actor; the wrapper exists so the
/// environment key's static default can stay Sendable under Swift 6.
struct PageHeaderContent: @unchecked Sendable {
    var view: AnyView
}

private struct PageHeaderKey: EnvironmentKey {
    static let defaultValue: PageHeaderContent? = nil
}

extension EnvironmentValues {
    /// The owning tab's search/mode/scope chrome. It is contributed through
    /// the environment so whichever lazy result list is visible can place it
    /// inside its own scroll content: header and rows scroll together, and
    /// large lists stay lazy instead of being wrapped in an eager VStack.
    var pageHeader: PageHeaderContent? {
        get { self[PageHeaderKey.self] }
        set { self[PageHeaderKey.self] = newValue }
    }
}

/// First child of a page's scroll content. Renders the injected header when a
/// tab supplied one; empty for pushed detail screens and standalone previews.
struct PageHeaderSlot: View {
    @Environment(\.pageHeader) private var pageHeader
    var horizontalPadding: CGFloat = 0

    var body: some View {
        if let pageHeader {
            pageHeader.view
                .padding(.horizontal, horizontalPadding)
        }
    }
}
