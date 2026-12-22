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
