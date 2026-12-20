import SwiftUI

/// One timed line (or lines) of subtitle text. Times are in seconds.
struct SubtitleCue: Identifiable, Equatable {
    let id: Int
    let start: Double
    let end: Double
    let text: String
}

enum SubtitleColor: String, CaseIterable, Identifiable {
    case white, yellow, cyan

    var id: String { rawValue }

    var color: Color {
        switch self {
        case .white: return .white
        case .yellow: return .yellow
        case .cyan: return .cyan
        }
    }
}

/// Decides which cues are visible at a given playback time.
enum SubtitleTimeline {
    /// - Parameter offset: positive values show subtitles *later*, negative values *earlier*.
    /// - Returns: the text of every cue that is active (overlapping cues are joined), or nil.
    static func text(at playbackTime: Double, offset: Double, in cues: [SubtitleCue]) -> String? {
        let time = playbackTime - offset
        let active = cues.filter { $0.start <= time && time < $0.end }
        guard !active.isEmpty else { return nil }
        return active.map { $0.text }.joined(separator: "\n")
    }
}
