import AppKit
import SwiftUI

final class SearchModel: ObservableObject {
    @Published var query = "" { didSet { run() } }
    @Published var platform = "" { didSet { run() } }
    @Published var tag = "" { didSet { run() } }
    /// Days back from now; zero is any time.
    @Published var days = 0 { didSet { run() } }
    @Published private(set) var hits: [SearchHit] = []
    @Published private(set) var platforms: [String] = []
    @Published private(set) var tags: [String] = []
    @Published var selection: Int?
    @Published private(set) var status = ""

    private var store: ArchiveStore?

    init(store: ArchiveStore? = nil) {
        do {
            self.store = try store ?? ArchiveStore()
            reload()
        } catch {
            status = "\(error)"
        }
    }

    /// Brings the index up to date without holding up the window.
    func refresh(folders: [URL] = SearchService.searchedFolders()) {
        status = "Indexing…"
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let failure: String
            do {
                try SearchService.refresh(ArchiveStore(), folders: folders)
                failure = ""
            } catch {
                failure = "\(error)"
            }
            DispatchQueue.main.async {
                self?.status = failure
                self?.reload()
            }
        }
    }

    func reload() {
        platforms = (try? store?.platforms()) ?? []
        tags = (try? store?.allTags()) ?? []
        run()
    }

    private func run() {
        selection = nil
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let store, !trimmed.isEmpty else { return hits = [] }
        let since = days > 0 ? Date().addingTimeInterval(-86_400 * Double(days)) : nil
        hits = (try? store.search(
            trimmed, limit: 100,
            platform: platform.isEmpty ? nil : platform,
            tag: tag.isEmpty ? nil : tag,
            since: since
        )) ?? []
    }

    var selected: SearchHit? { selection.flatMap { hits.indices.contains($0) ? hits[$0] : nil } }

    /// The matching message with the one before and after it.
    var preview: String {
        guard let hit = selected else { return "" }
        return (hit.turn - 1 ... hit.turn + 1).compactMap { turn in
            guard turn >= 0, let message = try? store?.message(atPath: hit.path, turn: turn) else { return nil }
            return "\(turn == hit.turn ? "▶ " : "")\(message.role.capitalized)\n\n\(message.body)"
        }.joined(separator: "\n\n———\n\n")
    }
}

struct SearchView: View {
    @ObservedObject var model: SearchModel

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                TextField("Search saved conversations", text: $model.query)
                    .textFieldStyle(.roundedBorder)
                Picker("Platform", selection: $model.platform) {
                    Text("Any").tag("")
                    ForEach(model.platforms, id: \.self) { Text($0).tag($0) }
                }.fixedSize()
                Picker("Tag", selection: $model.tag) {
                    Text("Any").tag("")
                    ForEach(model.tags, id: \.self) { Text($0).tag($0) }
                }.fixedSize()
                Picker("Changed", selection: $model.days) {
                    Text("Any time").tag(0)
                    Text("Past week").tag(7)
                    Text("Past month").tag(31)
                    Text("Past year").tag(365)
                }.fixedSize()
            }
            HSplitView {
                List(selection: $model.selection) {
                    ForEach(Array(model.hits.enumerated()), id: \.offset) { index, hit in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(hit.title.isEmpty ? (hit.path as NSString).lastPathComponent : hit.title).bold()
                            // Newlines would use up both lines before the match.
                            Text(hit.snippet.replacingOccurrences(of: "<<", with: "").replacingOccurrences(of: ">>", with: "")
                                .split(whereSeparator: \.isWhitespace).joined(separator: " "))
                                .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                            // Copies of one file are told apart by their folder.
                            Text(((hit.path as NSString).deletingLastPathComponent as NSString).abbreviatingWithTildeInPath)
                                .font(.caption2).foregroundStyle(.tertiary).lineLimit(1).truncationMode(.head)
                        }.tag(index)
                    }
                }
                .frame(minWidth: 260)
                ScrollView {
                    Text(model.preview)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(8)
                }
                .frame(minWidth: 320)
            }
            HStack {
                Text(!model.status.isEmpty || model.query.isEmpty ? model.status : "\(model.hits.count) matches")
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Show in Finder") {
                    if let url = url { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                }.disabled(model.selected == nil)
                Button("Open File") {
                    if let url = url { NSWorkspace.shared.open(url) }
                }.disabled(model.selected == nil).keyboardShortcut(.defaultAction)
            }
        }
        .padding(12)
        .frame(minWidth: 760, minHeight: 460)
    }

    private var url: URL? { model.selected.map { URL(fileURLWithPath: $0.path) } }
}
