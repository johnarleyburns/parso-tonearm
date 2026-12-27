import Foundation

/// Reads a song's tags over HTTP with byte-range requests.
public enum RemoteTagFetcher {
    public static func tags(of asset: ResolvedAsset) async throws -> AudioTags? {
        guard asset.supportsByteRanges, !asset.url.isFileURL else { return nil }
        return try await AudioTagReader.read(size: asset.sizeBytes) { offset, count in
            try await bytes(of: asset, offset: offset, count: count)
        }
    }

    private static func bytes(of asset: ResolvedAsset, offset: Int64, count: Int) async throws -> Data {
        var request = URLRequest(url: asset.url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        for (field, value) in asset.headers { request.setValue(value, forHTTPHeaderField: field) }
        request.setValue("bytes=\(offset)-\(offset + Int64(count) - 1)", forHTTPHeaderField: "Range")
        let (stream, response) = try await URLSession.shared.bytes(for: request)
        // A server that ignores the range answers 200 and starts sending the whole song.
        // Stop after the bytes that were asked for; past the beginning they'd be the wrong ones.
        defer { stream.task.cancel() }
        try RemoteHTTPError.validate(response)
        guard (response as? HTTPURLResponse)?.statusCode == 206 || offset == 0 else {
            throw URLError(.cannotParseResponse)
        }
        var data = Data()
        data.reserveCapacity(count)
        for try await byte in stream {
            data.append(byte)
            if data.count == count { break }
        }
        return data
    }
}
