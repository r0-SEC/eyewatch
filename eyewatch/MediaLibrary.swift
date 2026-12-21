import Foundation
import SwiftUI

enum RemoteAddError: LocalizedError {
    case invalid
    case loopbackWithoutServer

    var errorDescription: String? {
        switch self {
        case .invalid:
            return "Enter a valid http:// or https:// address."
        case .loopbackWithoutServer:
            return "Links starting with 127.0.0.1 or localhost point to the device itself. On an iPhone that is not your PC. Enter your PC's address below (for example 192.168.1.50:11470), then add the link again."
        }
    }
}

enum AppTheme: String, CaseIterable, Identifiable {
    case system, dark, light
    var id: String { rawValue }
    var title: String {
        switch self { case .system: return "System"; case .dark: return "Dark"; case .light: return "Light" }
    }
    var colorScheme: ColorScheme? {
        switch self { case .system: return nil; case .dark: return .dark; case .light: return .light }
    }
}

enum AccentChoice: String, CaseIterable, Identifiable {
    case teal, blue, pink, orange, green
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    var color: Color {
        switch self {
        case .teal: return Color(red: 0.42, green: 0.78, blue: 0.72)
        case .blue: return Color(red: 0.35, green: 0.60, blue: 0.98)
        case .pink: return Color(red: 0.96, green: 0.45, blue: 0.65)
        case .orange: return Color(red: 0.98, green: 0.62, blue: 0.25)
        case .green: return Color(red: 0.45, green: 0.85, blue: 0.45)
        }
    }
}

@MainActor
final class MediaLibrary: ObservableObject {

    // MARK: Library state

    @Published private(set) var items: [MediaItem] = []
    @Published var statusMessage: String?
    @Published private(set) var downloading: Set<UUID> = []
    @Published private(set) var isImporting = false

    // MARK: Subtitles for the video that is currently open

    @Published private(set) var subtitleCues: [SubtitleCue] = []
    @Published private(set) var subtitleFileName: String?
    @Published private(set) var subtitleStatus: String?
    /// Positive values show subtitles later, negative values earlier.
    @Published var subtitleOffset: Double = 0

    // MARK: Subtitle appearance (remembered between launches)

    @Published var subtitleFontSize: Double = 20 {
        didSet { defaults.set(subtitleFontSize, forKey: PreferenceKey.fontSize) }
    }
    @Published var subtitleColor: SubtitleColor = .white {
        didSet { defaults.set(subtitleColor.rawValue, forKey: PreferenceKey.color) }
    }
    @Published var subtitleBackgroundOpacity: Double = 0.68 {
        didSet { defaults.set(subtitleBackgroundOpacity, forKey: PreferenceKey.background) }
    }
    @Published var subtitleBottomPadding: Double = 75 {
        didSet { defaults.set(subtitleBottomPadding, forKey: PreferenceKey.bottomPadding) }
    }

    // MARK: Streaming server (for links that start with 127.0.0.1 / localhost)

    /// Address of the PC that runs the streaming server, e.g. "192.168.1.50:11470".
    @Published var streamingServerText: String = "" {
        didSet { defaults.set(streamingServerText, forKey: PreferenceKey.streamingServer) }
    }

    var streamingServerBase: URL? {
        MediaFileOperations.normalizedServerBase(from: streamingServerText)
    }

    // MARK: App appearance and compatibility (remembered between launches)

    @Published var theme: AppTheme = .dark {
        didSet { defaults.set(theme.rawValue, forKey: PreferenceKey.theme) }
    }
    @Published var accentChoice: AccentChoice = .teal {
        didSet { defaults.set(accentChoice.rawValue, forKey: PreferenceKey.accent) }
    }
    @Published var showHero: Bool = true {
        didSet { defaults.set(showHero, forKey: PreferenceKey.showHero) }
    }
    @Published var showContinueWatching: Bool = true {
        didSet { defaults.set(showContinueWatching, forKey: PreferenceKey.showContinue) }
    }
    @Published var showProgressBars: Bool = true {
        didSet { defaults.set(showProgressBars, forKey: PreferenceKey.showProgress) }
    }
    @Published var compactRows: Bool = false {
        didSet { defaults.set(compactRows, forKey: PreferenceKey.compactRows) }
    }
    /// Ask the streaming server to convert server links to HLS (H.264/AAC) when playing online.
    @Published var convertOnServer: Bool = false {
        didSet { defaults.set(convertOnServer, forKey: PreferenceKey.convertOnServer) }
    }

