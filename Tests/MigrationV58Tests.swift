import Foundation
import GRDB
import Testing

@testable import TonearmCore

/// v58/v59: Google Drive moved to drive.file + Google Picker.
///
/// v58 originally nulled `originalURL` for every Drive source, and a launch
/// cleanup then deleted every source with a null URL. That cascaded through
/// tracks, albums, playlist items and play history, destroying a user's whole
/// Drive library. These tests pin the non-destructive shape: v58 only
/// normalizes the prototype kind, v59 tries to recover a Picker selection from
/// track assets, and no launch-time purge remains.
@Suite struct MigrationV58Tests {
    private func makeQueue(upTo target: String) throws -> DatabaseQueue {
        let queue = try DatabaseQueue()
        try Schema.migrator(upTo: target).migrate(queue)
        return queue
    }

    @Test func testV58NormalizesPickerKindAndPreservesOriginalURL() throws {
        let queue = try makeQueue(upTo: "v57")
        try queue.write { db in
            try db.execute(
                sql: """
                    INSERT INTO source (kind, title, addedAt, followUpdates, memberCapHit)
                    VALUES ('googleDrive', 'Legacy Google Drive', ?, 0, 0)
                    """, arguments: [Date()])
            try db.execute(
                sql: """
                    INSERT INTO source (kind, title, originalURL, addedAt, followUpdates, memberCapHit)
                    VALUES ('googleDrivePicker', 'Picker prototype', 'file-1', ?, 0, 0)
                    """, arguments: [Date()])
        }

        try Schema.migrator(upTo: "v58").migrate(queue)

        try queue.read { db in
            let rows = try Row.fetchAll(db, sql: "SELECT title, kind, originalURL FROM source ORDER BY id")
            #expect(rows.count == 2)
            #expect(rows.allSatisfy { ($0["kind"] as String) == "googleDrive" })
            #expect(rows[0]["originalURL"] as String? == nil)
            #expect(rows[1]["originalURL"] as String? == "file-1",
                    "a Picker source's selected file IDs must survive v58")
        }
    }

    @Test func testV59RecoversPickerSelectionFromDriveAssetURLs() throws {
        let queue = try makeQueue(upTo: "v58")
        try queue.write { db in
            try db.execute(
                sql: """
                    INSERT INTO source (kind, title, addedAt, followUpdates, memberCapHit)
                    VALUES ('googleDrive', 'Recovered Drive', ?, 0, 0)
                    """, arguments: [Date()])
            let sourceId = db.lastInsertedRowID
            for (title, fileID) in [("One", "file%201"), ("Two", "file%202")] {
                try db.execute(
                    sql: "INSERT INTO track (sourceId, title, sortKey) VALUES (?, ?, ?)",
                    arguments: [sourceId, title, title.lowercased()])
                let trackId = db.lastInsertedRowID
                try db.execute(
                    sql: "INSERT INTO asset (trackId, kind, remoteURL) VALUES (?, 'remote', ?)",
                    arguments: [trackId,
                                "https://www.googleapis.com/drive/v3/files/\(fileID)?alt=media"])
            }
        }

        try Schema.migrator(upTo: "v59").migrate(queue)

        try queue.read { db in
            let raw = try String.fetchOne(
                db, sql: "SELECT originalURL FROM source WHERE title = 'Recovered Drive'")
            #expect(raw == "file 1\nfile 2",
                    "v59 should rebuild the Picker selection from asset URLs")
        }
    }

    @Test func testNoDestructiveDrivePurgeOrLocalizedSentinelTitlesRemain() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
        func source(_ path: String) throws -> String {
            try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
        }

        let appState = try source("Sources/App/AppState.swift")
        let store = try source("Sources/Data/LibraryStore+Sources.swift")
        #expect(!appState.contains("purgeLegacyGoogleDriveSources"))
        #expect(!store.contains("purgeLegacyGoogleDriveSources"))

        let builtIn = try source("Sources/App/AppState+BuiltInLibrary.swift")
        #expect(builtIn.contains("private static let builtInSourceTitle = \"Built-in Sounds\""),
                "the hidden source title is a stable identity, not localizable copy")
        #expect(!builtIn.contains("String(localized: \"Built-in Sounds\")"))

        let jamendo = try source("Sources/Remote/Providers/JamendoGenreProvider.swift")
        #expect(jamendo.contains("public static let sourceTitle = \"Jamendo Search\""),
                "the Jamendo import source identity must not change with the UI language")
    }
}
