/// The picker's in-memory identity list for Apple Music. This is deliberately
/// not a library model: MusicKit owns the queue, and nothing here is written to
/// the Tonearm store. Keeping the deduplication rule in a tiny value type makes
/// it testable on the host without importing MusicKit.
public struct AppleMusicQueueModel: Equatable, Sendable {
    public private(set) var itemIDs: [String]

    public init(itemIDs: [String] = []) {
        var seen = Set<String>()
        self.itemIDs = itemIDs.filter { seen.insert($0).inserted }
    }

    public var isEmpty: Bool { itemIDs.isEmpty }

    /// Appends only IDs that are not already in the session and returns the
    /// accepted IDs in the caller's order.
    @discardableResult
    public mutating func append(_ newIDs: [String]) -> [String] {
        var seen = Set(itemIDs)
        var accepted: [String] = []
        for id in newIDs where seen.insert(id).inserted {
            itemIDs.append(id)
            accepted.append(id)
        }
        return accepted
    }

    public mutating func removeAll() {
        itemIDs.removeAll()
    }
}