    // MARK: Storage

    let mediaFolder: URL
    private let store: LibraryStore
    private let defaults: UserDefaults
    private var subtitleOwnerID: UUID?

    private enum PreferenceKey {
        static let fontSize = "subtitle.fontSize"
        static let color = "subtitle.color"
        static let background = "subtitle.backgroundOpacity"
        static let bottomPadding = "subtitle.bottomPadding"
        static let streamingServer = "streamingServer.address"
        static let theme = "app.theme"
        static let accent = "app.accent"
        static let showHero = "app.showHero"
        static let showContinue = "app.showContinueWatching"
        static let showProgress = "app.showProgressBars"
        static let compactRows = "app.compactRows"
        static let convertOnServer = "streamingServer.convertToHLS"
    }

    init(mediaFolder: URL = MediaPaths.defaultMediaFolder,
         indexURL: URL = MediaPaths.defaultIndexURL,
         defaults: UserDefaults = .standard) {
        self.mediaFolder = mediaFolder
        self.store = LibraryStore(fileURL: indexURL)
        self.defaults = defaults
        prepareMediaFolder()
        loadPreferences()
        items = reconciled(store.load())
    }

    // MARK: - Lookup

    /// The stored copy of the video, if it exists on disk.
    func fileURL(for item: MediaItem) -> URL? {
        guard let name = item.localFileName else { return nil }
        let url = mediaFolder.appendingPathComponent(name)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    /// Prefers the offline copy, falls back to the remote stream.
    func playbackURL(for item: MediaItem) -> URL? {
        if let local = fileURL(for: item) { return local }
        guard let remote = item.remoteURL else { return nil }
        if convertOnServer, let base = streamingServerBase,
           let hls = MediaFileOperations.hlsTranscodeURL(for: remote, server: base) {
            return hls
        }
        return resolvedURL(remote)
    }

    /// Links are stored exactly as pasted (with 127.0.0.1). The configured PC address is applied
    /// when playing or downloading, so changing the address later fixes every stored link.
    func resolvedURL(_ url: URL) -> URL {
        guard let base = streamingServerBase else { return url }
        return MediaFileOperations.rewritingLoopback(url, toServer: base)
    }

    // MARK: - Importing local videos

    /// Copies videos picked in the Files app into the app's media folder.
    func importVideos(from sources: [URL]) async {
        guard !sources.isEmpty else { return }
        guard !isImporting else {
            statusMessage = "Another import is still running."
            return
        }
        isImporting = true
        defer { isImporting = false }

        let folder = mediaFolder
        var added = 0
        var failures: [String] = []
        var unsupported: [String] = []

        for source in sources {
            do {
                // Copying a large video can take seconds, so keep it off the main thread.
                let storedName = try await Task.detached(priority: .userInitiated) {
                    try MediaFileOperations.importFile(from: source, into: folder)
                }.value
                let title = MediaFileOperations.title(fromFileName: storedName)
                items.insert(MediaItem(title: title, localFileName: storedName), at: 0)
                added += 1
                if MediaFileOperations.likelyUnsupportedByAVPlayer(storedName) {
                    unsupported.append(storedName)
                }
            } catch {
                failures.append("\(source.lastPathComponent): \(error.localizedDescription)")
            }
        }

        if added > 0 { saveIndex() }

        var message = added == 0 ? "" : (added == 1 ? "Added 1 video to your library." : "Added \(added) videos to your library.")
        if !unsupported.isEmpty {
            message += " Note: iOS's built-in player usually cannot play this format (\(unsupported.joined(separator: ", ")))."
        }
        if !failures.isEmpty {
            message += (message.isEmpty ? "" : "\n") + "Import failed: " + failures.joined(separator: "; ")
        }
        if !message.isEmpty { statusMessage = message.trimmingCharacters(in: .whitespaces) }
    }

    func reportPickerFailure(_ error: Error) {
        if (error as? CocoaError)?.code == .userCancelled { return }
        statusMessage = "Could not open the file picker result: \(error.localizedDescription)"
    }

    // MARK: - Remote streams and downloads

    /// Validates what the user typed and adds it. Loopback links need a configured PC address first.
    @discardableResult
    func addRemoteStream(from text: String, title: String? = nil) throws -> MediaItem {
        guard let url = MediaFileOperations.validatedRemoteURL(from: text) else { throw RemoteAddError.invalid }
        if MediaFileOperations.isLoopbackHost(url.host) && streamingServerBase == nil {
            throw RemoteAddError.loopbackWithoutServer
        }
        return addRemoteURL(url, title: title)
    }

    /// Adds a direct http(s) video URL. Returns the new (or already existing) item.
    @discardableResult
    func addRemoteURL(_ url: URL, title: String? = nil) -> MediaItem {
        if let existing = items.first(where: { $0.remoteURL == url }) { return existing }
        let name: String
        if let cleaned = title?.trimmingCharacters(in: .whitespacesAndNewlines), !cleaned.isEmpty {
            name = cleaned
        } else {
            name = MediaFileOperations.title(forRemoteURL: url)
        }
        let item = MediaItem(title: name, remoteURL: url)
        items.insert(item, at: 0)
        saveIndex()
        return item
    }

    /// Downloads a remote item for offline viewing. Runs in the foreground only.
    func download(_ item: MediaItem) async {
        guard let storedRemote = item.remoteURL, !item.isOffline, !downloading.contains(item.id) else { return }
        let remote = resolvedURL(storedRemote)
        if MediaFileOperations.isLoopbackHost(remote.host) {
            statusMessage = "This link points to the device itself. Enter your PC's address under Settings > Streaming server first."
            return
        }
        downloading.insert(item.id)
        defer { downloading.remove(item.id) }

        let folder = mediaFolder
        do {
            let storedName = try await MediaDownloader.download(from: remote, into: folder)
            if let index = items.firstIndex(where: { $0.id == item.id }) {
                items[index].localFileName = storedName
                saveIndex()
                statusMessage = "Saved “\(items[index].title)” for offline viewing."
            } else {
                // The item was removed while the download was running.
                try? FileManager.default.removeItem(at: folder.appendingPathComponent(storedName))
            }
        } catch {
            statusMessage = "Download failed: \(error.localizedDescription)"
        }
    }

    // MARK: - Removing

    /// Removes the item and its offline copy.
    func delete(_ item: MediaItem) {
        if let url = fileURL(for: item) { try? FileManager.default.removeItem(at: url) }
        items.removeAll { $0.id == item.id }
        if subtitleOwnerID == item.id { clearSubtitles() }
        saveIndex()
    }

    /// Deletes only the offline copy. A remote stream stays in the library; a local-only item is removed.
    func removeDownload(_ item: MediaItem) {
        guard item.remoteURL != nil else {
            delete(item)
            return
        }
        if let url = fileURL(for: item) { try? FileManager.default.removeItem(at: url) }
        if let index = items.firstIndex(where: { $0.id == item.id }) {
            items[index].localFileName = nil
            saveIndex()
        }
    }

    // MARK: - Playback progress

    func updateProgress(for id: UUID, position: Double, duration: Double?) {
        guard position.isFinite, let index = items.firstIndex(where: { $0.id == id }) else { return }
        items[index].lastPosition = max(0, position)
        if let duration, duration.isFinite, duration > 0 { items[index].duration = duration }
        items[index].lastPlayedAt = Date()
        saveIndex()
    }

    // MARK: - Subtitles

    /// Called when a video opens. Subtitles belong to one video, so they are cleared when another one opens.
    func beginPlayback(of item: MediaItem) {
        if subtitleOwnerID != item.id { clearSubtitles() }
        subtitleOwnerID = item.id
    }

    func clearSubtitles() {
        subtitleCues = []
        subtitleFileName = nil
        subtitleStatus = nil
        subtitleOffset = 0
    }

    func importSubtitles(from source: URL) {
        let scoped = source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }
        do {
            let data = try Data(contentsOf: source)
            let cues = SubtitleParser.parse(data: data)
            guard !cues.isEmpty else {
                subtitleStatus = "No subtitle lines were found in “\(source.lastPathComponent)”. Only .srt and .vtt files are supported."
                return
            }
            subtitleCues = cues
            subtitleFileName = source.lastPathComponent
            subtitleStatus = "Loaded \(cues.count) subtitle lines."
        } catch {
            subtitleStatus = "Could not read the subtitle file: \(error.localizedDescription)"
        }
    }

