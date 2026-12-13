import Foundation
import Testing

@testable import TonearmCore

@Suite struct YourListeningSummaryTests {
    private func history(
        plays: Int = 12,
        activeDays: Int = 4,
        artists: [String] = ["Nina Simone"],
        tracks: [String] = ["Sinnerman"],
        artistPlays: Int = 7,
        trackPlays: Int = 4
    ) -> YourListeningContext {
        YourListeningContext(
            playCount: plays,
            listeningTime: 3_900,
            activeDays: activeDays,
            topArtists: artists,
            topTracks: tracks,
            hasLibrary: true,
            topArtistPlayCount: artistPlays,
            topTrackPlayCount: trackPlays,
            currentStreakDays: 9)
    }

    @Test func testNoHistoryEncouragesLibrariesOrCreativeCommons() {
        let text = YourListeningSummaryComposer.fallback(
            for: YourListeningContext(
                playCount: 0, listeningTime: 0, activeDays: 0, hasLibrary: false))
        #expect(text.contains("Libraries"))
        #expect(text.contains("Creative Commons picks"))
        #expect(!text.contains("Top 40"), "Listen no longer shows a Top 40 section")
        #expect(text.count <= YourListeningSummaryComposer.maximumLength)
    }

    @Test func testHistoryNamesTheTopTrackAndArtist() {
        let text = YourListeningSummaryComposer.fallback(for: history())
        #expect(text.contains("Nina Simone"))
        #expect(text.contains("Sinnerman"))
        #expect(text.contains("12"))
        #expect(text.count <= YourListeningSummaryComposer.maximumLength)
    }

    @Test func testAngleIsChosenInCodeRatherThanInThePrompt() {
        #expect(YourListeningSummaryComposer.angle(for: history(
            plays: 10, artists: ["Artist"], tracks: ["Song"],
            artistPlays: 2, trackPlays: 6)) == .repeatTrack)
        #expect(YourListeningSummaryComposer.angle(for: history(
            plays: 10, artists: ["Artist"], tracks: ["Song"],
            artistPlays: 6, trackPlays: 2)) == .artistFocus)
        #expect(YourListeningSummaryComposer.angle(for: history(
            plays: 10, activeDays: 6, artistPlays: 2, trackPlays: 2)) == .steadyWeek)
        #expect(YourListeningSummaryComposer.angle(for: history(
            plays: 3, activeDays: 1, artistPlays: 1, trackPlays: 1)) == .lightWeek)
        #expect(YourListeningSummaryComposer.angle(for: history(
            plays: 6, activeDays: 3, artistPlays: 2, trackPlays: 2)) == .balancedWeek)
        #expect(YourListeningSummaryComposer.angle(for: YourListeningContext(
            playCount: 0, listeningTime: 0, activeDays: 0, hasLibrary: true)) == .noHistory)
        #expect(YourListeningSummaryComposer.angle(for: YourListeningContext(
            playCount: 0, listeningTime: 0, activeDays: 0, hasLibrary: false)) == .noLibrary)
    }

    @Test func testPromptIsCompactAndCarriesOnlyTheFactsTheModelNeeds() {
        let context = history(
            artists: ["Nina Simone", "Second Artist", "Third Artist"],
            tracks: ["Sinnerman", "Second Song", "Third Song"])
        let prompt = YourListeningSummaryComposer.prompt(for: context)
        let instructions = YourListeningSummaryComposer.instructions

        #expect(instructions.contains("at most 18 words"))
        #expect(instructions.contains("at most 14 words"))
        #expect(instructions.contains("Never invent"))
        #expect(prompt.contains("Nina Simone"))
        #expect(prompt.contains("Sinnerman"))
        #expect(prompt.contains("7 plays"))
        #expect(prompt.contains("4 plays"))
        #expect(prompt.contains("Write in English"))
        #expect(prompt.contains("Angle:"))
        #expect(!prompt.contains("Second Artist"))
        #expect(!prompt.contains("Third Song"),
                "only the leading artist and track belong in the tiny context")
        #expect(!prompt.contains("Platterhead"))
        #expect(prompt.count < 600,
                "the prompt must stay tiny next to the 4096-token window")
    }

    @Test func testPromptUsesTheRequestedLanguage() {
        var context = history()
        context.languageName = "German"
        #expect(YourListeningSummaryComposer.prompt(for: context).contains("Write in German"))
    }

    @Test func testComposeKeepsTheLocalFactsAndAddsTheModelSentences() {
        let context = history()
        let fallback = YourListeningSummaryComposer.fallback(for: context)
        let composed = YourListeningSummaryComposer.compose(
            lead: fallback,
            observation: "A focused week with one artist doing the heavy lifting.",
            suggestion: "Try a full album next.",
            fallback: fallback)
        #expect(composed.contains("Nina Simone"))
        #expect(composed.contains("Sinnerman"))
        #expect(composed.contains("A focused week with one artist doing the heavy lifting."))
        #expect(composed.contains("Try a full album next."))
        #expect(composed.count <= YourListeningSummaryComposer.maximumGeneratedLength)
    }

    @Test func testComposeFallsBackWhenTheModelInventsNumbersOrRunsLong() {
        let context = history()
        let fallback = YourListeningSummaryComposer.fallback(for: context)

        let withNumber = YourListeningSummaryComposer.compose(
            lead: fallback,
            observation: "You played 99 songs this week.",
            suggestion: "Try a full album next.",
            fallback: fallback)
        #expect(withNumber == fallback)

        let tooLong = YourListeningSummaryComposer.compose(
            lead: fallback,
            observation: Array(repeating: "word", count: 19).joined(separator: " "),
            suggestion: "Try a full album next.",
            fallback: fallback)
        #expect(tooLong == fallback)

        let empty = YourListeningSummaryComposer.compose(
            lead: fallback,
            observation: "",
            suggestion: "Try a full album next.",
            fallback: fallback)
        #expect(empty == fallback)

        let trivial = YourListeningSummaryComposer.compose(
            lead: fallback,
            observation: "Nice.",
            suggestion: "Good.",
            fallback: fallback)
        #expect(trivial == fallback)

        let notActionable = YourListeningSummaryComposer.compose(
            lead: fallback,
            observation: "A focused week with one artist doing the heavy lifting.",
            suggestion: "You had a good week.",
            fallback: fallback)
        #expect(notActionable == fallback)
    }

    @Test func testComposeDoesNotApplyEnglishVerbHeuristicsToOtherLanguages() {
        let context = history()
        let fallback = YourListeningSummaryComposer.fallback(for: context)
        let composed = YourListeningSummaryComposer.compose(
            lead: fallback,
            observation: "Eine fokussierte Woche mit einem Künstler.",
            suggestion: "Hör als Nächstes das ganze Album.",
            fallback: fallback,
            languageName: "Deutsch")
        #expect(composed != fallback)
        #expect(composed.contains("Hör als Nächstes das ganze Album."))
    }

    @Test func testPromptBudgetReservesRoomForTheSchemaAndResponse() {
        #expect(YourListeningPromptBudget.fits(
            promptTokens: 80, instructionTokens: 80, contextSize: 4_096))
        #expect(YourListeningPromptBudget.fits(
            promptTokens: 80, instructionTokens: 80, contextSize: 8_192))
        #expect(!YourListeningPromptBudget.fits(
            promptTokens: 3_900, instructionTokens: 100, contextSize: 4_096))
        #expect(!YourListeningPromptBudget.fits(
            promptTokens: 80, instructionTokens: 80, contextSize: 0))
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
