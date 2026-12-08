import Foundation
import Testing

@testable import TonearmCore

@Suite struct ArchiveRightsPolicyTests {
    @Test func testRadioAllowsOnlyPublicDomainCC0AndPlainCCBY() {
        let policy = ArchiveRightsPolicy.publicDomainOrAttribution
        #expect(policy.permits(
            licenseURL: "https://creativecommons.org/publicdomain/zero/1.0/",
            rights: nil, date: nil))
        #expect(policy.permits(
            licenseURL: "http://creativecommons.org/licenses/by/3.0/",
            rights: nil, date: nil))
        #expect(policy.permits(
            licenseURL: "http://creativecommons.org/publicdomain/mark/1.0/",
            rights: nil, date: nil))
        #expect(!policy.permits(
            licenseURL: "http://creativecommons.org/licenses/by-nc-sa/3.0/",
            rights: nil, date: nil),
            "All Things Cage's 63 NC-SA episodes must never ship")
        #expect(!policy.permits(
            licenseURL: "http://creativecommons.org/licenses/by-nd/3.0/",
            rights: nil, date: nil))
        #expect(!policy.permits(
            licenseURL: "http://creativecommons.org/licenses/by-sa/3.0/",
            rights: nil, date: nil))
        #expect(!policy.permits(licenseURL: nil, rights: nil, date: nil),
                "an unlicensed radio item is not cleared")
    }

    @Test func test78RPMAcceptsPre1926OrTrustedPublicDomain() {
        let policy = ArchiveRightsPolicy.publicDomainOrPre1926
        #expect(policy.permits(
            licenseURL: nil, rights: nil, date: "1925-12-31T00:00:00Z"))
        #expect(policy.permits(
            licenseURL: nil, rights: nil, date: "1904-01-01T00:00:00Z"))
        #expect(!policy.permits(
            licenseURL: nil, rights: nil, date: "1926-01-01T00:00:00Z"))
        #expect(!policy.permits(
            licenseURL: nil, rights: nil, date: nil),
            "no date and no clearance evidence must be excluded")
        #expect(policy.permits(
            licenseURL: "https://creativecommons.org/publicdomain/zero/1.0/",
            rights: nil, date: "1938-01-01T00:00:00Z"),
            "an explicit PD/CC0 tag is trusted even when the date is later")
    }

    @Test func testRestrictedCollectionsAreAlwaysExcluded() {
        for policy in [ArchiveRightsPolicy.any,
                       .publicDomainOrAttribution,
                       .publicDomainOrPre1926] {
            #expect(!policy.permits(
                licenseURL: "https://creativecommons.org/publicdomain/zero/1.0/",
                rights: "Public Domain",
                date: "1920-01-01T00:00:00Z",
                collections: ["78rpm", "georgeblood"]))
            #expect(!policy.permits(
                licenseURL: "https://creativecommons.org/publicdomain/zero/1.0/",
                rights: "Public Domain",
                date: "1920-01-01T00:00:00Z",
                collections: ["78rpm", "unlockedrecordings"]))
        }
    }

    @Test func testRestrictedLanguageWinsOverAPermissiveURL() {
        let policy = ArchiveRightsPolicy.publicDomainOrAttribution
        #expect(!policy.permits(
            licenseURL: "http://creativecommons.org/licenses/by/3.0/",
            rights: "Stream only · research use",
            date: nil))
    }
}
