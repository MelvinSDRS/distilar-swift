import CryptoKit
import Foundation

/// The last list of ideas the server gave, kept on the device to show when
/// there is no connection.
struct IdeaCache: Sendable {
    var file: URL

    private struct Saved: Codable {
        var owner: String
        var ideas: [Idea]
    }

    /// The ideas saved for `owner`; nil when there are none, or when they
    /// are another person's or another project's.
    func ideas(of owner: String) -> [Idea]? {
        guard let data = try? Data(contentsOf: file),
              let saved = try? JSONDecoder().decode(Saved.self, from: data),
              saved.owner == owner else { return nil }
        return saved.ideas
    }

    /// Keeps `ideas` in place of the last ones. Failing to is no loss: the
    /// next list replaces them.
    func save(_ ideas: [Idea], of owner: String) {
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(Saved(owner: owner, ideas: ideas)).write(to: file, options: .atomic)
    }

    /// Names whose list it is, without writing the person's id or the key
    /// in one more file.
    static func owner(client: IngestClient, person: Reporter) -> String {
        let parts = [client.projectKey, person.userID ?? person.installID ?? ""]
        return SHA256.hash(data: Data(parts.joined(separator: "\n").utf8)).map { String(format: "%02x", $0) }.joined()
    }

    static var standard: IdeaCache {
        #if os(macOS)
        // Caches is shared by every app on a Mac.
        let folder = (Bundle.main.bundleIdentifier ?? "Distilar") + "/Distilar"
        #else
        let folder = "Distilar"
        #endif
        return IdeaCache(file: URL.cachesDirectory.appending(path: folder + "/ideas.json"))
    }
}
