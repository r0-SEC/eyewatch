import Foundation

/// One entry in the library: a locally stored file, a remote stream, or both
/// (a remote stream that has been downloaded for offline viewing).
struct MediaItem: Identifiable, Codable, Equatable {
    var id: UUID
    var title: String
    /// Name of the file inside the app's media folder. Only the *name* is stored,
    /// because the absolute path of the app container can change between launches
    /// and app updates.
    var localFileName: String?
    var remoteURL: URL?
    var addedAt: Date
    /// Last saved playback position, in seconds.
    var lastPosition: Double
    /// Total duration in seconds, once the player has discovered it.
    var duration: Double?
    var lastPlayedAt: Date?

    init(id: UUID = UUID(),
         title: String,
         localFileName: String? = nil,
         remoteURL: URL? = nil,
         addedAt: Date = Date(),
         lastPosition: Double = 0,
         duration: Double? = nil,
         lastPlayedAt: Date? = nil) {
        self.id = id
        self.title = title
        self.localFileName = localFileName
        self.remoteURL = remoteURL
        self.addedAt = addedAt
        self.lastPosition = lastPosition
        self.duration = duration
        self.lastPlayedAt = lastPlayedAt
    }

    private enum CodingKeys: String, CodingKey {
        case id, title, localFileName, remoteURL, addedAt, lastPosition, duration, lastPlayedAt
    }

    /// Fields added in later versions are optional on disk, so an older library
    /// file never becomes unreadable after an app update.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        title = try container.decode(String.self, forKey: .title)
        localFileName = try container.decodeIfPresent(String.self, forKey: .localFileName)
        remoteURL = try container.decodeIfPresent(URL.self, forKey: .remoteURL)
        addedAt = try container.decodeIfPresent(Date.self, forKey: .addedAt) ?? Date()
        lastPosition = try container.decodeIfPresent(Double.self, forKey: .lastPosition) ?? 0
        duration = try container.decodeIfPresent(Double.self, forKey: .duration)
        lastPlayedAt = try container.decodeIfPresent(Date.self, forKey: .lastPlayedAt)
    }

    /// True when a copy of the video is stored on this device.
    var isOffline: Bool { localFileName != nil }

    /// Where playback should start. Near the very beginning or the very end
    /// the video simply starts from 0.
    var resumePosition: Double {
        guard lastPosition >= 5 else { return 0 }
        if let duration, duration > 0, lastPosition >= duration - 10 { return 0 }
        return lastPosition
    }

    /// 0...1 when the item is partly watched, otherwise nil.
    var watchedFraction: Double? {
        guard resumePosition > 0, let duration, duration > 0 else { return nil }
        return min(1, resumePosition / duration)
    }
}
