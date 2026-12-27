import Foundation
import Testing

@testable import TonearmDiscovery
import TonearmCore

/// A name and the Sound Index's BPM, key and energy narrow the same list.
@Suite struct SoundIndexSearchTests {
    private func row(_ id: Int64) -> TrackRow {
        TrackRow(track: Track(id: id, albumId: nil, sourceId: 1, title: "T\(id)", trackNo: nil, discNo: nil,
                              durationSec: nil, codec: nil, sampleRate: nil, bitDepthOrBitrate: nil,
                              sortKey: "t\(id)", genre: nil),
                 album: nil, source: nil, asset: nil)
    }

    private func ids(matching: [Int64]?, filter: MyMusicFilter) -> [Int64] {
        var fast = DJLoadTrackInfo(); fast.bpm = 126
        var slow = DJLoadTrackInfo(); slow.bpm = 80
        return SoundIndexSearch.rows(
            [row(1), row(2), row(3), row(4)], nameMatches: matching.map(Set.init),
            info: [1: fast, 2: slow, 3: fast], filter: filter).map(\.id)
    }

    private let house = MyMusicFilter(mixBPM: 125, mixBPMRange: 120...130)

    @Test func testFilterAlone() {
        #expect(ids(matching: nil, filter: house) == [1, 3])
    }

    @Test func testNameAndFilterMustBothMatch() {
        #expect(ids(matching: [2, 3, 4], filter: house) == [3])
    }

    /// With no filter chosen, songs the Sound Index hasn't reached yet still show up.
    @Test func testNameAloneKeepsSongsThatAreNotIndexed() {
        #expect(ids(matching: [2, 4], filter: MyMusicFilter()) == [2, 4])
    }

    @Test func testANameThatMatchesNothingShowsNothing() {
        #expect(ids(matching: [], filter: MyMusicFilter()).isEmpty)
    }
}
