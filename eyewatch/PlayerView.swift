import SwiftUI
import AVKit

struct PlayerView: View {
    @EnvironmentObject private var library: MediaLibrary
    @StateObject private var model: PlayerModel
    @State private var showSubtitleSettings = false
    let item: MediaItem

    init(item: MediaItem, url: URL?) {
        self.item = item
        _model = StateObject(wrappedValue: PlayerModel(
            url: url,
            startAt: item.resumePosition,
            fileName: item.localFileName ?? url?.lastPathComponent
        ))
    }

    private var subtitleText: String? {
        SubtitleTimeline.text(at: model.currentTime, offset: library.subtitleOffset, in: library.subtitleCues)
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let message = model.errorMessage {
                errorView(message)
            } else {
                PlayerSurface(
                    player: model.player,
                    overlay: SubtitleOverlay(
                        text: subtitleText,
                        fontSize: library.subtitleFontSize,
                        color: library.subtitleColor.color,
                        backgroundOpacity: library.subtitleBackgroundOpacity,
                        bottomPadding: library.subtitleBottomPadding
                    )
                )
                .ignoresSafeArea(edges: .bottom)
            }
        }
        .navigationTitle(item.title)
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarHidden(false)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button { showSubtitleSettings = true } label: { Image(systemName: "captions.bubble") }
                    .accessibilityLabel("Subtitles")
            }
        }
        .sheet(isPresented: $showSubtitleSettings) {
            // A sheet (not a pushed screen) keeps the player alive and visible while subtitles are adjusted.
            NavigationView { SubtitleSettingsView(showsImport: true) }
                .presentationDetents([.medium, .large])
        }
        .onAppear {
            library.beginPlayback(of: item)
            let itemID = item.id
            let library = self.library
            model.onProgress = { position, duration in
                library.updateProgress(for: itemID, position: position, duration: duration)
            }
        }
        .onDisappear {
            model.reportProgress()
            model.pause()
        }
    }

    private func errorView(_ message: String) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 40))
                .foregroundColor(.orange)
            Text("Can't play this video").font(.headline)
            Text(message)
                .font(.footnote)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(28)
    }
}

/// Subtitle text drawn over the video.
struct SubtitleOverlay: View {
    let text: String?
    let fontSize: Double
    let color: Color
    let backgroundOpacity: Double
    let bottomPadding: Double

    var body: some View {
        VStack {
            Spacer()
            if let text {
                Text(text)
                    .font(.system(size: fontSize, weight: .semibold))
                    .foregroundColor(color)
                    .multilineTextAlignment(.center)
                    .shadow(color: .black, radius: 2)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .background(Color.black.opacity(backgroundOpacity))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .padding(.horizontal, 24)
            }
        }
        .padding(.bottom, bottomPadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .allowsHitTesting(false)
    }
}

/// AVPlayerViewController with a SwiftUI overlay placed in its `contentOverlayView`.
/// That view sits above the video and below the playback controls, and it stays
/// visible in the system's full-screen mode (a plain SwiftUI ZStack overlay would not).
struct PlayerSurface<Overlay: View>: UIViewControllerRepresentable {
    let player: AVPlayer
    let overlay: Overlay

    final class Coordinator {
        var host: UIHostingController<Overlay>?
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        controller.player = player
        controller.videoGravity = .resizeAspect

        let host = UIHostingController(rootView: overlay)
        host.view.backgroundColor = .clear
        host.view.isUserInteractionEnabled = false
        host.view.translatesAutoresizingMaskIntoConstraints = false
        if let container = controller.contentOverlayView {
            container.addSubview(host.view)
            NSLayoutConstraint.activate([
                host.view.leadingAnchor.constraint(equalTo: container.leadingAnchor),
                host.view.trailingAnchor.constraint(equalTo: container.trailingAnchor),
                host.view.topAnchor.constraint(equalTo: container.topAnchor),
                host.view.bottomAnchor.constraint(equalTo: container.bottomAnchor)
            ])
        }
        context.coordinator.host = host
        return controller
    }

    func updateUIViewController(_ controller: AVPlayerViewController, context: Context) {
        context.coordinator.host?.rootView = overlay
    }
}
