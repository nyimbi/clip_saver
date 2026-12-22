import AppKit
import SwiftUI

/// Editable copy of the settings; every change is written straight through.
final class SettingsModel: ObservableObject {
    private let defaults: UserDefaults

    @Published var presets: [Destination.Preset] {
        didSet { DestinationResolver.save(presets, defaults: defaults) }
    }
    @Published var searchFolders: [String] {
        didSet { defaults.set(searchFolders, forKey: AppSettings.foldersKey) }
    }

    init(defaults: UserDefaults = AppSettings.defaults) {
        self.defaults = defaults
        presets = DestinationResolver.load(defaults: defaults)
        searchFolders = defaults.stringArray(forKey: AppSettings.foldersKey) ?? []
    }

    /// Names are how a destination is referred to, so they stay unique.
    func addDestination(path: String) {
        let base = (path as NSString).lastPathComponent
        var name = base
        var counter = 2
        while presets.contains(where: { $0.name == name }) {
            name = "\(base) \(counter)"
            counter += 1
        }
        presets.append(.init(name: name, path: path, behaviour: "separate"))
    }

    /// The first destination is the one saves go to.
    func makeDefault(_ name: String) {
        guard let index = presets.firstIndex(where: { $0.name == name }) else { return }
        presets.insert(presets.remove(at: index), at: 0)
    }

    func removeDestination(_ name: String) {
        presets.removeAll { $0.name == name }
    }

    func addSearchFolder(_ path: String) {
        if !searchFolders.contains(path) { searchFolders.append(path) }
    }
}

struct SettingsView: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        Form {
            Section("Where conversations are saved") {
                if model.presets.isEmpty {
                    Text("Documents/Conversations, one file per conversation.")
                        .foregroundStyle(.secondary)
                }
                ForEach(model.presets, id: \.name) { preset in
                    destinationRow(preset)
                }
                Button("Add Folder…") {
                    if let path = chooseFolder() { model.addDestination(path: path) }
                }
            }
            Section("Also search these folders") {
                ForEach(model.searchFolders, id: \.self) { path in
                    HStack {
                        Text(path).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Button("Remove") { model.searchFolders.removeAll { $0 == path } }
                    }
                }
                Button("Add Folder…") {
                    if let path = chooseFolder() { model.addSearchFolder(path) }
                }
            }
        }
        .formStyle(.grouped)
        .frame(minWidth: 560, minHeight: 360)
    }

    private func destinationRow(_ preset: Destination.Preset) -> some View {
        HStack {
            VStack(alignment: .leading) {
                Text(preset.name)
                Text(preset.path).font(.caption).foregroundStyle(.secondary)
                    .lineLimit(1).truncationMode(.middle)
            }
            Spacer()
            Picker("", selection: behaviour(of: preset.name)) {
                Text("One file each").tag("separate")
                Text("Daily note").tag("daily")
                Text("One growing file").tag("append")
            }
            .labelsHidden()
            .fixedSize()
            if model.presets.first?.name == preset.name {
                Text("Default").font(.caption)
            } else {
                Button("Make Default") { model.makeDefault(preset.name) }
            }
            Button("Remove") { model.removeDestination(preset.name) }
        }
    }

    private func behaviour(of name: String) -> Binding<String> {
        Binding(
            get: { model.presets.first { $0.name == name }?.behaviour ?? "separate" },
            set: { value in
                guard let index = model.presets.firstIndex(where: { $0.name == name }) else { return }
                model.presets[index].behaviour = value
            }
        )
    }

    private func chooseFolder() -> String? {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        return panel.runModal() == .OK ? panel.url?.path : nil
    }
}
