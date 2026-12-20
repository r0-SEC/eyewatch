import Foundation

/// Reads and writes the library index (a small JSON file).
struct LibraryStore {
    static let currentVersion = 1

    let fileURL: URL

    private struct Payload: Codable {
        var version: Int
        var items: [MediaItem]
    }

    /// Returns the saved items. A missing file gives an empty library. An unreadable file is
    /// moved aside (not overwritten) so nothing is lost silently.
    func load() -> [MediaItem] {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return [] }
        do {
            let data = try Data(contentsOf: fileURL)
            return try Self.makeDecoder().decode(Payload.self, from: data).items
        } catch {
            let stamp = Int(Date().timeIntervalSince1970)
            let aside = fileURL.deletingLastPathComponent()
                .appendingPathComponent("library.unreadable-\(stamp).json")
            try? FileManager.default.moveItem(at: fileURL, to: aside)
            return []
        }
    }

    func save(_ items: [MediaItem]) throws {
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        let data = try Self.makeEncoder().encode(Payload(version: Self.currentVersion, items: items))
        try data.write(to: fileURL, options: .atomic)
    }

    private static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    private static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
