import Foundation
import Testing

/// The Sound Index screen needs to say what it is for, under its title.
@Suite struct SoundIndexExplainerContractTests {
    private func source(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    @Test func testSoundIndexExplainsItselfUnderTheTitle() throws {
        let view = try source("Sources/Features/Discovery/IndexStatusView.swift")
        #expect(view.contains("soundIndex.explainer"))
        #expect(view.contains("BPM, key and energy analysis for your music."))
        let scroll = try #require(view.range(of: "ScrollView {"))
        let explainer = try #require(view.range(of: "soundIndex.explainer"))
        #expect(scroll.lowerBound < explainer.lowerBound)
    }

    @Test func testSoundIndexDismissesWithABackChevronInsteadOfDone() throws {
        let view = try source("Sources/Features/Discovery/IndexStatusView.swift")
        #expect(!view.contains("Button(\"Done\") { dismiss() }"))
        #expect(view.contains("Image(systemName: \"chevron.left\")"))
        #expect(view.contains(".accessibilityLabel(\"Back\")"))
    }
}
