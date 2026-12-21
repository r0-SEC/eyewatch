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
        if let stream = serverStreamParts(url) {
            return "Stream \(stream.hash.prefix(8)) · file \(stream.fileIndex)"
        }
        let last = url.deletingPathExtension().lastPathComponent
        if last.isEmpty || last == "/" { return url.host ?? "Online video" }
        return last
    }

    // MARK: - Streaming-server links (for example Stremio: http://127.0.0.1:11470/<40-hex>/<file>)

    /// True for addresses that mean "this very device": on an iPhone they never reach your PC.
    static func isLoopbackHost(_ host: String?) -> Bool {
        guard let host = host?.lowercased() else { return false }
        if host == "localhost" || host == "::1" || host == "[::1]" || host == "0.0.0.0" { return true }
        return host.range(of: "^127(\\.[0-9]{1,3}){3}$", options: .regularExpression) != nil
    }

    /// Turns what the user typed ("192.168.1.50", "192.168.1.50:11470", "http://pc.local:11470/")
    /// into a base URL. Rejects loopback addresses, since those cannot work from a phone.
    static func normalizedServerBase(from text: String) -> URL? {
        var trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if !trimmed.contains("://") { trimmed = "http://" + trimmed }
        guard var components = URLComponents(string: trimmed),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = components.host, !host.isEmpty,
              !isLoopbackHost(host) else { return nil }
        if components.port == nil && scheme == "http" { components.port = 11470 }
        components.scheme = scheme
        components.user = nil          // never keep credentials inside a stored URL
        components.password = nil
        components.path = ""
        components.query = nil
        components.fragment = nil
        return components.url
    }

    /// Replaces a loopback host (127.0.0.1, localhost) by the configured server, keeping path and query.
    static func rewritingLoopback(_ url: URL, toServer base: URL) -> URL {
        guard isLoopbackHost(url.host),
              let baseHost = base.host,
              var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url }
        components.scheme = base.scheme
        components.host = baseHost
        components.port = base.port
        return components.url ?? url
    }

    /// Recognises the "/<40 hex characters>/<number>" shape used by torrent streaming servers.
    private static func serverStreamParts(_ url: URL) -> (hash: String, fileIndex: String)? {
        let parts = url.path.split(separator: "/").map { String($0) }
        guard parts.count == 2,
              parts[0].count == 40, parts[0].allSatisfy({ $0.isHexDigit }),
              !parts[1].isEmpty, parts[1].unicodeScalars.allSatisfy({ $0.value >= 48 && $0.value <= 57 })
        else { return nil }
        return (hash: parts[0], fileIndex: parts[1])
    }

    /// Builds a link that asks the streaming server to convert the video to HLS (H.264 + AAC),
    /// which the iOS player can play even when the source is MKV or has AC3/DTS sound.
    /// Only for server links ("/<40 hex>/<number>") that are loopback or already point at `base`.
    /// The server fetches the source itself, so the inner link always uses 127.0.0.1.
    /// NOTE: the endpoint shape (/hlsv2/<id>/master.m3u8?mediaURL=...) follows Stremio's server
    /// and has not been verified against a real server yet.
    static func hlsTranscodeURL(for original: URL, server base: URL) -> URL? {
        guard let stream = serverStreamParts(original),
              isLoopbackHost(original.host) || original.host == base.host,
              var out = URLComponents(url: base, resolvingAgainstBaseURL: false) else { return nil }
        var inner = "http://127.0.0.1:\(base.port ?? 11470)/\(stream.hash)/\(stream.fileIndex)"
        if let query = original.query, !query.isEmpty { inner += "?" + query }
        let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        guard let encoded = inner.addingPercentEncoding(withAllowedCharacters: unreserved) else { return nil }
        out.path = "/hlsv2/\(stream.hash)/master.m3u8"
        out.percentEncodedQuery = "mediaURL=\(encoded)&videoCodecs=h264&audioCodecs=aac&maxAudioChannels=2"
        return out.url
    }

    static func isServerStreamURL(_ url: URL) -> Bool {
        serverStreamParts(url) != nil || url.port == 11470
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

/// Checks that a streaming server answers, without following redirects to other sites.
enum StreamingServerTester {

    private final class NoRedirect: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession,
                        task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest,
                        completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    /// - Returns: a short message for the user. Any HTTP answer counts as "reachable".
    static func test(base: URL) async -> String {
        var request = URLRequest(url: base)
        request.timeoutInterval = 6
        let target = "\(base.host ?? "server"):\(base.port.map { String($0) } ?? "")"
        do {
            let (_, response) = try await URLSession.shared.data(for: request, delegate: NoRedirect())
            if let http = response as? HTTPURLResponse {
                return "Reached \(target). The server answered (HTTP \(http.statusCode))."
            }
            return "Reached \(target)."
        } catch let error as URLError where error.code == .timedOut {
            return "No answer from \(target). Check that the PC address is right, Stremio is running, and the Windows firewall allows it on private networks."
        } catch let error as URLError where error.code == .notConnectedToInternet {
            return "Could not reach \(target). If iOS asked for Local Network access and you declined, allow it in iPhone Settings > eyewatch. Also check that the iPhone is on the same Wi-Fi as the PC."
        } catch {
            return "Could not connect to \(target): \(error.localizedDescription)"
        }
    }
}
