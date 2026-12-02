import Foundation
import TonearmCore

enum OAuthClientConfiguration {
    /// Must stay byte-for-byte identical to the literal `CFBundleURLSchemes` entry registered
    /// in project.yml for `guru.parso.tonearm.google-oauth` — Xcode's Info.plist build-setting
    /// substitution silently collapses a string nested this deep (array > dict > array >
    /// string) to 1 garbage character (confirmed against real archived builds #808/#809), so
    /// this can't be read from Info.plist via `$(TONEARM_GOOGLE_DRIVE_REVERSED_CLIENT_ID)`
    /// either — it's hardcoded here too, for the same reason. If the Google Drive OAuth app is
    /// ever re-created, update both this constant and project.yml's literal together.
    private static let googleDriveReversedClientID = "com.googleusercontent.apps.335073009979-oqjttmqu57crphg658tfjps7mq189t8f"

    /// Prototype-only Picker client (`drive.file`). This is a separate Google
    /// Cloud project/client from the existing readonly Google Drive connector,
    /// so it must keep its own client ID and reversed callback scheme.
    private static let googleDrivePickerReversedClientID = "com.googleusercontent.apps.723924666588-gnff0cec7i2vkqr01jheppjhi2mmkbnl"

    /// Compiled in as real Swift string literals (`GeneratedOAuthCredentials`, written by
    /// scripts/generate-project.sh from Config/Secrets.xcconfig on every `make project`), not
    /// read from Info.plist. Four separate fix attempts at threading these through Info.plist's
    /// `$(VAR)` build-setting substitution — a shared dict one level deep, a flat top-level key
    /// matching JamendoClientID's own proven-working shape, pre-declaring the build setting in
    /// Config/Base.xcconfig, and checking generation- vs. build-time divergence — never changed
    /// the symptom: Jamendo's structurally-identical key substituted correctly every time, these
    /// kept reading back empty in the real archived Info.plist. Confirmed by a real-device
    /// report after build #811: still "OAuth is not configured" for both Dropbox and Google
    /// despite the Google URL-scheme fix landing.
    private static func clientID(for provider: CloudDriveAPI.Provider) -> String {
        switch provider {
        case .dropbox: return GeneratedOAuthCredentials.dropboxClientID
        case .googleDrive: return GeneratedOAuthCredentials.googleDriveClientID
        case .oneDrive: return GeneratedOAuthCredentials.oneDriveClientID
        case .pCloud: return GeneratedOAuthCredentials.pCloudClientID
        case .box: return GeneratedOAuthCredentials.boxClientID
        case .yandexDisk: return GeneratedOAuthCredentials.yandexClientID
        }
    }

    /// pCloud and Box are confidential-client providers (pCloud's token exchange isn't
    /// PKCE-only; Box's token endpoint has no code_verifier/code_challenge field at all) and need
    /// a real client secret. Yandex ID confirmed real PKCE support ("you don't need to pass the
    /// secret key" once code_verifier is sent) — it stays in the empty-secret bucket with
    /// Dropbox/Google Drive/OneDrive unless the owner's own app registration says otherwise, in
    /// which case filling in TONEARM_YANDEX_CLIENT_SECRET here is enough (OAuthProviderConfig
    /// already threads an optional secret through regardless of PKCE usage).
    private static func clientSecret(for provider: CloudDriveAPI.Provider) -> String {
        switch provider {
        case .pCloud: return GeneratedOAuthCredentials.pCloudClientSecret
        case .box: return GeneratedOAuthCredentials.boxClientSecret
        case .yandexDisk: return GeneratedOAuthCredentials.yandexClientSecret
        case .dropbox, .googleDrive, .oneDrive: return ""
        }
    }

    static func config(for provider: CloudDriveAPI.Provider) throws -> OAuthProviderConfig {
        let clientID = clientID(for: provider)
        let clientSecret = clientSecret(for: provider)
        let redirectURI = try redirectURI(for: provider)
        return try OAuthProviderConfig.cloudDrive(
            provider: provider,
            clientID: clientID,
            clientSecret: clientSecret.isEmpty ? nil : clientSecret,
            redirectURI: redirectURI
        )
    }

    /// Prototype-only Google Drive configuration: `drive.file` plus Google
    /// Picker. Unlike the existing `.googleDrive` connector this asks for no
    /// folder-wide access; the Picker returns `picked_file_ids` and the app can
    /// only read those files.
    static func googleDrivePickerConfig() throws -> OAuthProviderConfig {
        let clientID = GeneratedOAuthCredentials.googleDrivePickerClientID
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clientID.isEmpty,
              let redirectURI = URL(string: "\(googleDrivePickerReversedClientID):/oauth2redirect")
        else {
            throw OAuthError.invalidClientConfiguration(SourceKind.googleDrivePicker.rawValue)
        }
        return OAuthProviderConfig(
            provider: .googleDrive,
            clientID: clientID,
            authorizationEndpoint: URL(string: "https://accounts.google.com/o/oauth2/v2/auth")!,
            tokenEndpoint: URL(string: "https://oauth2.googleapis.com/token")!,
            redirectURI: redirectURI,
            scopes: ["https://www.googleapis.com/auth/drive.file"],
            apiEnvironment: .production(provider: .googleDrive),
            additionalAuthorizationParameters: [
                "access_type": "offline",
                "prompt": "consent",
                "trigger_onepick": "true",
                "allow_multiple": "true",
                "mimetypes": "audio/mpeg,audio/flac,audio/x-flac,audio/mp4,audio/x-m4a,audio/ogg,audio/opus,audio/wav,audio/x-wav,audio/aiff",
            ]
        )
    }

    /// Google's native-app OAuth redirect must be the reversed-client-ID custom scheme
    /// (`com.googleusercontent.apps.<id>`), not the generic `tonearm://oauth/<provider>` scheme
    /// the other three cloud providers use. Google's "iOS" OAuth client type has no free-text
    /// redirect field at all, precisely because it ties the redirect to this scheme, scoped to
    /// whichever app holds that specific client ID — an arbitrary private-use scheme like
    /// `tonearm://` isn't exclusively claimable by one app on iOS, so Google won't accept it for
    /// a native client.
    private static func redirectURI(for provider: CloudDriveAPI.Provider) throws -> URL {
        guard provider == .googleDrive else {
            return URL(string: "tonearm://oauth/\(provider.rawValue)")!
        }
        guard let url = URL(string: "\(googleDriveReversedClientID):/oauth2redirect") else {
            throw OAuthError.invalidClientConfiguration(provider.rawValue)
        }
        return url
    }
}
