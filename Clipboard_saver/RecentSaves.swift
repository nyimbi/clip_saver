import Foundation

struct RecentSave: Codable, Equatable {
    var path: String
    var date: Date
    /// Whether the save made this file. Only such a save can be undone: one
    /// that added to or replaced a file holds older text as well.
    var created: Bool
}

/// The last few saves, from the app and the browser host alike.
enum RecentSaves {

    static let key = "recentSaves"
    static let limit = 10

    static func load(defaults: UserDefaults = AppSettings.defaults) -> [RecentSave] {
        guard let data = defaults.data(forKey: key) else { return [] }
        return (try? JSONDecoder().decode([RecentSave].self, from: data)) ?? []
    }

    static func record(_ path: String, created: Bool, defaults: UserDefaults = AppSettings.defaults) {
        var saves = load(defaults: defaults).filter { $0.path != path }
        saves.insert(RecentSave(path: path, date: Date(), created: created), at: 0)
        store(Array(saves.prefix(limit)), defaults)
    }

    /// The save that "Undo" would remove: the latest, if it made a file.
    static func undoable(defaults: UserDefaults = AppSettings.defaults) -> RecentSave? {
        guard let latest = load(defaults: defaults).first, latest.created,
              FileManager.default.fileExists(atPath: latest.path) else { return nil }
        return latest
    }

    /// Moves the file to the Trash, never deletes it.
    static func undo(defaults: UserDefaults = AppSettings.defaults) throws {
        guard let latest = undoable(defaults: defaults) else { return }
        try FileManager.default.trashItem(at: URL(fileURLWithPath: latest.path), resultingItemURL: nil)
        store(Array(load(defaults: defaults).dropFirst()), defaults)
    }

    private static func store(_ saves: [RecentSave], _ defaults: UserDefaults) {
        if let data = try? JSONEncoder().encode(saves) { defaults.set(data, forKey: key) }
    }
}
