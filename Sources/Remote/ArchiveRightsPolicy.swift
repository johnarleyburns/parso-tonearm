import Foundation

/// Rights rules for archive.org discovery shelves. Archive.org hosts content
/// with very different clearances, so a collection allowlist alone is not
/// enough: each member must also pass its own license/date check.
public enum ArchiveRightsPolicy: Equatable, Sendable {
    /// No additional rights filtering (still excludes known restricted pools
    /// when the caller supplies collections).
    case any
    /// Public domain, CC0, or plain CC BY. Non-commercial, no-derivatives, and
    /// share-alike-only items are deliberately excluded.
    case publicDomainOrAttribution
    /// 78 RPM rule: US recordings published before 1926 are public domain, and
    /// an explicit public-domain/CC0 tag is trusted even when the date is
    /// missing or later.
    case publicDomainOrPre1926

    private static let restrictedCollections: Set<String> = [
        "georgeblood", "unlockedrecordings",
    ]

    public func permits(
        licenseURL: String?,
        rights: String?,
        date: String?,
        collections: [String] = []
    ) -> Bool {
        let lowerCollections = Set(collections.map { $0.lowercased() })
        guard lowerCollections.isDisjoint(with: Self.restrictedCollections) else {
            return false
        }

        let license = licenseURL?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased() ?? ""
        let rightsText = rights?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased() ?? ""

        guard !Self.hasRestrictedLanguage(license, rightsText) else { return false }

        switch self {
        case .any:
            return true
        case .publicDomainOrAttribution:
            return Self.isPublicDomain(licenseURL: license, rights: rightsText)
                || Self.isPlainAttribution(licenseURL: license, rights: rightsText)
        case .publicDomainOrPre1926:
            if Self.isPublicDomain(licenseURL: license, rights: rightsText) {
                return true
            }
            guard let year = Self.year(from: date) else { return false }
            return year <= 1925
        }
    }

    public static func year(from date: String?) -> Int? {
        guard let date else { return nil }
        let digits = date.prefix(4)
        guard digits.count == 4, let year = Int(digits) else { return nil }
        return year
    }

    public static func isPublicDomain(licenseURL: String?, rights: String?) -> Bool {
        let license = licenseURL?.lowercased() ?? ""
        let rights = rights?.lowercased() ?? ""
        return license.contains("publicdomain")
            || license.contains("public-domain")
            || license.contains("cc0")
            || license.contains("creativecommons.org/zero")
            || rights.contains("public domain")
            || rights.contains("public-domain")
            || rights.contains("cc0")
    }

    public static func isPlainAttribution(licenseURL: String?, rights: String?) -> Bool {
        let license = licenseURL?.lowercased() ?? ""
        let rights = rights?.lowercased() ?? ""
        guard !license.isEmpty || !rights.isEmpty else { return false }
        if license.contains("/licenses/by/") {
            return true
        }
        // Hand-written rights statements sometimes say only "CC BY" or
        // "Creative Commons Attribution"; never accept variants carrying an
        // NC/ND/SA restriction.
        let saysAttribution = rights.contains("cc by")
            || rights.contains("creative commons attribution")
            || rights.contains("creativecommons attribution")
        return saysAttribution
            && !rights.contains("noncommercial")
            && !rights.contains("non-commercial")
            && !rights.contains("noderiv")
            && !rights.contains("no derivative")
            && !rights.contains("sharealike")
            && !rights.contains("share-alike")
    }

    private static func hasRestrictedLanguage(_ license: String, _ rights: String) -> Bool {
        let text = license + " " + rights
        return [
            "by-nc", "by-nd", "by-sa", "noncommercial", "non-commercial",
            "noderivatives", "no derivatives", "no-derivatives",
            "restricted", "research only", "private study", "stream only",
            "streaming only", "all rights reserved",
        ].contains { text.contains($0) }
    }
}
