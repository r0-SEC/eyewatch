import XCTest
@testable import eyewatch

final class SubtitleParserTests: XCTestCase {

    // MARK: SRT

    func testParsesBasicSRTWithCRLFLineEndings() {
        let srt = "1\r\n00:00:01,000 --> 00:00:02,500\r\nHello\r\n\r\n2\r\n00:00:03,000 --> 00:00:04,000\r\nWorld\r\n"
        let cues = SubtitleParser.parse(srt)
        XCTAssertEqual(cues.count, 2)
        XCTAssertEqual(cues[0].start, 1.0, accuracy: 0.001)
        XCTAssertEqual(cues[0].end, 2.5, accuracy: 0.001)
        XCTAssertEqual(cues[0].text, "Hello")
        XCTAssertEqual(cues[1].text, "World")
    }

    func testParsesSRTWithLFAndWithoutCueNumbers() {
        let srt = "00:00:01,000 --> 00:00:02,000\nNo index here\n\n00:00:05,000 --> 00:00:06,000\nStill fine\n"
        let cues = SubtitleParser.parse(srt)
        XCTAssertEqual(cues.map { $0.text }, ["No index here", "Still fine"])
    }

    func testIgnoresPositionSettingsAfterEndTimestamp() {
        let srt = "1\n00:00:01,000 --> 00:00:02,000  X1:100 X2:300 Y1:50 Y2:80\nPositioned\n"
        let cues = SubtitleParser.parse(srt)
        XCTAssertEqual(cues.count, 1)
        XCTAssertEqual(cues[0].end, 2.0, accuracy: 0.001)
        XCTAssertEqual(cues[0].text, "Positioned")
    }

    func testKeepsMultiLineCueText() {
        let srt = "1\n00:00:01,000 --> 00:00:03,000\nLine one\nLine two\n"
        XCTAssertEqual(SubtitleParser.parse(srt).first?.text, "Line one\nLine two")
    }

    func testAcceptsDecimalPointAndDecimalComma() {
        let srt = "00:00:01.500 --> 00:00:02,250\nMixed\n"
        let cue = SubtitleParser.parse(srt).first
        XCTAssertEqual(cue?.start ?? -1, 1.5, accuracy: 0.001)
        XCTAssertEqual(cue?.end ?? -1, 2.25, accuracy: 0.001)
    }

    func testSurvivesMissingBlankLineBetweenCues() {
        let srt = "1\n00:00:01,000 --> 00:00:02,000\nFirst\n2\n00:00:03,000 --> 00:00:04,000\nSecond\n"
        let cues = SubtitleParser.parse(srt)
        XCTAssertEqual(cues.map { $0.text }, ["First", "Second"])
    }

    func testMalformedInputDoesNotCrashAndKeepsValidCues() {
        let junk = """
        garbage
        1
        00:00:xx,000 --> 00:00:02,000
        broken timestamp

        2
        00:00:05,000 --> 00:00:04,000
        end before start

        3
        --> 
        no times

        4
        00:00:10,000 --> 00:00:11,000
        The only valid one
        """
        let cues = SubtitleParser.parse(junk)
        XCTAssertEqual(cues.count, 1)
        XCTAssertEqual(cues[0].text, "The only valid one")
    }

    func testEmptyAndWhitespaceInput() {
        XCTAssertTrue(SubtitleParser.parse("").isEmpty)
        XCTAssertTrue(SubtitleParser.parse("\n\n   \n").isEmpty)
    }

    func testCuesAreSortedByStartTime() {
        let srt = "1\n00:00:09,000 --> 00:00:10,000\nLater\n\n2\n00:00:01,000 --> 00:00:02,000\nEarlier\n"
        XCTAssertEqual(SubtitleParser.parse(srt).map { $0.text }, ["Earlier", "Later"])
    }

    func testStripsByteOrderMark() {
        let srt = "\u{FEFF}1\n00:00:01,000 --> 00:00:02,000\nBOM\n"
        XCTAssertEqual(SubtitleParser.parse(srt).first?.text, "BOM")
    }

    // MARK: WebVTT

    func testParsesWebVTTWithHeaderNotesIdentifiersAndSettings() {
        let vtt = """
        WEBVTT - sample file

        NOTE This is a comment
        that spans two lines

        STYLE
        ::cue { color: yellow }

        intro
        00:01.000 --> 00:03.500 align:start position:10%
        Short timestamp

        00:00:05.000 --> 00:00:06.000
        Long timestamp
        """
        let cues = SubtitleParser.parse(vtt)
        XCTAssertEqual(cues.count, 2)
        XCTAssertEqual(cues[0].start, 1.0, accuracy: 0.001)
        XCTAssertEqual(cues[0].end, 3.5, accuracy: 0.001)
        XCTAssertEqual(cues[0].text, "Short timestamp")
        XCTAssertEqual(cues[1].text, "Long timestamp")
    }

    func testRemovesWebVTTInlineTags() {
        let vtt = "WEBVTT\n\n00:00:01.000 --> 00:00:04.000\n<v Roger>Hello <c.yellow>there</c> <00:00:02.000>friend\n"
        XCTAssertEqual(SubtitleParser.parse(vtt).first?.text, "Hello there friend")
    }

    // MARK: Markup and text

    func testRemovesCommonMarkupButKeepsWords() {
        let srt = "1\n00:00:01,000 --> 00:00:02,000\n<i>Italic</i> <b>bold</b> <font color=\"#ff0000\">red</font> {\\an8}top\n"
        XCTAssertEqual(SubtitleParser.parse(srt).first?.text, "Italic bold red top")
    }

