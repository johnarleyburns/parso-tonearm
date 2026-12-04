import Foundation
import Testing

/// Owner request: while adding a remote library, be able to reveal the
/// password/token to verify it was entered correctly. Applies to every
/// username/password remote connector that uses AddServerSheet's secure field.
@Suite struct PasswordRevealTests {
    private func source() throws -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        return try String(
            contentsOf: root.appendingPathComponent("Sources/Features/Ingest/AddServerSheet.swift"),
            encoding: .utf8)
    }

    @Test func testSecureFieldsExposeARevealToggle() throws {
        let text = try source()
        #expect(text.contains("@State private var revealPassword = false"))
        #expect(text.contains("@State private var revealToken = false"))
        #expect(text.contains("isSecure: !reveal.wrappedValue"))
        #expect(text.contains("textField.isSecureTextEntry != isSecure"))
        #expect(text.contains("Image(systemName: reveal.wrappedValue ? \"eye.slash\" : \"eye\")"))
        #expect(text.contains("Add Remote Library \\(identifier) Reveal"))
        #expect(text.contains("secureField(label: \"PASSWORD\""))
        #expect(text.contains("secureField(label: \"PLEX TOKEN\""))
    }
}
