import Testing
import ParsoAudioAnalysis
import TonearmCore
@testable import TonearmDiscovery

@Suite struct MyMusicFilterTests {
    @Test func testBPMAndKeyFilterUsesKnownMetadataOnly() {
        let filter = MyMusicFilter(bpmMin: 120, bpmMax: 130, key: "8A")
        #expect(filter.matches(DJLoadTrackInfo(bpm: 126, camelotKey: "8a")))
        #expect(!filter.matches(DJLoadTrackInfo(bpm: 126, camelotKey: nil)))
        #expect(!filter.matches(DJLoadTrackInfo(bpm: 131, camelotKey: "8A")))
    }

    @Test func testDJMixMatchUsesCompatibleKeyAndEightPercentBPMWindow() {
        let filter = MyMusicFilter(mixBPM: 125, mixKey: "8A")
        #expect(filter.matches(DJLoadTrackInfo(bpm: 130, camelotKey: "8B")))
        #expect(!filter.matches(DJLoadTrackInfo(bpm: 145, camelotKey: "8B")))
        #expect(!filter.matches(DJLoadTrackInfo(bpm: 130, camelotKey: "2A")))
    }

    @Test func testMixPresetRangeIsAppliedAsAnExplicitGenreRange() {
        let filter = MyMusicFilter(mixBPMRange: 120...130)
        #expect(filter.matches(DJLoadTrackInfo(bpm: 120, camelotKey: nil)))
        #expect(filter.matches(DJLoadTrackInfo(bpm: 130, camelotKey: nil)))
        #expect(!filter.matches(DJLoadTrackInfo(bpm: 131, camelotKey: nil)))
        #expect(!filter.matches(DJLoadTrackInfo(bpm: nil, camelotKey: nil)))
    }

    @Test func testMixKeyCanBeSelectedWithoutABPMPreset() {
        let filter = MyMusicFilter(mixKey: "8A")
        #expect(filter.matches(DJLoadTrackInfo(bpm: nil, camelotKey: "8B")))
        #expect(!filter.matches(DJLoadTrackInfo(bpm: nil, camelotKey: "2A")))
    }

    @Test func testEnergyFilterRequiresKnownEnergyInRange() {
        let filter = MyMusicFilter(energyRange: 0.4...0.7)
        #expect(filter.isEmpty == false)
        #expect(filter.matches(DJLoadTrackInfo(energy: 0.5)))
        #expect(!filter.matches(DJLoadTrackInfo(energy: 0.2)))
        #expect(!filter.matches(DJLoadTrackInfo(energy: nil)))
    }

    @Test func testBPMKeyAndEnergyCanBeCombined() {
        let filter = MyMusicFilter(mixBPMRange: 120...130, mixKey: "8A", energyRange: 0.7...1.0)
        #expect(filter.matches(DJLoadTrackInfo(bpm: 125, camelotKey: "8B", energy: 0.8)))
        #expect(!filter.matches(DJLoadTrackInfo(bpm: 125, camelotKey: "8B", energy: 0.5)))
    }
}
