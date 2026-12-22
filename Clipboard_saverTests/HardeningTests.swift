import AppKit
import XCTest
@testable import Clipboard_saver

final class HardeningTests: XCTestCase {

    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("hardening-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
    }

    private func conversation(_ turns: [Turn] = [Turn(role: .user, body: "q"), Turn(role: .assistant, body: "a")]) -> Conversation {
        Conversation(title: "Thread", source: .claude, turns: turns)
    }

    private func write(_ text: String, _ path: String) throws {
        let url = folder.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: url, atomically: true, encoding: .utf8)
    }

    func testAskWithoutAPromptSavesRatherThanCancelling() throws {
        let result = try ConversationSaver().save(conversation(), destination: folder.path, behaviour: .ask)
        XCTAssertNotNil(result.path)
    }

    func testAPromptThatIsCancelledStillCancels() {
        let saver = ConversationSaver(requestFilename: { _, _ in nil })
        XCTAssertThrowsError(try saver.save(conversation(), destination: folder.path, behaviour: .ask))
    }

    func testThePanelFolderWins() {
        let offered = [URL(fileURLWithPath: "/a"), URL(fileURLWithPath: "/b")]
        let result = AppDelegate.directories(choosing: URL(fileURLWithPath: "/c/x.md"), offered: offered)
        XCTAssertEqual(result.map(\.path), ["/c", "/b"])
    }

    func testRemovedDocumentsLeaveNoSearchTerms() throws {
        let store = try ArchiveStore(inMemory: true)
        let indexer = ArchiveIndexer(store: store)
        try write("## User\n\nzebra\n", "old.md")
        try indexer.indexFolder(folder)
        try FileManager.default.removeItem(at: folder.appendingPathComponent("old.md"))
        try indexer.indexFolder(folder)
        try write("## User\n\ngiraffe\n", "new.md")
        try indexer.indexFolder(folder)
        XCTAssertEqual(try store.search("zebra").count, 0)
        XCTAssertEqual(try store.search("giraffe").count, 1)
    }

    func testIndexingASecondFolderKeepsTheFirst() throws {
        let store = try ArchiveStore(inMemory: true)
        let indexer = ArchiveIndexer(store: store)
        try write("## User\n\none\n", "a/one.md")
        try write("## User\n\ntwo\n", "ab/two.md")
        try indexer.indexFolder(folder.appendingPathComponent("a"))
        try indexer.indexFolder(folder.appendingPathComponent("ab"))
        XCTAssertEqual(try store.documentCount(), 2)
    }

    private func suite() -> UserDefaults {
        let name = "hardening-\(UUID().uuidString)"
        addTeardownBlock { UserDefaults.standard.removePersistentDomain(forName: name) }
        return UserDefaults(suiteName: name)!
    }

    func testPlainTextFilesAreSearchable() throws {
        try write("a note about wombats", "notes.txt")
        let store = try ArchiveStore(inMemory: true)
        try ArchiveIndexer(store: store).indexFolder(folder)
        XCTAssertEqual(try store.search("wombats").count, 1)
    }

    func testSearchCoversDestinations() {
        let defaults = suite()
        let model = SettingsModel(defaults: defaults)
        model.addDestination(path: folder.path)
        XCTAssertTrue(SearchService.searchedFolders(fromDefaults: defaults).map(\.path).contains(folder.path))
    }

    func testSettingsSurviveAReload() {
        let defaults = suite()
        let model = SettingsModel(defaults: defaults)
        model.addDestination(path: "/tmp/x/notes")
        model.addDestination(path: "/tmp/y/notes")
        model.makeDefault("notes 2")
        model.addSearchFolder("/tmp/z")
        let reloaded = SettingsModel(defaults: defaults)
        XCTAssertEqual(reloaded.presets.map(\.name), ["notes 2", "notes"])
        XCTAssertEqual(reloaded.searchFolders, ["/tmp/z"])
    }

    func testOldSettingsAreMigratedOnce() {
        let old = suite(), new = suite()
        old.set(["/tmp/old"], forKey: AppSettings.foldersKey)
        AppSettings.migrate(from: old, to: new)
        XCTAssertEqual(new.stringArray(forKey: AppSettings.foldersKey), ["/tmp/old"])
        new.set([String](), forKey: AppSettings.foldersKey)
        AppSettings.migrate(from: old, to: new)
        XCTAssertEqual(new.stringArray(forKey: AppSettings.foldersKey), [])
    }

    func testAConfiguredDestinationIsUsedWhenNoneIsNamed() throws {
        let defaults = suite()
        DestinationResolver.save([.init(name: "n", path: folder.path)], defaults: defaults)
        var saver = ConversationSaver()
        saver.defaults = defaults
        let result = try saver.save(conversation(), destination: nil, behaviour: .auto)
        XCTAssertEqual(URL(fileURLWithPath: result.path ?? "").deletingLastPathComponent().lastPathComponent, folder.lastPathComponent)
    }

    private func page(_ answer: String, complete: Bool = true) -> Conversation {
        Conversation(
            title: "Thread", source: .claude, url: URL(string: "https://claude.ai/chat/1"),
            turns: [Turn(role: .user, body: "q"), Turn(role: .assistant, body: answer)],
            confidence: ExtractionConfidence(score: complete ? 1 : 0.4, complete: complete, strategy: .dom)
        )
    }

    private func markdownFiles() throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.hasSuffix(".md") }.sorted()
    }

    func testARegeneratedReplyRewritesAndKeepsTheOld() throws {
        let saver = ConversationSaver()
        _ = try saver.save(page("first answer"), destination: folder.path, behaviour: .auto)
        let result = try saver.save(page("second answer"), destination: folder.path, behaviour: .auto)
        XCTAssertEqual(result.action, "rewrite")
        XCTAssertEqual(try markdownFiles().count, 1)
        let history = folder.appendingPathComponent(".history")
        let kept = try FileManager.default.contentsOfDirectory(atPath: history.path)
        XCTAssertEqual(kept.count, 1)
        XCTAssertTrue(try String(contentsOf: history.appendingPathComponent(kept[0]), encoding: .utf8).contains("first answer"))
    }

    func testAnIncompleteCaptureNeverReplaces() throws {
        let saver = ConversationSaver()
        _ = try saver.save(page("first answer"), destination: folder.path, behaviour: .auto)
        _ = try saver.save(page("partial", complete: false), destination: folder.path, behaviour: .auto)
        XCTAssertEqual(try markdownFiles().count, 2)
    }

    func testAnHTMLCaptureSavedTwiceIsOneFile() throws {
        let capture = Conversation(title: "Article", source: .webPage, turns: [
            Turn(role: .user, body: "<h2>Head</h2><p>Body text</p>", format: .html),
        ])
        let saver = ConversationSaver()
        _ = try saver.save(capture, destination: folder.path, behaviour: .auto)
        let again = try saver.save(capture, destination: folder.path, behaviour: .auto)
        XCTAssertEqual(again.action, "unchanged")
        XCTAssertEqual(try markdownFiles().count, 1)
    }

    func testEmbeddedImagesBecomeFiles() throws {
        let saver = ConversationSaver()
        let conversation = conversation([Turn(role: .assistant, body: "![dot](data:image/png;base64,aGVsbG8=)")])
        let result = try saver.save(conversation, destination: folder.path, behaviour: .auto)
        let text = try String(contentsOfFile: result.path ?? "", encoding: .utf8)
        XCTAssertFalse(text.contains("base64"))
        let assets = try FileManager.default.contentsOfDirectory(atPath: folder.appendingPathComponent("assets").path)
        XCTAssertEqual(assets.count, 1)
        XCTAssertTrue(text.contains("](assets/\(assets[0]))"))
    }

    func testAPictureOnTheClipboardIsSaved() {
        XCTAssertTrue(ImageAssets.isLoneImageLink("![a](https://example.com/a.png)\n"))
        XCTAssertFalse(ImageAssets.isLoneImageLink("see ![a](a.png)"))
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        board.clearContents()
        board.setData(Data([1, 2, 3]), forType: .png)
        XCTAssertEqual(ImageAssets.png(from: board), Data([1, 2, 3]))
        guard case .written(let urls) = AppDelegate().save(image: Data([1]), into: [folder], name: "a.png") else {
            return XCTFail("not written")
        }
        XCTAssertEqual(urls.map(\.lastPathComponent), ["a.png"])
    }

    func testOnlyASaveThatMadeAFileCanBeUndone() throws {
        let defaults = suite()
        try write("x", "made.md")
        let path = folder.appendingPathComponent("made.md").path
        RecentSaves.record(path, created: false, defaults: defaults)
        XCTAssertNil(RecentSaves.undoable(defaults: defaults))
        RecentSaves.record(path, created: true, defaults: defaults)
        XCTAssertEqual(RecentSaves.load(defaults: defaults).count, 1)
        try RecentSaves.undo(defaults: defaults)
        XCTAssertFalse(FileManager.default.fileExists(atPath: path))
        XCTAssertTrue(RecentSaves.load(defaults: defaults).isEmpty)
    }

    func testSearchFiltersAndPreview() throws {
        try write("---\nplatform: Claude\n---\n\n## User\n\nheron\n\n## Assistant\n\n```swift\nheron\n```\n", "c.md")
        try write("---\nplatform: ChatGPT\n---\n\n## User\n\nheron\n", "g.md")
        let store = try ArchiveStore(inMemory: true)
        try ArchiveIndexer(store: store).indexFolder(folder)
        XCTAssertEqual(try store.platforms(), ["ChatGPT", "Claude"])
        XCTAssertEqual(try store.search("heron", platform: "ChatGPT").count, 1)
        XCTAssertEqual(try store.search("heron", tag: "swift").count, 2)
        XCTAssertEqual(try store.search("heron", since: Date().addingTimeInterval(60)).count, 0)
        let model = SearchModel(store: store)
        model.platform = "ChatGPT"
        model.query = "heron"
        model.selection = 0
        XCTAssertTrue(model.preview.contains("▶ User"))
    }

    func testTwoConversationsWithOneTitleBothSurvive() throws {
        let saver = ConversationSaver()
        for question in ["about herons", "about wombats"] {
            _ = try saver.save(conversation([Turn(role: .user, body: question)]), destination: folder.path, behaviour: .auto)
        }
        XCTAssertEqual(try markdownFiles().count, 2)
    }

    private let chatGPTExport = #"""
    [{"title":"T","create_time":1700000000,"current_node":"c","conversation_id":"abc","mapping":{
      "r":{"parent":null,"message":null},
      "a":{"parent":"r","message":{"author":{"role":"user"},"content":{"content_type":"text","parts":["## User\nwhy"]}}},
      "x":{"parent":"a","message":{"author":{"role":"assistant"},"content":{"content_type":"text","parts":["abandoned"]}}},
      "c":{"parent":"a","message":{"author":{"role":"assistant"},"content":{"content_type":"text","parts":["kept"]}}}}}]
    """#

    func testImportingChatGPTTwiceAddsOnce() throws {
        let conversations = try ChatExport.parse(Data(chatGPTExport.utf8))
        XCTAssertEqual(conversations.first?.turns.map(\.body), ["## User\nwhy", "kept"])
        let first = try ChatImporter().run(conversations, into: folder)
        let second = try ChatImporter().run(conversations, into: folder)
        XCTAssertEqual(first, ChatImporter.Summary(added: 1))
        XCTAssertEqual(second, ChatImporter.Summary(unchanged: 1))
        let text = try String(contentsOf: folder.appendingPathComponent(markdownFiles()[0]), encoding: .utf8)
        XCTAssertTrue(text.contains("date: 2023-11-14") || text.contains("date: \"2023-11-14\""))
    }

    func testImportingAClaudeZip() throws {
        try write(#"[{"uuid":"u","name":"N","created_at":"2024-05-01T10:00:00.000000Z","chat_messages":[{"sender":"human","text":"hi"},{"sender":"assistant","content":[{"type":"text","text":"hello"}]}]}]"#, "conversations.json")
        let zip = Process()
        zip.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        zip.currentDirectoryURL = folder
        zip.arguments = ["-q", "export.zip", "conversations.json"]
        try zip.run()
        zip.waitUntilExit()
        let conversations = try ChatExport.load(folder.appendingPathComponent("export.zip"))
        XCTAssertEqual(conversations.first?.turns.map(\.body), ["hi", "hello"])
        XCTAssertEqual(conversations.first?.source, .claude)
    }

    func testAnUnknownFileIsRefused() {
        XCTAssertThrowsError(try ChatExport.parse(Data(#"[{"a":1}]"#.utf8)))
    }

    func testAnEmptyLogFileAcceptsASave() throws {
        try write("", "log.md")
        let url = folder.appendingPathComponent("log.md")
        _ = try ConversationSaver().write(conversation(), into: .append(url, name: "log.md"), behaviour: .auto)
        XCTAssertFalse(try String(contentsOf: url, encoding: .utf8).isEmpty)
    }

    func testAnAppendPresetNamingAFolderWritesAFileInIt() throws {
        let preset = Destination.Preset(name: "log", path: folder.path, behaviour: "append")
        let result = try ConversationSaver().write(conversation(), into: preset.resolved(), behaviour: .auto)
        XCTAssertEqual(URL(fileURLWithPath: result.path ?? "").lastPathComponent, "log.md")
    }
}

final class TestIsolationTests: XCTestCase {

	func testTheTestHostDoesNotTouchTheUsersSettingsOrIndex() throws {
		XCTAssertTrue(AppSettings.isTesting)
		let key = "isolationProbe"
		AppSettings.defaults.set(true, forKey: key)
		addTeardownBlock { AppSettings.defaults.removeObject(forKey: key) }
		XCTAssertNil(UserDefaults(suiteName: AppSettings.suiteName)?.object(forKey: key))
		XCTAssertTrue(try ArchiveStore.defaultURL().path.contains("Clipboard_saver-tests"))
	}
}

final class BridgeDateTests: XCTestCase {

	/// The extension sends `Date.toISOString()`, which has milliseconds.
	func testTimestampsDecodeWithAndWithoutMilliseconds() throws {
		for text in ["2026-01-02T03:04:05.678Z", "2026-01-02T03:04:05Z"] {
			let date = try NativeMessage.decoder().decode([Date].self, from: Data("[\"\(text)\"]".utf8))
			XCTAssertEqual(date.first.map { Int($0.timeIntervalSince1970) }, 1_767_323_045, text)
		}
	}
}
