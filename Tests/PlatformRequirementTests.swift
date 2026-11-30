import Foundation
import Testing

/// The App Store submission is built with the iOS 27 SDK and requires iOS 27.
/// Keep that contract visible instead of relying on a comment.
@Suite struct PlatformRequirementTests {
    private func source(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    @Test func testProjectRequiresIOS27AndShipsPhoneAndIPadFamilies() throws {
        let project = try source("project.yml")
        #expect(project.contains("deploymentTarget:\n    iOS: \"27.0\""))
        #expect(project.contains("IPHONEOS_DEPLOYMENT_TARGET: \"27.0\""))
        let familyLines = project.components(separatedBy: "TARGETED_DEVICE_FAMILY: \"1,2\"").count - 1
        #expect(familyLines >= 4,
                "the app and every embedded iOS extension must support iPhone and iPad")
        #expect(!project.contains("TARGETED_DEVICE_FAMILY: \"1\""),
                "no iPhone-only iOS target may remain")
    }

    @Test func testSwiftPackageMinimumIsIOS27() throws {
        let package = try source("Package.swift")
        #expect(package.contains(".iOS(\"27.0\")"))
    }

    @Test func testCIRequiresXcode27AndIOS27SDK() throws {
        let workflow = try source(".github/workflows/ios.yml")
        #expect(workflow.contains("xcode-27"))
        #expect(workflow.contains("Xcode 27"))
        #expect(workflow.contains("iOS 27 SDK"))
    }

    @Test func testReadmeNoLongerClaimsIOS18() throws {
        let readme = try source("README.md")
        #expect(readme.contains("Requires iOS 27"))
        #expect(!readme.contains("Requires iOS 18"))
    }
}