    func reportSubtitlePickerFailure(_ error: Error) {
        if (error as? CocoaError)?.code == .userCancelled { return }
        subtitleStatus = "Could not open the subtitle file: \(error.localizedDescription)"
    }

    // MARK: - Persistence helpers

    private func saveIndex() {
        do {
            try store.save(items)
        } catch {
            statusMessage = "Could not save your library: \(error.localizedDescription)"
        }
    }

    /// Keeps the index consistent with the disk: if an offline file is gone, a stream entry
    /// stays (without the offline copy) and a local-only entry is dropped.
    private func reconciled(_ loaded: [MediaItem]) -> [MediaItem] {
        loaded.compactMap { item -> MediaItem? in
            if let name = item.localFileName {
                let exists = FileManager.default.fileExists(atPath: mediaFolder.appendingPathComponent(name).path)
                if exists { return item }
                guard item.remoteURL != nil else { return nil }
                var copy = item
                copy.localFileName = nil
                return copy
            }
            return item.remoteURL == nil ? nil : item
        }
    }

    private func prepareMediaFolder() {
        try? FileManager.default.createDirectory(at: mediaFolder, withIntermediateDirectories: true)
        // Large videos should not fill up the user's iCloud backup.
        var folder = mediaFolder
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? folder.setResourceValues(values)
    }

