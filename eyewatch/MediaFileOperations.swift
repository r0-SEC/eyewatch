import Foundation

/// Default on-disk locations. Kept separate from `MediaLibrary` so tests can use temporary folders.
enum MediaPaths {
    static var defaultMediaFolder: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("eyewatch-media", isDirectory: true)
    }

    static var defaultIndexURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("eyewatch", isDirectory: true)
            .appendingPathComponent("library.json")
    }
}

enum MediaDownloadError: LocalizedError {
    case badStatus(Int)
    case notMedia(String)
    case noFile

    var errorDescription: String? {
        switch self {
        case .badStatus(let code):
            return "The server answered with HTTP \(code)."
        case .notMedia(let mime) where mime.contains("mpegurl"):
            return "This is an HLS playlist. It can be streamed, but not saved as a single file."
        case .notMedia(let mime):
            return "The link does not point to a video file (the server sent \(mime))."
        case .noFile:
            return "The server did not return a file."
        }
    }
}

/// Pure file-system and URL helpers (no UI, no shared state).
enum MediaFileOperations {

    static let videoExtensions: Set<String> = ["mp4", "m4v", "mov", "mkv", "avi", "webm", "ts", "mpg", "mpeg", "3gp"]

    /// Containers that iOS's built-in player usually cannot open.
    private static let usuallyUnsupported: Set<String> = ["mkv", "avi", "webm", "wmv", "flv"]

    static func likelyUnsupportedByAVPlayer(_ fileName: String?) -> Bool {
        guard let fileName else { return false }
        return usuallyUnsupported.contains((fileName as NSString).pathExtension.lowercased())
    }

    // MARK: - File names

    /// Turns arbitrary text (for example the last component of a URL) into one safe file name.
    static func sanitizedFileName(_ raw: String, fallback: String = "video") -> String {
        let forbidden = CharacterSet(charactersIn: "/\\:*?\"<>|")
            .union(.controlCharacters)
            .union(.newlines)
        var name = raw.components(separatedBy: forbidden).joined(separator: "_")
        name = name.trimmingCharacters(in: .whitespaces)
        while name.hasPrefix(".") { name.removeFirst() }

        let maxLength = 120
        if name.count > maxLength {
            let ext = (name as NSString).pathExtension
            let base = (name as NSString).deletingPathExtension
            let room = max(1, maxLength - ext.count - 1)
            let shortBase = String(base.prefix(room))
            name = ext.isEmpty ? shortBase : shortBase + "." + ext
        }
        return name.isEmpty ? fallback : name
    }

    /// A destination in `folder` that does not exist yet: "Movie.mp4", "Movie 2.mp4", "Movie 3.mp4", ...
    static func uniqueDestination(for fileName: String, in folder: URL) -> URL {
        let base = (fileName as NSString).deletingPathExtension
        let ext = (fileName as NSString).pathExtension
        var candidate = folder.appendingPathComponent(fileName)
        var number = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            let numbered = ext.isEmpty ? "\(base) \(number)" : "\(base) \(number).\(ext)"
            candidate = folder.appendingPathComponent(numbered)
            number += 1
        }
        return candidate
    }

    static func title(fromFileName fileName: String) -> String {
        let base = (fileName as NSString).deletingPathExtension
        return base.isEmpty ? fileName : base
    }

    // MARK: - Local import

    /// Copies a file chosen in the Files picker into `folder` and returns the stored file name.
    /// Blocking: call it off the main thread for large videos.
    static func importFile(from source: URL, into folder: URL) throws -> String {
        let scoped = source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }

        let destination = uniqueDestination(for: sanitizedFileName(source.lastPathComponent), in: folder)
        do {
            try FileManager.default.copyItem(at: source, to: destination)
        } catch {
            try? FileManager.default.removeItem(at: destination)   // never leave a half-copied file behind
            throw error
        }
        return destination.lastPathComponent
    }

    // MARK: - Remote URLs

    /// Accepts only well-formed http(s) URLs with a host.
    static func validatedRemoteURL(from text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = url.host, !host.isEmpty else { return nil }
        return url
    }

    static func title(forRemoteURL url: URL) -> String {
        let last = url.deletingPathExtension().lastPathComponent
        if last.isEmpty || last == "/" { return url.host ?? "Online video" }
        return last
    }

    static func isNonMediaMimeType(_ mimeType: String) -> Bool {
        let mime = mimeType.lowercased()
        return mime.hasPrefix("text/") || mime.contains("html") || mime.contains("json")
            || mime.contains("xml") || mime.contains("mpegurl")
    }

    /// Checks the HTTP status and content type of a download. Returns the MIME type if known.
    static func validate(response: URLResponse?) throws -> String? {
        guard let http = response as? HTTPURLResponse else { return nil }
        guard (200..<300).contains(http.statusCode) else { throw MediaDownloadError.badStatus(http.statusCode) }
        let mime = http.mimeType?.lowercased()
        if let mime, isNonMediaMimeType(mime) { throw MediaDownloadError.notMedia(mime) }
        return mime
    }

    /// File name for a downloaded video. The player needs a sensible extension to recognise a local file.
    static func downloadFileName(for remote: URL, mimeType: String?) -> String {
        let component = remote.lastPathComponent == "/" ? "" : remote.lastPathComponent
        let last = sanitizedFileName(component, fallback: "video")
        let ext = (last as NSString).pathExtension.lowercased()
        if videoExtensions.contains(ext) { return last }
        return last + "." + fileExtension(forMimeType: mimeType)
    }

    static func fileExtension(forMimeType mimeType: String?) -> String {
        switch mimeType?.lowercased() {
        case "video/quicktime": return "mov"
        case "video/x-m4v": return "m4v"
        case "video/mpeg": return "mpg"
        case "video/webm": return "webm"
        case "video/x-matroska": return "mkv"
        default: return "mp4"
        }
    }
}

/// Downloads a direct http(s) video URL into the media folder.
enum MediaDownloader {

    /// - Returns: the stored file name inside `folder`.
    static func download(from remote: URL, into folder: URL) async throws -> String {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<String, Error>) in
            let task = URLSession.shared.downloadTask(with: remote) { temporaryURL, response, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                guard let temporaryURL else {
                    continuation.resume(throwing: MediaDownloadError.noFile)
                    return
                }
                do {
                    let mime = try MediaFileOperations.validate(response: response)
                    let name = MediaFileOperations.downloadFileName(for: remote, mimeType: mime)
                    let destination = MediaFileOperations.uniqueDestination(for: name, in: folder)
                    // The temporary file is deleted as soon as this handler returns,
                    // so it must be moved right here, synchronously.
                    try FileManager.default.moveItem(at: temporaryURL, to: destination)
                    continuation.resume(returning: destination.lastPathComponent)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
            task.resume()
        }
    }
}
