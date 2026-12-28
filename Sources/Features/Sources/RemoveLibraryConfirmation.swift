import SwiftUI
import TonearmCore

/// Asks before a library leaves My Music, and says what happens to its songs.
struct RemoveLibraryConfirmation: ViewModifier {
    let source: Source
    /// Remote libraries are disconnected; files on this device are removed from the list.
    let disconnects: Bool
    @Binding var isPresented: Bool
    var onRemoved: () -> Void = {}

    func body(content: Content) -> some View {
        content.confirmationDialog(
            disconnects ? "Disconnect this library?" : "Remove this library?",
            isPresented: $isPresented, titleVisibility: .visible
        ) {
            Button(disconnects ? "Disconnect Library" : "Remove Library", role: .destructive) {
                Task {
                    await AppState.shared?.removeLibrary(source)
                    onRemoved()
                }
            }
            .accessibilityIdentifier("source.remove.confirm")
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(message)
        }
    }

    private var message: String {
        let songs = AppState.shared?.allTracks.reduce(0) { $0 + ($1.track.sourceId == source.id ? 1 : 0) } ?? 0
        return disconnects
            ? String(localized: "This library’s songs (\(songs)) will leave My Music. Their plays, favorites and playlist places are kept, and come back when you connect the same account again.")
            : String(localized: "This library’s songs (\(songs)) will leave My Music. Their plays, favorites and playlist places are kept, and come back when you add the same files again. The files themselves aren’t deleted.")
    }
}