    private func loadPreferences() {
        streamingServerText = defaults.string(forKey: PreferenceKey.streamingServer) ?? ""
        if defaults.object(forKey: PreferenceKey.fontSize) != nil {
            subtitleFontSize = min(40, max(14, defaults.double(forKey: PreferenceKey.fontSize)))
        }
        if let raw = defaults.string(forKey: PreferenceKey.color), let color = SubtitleColor(rawValue: raw) {
            subtitleColor = color
        }
        if defaults.object(forKey: PreferenceKey.background) != nil {
            subtitleBackgroundOpacity = min(1, max(0, defaults.double(forKey: PreferenceKey.background)))
        }
        if defaults.object(forKey: PreferenceKey.bottomPadding) != nil {
            subtitleBottomPadding = min(200, max(20, defaults.double(forKey: PreferenceKey.bottomPadding)))
        }
        if let raw = defaults.string(forKey: PreferenceKey.theme), let value = AppTheme(rawValue: raw) { theme = value }
        if let raw = defaults.string(forKey: PreferenceKey.accent), let value = AccentChoice(rawValue: raw) { accentChoice = value }
        if defaults.object(forKey: PreferenceKey.showHero) != nil { showHero = defaults.bool(forKey: PreferenceKey.showHero) }
        if defaults.object(forKey: PreferenceKey.showContinue) != nil { showContinueWatching = defaults.bool(forKey: PreferenceKey.showContinue) }
        if defaults.object(forKey: PreferenceKey.showProgress) != nil { showProgressBars = defaults.bool(forKey: PreferenceKey.showProgress) }
        if defaults.object(forKey: PreferenceKey.compactRows) != nil { compactRows = defaults.bool(forKey: PreferenceKey.compactRows) }
        if defaults.object(forKey: PreferenceKey.convertOnServer) != nil { convertOnServer = defaults.bool(forKey: PreferenceKey.convertOnServer) }
    }
}
