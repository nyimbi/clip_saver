import AppKit
import ServiceManagement
import SwiftUI

@main
struct Clipboard_saverApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        // `LSUIElement` in Info.plist keeps the app out of the Dock.
        Settings {
            SettingsView(model: SettingsModel())
        }
    }
}

enum SaveOutcome {
    case written([URL])
    case cancelled
    case failed(String)
}

final class AppDelegate: NSObject, NSApplicationDelegate {

    // MARK: - Launch

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.servicesProvider = self
        NSUpdateDynamicServices()
        registerAtLoginIfNeeded()
    }

    /// Finder only lists this app's services while the provider process is
    /// running. Nothing else launches a Services-only app, so after a reboot
    /// the context menu simply does not offer the service and the tool looks
    /// broken until the user opens it by hand. Registering as a login item
    /// makes the provider present on every session.
    ///
    /// This is a no-op once the OS reports the item as enabled, so it does not
    /// prompt repeatedly.
    private func registerAtLoginIfNeeded() {
        guard SMAppService.mainApp.status != .enabled else { return }
        do {
            try SMAppService.mainApp.register()
        } catch {
            // Registration can legitimately fail (managed device, user
            // declined). The app still works when it is running, so this is not
            // worth interrupting the user over.
            NSLog("Clipboard Saver could not register as a login item: \(error.localizedDescription)")
        }
    }

    // MARK: - Settings

    private var settingsWindow: NSWindow?

    /// Opening the app again, from Finder or Spotlight, shows its settings.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings()
        return false
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    @objc func showSettings() {
        if settingsWindow == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(model: SettingsModel())))
            window.title = "Clipboard Saver Settings"
            window.isReleasedWhenClosed = false
            settingsWindow = window
        }
        NSApp.activate()
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    // MARK: - Services

    /// "Save Clipboard to File" — the Services menu of any application.
    ///
    /// The selector is deliberately not called `run`: that collides with
    /// `NSApplication.run()`, and a service whose message shares a name with a
    /// framework method is not offered in the Services menu at all.
    @objc func saveToDesktop(_ pasteboard: NSPasteboard, userData: String, error: AutoreleasingUnsafeMutablePointer<NSString>) {
        guard let desktop = desktopDirectory() else {
            return finish(.failed("Could not locate the Desktop directory."), reveal: false, error)
        }
        saveInteractively(pasteboard: pasteboard, into: [desktop], reveal: false, error)
    }

    /// "Save Clipboard as Markdown" — right-clicked folder(s) or file(s).
    ///
    /// Finder only offers this one when the pasteboard actually carries file
    /// URLs, so it is the service for right-clicking something. The
    /// front-window fallback below covers the case where it is somehow invoked
    /// without one.
    @objc func saveToFolder(_ pasteboard: NSPasteboard, userData: String, error: AutoreleasingUnsafeMutablePointer<NSString>) {
        let folders = resolveDestinations(from: pasteboard, frontWindowFolder: frontFinderDirectory())
        guard !folders.isEmpty else {
            return finish(
                .failed("Could not determine which folder to save into. Open a Finder window first."),
                reveal: false, error
            )
        }
        // Clipboard content comes from the general pasteboard; the selection
        // pasteboard only carries the file URLs.
        saveInteractively(pasteboard: .general, into: folders, reveal: true, error)
    }

    /// "Save Clipboard as Markdown Here" — right-clicked the Finder
    /// background.
    ///
    /// This one carries no `NSSendTypes`, so Finder offers it unconditionally.
    /// That matters: on a background right-click the pasteboard has no file
    /// URL, so `saveToFolder` is not offered at all and this is the only way to
    /// save into the current folder. The two are not duplicates.
    @objc func saveHere(_ pasteboard: NSPasteboard, userData: String, error: AutoreleasingUnsafeMutablePointer<NSString>) {
        guard let folder = frontFinderDirectory() else {
            return finish(
                .failed("Could not determine the Finder folder. Open a Finder window first."),
                reveal: false, error
            )
        }
        saveInteractively(pasteboard: .general, into: [folder], reveal: true, error)
    }

    /// "Search Archived Chats" — the Services menu, query taken from the
    /// pasteboard.
    ///
    /// This is what turns a folder of files into something worth keeping. An
    /// archive you cannot search is a folder of documents; an archive you can
    /// search is a memory. It deliberately does not use `NSPasteboard` write
    /// types like the other services: it accepts plain text, so it is offered
    /// wherever there is text to read, and the result is put on the pasteboard
    /// and shown in a panel.
    @objc func searchArchive(_ pasteboard: NSPasteboard, userData: String, error: AutoreleasingUnsafeMutablePointer<NSString>) {
        let query = pasteboard.string(forType: .string)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        guard !query.isEmpty else {
            return finish(.failed("Copy some words to search for, then run this service again."), reveal: false, error)
        }

        let result = SearchService.search(query, folders: SearchService.searchedFolders())
        let markdown = result.markdown()

        // The result goes on the pasteboard as well as into a panel: the user
        // almost always wants to paste the match somewhere, and this is the same
        // clipboard-first workflow as the rest of the app.
        // The general pasteboard: the one handed to a service is private to
        // this request, and writing to it reaches nobody.
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(markdown, forType: .string)

        presentSearchResult(markdown, error: error)
    }

    /// Where a save should land.
    ///
    /// Prefers what was selected — a right-clicked folder is used directly, a
    /// right-clicked file contributes its parent. Falls back to the folder shown
    /// in the front Finder window.
    func resolveDestinations(from pasteboard: NSPasteboard, frontWindowFolder: URL?) -> [URL] {
        let selected = destinationFolders(from: pasteboard)
        if !selected.isEmpty { return selected }
        guard let frontWindowFolder else { return [] }
        return [frontWindowFolder]
    }

    // MARK: - Interactive entry point

    /// Reads the clipboard, asks for a filename, then writes.
    ///
    /// The filename is offered pre-filled with the document's own title and
    /// stays fully editable. A save panel is modal here on purpose: the service
    /// must not return before it knows the outcome.
    private func saveInteractively(
        pasteboard: NSPasteboard,
        into directories: [URL],
        reveal: Bool,
        _ error: AutoreleasingUnsafeMutablePointer<NSString>
    ) {
        let export = MarkdownExporter.export(from: pasteboard)
        if export.map({ ImageAssets.isLoneImageLink($0.text) }) ?? true,
           let png = ImageAssets.png(from: pasteboard) {
            return saveImage(png, into: directories, reveal: reveal, error)
        }
        guard let export else {
            return finish(.failed("The clipboard holds no text or picture."), reveal: false, error)
        }
        guard let first = directories.first else {
            return finish(.failed("Could not determine where to save."), reveal: false, error)
        }

        let suggested = FilenameGenerator.make(
            from: export.text,
            fileExtension: export.source.fileExtension,
            in: first
        )
        guard let chosen = askForFilename(suggesting: suggested, in: first) else {
            // Cancelling is not an error: no alert, no file.
            return finish(.cancelled, reveal: false, error)
        }

        let targets = Self.directories(choosing: chosen, offered: directories)
        finish(save(export: export, into: targets, name: chosen.lastPathComponent), reveal: reveal, error)
    }

    private func saveImage(
        _ png: Data,
        into directories: [URL],
        reveal: Bool,
        _ error: AutoreleasingUnsafeMutablePointer<NSString>
    ) {
        guard let first = directories.first else {
            return finish(.failed("Could not determine where to save."), reveal: false, error)
        }
        let suggested = FilenameGenerator.resolveCollision(ImageAssets.filename(), in: first)
        guard let chosen = askForFilename(suggesting: suggested, in: first) else {
            return finish(.cancelled, reveal: false, error)
        }
        let targets = Self.directories(choosing: chosen, offered: directories)
        finish(save(image: png, into: targets, name: chosen.lastPathComponent), reveal: reveal, error)
    }

    /// Like `save(export:into:name:)`, for a picture.
    func save(image: Data, into directories: [URL], name: String) -> SaveOutcome {
        var written: [URL] = []
        var failures: [String] = []
        for (index, directory) in directories.enumerated() {
            let target = index == 0 ? name : FilenameGenerator.resolveCollision(name, in: directory)
            do {
                let url = directory.appendingPathComponent(target)
                try image.write(to: url, options: .atomic)
                written.append(url)
            } catch {
                failures.append("\(directory.lastPathComponent): \(error.localizedDescription)")
            }
        }
        if failures.isEmpty { return .written(written) }
        return .failed("Could not save:\n" + failures.joined(separator: "\n"))
    }

    /// Shows a save panel seeded with `suggested` in `directory`. Returns the
    /// file to write, or `nil` only when the user cancels.
    private func askForFilename(suggesting suggested: String, in directory: URL) -> URL? {
        let panel = NSSavePanel()
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        panel.nameFieldStringValue = suggested
        panel.directoryURL = directory
        panel.title = "Save Clipboard as Markdown"
        panel.prompt = "Save"
        panel.message = "Choose a name for the clipboard contents."
        NSApp.activate()

        guard panel.runModal() == .OK else { return nil }
        // The user may type anything, including a path separator, so the name
        // is sanitised again before it reaches the file system.
        guard let name = Self.resolveTypedFilename(panel.nameFieldStringValue, fallback: suggested) else {
            return nil
        }
        // The user may have browsed somewhere else; that folder is the answer.
        let folder = panel.url?.deletingLastPathComponent() ?? directory
        return folder.appendingPathComponent(name)
    }

    /// The folder picked in the save panel replaces the first one offered.
    static func directories(choosing chosen: URL, offered: [URL]) -> [URL] {
        let folder = chosen.deletingLastPathComponent()
        let rest = offered.dropFirst().filter { $0.standardizedFileURL.path != folder.standardizedFileURL.path }
        return [folder] + rest
    }

    /// Turns whatever the user typed into a legal filename.
    ///
    /// The name field accepts anything, so illegal characters are removed. A
    /// missing extension is restored from the suggestion, and an extension the
    /// user typed is respected.
    ///
    /// A name made entirely of illegal characters sanitises to nothing. That
    /// used to be reported as a cancellation, which meant pressing Save did
    /// nothing at all with no explanation; it now falls back to the suggestion
    /// so a save is never silently dropped. The only `nil` here is a
    /// suggestion that is itself unusable.
    static func resolveTypedFilename(_ typed: String, fallback suggested: String) -> String? {
        let cleaned = typed
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .sanitizedForTypedFilename
        // The suggestion is sanitised too, so neither path can produce a name
        // made only of illegal characters.
        let candidate = cleaned.isEmpty
            ? suggested.sanitizedForTypedFilename
            : cleaned
        guard !candidate.isEmpty else { return nil }

        let extensionName = (candidate as NSString).pathExtension
        let stem = (candidate as NSString).deletingPathExtension
        guard !stem.isEmpty else { return nil }
        guard extensionName.isEmpty else { return candidate }

        let fallbackExtension = (suggested as NSString).pathExtension
        return fallbackExtension.isEmpty ? stem : "\(stem).\(fallbackExtension)"
    }

    // MARK: - Pipeline

    /// Writes one file per destination directory. Returns an outcome rather
    /// than terminating, so the pipeline is testable.
    ///
    /// - Parameter name: the filename to use. The first directory receives it
    ///   verbatim, because the save panel already asked the user to confirm any
    ///   replacement. Every additional directory gets collision resolution, so
    ///   a multi-folder save never silently overwrites a second file.
    func save(export: (text: String, source: MarkdownSource), into directories: [URL], name: String) -> SaveOutcome {
        var written: [URL] = []
        var failures: [String] = []

        for (index, directory) in directories.enumerated() {
            let target = index == 0 ? name : FilenameGenerator.resolveCollision(name, in: directory)
            do {
                written.append(try write(export: export, name: target, to: directory))
            } catch {
                failures.append("\(directory.lastPathComponent): \(error.localizedDescription)")
            }
        }

        if failures.isEmpty { return .written(written) }
        return .failed("Could not save:\n" + failures.joined(separator: "\n"))
    }

    /// Derives the filename from the document, then writes to every
    /// destination. Never overwrites.
    func save(pasteboard: NSPasteboard, into directories: [URL]) -> SaveOutcome {
        guard let export = MarkdownExporter.export(from: pasteboard) else {
            return .failed("The clipboard holds no text.")
        }
        var written: [URL] = []
        var failures: [String] = []

        for directory in directories {
            do {
                let name = FilenameGenerator.make(
                    from: export.text,
                    fileExtension: export.source.fileExtension,
                    in: directory
                )
                written.append(try write(export: export, name: name, to: directory))
            } catch {
                failures.append("\(directory.lastPathComponent): \(error.localizedDescription)")
            }
        }

        if failures.isEmpty { return .written(written) }
        return .failed("Could not save:\n" + failures.joined(separator: "\n"))
    }

    // MARK: - Writing

    private func write(
        export: (text: String, source: MarkdownSource),
        name: String,
        to directory: URL
    ) throws -> URL {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: directory.path, isDirectory: &isDirectory),
              isDirectory.boolValue else {
            throw NSError(
                domain: "ClipboardSaver",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "\(directory.path) is not a folder."]
            )
        }

        let fileURL = directory.appendingPathComponent(name)
        let extracted = ImageAssets.extract(from: export.text)
        try ImageAssets.write(extracted.files, in: directory)
        try extracted.text.write(to: fileURL, atomically: true, encoding: .utf8)
        return fileURL
    }

    // MARK: - Locations

    private func desktopDirectory() -> URL? {
        FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
    }

    /// Folders the service should write into. A selected folder is used
    /// directly; a selected file contributes its parent, so right-clicking a
    /// document drops the new file alongside it.
    func destinationFolders(from pasteboard: NSPasteboard) -> [URL] {
        let modern = pasteboard.readObjects(
            forClasses: [NSURL.self],
            options: [NSPasteboard.ReadingOptionKey.urlReadingFileURLsOnly: true]
        ) as? [URL] ?? []

        let urls: [URL]
        if !modern.isEmpty {
            urls = modern
        } else {
            // Fallback for writers that predate `public.file-url`.
            urls = Self.urls(fromLegacyPathList: pasteboard.propertyList(
                forType: NSPasteboard.PasteboardType("NSFilenamesPboardType")
            ))
        }
        return Self.folders(for: urls)
    }

    /// `NSFilenamesPboardType` carries an array of POSIX paths, but a
    /// misbehaving writer can put anything in there. Only non-blank strings
    /// are taken — filtering element by element rather than casting the whole
    /// array, so one bad entry does not discard the paths around it.
    ///
    /// The pasteboard type itself cannot be synthesised, so this is where the
    /// legacy branch gets its coverage: the parsing is separated from the
    /// acquisition so the parsing can be tested.
    static func urls(fromLegacyPathList propertyList: Any?) -> [URL] {
        guard let entries = propertyList as? [Any] else { return [] }
        return entries
            .compactMap { $0 as? String }
            .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            .map { URL(fileURLWithPath: $0) }
    }

    /// Resolves selected items to the folders a save should land in, dropping
    /// duplicates. Selecting a file and its parent folder must not write twice.
    static func folders(for urls: [URL]) -> [URL] {
        var seen = Set<String>()
        return urls.compactMap { url in
            var isDirectory: ObjCBool = false
            let folder = FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory)
                && isDirectory.boolValue ? url : url.deletingLastPathComponent()
            return seen.insert(folder.standardizedFileURL.path).inserted ? folder : nil
        }
    }

    /// The folder shown in the front Finder window.
    private func frontFinderDirectory() -> URL? {
        let script = NSAppleScript(source: """
            tell application "Finder"
                if (count of Finder windows) is 0 then return ""
                return POSIX path of (target of front Finder window as alias)
            end tell
            """)
        var error: NSDictionary?
        let result = script?.executeAndReturnError(&error)
        guard error == nil, let path = result?.stringValue, !path.isEmpty else { return nil }
        return URL(fileURLWithPath: path)
    }

    // MARK: - Reporting

    /// Offers to keep the results as a file.
    private func presentSearchResult(_ markdown: String, error: AutoreleasingUnsafeMutablePointer<NSString>) {
        let panel = NSSavePanel()
        panel.canCreateDirectories = true
        panel.title = "Archived Chats"
        panel.prompt = "Copy"
        panel.message = "Results are on the clipboard."
        panel.nameFieldStringValue = "Archived Chats.md"
        panel.directoryURL = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first

        NSApp.activate()
        if panel.runModal() == .OK {
            let target = panel.url ?? panel.directoryURL?
                .appendingPathComponent(panel.nameFieldStringValue)
            if let target {
                try? markdown.write(to: target, atomically: true, encoding: .utf8)
                finish(.written([target]), reveal: false, error)
                return
            }
        }
        // A cancelled panel is not an error: the clipboard already holds the
        // answer, which is the part the user came for.
        finish(.cancelled, reveal: false, error)
    }

    /// A non-nil `error` makes macOS show the message; a nil one lets the
    /// service complete silently.
    private func finish(
        _ outcome: SaveOutcome,
        reveal: Bool,
        _ error: AutoreleasingUnsafeMutablePointer<NSString>
    ) {
        switch outcome {
        case .written(let urls):
            if reveal, let first = urls.first {
                NSWorkspace.shared.activateFileViewerSelecting([first])
            }
        case .cancelled:
            break
        case .failed(let message):
            error.pointee = message as NSString
        }
    }
}
