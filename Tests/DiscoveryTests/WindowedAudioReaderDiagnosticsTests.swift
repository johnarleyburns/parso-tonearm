#if !os(watchOS)
import Foundation
import Testing
@testable import StarterGeneratorSupport

/// Real report: Sound Index only said "The operation could not be completed."
/// for an unreadable track, which names neither the cause nor enough
/// diagnostic context to act on. The reader must keep the framework's own
/// error domain/code (and any underlying error) in the detail it records.
@Suite struct WindowedAudioReaderDiagnosticsTests {
    @Test func testDiagnosticDescriptionKeepsDomainCodeAndUnderlyingError() {
        let underlying = NSError(
            domain: "NSOSStatusErrorDomain", code: -12746,
            userInfo: [NSLocalizedDescriptionKey: "The file could not be opened."])
        let error = NSError(
            domain: "AVFoundationErrorDomain", code: -11800,
            userInfo: [
                NSLocalizedDescriptionKey: "The operation could not be completed.",
                NSUnderlyingErrorKey: underlying,
            ])

        let detail = WindowedAudioReader.diagnosticDescription(for: error)

        #expect(detail.contains("The operation could not be completed."), "\(detail)")
        #expect(detail.contains("AVFoundationErrorDomain"), "\(detail)")
        #expect(detail.contains("-11800"), "\(detail)")
        #expect(detail.contains("NSOSStatusErrorDomain"), "\(detail)")
        #expect(detail.contains("-12746"), "\(detail)")
    }
}
#endif
