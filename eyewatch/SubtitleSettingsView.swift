import SwiftUI
import UniformTypeIdentifiers

struct SubtitleSettingsView: View {
    @EnvironmentObject private var library: MediaLibrary
    @Environment(\.dismiss) private var dismiss
    /// Importing only makes sense while a video is open. The Settings tab shows appearance only.
    let showsImport: Bool
    @State private var showImporter = false

    private static var subtitleTypes: [UTType] {
        // .srt and .vtt have no system-declared type on iOS, so accept any file and validate by parsing.
        [UTType(filenameExtension: "srt"), UTType(filenameExtension: "vtt"), .plainText, .data].compactMap { $0 }
    }

    var body: some View {
        Form {
            if showsImport {
                Section("Subtitle file") {
                    Button("Import .srt or .vtt file") { showImporter = true }
                    Text(library.subtitleFileName ?? "No external subtitles loaded")
                        .font(.caption).foregroundColor(.secondary)
                    if let status = library.subtitleStatus {
                        Text(status).font(.caption).foregroundColor(.secondary)
                    }
                    if library.subtitleFileName != nil {
                        Button("Remove subtitles", role: .destructive) { library.clearSubtitles() }
                    }
                }
                Section("Timing") {
                    HStack {
                        Text("Offset")
                        Spacer()
                        Text(String(format: "%+.1f s", library.subtitleOffset)).monospacedDigit()
                    }
                    Slider(value: $library.subtitleOffset, in: -30...30, step: 0.1)
                    Text("Positive values show subtitles later; negative values show them earlier.")
                        .font(.caption).foregroundColor(.secondary)
                    Button("Reset offset") { library.subtitleOffset = 0 }
                        .disabled(library.subtitleOffset == 0)
                }
            }
            Section("Appearance") {
                VStack(alignment: .leading) {
                    Text("Text size: \(Int(library.subtitleFontSize)) pt")
                    Slider(value: $library.subtitleFontSize, in: 14...40, step: 1)
                }
                Picker("Text color", selection: $library.subtitleColor) {
                    ForEach(SubtitleColor.allCases) { color in
                        Text(color.rawValue.capitalized).tag(color)
                    }
                }
                VStack(alignment: .leading) {
                    Text("Background: \(Int(library.subtitleBackgroundOpacity * 100))%")
                    Slider(value: $library.subtitleBackgroundOpacity, in: 0...1, step: 0.05)
                }
                VStack(alignment: .leading) {
                    Text("Distance from bottom: \(Int(library.subtitleBottomPadding)) pt")
                    Slider(value: $library.subtitleBottomPadding, in: 20...200, step: 5)
                }
            }
            Section {
                Text("SRT and WebVTT subtitles are shown as an overlay. Embedded subtitle tracks and ASS/SSA styling are not supported yet.")
                    .font(.caption).foregroundColor(.secondary)
            }
        }
        .navigationTitle("Subtitles")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") { dismiss() }
            }
        }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: Self.subtitleTypes) { result in
            switch result {
            case .success(let url): library.importSubtitles(from: url)
            case .failure(let error): library.reportSubtitlePickerFailure(error)
            }
        }
    }
}
