import Foundation

/// Local, bundled brand marks for the remote library rows and detail pages.
/// Keeping these in the asset catalog (rather than loading a website favicon at
/// runtime) means the Libraries list is fully branded offline and on the first
/// launch, before any provider request has been made.
public enum ProviderLogo {
    public static let jamendo = "ProviderJamendo"

    public static func assetName(for kind: SourceKind) -> String? {
        switch kind {
        case .iaItem, .iaList, .iaCollection, .iaFavorites:
            return "ProviderArchiveOrg"
        case .subsonic:
            return "ProviderSubsonic"
        case .jellyfin:
            return "ProviderJellyfin"
        case .emby:
            return "ProviderEmby"
        case .plex:
            return "ProviderPlex"
        case .dropbox:
            return "ProviderDropbox"
        case .googleDrive:
            return "ProviderGoogleDrive"
        case .oneDrive:
            return "ProviderOneDrive"
        case .pCloud:
            return "ProviderPCloud"
        case .box:
            return "ProviderBox"
        case .jamendoGenre:
            return "ProviderJamendo"
        case .podcast, .local, .webDAV, .smb, .yandexDisk, .appleMusic:
            return nil
        }
    }

    /// The SF Symbol used when a provider has no official mark (WebDAV is a
    /// protocol, not a service) or when an asset is unavailable.
    public static func fallbackIcon(for kind: SourceKind) -> String {
        switch kind {
        case .iaItem, .iaList, .iaCollection, .iaFavorites:
            return "link"
        case .subsonic, .jellyfin, .emby, .plex:
            return "server.rack"
        case .dropbox, .googleDrive, .oneDrive, .pCloud, .box:
            return "externaldrive.connected.to.line.below"
        case .jamendoGenre:
            return "dot.radiowaves.left.and.right"
        case .podcast:
            return "mic"
        case .webDAV:
            return "externaldrive.connected.to.line.below"
        case .local:
            return "folder"
        case .smb:
            return "externaldrive.connected.to.line.below"
        case .yandexDisk:
            return "externaldrive.connected.to.line.below"
        case .appleMusic:
            return "music.note"
        }
    }
}
