import Foundation

/// Settings shared by the app and the browser host.
///
/// The host is a bare executable with no bundle identifier, so `.standard`
/// would give each of them its own private copy.
enum AppSettings {

    static let suiteName = "datacraft.Clipboard-saver.shared"
    static let foldersKey = "archiveFolders"

    /// True inside the test host. Tests must never read or write the user's
    /// settings, recent saves or search index.
    static let isTesting = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil

    static var defaults: UserDefaults {
        if isTesting { return UserDefaults(suiteName: "datacraft.Clipboard-saver.tests") ?? .standard }
        let shared = UserDefaults(suiteName: suiteName) ?? .standard
        migrate(from: .standard, to: shared)
        return shared
    }

    /// Carries over settings written before the shared suite existed.
    static func migrate(from old: UserDefaults, to new: UserDefaults) {
        for key in [DestinationResolver.defaultsKey, foldersKey] where new.object(forKey: key) == nil {
            if let value = old.object(forKey: key) { new.set(value, forKey: key) }
        }
    }
}
