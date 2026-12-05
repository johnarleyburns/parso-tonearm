import Foundation
import GRDB

/// Read-only counts used by Settings' on-device diagnostics export. These are
/// intentionally cheap `COUNT(*)` reads so they work even when the UI is
/// showing an empty library and we need to know whether the rows still exist.
public struct LibraryDatabaseCounts: Equatable, Sendable {
    public var libraries: Int
    public var tracks: Int
    public var albums: Int
    public var artists: Int
    public var plays: Int
    public var favorites: Int
    public var playlists: Int

    public static let zero = LibraryDatabaseCounts(
        libraries: 0, tracks: 0, albums: 0, artists: 0,
        plays: 0, favorites: 0, playlists: 0)
}

extension LibraryStore {
    /// Actor-isolated accessor so SwiftUI never reads an actor property
    /// directly from the main actor.
    public func databaseFileURL() -> URL? { databaseURL }

    public func databaseCounts() throws -> LibraryDatabaseCounts {
        try dbQueue.read { db in
            func count(_ table: String) throws -> Int {
                try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM \(table)") ?? 0
            }
            return LibraryDatabaseCounts(
                libraries: try count("source"),
                tracks: try count("track"),
                albums: try count("album"),
                artists: try count("artist"),
                plays: try count("play_history"),
                favorites: try count("favorite"),
                playlists: try count("playlist"))
        }
    }

    /// A dated pre-migration copy, newest last.
    public func latestBackupURL() -> URL? {
        guard let databaseURL else { return nil }
        let backups = databaseURL.deletingLastPathComponent()
            .appendingPathComponent("Backups", isDirectory: true)
        return ((try? FileManager.default.contentsOfDirectory(
            at: backups,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles])) ?? [])
            .filter { $0.lastPathComponent.hasPrefix("library-") && $0.pathExtension == "sqlite" }
            .max { $0.lastPathComponent < $1.lastPathComponent }
    }
}
