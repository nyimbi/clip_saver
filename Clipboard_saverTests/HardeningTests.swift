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
