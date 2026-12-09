import Testing
@testable import TonearmCore

@Suite struct AppleMusicQueueModelTests {
    @Test func appendsUniqueIDsInPickOrder() {
        var queue = AppleMusicQueueModel()

        let first = queue.append(["song-a", "song-b"])
        let second = queue.append(["song-b", "song-c"])

        #expect(first == ["song-a", "song-b"])
        #expect(second == ["song-c"])
        #expect(queue.itemIDs == ["song-a", "song-b", "song-c"])
    }

    @Test func initializerDropsDuplicatesWithoutReordering() {
        let queue = AppleMusicQueueModel(itemIDs: ["a", "b", "a", "c", "b"])

        #expect(queue.itemIDs == ["a", "b", "c"])
    }

    @Test func removeAllClearsTheInMemorySession() {
        var queue = AppleMusicQueueModel(itemIDs: ["a", "b"])

        queue.removeAll()

        #expect(queue.isEmpty)
        #expect(queue.itemIDs.isEmpty)

        let appended = queue.append(["c"])
        #expect(appended == ["c"])
    }
}
