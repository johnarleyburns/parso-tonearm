import Foundation
import Testing

/// Source-level contract for the Listen tab's single resume surface: the
/// Continue card appears there, and the system mini player is suppressed only
/// while that card is on screen.
@Suite struct ListenContinueListeningContractTests {
    private func source(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    @Test func testListenShowsTheContinueCardAboveTheShelves() throws {
        let listen = try source("Sources/Features/Listen/ListenView.swift")
        #expect(listen.contains("ContinueListeningCard("))
        #expect(listen.contains("player.continueListeningPresentation"))
        let card = try #require(listen.range(of: "ContinueListeningCard("))
        let songs = try #require(listen.range(of: "title: \"Songs\", rowCount: 4"))
        #expect(card.lowerBound < songs.lowerBound, "the continue card is the first item")
    }

    @Test func testCardNamesAlbumPlaylistOrQueue() throws {
        let card = try source("Sources/Features/Listen/ContinueListeningCard.swift")
        #expect(card.contains("listen.continueListening"))
        #expect(card.contains("\"Continue your album\""))
        #expect(card.contains("\"Continue your playlist\""))
        #expect(card.contains("\"Continue your queue\""))
        #expect(card.contains("presentation.progressText"))
        #expect(card.contains(".font(Typography.headline)"))
        #expect(card.contains(".foregroundStyle(Palette.ink)"))
    }

    /// Owner layout request: drop the inset "section" card so the headline,
    /// artwork and progress track share the Listen page's own 16pt content
    /// margins, exactly like the shelf titles and their trailing "More" text.
    /// The artwork is exactly double the 48pt shelf artwork.
    @Test func testContinueCardUsesThePageMarginsAndDoubleSizedArtwork() throws {
        let card = try source("Sources/Features/Listen/ContinueListeningCard.swift")
        #expect(!card.contains(".glassSurface"), "the card must not keep its own section wrap")
        #expect(!card.contains(".padding(14)"), "the card must not inset itself away from the page margin")
        #expect(card.contains("artworkSide: CGFloat = 96"),
                "continue artwork is exactly 2 × the 48pt shelf artwork")
        #expect(card.contains(".frame(width: artworkSide, height: artworkSide)"))
        #expect(card.contains("ProgressView(value: fraction)"))

        let listen = try source("Sources/Features/Listen/ListenView.swift")
        #expect(listen.contains(".padding(.horizontal, 16)"),
                "the Listen page keeps one content margin for the card, shelves and stats")
    }

    @Test func testMiniPlayerIsSuppressedOnlyOnListenWhileCardIsVisible() throws {
        let root = try source("Sources/Features/RootView.swift")
        #expect(root.contains("isListenActive: appState.tab == .listen"))
        #expect(root.contains("showsListenContinue:"))
        let chrome = try source("Sources/Domain/FindSearchChromeState.swift")
        #expect(chrome.contains("!(isListenActive && showsListenContinue)"))
    }

    @Test func testOtherTabsDoNotHostTheCard() throws {
        let myMusic = try source("Sources/Features/MyMusic/MyMusicView.swift")
        let find = try source("Sources/Features/Find/FindView.swift")
        #expect(!myMusic.contains("ContinueListeningCard"))
        #expect(!find.contains("ContinueListeningCard"))
    }
}
