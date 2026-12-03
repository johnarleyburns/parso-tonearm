import Foundation
import Testing

/// Owner report: a played track did not appear in Jump Back In until much
/// later. play_history was written, but `AppState.recentlyPlayed` only
/// refreshed on the next full catalog reload. The play writer now posts a
/// targeted notification and AppState refreshes that one projection.
@Suite struct JumpBackInRefreshTests {
    private func source(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    @Test func testCreditedPlayPostsHistoryChangeAfterWrite() throws {
        let history = try source("Sources/Audio/AudioPlayer+ListeningHistory.swift")
        #expect(history.contains("tonearmPlayHistoryDidChange"))
        #expect(history.contains("recordPlay("))
        let record = try #require(history.range(of: "try await LibraryStore.shared.recordPlay("))
        let post = try #require(history.range(of: "NotificationCenter.default.post(name: .tonearmPlayHistoryDidChange"))
        #expect(record.lowerBound < post.lowerBound, "post only after the history write succeeds")
    }

    @Test func testAppStateRefreshesJumpBackInOnHistoryChange() throws {
        let state = try source("Sources/App/AppState.swift")
        #expect(state.contains("tonearmPlayHistoryDidChange"))
        #expect(state.contains("refreshRecentlyPlayed()"))
        #expect(state.contains("recentlyPlayed = (try? await store.recentlyPlayedRows())"))
    }
}
