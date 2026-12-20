import XCTest
@testable import eyewatch

final class MediaFileOperationsTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("eyewatch-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
    }

    // MARK: File names

    func testSanitizedFileNameRemovesPathSeparatorsAndTraversal() {
        let name = MediaFileOperations.sanitizedFileName("../../etc/passwd")
        XCTAssertFalse(name.contains("/"))
        XCTAssertFalse(name.hasPrefix("."))
        XCTAssertEqual(MediaFileOperations.sanitizedFileName("a:b*c?.mp4"), "a_b_c_.mp4")
    }

    func testSanitizedFileNameFallbackAndLength() {
        XCTAssertEqual(MediaFileOperations.sanitizedFileName("   "), "video")
        XCTAssertEqual(MediaFileOperations.sanitizedFileName("...", fallback: "x"), "x")
        let long = String(repeating: "a", count: 300) + ".mp4"
        let result = MediaFileOperations.sanitizedFileName(long)
        XCTAssertLessThanOrEqual(result.count, 120)
        XCTAssertTrue(result.hasSuffix(".mp4"))
    }

    func testSanitizedFileNameKeepsUkrainianLetters() {
        XCTAssertEqual(MediaFileOperations.sanitizedFileName("Тіні забутих предків.mp4"), "Тіні забутих предків.mp4")
    }

    func testUniqueDestinationNumbersDuplicates() throws {
        try Data().write(to: folder.appendingPathComponent("Movie.mp4"))
        XCTAssertEqual(MediaFileOperations.uniqueDestination(for: "Movie.mp4", in: folder).lastPathComponent, "Movie 2.mp4")
        try Data().write(to: folder.appendingPathComponent("Movie 2.mp4"))
        XCTAssertEqual(MediaFileOperations.uniqueDestination(for: "Movie.mp4", in: folder).lastPathComponent, "Movie 3.mp4")
        XCTAssertEqual(MediaFileOperations.uniqueDestination(for: "Other.mp4", in: folder).lastPathComponent, "Other.mp4")
    }

    // MARK: Import

    func testImportFileCopiesAndNeverOverwritesExistingFiles() throws {
        let sourceFolder = folder.appendingPathComponent("source")
        let mediaFolder = folder.appendingPathComponent("media")
        try FileManager.default.createDirectory(at: sourceFolder, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: mediaFolder, withIntermediateDirectories: true)
        let source = sourceFolder.appendingPathComponent("Film.mp4")
        try Data("first".utf8).write(to: source)

        let first = try MediaFileOperations.importFile(from: source, into: mediaFolder)
        try Data("second".utf8).write(to: source)
        let second = try MediaFileOperations.importFile(from: source, into: mediaFolder)

        XCTAssertEqual(first, "Film.mp4")
        XCTAssertEqual(second, "Film 2.mp4")
        XCTAssertEqual(try String(contentsOf: mediaFolder.appendingPathComponent(first), encoding: .utf8), "first")
        XCTAssertEqual(try String(contentsOf: mediaFolder.appendingPathComponent(second), encoding: .utf8), "second")
        XCTAssertTrue(FileManager.default.fileExists(atPath: source.path), "the original must stay untouched")
    }

    func testImportFileFailsCleanlyForMissingSource() {
        let missing = folder.appendingPathComponent("nope.mp4")
        XCTAssertThrowsError(try MediaFileOperations.importFile(from: missing, into: folder))
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appendingPathComponent("nope.mp4").path))
    }

    // MARK: Remote URLs and downloads

    func testValidatedRemoteURL() {
        XCTAssertNotNil(MediaFileOperations.validatedRemoteURL(from: " https://example.com/a.mp4 "))
        XCTAssertNotNil(MediaFileOperations.validatedRemoteURL(from: "http://192.168.1.20:11470/stream"))
        XCTAssertNil(MediaFileOperations.validatedRemoteURL(from: "ftp://example.com/a.mp4"))
        XCTAssertNil(MediaFileOperations.validatedRemoteURL(from: "file:///etc/passwd"))
        XCTAssertNil(MediaFileOperations.validatedRemoteURL(from: "javascript:alert(1)"))
        XCTAssertNil(MediaFileOperations.validatedRemoteURL(from: "https://"))
        XCTAssertNil(MediaFileOperations.validatedRemoteURL(from: "not a url"))
        XCTAssertNil(MediaFileOperations.validatedRemoteURL(from: ""))
    }

    func testRemoteTitle() throws {
        XCTAssertEqual(MediaFileOperations.title(forRemoteURL: try XCTUnwrap(URL(string: "https://x.org/movies/Big%20Film.mp4"))), "Big Film")
        XCTAssertEqual(MediaFileOperations.title(forRemoteURL: try XCTUnwrap(URL(string: "https://example.com/"))), "example.com")
    }

    func testDownloadFileNameAlwaysHasPlayableExtension() throws {
        let withExt = try XCTUnwrap(URL(string: "https://x.org/a/clip.MP4?token=1"))
        XCTAssertEqual(MediaFileOperations.downloadFileName(for: withExt, mimeType: nil), "clip.MP4")
        let noExt = try XCTUnwrap(URL(string: "https://x.org/stream/12345"))
        XCTAssertEqual(MediaFileOperations.downloadFileName(for: noExt, mimeType: "video/quicktime"), "12345.mov")
        XCTAssertEqual(MediaFileOperations.downloadFileName(for: noExt, mimeType: nil), "12345.mp4")
        let root = try XCTUnwrap(URL(string: "https://x.org/"))
        XCTAssertTrue(MediaFileOperations.downloadFileName(for: root, mimeType: nil).hasSuffix(".mp4"))
    }

    func testResponseValidation() throws {
        let url = try XCTUnwrap(URL(string: "https://x.org/a.mp4"))
        func response(_ status: Int, _ mime: String) throws -> HTTPURLResponse {
            try XCTUnwrap(HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: ["Content-Type": mime]))
        }
        XCTAssertEqual(try MediaFileOperations.validate(response: response(200, "video/mp4")), "video/mp4")
        XCTAssertEqual(try MediaFileOperations.validate(response: response(206, "application/octet-stream")), "application/octet-stream")
        XCTAssertThrowsError(try MediaFileOperations.validate(response: response(404, "video/mp4")))
        XCTAssertThrowsError(try MediaFileOperations.validate(response: response(200, "text/html; charset=utf-8")))
        XCTAssertThrowsError(try MediaFileOperations.validate(response: response(200, "application/json")))
        XCTAssertThrowsError(try MediaFileOperations.validate(response: response(200, "application/vnd.apple.mpegurl")))
        XCTAssertNil(try MediaFileOperations.validate(response: nil))
    }

    func testLikelyUnsupportedFormats() {
        XCTAssertTrue(MediaFileOperations.likelyUnsupportedByAVPlayer("movie.MKV"))
        XCTAssertTrue(MediaFileOperations.likelyUnsupportedByAVPlayer("a.avi"))
        XCTAssertFalse(MediaFileOperations.likelyUnsupportedByAVPlayer("a.mp4"))
        XCTAssertFalse(MediaFileOperations.likelyUnsupportedByAVPlayer(nil))
    }
}
