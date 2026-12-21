import AVFoundation
import Foundation

/// Owns one AVPlayer for one playback session and reports progress.
/// Created once per opened video (via `@StateObject`), so leaving and re-entering a
/// screen on top of the player does not restart the video.
final class PlayerModel: ObservableObject {
    let player = AVPlayer()

    @Published private(set) var currentTime: Double = 0
    @Published private(set) var errorMessage: String?

    /// Called every ~10 seconds of playback and when playback is left.
    var onProgress: ((_ position: Double, _ duration: Double?) -> Void)?

    private var timeObserver: Any?
    private var statusObservation: NSKeyValueObservation?
    private var lastReportedPosition: Double = 0
    private let fileName: String?
    private let isServerStream: Bool

    init(url: URL?, startAt: Double, fileName: String?) {
        self.fileName = fileName
        self.isServerStream = url.map { MediaFileOperations.isServerStreamURL($0) } ?? false
        guard let url else {
            errorMessage = "This video is no longer available. Its file is missing and it has no online address."
            return
        }
        if MediaFileOperations.isLoopbackHost(url.host) {
            errorMessage = "This link points to 127.0.0.1, which on an iPhone means the iPhone itself, not your PC.\n\nOpen Settings > Streaming server and enter your PC's address (for example 192.168.1.50:11470). Links keep working after that without being added again."
            return
        }

        Self.activateAudioSession()

        let playerItem = AVPlayerItem(url: url)
        player.replaceCurrentItem(with: playerItem)
        lastReportedPosition = startAt

        statusObservation = playerItem.observe(\.status, options: [.new]) { [weak self] item, _ in
            DispatchQueue.main.async { self?.handleStatus(of: item) }
        }
        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.1, preferredTimescale: 600),
            queue: .main
        ) { [weak self] time in
            self?.handleTick(time)
        }

        if startAt > 0 {
            player.seek(to: CMTime(seconds: startAt, preferredTimescale: 600))
        }
        player.play()
    }

    deinit {
        if let timeObserver { player.removeTimeObserver(timeObserver) }
        statusObservation?.invalidate()
        player.pause()
    }

    func pause() {
        player.pause()
    }

    /// Reports the current position right now (used when the player screen is left).
    func reportProgress() {
        let position = player.currentTime().seconds
        guard position.isFinite, player.currentItem != nil else { return }
        lastReportedPosition = position
        onProgress?(position, knownDuration)
    }

    private var knownDuration: Double? {
        guard let seconds = player.currentItem?.duration.seconds, seconds.isFinite, seconds > 0 else { return nil }
        return seconds
    }

    private func handleTick(_ time: CMTime) {
        let seconds = time.seconds
        guard seconds.isFinite else { return }
        currentTime = seconds
        if abs(seconds - lastReportedPosition) >= 10 { reportProgress() }
    }

    private func handleStatus(of item: AVPlayerItem) {
        guard item.status == .failed else { return }
        var message = "This video can't be played."
        if let reason = item.error?.localizedDescription { message += "\n\(reason)" }
        if isServerStream {
            message += "\n\nThis video comes from a streaming server. Check that the server is running on your PC, that the iPhone is on the same Wi-Fi, and that Local Network access is allowed for eyewatch (iPhone Settings > eyewatch). Videos from such servers are often MKV or use AC3/DTS sound, which the built-in iOS player cannot play. Try Settings > Compatibility > Convert video on the PC (HLS)."
        } else if MediaFileOperations.likelyUnsupportedByAVPlayer(fileName) {
            message += "\n\nThis file format (MKV, AVI, WebM and similar) is usually not supported by the built-in iOS player. Converting the video to MP4 (H.264/HEVC) usually fixes it."
        }
        errorMessage = message
    }

    private static func activateAudioSession() {
        // Without the .playback category the video is silent when the ring/silent switch is on.
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .moviePlayback)
        try? session.setActive(true)
    }
}
