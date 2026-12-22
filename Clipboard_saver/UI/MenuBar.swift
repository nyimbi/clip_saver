import AppKit
import Carbon.HIToolbox
import UniformTypeIdentifiers

extension AppDelegate: NSMenuDelegate {

    func installMenuBar() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "square.and.arrow.down", accessibilityDescription: "Clipboard Saver")
        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false
        item.menu = menu
        statusItem = item
        // Control-Option-Command-S.
        hotKey = HotKey(keyCode: kVK_ANSI_S, modifiers: controlKey | optionKey | cmdKey) { [weak self] in
            self?.saveClipboard()
        }
    }

    /// Rebuilt each time it opens, so it reflects saves made by the browser.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let save = add(menu, "Save Clipboard…", #selector(saveClipboard))
        save.keyEquivalent = "s"
        save.keyEquivalentModifierMask = [.control, .option, .command]
        add(menu, "Search Archive…", #selector(openSearch))
        menu.addItem(.separator())

        let recent = RecentSaves.load()
        if recent.isEmpty {
            add(menu, "No Recent Saves", nil).isEnabled = false
        }
        for entry in recent {
            let item = add(menu, (entry.path as NSString).lastPathComponent, #selector(openRecent(_:)))
            item.representedObject = entry.path
            item.toolTip = entry.path
        }
        add(menu, "Undo Last Save", #selector(undoLastSave)).isEnabled = RecentSaves.undoable() != nil
        menu.addItem(.separator())
        add(menu, "Import Chat Export…", #selector(importExport))
        add(menu, "Settings…", #selector(showSettings))
        add(menu, "Quit Clipboard Saver", #selector(quit))
    }

    @discardableResult
    private func add(_ menu: NSMenu, _ title: String, _ action: Selector?) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        menu.addItem(item)
        return item
    }

    /// Saves to the default destination's folder, or the Desktop.
    @objc func saveClipboard() {
        let configured = DestinationResolver.load().first.map { $0.resolved().directory }
        guard let folder = configured ?? FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first else { return }
        if case .failed(let message) = saveInteractively(pasteboard: .general, into: [folder], reveal: false) {
            alert(message)
        }
    }

    @objc private func importExport() {
        let panel = NSOpenPanel()
        panel.message = "Choose a ChatGPT or Claude export (.zip or conversations.json)."
        panel.allowedContentTypes = [.zip, .json]
        NSApp.activate()
        guard panel.runModal() == .OK, let file = panel.url else { return }

        let target = NSOpenPanel()
        target.message = "Choose the folder to import into."
        target.prompt = "Import"
        target.canChooseFiles = false
        target.canChooseDirectories = true
        target.canCreateDirectories = true
        target.directoryURL = DestinationResolver.load().first.map { $0.resolved().directory }
            ?? DestinationResolver.defaultDirectory()
        guard target.runModal() == .OK, let folder = target.url else { return }

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let message: String
            do {
                let summary = try ChatImporter().run(ChatExport.load(file), into: folder)
                message = "Added \(summary.added), updated \(summary.updated), "
                    + "already present \(summary.unchanged), failed \(summary.failed)."
            } catch {
                message = error.localizedDescription
            }
            DispatchQueue.main.async { self?.alert(message) }
        }
    }

    @objc private func openRecent(_ sender: NSMenuItem) {
        guard let path = sender.representedObject as? String else { return }
        NSWorkspace.shared.open(URL(fileURLWithPath: path))
    }

    @objc private func undoLastSave() {
        do { try RecentSaves.undo() } catch { alert("Could not move the file to the Trash: \(error.localizedDescription)") }
    }

    @objc private func quit() { NSApp.terminate(nil) }

    func alert(_ message: String) {
        let alert = NSAlert()
        alert.messageText = "Clipboard Saver"
        alert.informativeText = message
        NSApp.activate()
        alert.runModal()
    }
}
