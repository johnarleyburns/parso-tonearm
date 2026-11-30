import Foundation
import Testing

@testable import TonearmCore

@Suite struct YourListeningSummaryTests {
    @Test func testNoHistoryEncouragesLibrariesOrCreativeCommons() {
        let text = YourListeningSummaryComposer.fallback(
            for: YourListeningContext(
                playCount: 0, listeningTime: 0, activeDays: 0, hasLibrary: false))
        #expect(text.contains("Libraries"))
        #expect(text.contains("Creative Commons Top 40"))
        #expect(text.count <= YourListeningSummaryComposer.maximumLength)
    }

    @Test func testHistoryNamesTheTopTrackAndArtist() {
        let text = YourListeningSummaryComposer.fallback(
            for: YourListeningContext(
                playCount: 12,
                listeningTime: 3_900,
                activeDays: 4,
                topArtists: ["Nina Simone"],
                topTracks: ["Sinnerman"],
                hasLibrary: true))
        #expect(text.contains("Nina Simone"))
        #expect(text.contains("Sinnerman"))
        #expect(text.contains("12"))
        #expect(text.count <= YourListeningSummaryComposer.maximumLength)
    }

    @Test func testPromptAllowsFourSentencesAndNeverNamesTheUserPlatterhead() {
        let prompt = YourListeningSummaryComposer.prompt(
            for: YourListeningContext(
                playCount: 3,
                listeningTime: 600,
                activeDays: 1,
                topArtists: ["Artist"],
                topTracks: ["Song"],
                hasLibrary: true))
        #expect(prompt.contains("at most four short sentences"))
        #expect(prompt.contains("Never invent"))
        #expect(prompt.contains("Artist"))
        #expect(prompt.contains("Song"))
        #expect(!prompt.contains("Platterhead"))
    }

    @Test func testSanitizerStripsMarkdownWithoutTruncatingTheDialogText() {
        let long = String(repeating: "word ", count: 100)
        let cleaned = YourListeningSummaryComposer.sanitized("## **Bold**\n\n`code` \(long)")
        #expect(!cleaned.contains("*"))
        #expect(!cleaned.contains("#"))
        #expect(!cleaned.contains("\n"))
        #expect(cleaned.count > YourListeningSummaryComposer.maximumLength,
                "the full-text dialog must receive all of the generated text")
        #expect(cleaned.hasSuffix("word"))
    }
}
