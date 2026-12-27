import Foundation

/// The device ID this install sends to media servers. Jellyfin and Emby keep one session per
/// device ID and user, so an ID shared by every install meant that a second device signing in
/// to the same account signed the first one out.
public enum RemoteClientIdentity {
    static let defaultsKey = "remoteClientInstallID"

    /// Read once per process, so every provider sends the same value.
    public static let current = installID(defaults: .standard)

    static func installID(defaults: UserDefaults) -> String {
        if let saved = defaults.string(forKey: defaultsKey), !saved.isEmpty { return saved }
        let created = "tonearm-\(UUID().uuidString.lowercased())"
        defaults.set(created, forKey: defaultsKey)
        return created
    }
}
