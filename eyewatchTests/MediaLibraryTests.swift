import XCTest
@testable import eyewatch

final class MediaLibraryTests: XCTestCase {
    private var root: URL!
    private var mediaFolder: URL { root.appendingPathComponent("media", isDirectory: true) }
    private var indexURL: URL { root.appendingPathComponent("index/library.json") }
    private var suiteName: String!
    private var defaults: UserDefaults!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("eyewatch-lib-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        suiteName = "eyewatch.tests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDownWithError() throws {
        defaults.removePersistentDomain(forName: suiteName)
        try? FileManager.default.removeItem(at: root)
    }

    @MainActor
    private func makeLibrary() -> MediaLibrary {
        MediaLibrary(mediaFolder: mediaFolder, indexURL: indexURL, defaults: defaults)
    }

    @MainActor func testLibraryPersistsRemoteItemsAndProgressAcrossLaunches() throws {
        let url = try XCTUnwrap(URL(string: "https://example.com/video.mp4"))
        let first = makeLibrary()
        let item = first.addRemoteURL(url)
        first.updateProgress(for: item.id, position: 123.5, duration: 3600)

        let second = makeLibrary()
        XCTAssertEqual(second.items.count, 1)
        XCTAssertEqual(second.items[0].id, item.id)
        XCTAssertEqual(second.items[0].remoteURL, url)
        XCTAssertEqual(second.items[0].lastPosition, 123.5, accuracy: 0.001)
        XCTAssertEqual(second.items[0].duration ?? 0, 3600, accuracy: 0.001)
    }

    @MainActor func testAddingTheSameRemoteURLTwiceDoesNotDuplicate() throws {
        let url = try XCTUnwrap(URL(string: "https://example.com/video.mp4"))
        let library = makeLibrary()
        let first = library.addRemoteURL(url)
        let second = library.addRemoteURL(url)
        XCTAssertEqual(first.id, second.id)
        XCTAssertEqual(library.items.count, 1)
    }

    @MainActor func testImportCopiesFileAndPersistsIt() async throws {
        let source = root.appendingPathComponent("My Film.mp4")
        try Data("video".utf8).write(to: source)

        let library = makeLibrary()
        await library.importVideos(from: [source])

        XCTAssertEqual(library.items.count, 1)
        XCTAssertEqual(library.items[0].title, "My Film")
        XCTAssertTrue(library.items[0].isOffline)
        let stored = try XCTUnwrap(library.fileURL(for: library.items[0]))
        XCTAssertEqual(try String(contentsOf: stored, encoding: .utf8), "video")

        let reloaded = makeLibrary()
        XCTAssertEqual(reloaded.items.map { $0.title }, ["My Film"])
        XCTAssertNotNil(reloaded.fileURL(for: reloaded.items[0]))
    }

    @MainActor func testImportingSameFileNameTwiceKeepsBothFiles() async throws {
        let source = root.appendingPathComponent("Same.mp4")
        try Data("a".utf8).write(to: source)
        let library = makeLibrary()
        await library.importVideos(from: [source, source])
        XCTAssertEqual(library.items.count, 2)
        XCTAssertEqual(Set(library.items.compactMap { $0.localFileName }).count, 2)
    }

    @MainActor func testMissingOfflineFileIsReconciledOnLoad() throws {
        let remote = try XCTUnwrap(URL(string: "https://example.com/stream.mp4"))
        let keepsStream = MediaItem(title: "Stream", localFileName: "gone.mp4", remoteURL: remote)
        let localOnly = MediaItem(title: "Local", localFileName: "also-gone.mp4")
        try LibraryStore(fileURL: indexURL).save([keepsStream, localOnly])

        let library = makeLibrary()
        XCTAssertEqual(library.items.count, 1)
        XCTAssertEqual(library.items[0].title, "Stream")
        XCTAssertNil(library.items[0].localFileName)
    }

    @MainActor func testRemoveDownloadDeletesLocalOnlyItems() async throws {
        let source = root.appendingPathComponent("Local.mp4")
        try Data("x".utf8).write(to: source)
        let library = makeLibrary()
        await library.importVideos(from: [source])
        let local = try XCTUnwrap(library.items.first)
        let stored = try XCTUnwrap(library.fileURL(for: local))
        library.removeDownload(local)
        XCTAssertTrue(library.items.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: stored.path))
    }

