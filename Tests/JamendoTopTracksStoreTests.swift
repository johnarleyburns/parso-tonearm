import Foundation
import Testing

@testable import TonearmCore

@Suite struct JamendoTopTracksStoreTests {
    private static func track(_ id: String) -> JamendoTrack {
        JamendoTrack(
            id: id,
            name: "Track \(id)",
            duration: 180,
            artistID: nil,
            artistName: "Artist",
            albumName: "Album",
            albumID: nil,
            licenseCcurl: nil,
            audio: "https://example.test/\(id).mp3",
            audiodownload: nil,
            audiodownloadAllowed: true,
            albumImage: nil,
            musicinfo: nil)
    }

    private final class Counter: @unchecked Sendable {
        private let lock = NSLock()
        private var value = 0
        func increment() -> Int {
            lock.lock()
            defer { lock.unlock() }
            value += 1
            return value
        }
        func current() -> Int {
            lock.lock()
            defer { lock.unlock() }
            return value
        }
    }

    private func tempCache() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("jamendo-top-\(UUID().uuidString)")
            .appendingPathComponent("top.json")
    }

    @Test func testSameCalendarDayUsesCacheWithoutAnotherRequest() async throws {
        let cacheURL = tempCache()
        defer { try? FileManager.default.removeItem(at: cacheURL.deletingLastPathComponent()) }
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let counter = Counter()
        let store = JamendoTopTracksStore(
            cacheURL: cacheURL,
            now: { now },
            fetchTopTracks: {
                _ = counter.increment()
                return [Self.track("1")]
            })

        let first = try await store.snapshot()
        let second = try await store.snapshot()

        #expect(first.tracks.map(\.id) == ["1"])
        #expect(second.tracks.map(\.id) == ["1"])
        #expect(counter.current() == 1)
    }

    @Test func testNextCalendarDayFetchesFreshTracks() async throws {
        let cacheURL = tempCache()
        defer { try? FileManager.default.removeItem(at: cacheURL.deletingLastPathComponent()) }
        let dayOne = Date(timeIntervalSince1970: 1_800_000_000)
        let dayTwo = dayOne.addingTimeInterval(86_400)
        let firstStore = JamendoTopTracksStore(
            cacheURL: cacheURL,
            now: { dayOne },
            fetchTopTracks: { [Self.track("1")] })
        _ = try await firstStore.snapshot()

        let secondStore = JamendoTopTracksStore(
            cacheURL: cacheURL,
            now: { dayTwo },
            fetchTopTracks: { [Self.track("2")] })
        let second = try await secondStore.snapshot()

        #expect(second.tracks.map(\.id) == ["2"])
        #expect(!second.isStale)
    }

    @Test func testFailedRefreshKeepsStaleChart() async throws {
        let cacheURL = tempCache()
        defer { try? FileManager.default.removeItem(at: cacheURL.deletingLastPathComponent()) }
        let dayOne = Date(timeIntervalSince1970: 1_800_000_000)
        let dayTwo = dayOne.addingTimeInterval(86_400)
        let firstStore = JamendoTopTracksStore(
            cacheURL: cacheURL,
            now: { dayOne },
            fetchTopTracks: { [Self.track("1")] })
        _ = try await firstStore.snapshot()

        let failingStore = JamendoTopTracksStore(
            cacheURL: cacheURL,
            now: { dayTwo },
            fetchTopTracks: { throw URLError(.notConnectedToInternet) })
        let stale = try await failingStore.snapshot()

        #expect(stale.tracks.map(\.id) == ["1"])
        #expect(stale.isStale)
    }

    @Test func testFailedRefreshIsNotRetriedAgainThatDay() async throws {
        let cacheURL = tempCache()
        defer { try? FileManager.default.removeItem(at: cacheURL.deletingLastPathComponent()) }
        let dayOne = Date(timeIntervalSince1970: 1_800_000_000)
        let dayTwo = dayOne.addingTimeInterval(86_400)
        let firstStore = JamendoTopTracksStore(
            cacheURL: cacheURL,
            now: { dayOne },
            fetchTopTracks: { [Self.track("1")] })
        _ = try await firstStore.snapshot()

        let counter = Counter()
        let failingStore = JamendoTopTracksStore(
            cacheURL: cacheURL,
            now: { dayTwo },
            fetchTopTracks: {
                _ = counter.increment()
                throw URLError(.notConnectedToInternet)
            })
        _ = try await failingStore.snapshot()
        _ = try await failingStore.snapshot()

        #expect(counter.current() == 1, "a failed daily refresh stays cached for the rest of the day")
    }

    @Test func testForceRefreshBypassesSameDayCache() async throws {
        let cacheURL = tempCache()
        defer { try? FileManager.default.removeItem(at: cacheURL.deletingLastPathComponent()) }
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let counter = Counter()
        let store = JamendoTopTracksStore(
            cacheURL: cacheURL,
            now: { now },
            fetchTopTracks: {
                let count = counter.increment()
                return [Self.track("\(count)")]
            })

        _ = try await store.snapshot()
        let refreshed = try await store.snapshot(forceRefresh: true)

        #expect(refreshed.tracks.map(\.id) == ["2"])
        #expect(counter.current() == 2)
    }
}
