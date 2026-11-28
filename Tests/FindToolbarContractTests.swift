import Foundation
import Testing

/// Find's two search modes are always-visible toolbar buttons, not a mode menu
/// that hides the inactive mode.
@Suite struct FindToolbarContractTests {
    private func source(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    @Test func testBothModeButtonsAreAlwaysVisible() throws {
        let find = try source("Sources/Features/Find/FindView.swift")
        #expect(find.contains("modeButton(.all"))
        #expect(find.contains("modeButton(.mix"))
        #expect(find.contains("character.cursor.ibeam"))
        #expect(find.contains("key.fill"))
        #expect(!find.contains("FindModeMenu"))
        #expect(!find.contains("Menu {"))
        #expect(!find.contains("mode.icon"))
    }

    @Test func testModeButtonsReachBothModes() throws {
        let find = try source("Sources/Features/Find/FindView.swift")
        #expect(find.contains("mode = .all"))
        #expect(find.contains("mode = .mix"))
    }
}