    @MainActor func testRemoveDownloadKeepsStreamEntryButDeletesTheFile() throws {
        let remote = try XCTUnwrap(URL(string: "https://example.com/s.mp4"))
        _ = makeLibrary()   // creates the media folder
        let file = mediaFolder.appendingPathComponent("s.mp4")
        try Data("x".utf8).write(to: file)
        try LibraryStore(fileURL: indexURL).save([MediaItem(title: "S", localFileName: "s.mp4", remoteURL: remote)])

        let library = makeLibrary()
        XCTAssertTrue(try XCTUnwrap(library.items.first).isOffline)
        library.removeDownload(library.items[0])

        XCTAssertEqual(library.items.count, 1)
        XCTAssertFalse(library.items[0].isOffline)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        XCTAssertEqual(makeLibrary().items.count, 1)
    }

    @MainActor func testDeleteRemovesFileAndEntry() async throws {
        let source = root.appendingPathComponent("Delete me.mp4")
        try Data("x".utf8).write(to: source)
        let library = makeLibrary()
        await library.importVideos(from: [source])
        let item = try XCTUnwrap(library.items.first)
        let stored = try XCTUnwrap(library.fileURL(for: item))
        library.delete(item)
        XCTAssertFalse(FileManager.default.fileExists(atPath: stored.path))
        XCTAssertTrue(makeLibrary().items.isEmpty)
    }

