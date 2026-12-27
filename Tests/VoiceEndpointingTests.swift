import Foundation
import Testing

@testable import TonearmCore

/// Real report: "on CarPlay my voice search wasn't working." On-device recognition never marks a
/// phrase final by itself, and the app waited for that mark, so it listened forever.
@Suite struct VoiceEndpointingTests {
    @Test func testAPauseAfterSpeechFinishesWithTheLatestPhrase() {
        var voice = VoiceEndpointing(startedAt: 0)
        voice.heard("hotel", at: 1)
        voice.heard("hotel california", at: 1.6)
        #expect(voice.decision(at: 2.0) == .keepListening)
        #expect(voice.decision(at: 3.0) == .finish("hotel california"))
    }

    @Test func testRepeatedIdenticalResultsDoNotKeepTheMicrophoneOpen() {
        var voice = VoiceEndpointing(startedAt: 0)
        voice.heard("abba", at: 1)
        for tick in stride(from: 1.2, through: 2.4, by: 0.2) { voice.heard("abba", at: tick) }
        #expect(voice.decision(at: 2.5) == .finish("abba"))
    }

    @Test func testSilenceGivesUpInsteadOfListeningForever() {
        let voice = VoiceEndpointing(startedAt: 10)
        #expect(voice.decision(at: 14) == .keepListening)
        #expect(voice.decision(at: 18) == .nothingHeard)
    }

    @Test func testBlankResultsAreNotSpeech() {
        var voice = VoiceEndpointing(startedAt: 0)
        voice.heard("  ", at: 1)
        #expect(voice.decision(at: 3) == .keepListening)
        #expect(voice.decision(at: 9) == .nothingHeard)
    }

    @Test func testConstantTalkingStillEnds() {
        var voice = VoiceEndpointing(startedAt: 0)
        for second in 1...15 { voice.heard("word \(second)", at: Double(second)) }
        #expect(voice.decision(at: 15.1) == .finish("word 15"))
    }

    @Test func testCarPlayUsesItAndAlwaysClosesTheMicrophone() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let voice = try String(contentsOf: root.appendingPathComponent(
            "Sources/App/CarPlay/CarPlayVoiceSearchController.swift"), encoding: .utf8)
        #expect(voice.contains("VoiceEndpointing("))
        #expect(voice.contains("presentTemplate(voice"),
                "CarPlay shows the voice template modally; pushing it is refused, so the tap did nothing")
        #expect(!voice.contains("pushTemplate(voice"))
        #expect(voice.contains("endAudio()"))
        #expect(!voice.contains("guard result?.isFinal == true"), "final results never come on device")
        #expect(voice.contains("setCategory(.playback"), "music has to be audible again afterwards")
        #expect(voice.contains("\"permission\"") && voice.contains("\"language\""),
                "say why voice search can't run")
        let search = try String(contentsOf: root.appendingPathComponent(
            "Sources/App/CarPlay/CarPlaySearchController.swift"), encoding: .utf8)
        #expect(search.contains("remoteSongHits(matching:"), "voice covers connected libraries too")
    }
}
