import Testing
@testable import TonearmCore

@MainActor
@Suite struct RemoteLibraryCopyTests {
    @Test func testCredentialCopyUsesLocalAppleKeychainLanguage() {
        for connector in RemoteConnectorCatalog.all
            where connector.authKind != .urlOnly {
            let privacy = connector.guide.sections
                .first { $0.title == "Privacy" }?
                .body ?? ""
            #expect(
                privacy.contains("locally in Apple Keychain"),
                "\(connector.title) privacy copy should mention local Apple Keychain storage"
            )
        }

        #expect(RemoteConnectorCatalog.connector(for: .smb) == nil)
    }

    @Test func testTerminologyUsesMusicAndLibrariesForVisibleCoreLabels() {
        #expect(QueueSource.library.label == "From Music")
    }
}