    @MainActor func testCorruptIndexIsMovedAsideInsteadOfCrashing() throws {
        try FileManager.default.createDirectory(at: indexURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("this is not json".utf8).write(to: indexURL)
        let library = makeLibrary()
        XCTAssertTrue(library.items.isEmpty)
        let leftovers = try FileManager.default.contentsOfDirectory(atPath: indexURL.deletingLastPathComponent().path)
        XCTAssertTrue(leftovers.contains { $0.hasPrefix("library.unreadable-") })
    }

    @MainActor func testOlderIndexWithoutNewFieldsStillLoads() throws {
        let json = """
        {"version":1,"items":[{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","title":"Old","localFileName":null,"remoteURL":"https://example.com/o.mp4"}]}
        """
        try FileManager.default.createDirectory(at: indexURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(json.utf8).write(to: indexURL)
        let library = makeLibrary()
        XCTAssertEqual(library.items.count, 1)
        XCTAssertEqual(library.items[0].lastPosition, 0)
    }

    @MainActor func testSubtitleImportParsesAndIsClearedWhenAnotherVideoOpens() throws {
        let srt = root.appendingPathComponent("sub.srt")
        try Data("1\n00:00:01,000 --> 00:00:02,000\nПривіт\n".utf8).write(to: srt)
        let library = makeLibrary()
        let first = MediaItem(title: "A", remoteURL: URL(string: "https://example.com/a.mp4"))
        let second = MediaItem(title: "B", remoteURL: URL(string: "https://example.com/b.mp4"))

        library.beginPlayback(of: first)
        library.importSubtitles(from: srt)
        XCTAssertEqual(library.subtitleCues.count, 1)
        XCTAssertEqual(library.subtitleFileName, "sub.srt")

        library.beginPlayback(of: first)   // re-entering the same video keeps its subtitles
        XCTAssertEqual(library.subtitleCues.count, 1)

        library.beginPlayback(of: second)
        XCTAssertTrue(library.subtitleCues.isEmpty)
        XCTAssertEqual(library.subtitleOffset, 0)
    }

    @MainActor func testEmptySubtitleFileGivesMessageAndKeepsOldSubtitles() throws {
        let bad = root.appendingPathComponent("bad.srt")
        try Data("nothing useful in here".utf8).write(to: bad)
        let library = makeLibrary()
        library.importSubtitles(from: bad)
        XCTAssertTrue(library.subtitleCues.isEmpty)
        XCTAssertNotNil(library.subtitleStatus)
    }

    @MainActor func testSubtitlePreferencesArePersisted() {
        let first = makeLibrary()
        first.subtitleFontSize = 30
        first.subtitleColor = .yellow
        first.subtitleBackgroundOpacity = 0.25
        first.subtitleBottomPadding = 120

        let second = makeLibrary()
        XCTAssertEqual(second.subtitleFontSize, 30)
        XCTAssertEqual(second.subtitleColor, .yellow)
        XCTAssertEqual(second.subtitleBackgroundOpacity, 0.25, accuracy: 0.0001)
        XCTAssertEqual(second.subtitleBottomPadding, 120)
    }

    @MainActor func testLoopbackLinkNeedsServerAddressFirst() {
        let library = makeLibrary()
        XCTAssertThrowsError(try library.addRemoteStream(from: "http://127.0.0.1:11470/845c5075fbf94cf777df365d7b894a1e91f0afb3/102?")) { error in
            XCTAssertEqual(error as? RemoteAddError, RemoteAddError.loopbackWithoutServer)
        }
        XCTAssertTrue(library.items.isEmpty)
        XCTAssertThrowsError(try library.addRemoteStream(from: "not a link"))
    }

    @MainActor func testServerLinkIsStoredAsPastedAndResolvedWhenPlayed() throws {
        let library = makeLibrary()
        library.streamingServerText = "192.168.1.50"
        let pasted = "http://127.0.0.1:11470/845c5075fbf94cf777df365d7b894a1e91f0afb3/102?external=1&download=1"
        let item = try library.addRemoteStream(from: pasted, title: "  My film  ")

        XCTAssertEqual(item.title, "My film")
        XCTAssertEqual(item.remoteURL?.absoluteString, pasted)    // stored unchanged
        XCTAssertEqual(library.playbackURL(for: item)?.absoluteString,
                       "http://192.168.1.50:11470/845c5075fbf94cf777df365d7b894a1e91f0afb3/102?external=1&download=1")

        // Changing the address later fixes already-stored links.
        library.streamingServerText = "192.168.1.77:11470"
        XCTAssertEqual(library.playbackURL(for: item)?.host, "192.168.1.77")
    }

    @MainActor func testEmptyTitleFallsBackToGeneratedTitle() throws {
        let library = makeLibrary()
        library.streamingServerText = "192.168.1.50"
        let item = try library.addRemoteStream(from: "http://127.0.0.1:11470/845c5075fbf94cf777df365d7b894a1e91f0afb3/102", title: "   ")
        XCTAssertEqual(item.title, "Stream 845c5075 · file 102")
    }

    @MainActor func testRegularLinksDoNotNeedAServer() throws {
        let library = makeLibrary()
        let item = try library.addRemoteStream(from: "https://example.com/video.mp4")
        XCTAssertEqual(library.playbackURL(for: item)?.absoluteString, "https://example.com/video.mp4")
    }

    @MainActor func testConvertOnServerSwitchesPlaybackToHLS() throws {
        let library = makeLibrary()
        library.streamingServerText = "192.168.1.50"
        let item = try library.addRemoteStream(from: "http://127.0.0.1:11470/845c5075fbf94cf777df365d7b894a1e91f0afb3/102")
        XCTAssertFalse(try XCTUnwrap(library.playbackURL(for: item)).path.hasSuffix("master.m3u8"))
        library.convertOnServer = true
        let url = try XCTUnwrap(library.playbackURL(for: item))
        XCTAssertTrue(url.path.hasSuffix("master.m3u8"))
        XCTAssertEqual(url.host, "192.168.1.50")
        XCTAssertEqual(item.remoteURL?.host, "127.0.0.1")   // the stored link is untouched
    }

    @MainActor func testAppearancePreferencesArePersisted() {
        let first = makeLibrary()
        first.theme = .light
        first.accentChoice = .pink
        first.showHero = false
        first.showContinueWatching = false
        first.showProgressBars = false
        first.compactRows = true
        first.convertOnServer = true

        let second = makeLibrary()
        XCTAssertEqual(second.theme, .light)
        XCTAssertEqual(second.accentChoice, .pink)
        XCTAssertFalse(second.showHero)
        XCTAssertFalse(second.showContinueWatching)
        XCTAssertFalse(second.showProgressBars)
        XCTAssertTrue(second.compactRows)
        XCTAssertTrue(second.convertOnServer)
    }

    @MainActor func testServerAddressIsPersisted() {
        makeLibrary().streamingServerText = "192.168.1.50:11470"
        XCTAssertEqual(makeLibrary().streamingServerText, "192.168.1.50:11470")
    }
}

final class MediaItemTests: XCTestCase {
    func testResumePositionRules() {
        var item = MediaItem(title: "T")
        XCTAssertEqual(item.resumePosition, 0)

        item.lastPosition = 3                       // too close to the start
        XCTAssertEqual(item.resumePosition, 0)

        item.lastPosition = 600
        XCTAssertEqual(item.resumePosition, 600)    // duration unknown: trust the saved position

        item.duration = 3600
        XCTAssertEqual(item.resumePosition, 600)
        XCTAssertEqual(item.watchedFraction ?? 0, 600.0 / 3600.0, accuracy: 0.0001)

        item.lastPosition = 3595                    // finished: start over next time
        XCTAssertEqual(item.resumePosition, 0)
        XCTAssertNil(item.watchedFraction)
    }
}