    func testKeepsPlainAngleBracketsAndDecodesEntities() {
        XCTAssertEqual(SubtitleParser.sanitize("if x < y > z"), "if x < y > z")
        XCTAssertEqual(SubtitleParser.sanitize("Tom &amp; Jerry &lt;3"), "Tom & Jerry <3")
        XCTAssertEqual(SubtitleParser.sanitize("&amp;lt;"), "&lt;")
    }

    func testPreservesUkrainianText() {
        let srt = "1\n00:00:01,000 --> 00:00:02,000\nПривіт, світе! Їжак, є, ґанок.\n"
        XCTAssertEqual(SubtitleParser.parse(srt).first?.text, "Привіт, світе! Їжак, є, ґанок.")
    }

    // MARK: Timestamps

    func testTimestampConversion() {
        XCTAssertEqual(SubtitleParser.timestamp("01:02:03,500") ?? -1, 3723.5, accuracy: 0.001)
        XCTAssertEqual(SubtitleParser.timestamp("01:02:03.500") ?? -1, 3723.5, accuracy: 0.001)
        XCTAssertEqual(SubtitleParser.timestamp("02:03.250") ?? -1, 123.25, accuracy: 0.001)
        XCTAssertEqual(SubtitleParser.timestamp("00:00:01") ?? -1, 1.0, accuracy: 0.001)
        XCTAssertEqual(SubtitleParser.timestamp(" 00:00:07,000 ") ?? -1, 7.0, accuracy: 0.001)
    }

    func testInvalidTimestampsAreRejected() {
        XCTAssertNil(SubtitleParser.timestamp(""))
        XCTAssertNil(SubtitleParser.timestamp("aa:bb:cc"))
        XCTAssertNil(SubtitleParser.timestamp("12"))
        XCTAssertNil(SubtitleParser.timestamp("00:00:nan"))
        XCTAssertNil(SubtitleParser.timestamp("00:00:1.2.3"))
        XCTAssertNil(SubtitleParser.timestamp("00:-1:00"))
    }

    // MARK: Decoding

    func testDecodesUTF8WithAndWithoutBOM() {
        let text = "Привіт"
        XCTAssertEqual(SubtitleTextDecoder.decode(Data(text.utf8)), text)
        XCTAssertEqual(SubtitleTextDecoder.decode(Data([0xEF, 0xBB, 0xBF] + Array(text.utf8))), text)
    }

    func testDecodesUTF16WithBOM() throws {
        let text = "Привіт, світе"
        var data = Data([0xFF, 0xFE])
        data.append(try XCTUnwrap(text.data(using: .utf16LittleEndian)))
        XCTAssertEqual(SubtitleTextDecoder.decode(data), text)
    }

    func testDecodesWindows1251Cyrillic() throws {
        let text = "Привіт, світе! Їжак і ґанок."
        let data = try XCTUnwrap(text.data(using: .windowsCP1251))
        XCTAssertNil(String(data: data, encoding: .utf8), "test data must not be valid UTF-8")
        XCTAssertEqual(SubtitleTextDecoder.decode(data), text)
    }

    func testDecodesWindows1252WesternText() throws {
        let text = "Café déjà vu"
        let data = try XCTUnwrap(text.data(using: .windowsCP1252))
        XCTAssertEqual(SubtitleTextDecoder.decode(data), text)
    }

    func testParseDataEndToEndWithLegacyEncoding() throws {
        let srt = "1\r\n00:00:01,000 --> 00:00:02,000\r\nДоброго вечора\r\n"
        let data = try XCTUnwrap(srt.data(using: .windowsCP1251))
        XCTAssertEqual(SubtitleParser.parse(data: data).first?.text, "Доброго вечора")
    }

    // MARK: Timeline and offset

    func testPositiveOffsetShowsSubtitlesLater() {
        let cues = [SubtitleCue(id: 0, start: 10, end: 12, text: "Hi")]
        XCTAssertEqual(SubtitleTimeline.text(at: 10.5, offset: 0, in: cues), "Hi")
        XCTAssertNil(SubtitleTimeline.text(at: 10.5, offset: 2, in: cues), "with +2 s the cue must not appear yet")
        XCTAssertEqual(SubtitleTimeline.text(at: 12.5, offset: 2, in: cues), "Hi")
    }

    func testNegativeOffsetShowsSubtitlesEarlier() {
        let cues = [SubtitleCue(id: 0, start: 10, end: 12, text: "Hi")]
        XCTAssertEqual(SubtitleTimeline.text(at: 8.5, offset: -2, in: cues), "Hi")
    }

    func testCueEndIsExclusiveAndOverlapsAreJoined() {
        let cues = [
            SubtitleCue(id: 0, start: 1, end: 2, text: "A"),
            SubtitleCue(id: 1, start: 2, end: 3, text: "B"),
            SubtitleCue(id: 2, start: 2.5, end: 4, text: "C")
        ]
        XCTAssertEqual(SubtitleTimeline.text(at: 1.5, offset: 0, in: cues), "A")
        XCTAssertEqual(SubtitleTimeline.text(at: 2.0, offset: 0, in: cues), "B")
        XCTAssertEqual(SubtitleTimeline.text(at: 2.7, offset: 0, in: cues), "B\nC")
        XCTAssertNil(SubtitleTimeline.text(at: 4.0, offset: 0, in: cues))
    }
}
