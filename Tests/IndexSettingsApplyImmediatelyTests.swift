import Foundation
import Testing

/// Sound Index scheduling toggles ("Only index while charging", pause, Wi-Fi
/// only, remote indexing) must take effect on the next scheduling pass, not
/// after the 20-second foreground tick sleep or an app restart. Each setter
/// therefore reapplies the live scheduling state and drains immediately.
@Suite struct IndexSettingsApplyImmediatelyTests {
    private func controller() throws -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent("Sources/App/DiscoveryRuntimeController.swift"),
                          encoding: .utf8)
    }

    @Test func testEverySchedulingSetterAppliesImmediately() throws {
        let source = try controller()
        for signature in [
            "func setPaused(",
            "func setChargingOnly(",
            "func setRemoteIndexingEnabled(",
            "func setRemoteIndexingWiFiOnly(",
        ] {
            let start = try #require(source.range(of: signature))
            let rest = source[start.upperBound...]
            let end = try #require(rest.range(of: "\n    func "))
            let body = rest[..<end.lowerBound]
            #expect(body.contains("await applySchedulingSettingsChange()"),
                    "\(signature) must apply the change instead of waiting for the next tick")
        }
    }

    @Test func testApplyResyncsStateAndDrainsNow() throws {
        let source = try controller()
        #expect(source.contains("func applySchedulingSettingsChange()"))
        #expect(source.contains("currentApplicationStateIsBackground()"),
                "a stale background flag must not mask the new setting")
        #expect(source.contains("try await assembly.drainQueue()"),
                "the change must kick a drain immediately")
        #expect(source.contains("UIDevice.batteryStateDidChangeNotification"),
                "plugging in must wake the scheduler too")
    }
}
