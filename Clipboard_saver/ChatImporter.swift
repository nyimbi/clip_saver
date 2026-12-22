import Foundation

/// Reads the data exports offered by ChatGPT and Claude.
enum ChatExport {

    enum Failure: Error, LocalizedError {
        case unrecognised
        case unreadableArchive

        var errorDescription: String? {
            switch self {
            case .unrecognised: return "This is not a ChatGPT or Claude conversations export."
            case .unreadableArchive: return "No conversations file could be read from the archive."
            }
        }
    }

    /// Conversations from a `conversations.json`, or from the zip holding it.
    static func load(_ file: URL) throws -> [Conversation] {
        guard file.pathExtension.lowercased() == "zip" else { return try parse(Data(contentsOf: file)) }
        let names = try String(decoding: unzip(["-Z1", file.path]), as: UTF8.self)
            .split(separator: "\n").map(String.init)
            .filter { ($0 as NSString).lastPathComponent.hasPrefix("conversations") && $0.hasSuffix(".json") }
        guard !names.isEmpty else { throw Failure.unreadableArchive }
        return try names.flatMap { try parse(unzip(["-p", file.path, $0])) }
    }

    private static func unzip(_ arguments: [String]) throws -> Data {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        process.arguments = arguments
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        try process.run()
        // Drained before waiting: a full pipe would stall unzip for good.
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw Failure.unreadableArchive }
        return data
    }

    static func parse(_ data: Data) throws -> [Conversation] {
        guard let items = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            throw Failure.unrecognised
        }
        if items.contains(where: { $0["mapping"] != nil }) { return items.compactMap(chatGPT) }
        if items.contains(where: { $0["chat_messages"] != nil }) { return items.compactMap(claude) }
        if items.isEmpty { return [] }
        throw Failure.unrecognised
    }

    /// ChatGPT stores a tree. The thread on screen is the path from
    /// `current_node` back to the root.
    private static func chatGPT(_ item: [String: Any]) -> Conversation? {
        guard let mapping = item["mapping"] as? [String: [String: Any]] else { return nil }
        var turns: [Turn] = []
        var visited = Set<String>()
        var node = item["current_node"] as? String
        while let id = node, visited.insert(id).inserted, let entry = mapping[id] {
            node = entry["parent"] as? String
            guard let message = entry["message"] as? [String: Any],
                  let author = message["author"] as? [String: Any],
                  let role = (author["role"] as? String).flatMap(TurnRole.init(rawValue:)),
                  (message["recipient"] as? String ?? "all") == "all",
                  (message["metadata"] as? [String: Any])?["is_visually_hidden_from_conversation"] as? Bool != true,
                  let content = message["content"] as? [String: Any],
                  ["text", "multimodal_text"].contains(content["content_type"] as? String ?? "")
            else { continue }
            let body = (content["parts"] as? [Any] ?? [])
                .map { $0 as? String ?? "*(attachment not included)*" }
                .joined(separator: "\n\n")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !body.isEmpty { turns.append(Turn(role: role, body: body)) }
        }
        let identifier = item["conversation_id"] as? String ?? item["id"] as? String
        return conversation(
            title: item["title"] as? String, source: .chatgpt,
            url: identifier.map { "https://chatgpt.com/c/\($0)" },
            date: (item["create_time"] as? Double).map(Date.init(timeIntervalSince1970:)),
            turns: turns.reversed()
        )
    }

    private static func claude(_ item: [String: Any]) -> Conversation? {
        let turns = (item["chat_messages"] as? [[String: Any]] ?? []).compactMap { message -> Turn? in
            let role: TurnRole
            switch message["sender"] as? String {
            case "human": role = .user
            case "assistant": role = .assistant
            default: return nil
            }
            let blocks = (message["content"] as? [[String: Any]] ?? [])
                .filter { $0["type"] as? String == "text" }
                .compactMap { $0["text"] as? String }
            let body = (blocks.isEmpty ? message["text"] as? String ?? "" : blocks.joined(separator: "\n\n"))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let files = (message["attachments"] as? [[String: Any]] ?? []) + (message["files"] as? [[String: Any]] ?? [])
            let attachments = files.compactMap { file -> Attachment? in
                guard let name = file["file_name"] as? String, !name.isEmpty else { return nil }
                return Attachment(name: name, byteSize: file["file_size"] as? Int)
            }
            if body.isEmpty && attachments.isEmpty { return nil }
            return Turn(role: role, body: body, attachments: attachments)
        }
        return conversation(
            title: item["name"] as? String, source: .claude,
            url: (item["uuid"] as? String).map { "https://claude.ai/chat/\($0)" },
            date: (item["created_at"] as? String).flatMap(date(fromISO:)),
            turns: turns
        )
    }

    private static func date(fromISO text: String) -> Date? {
        let format = ISO8601DateFormatter()
        format.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = format.date(from: text) { return date }
        format.formatOptions = [.withInternetDateTime]
        return format.date(from: text)
    }

    private static func conversation(
        title: String?, source: ConversationSource, url: String?, date: Date?, turns: [Turn]
    ) -> Conversation? {
        guard !turns.isEmpty else { return nil }
        return Conversation(
            title: title?.isEmpty == false ? title : nil, source: source,
            url: url.flatMap(URL.init(string:)), turns: turns, extractedAt: date ?? Date()
        )
    }
}

/// Writes exported conversations into a folder. Running it again adds nothing.
struct ChatImporter {

    struct Summary: Equatable {
        var added = 0
        var updated = 0
        var unchanged = 0
        var failed = 0
    }

    func run(_ conversations: [Conversation], into folder: URL) throws -> Summary {
        var summary = Summary()
        // Read once: looking through the folder again for every conversation
        // would grow with the square of the export.
        var known: [String: [(url: URL, fingerprint: String)]] = [:]
        for name in try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
        where name.lowercased().hasSuffix(".md") {
            let file = folder.appendingPathComponent(name)
            guard let text = try? String(contentsOf: file, encoding: .utf8),
                  let fields = Frontmatter.parse(text), let address = fields["url"] else { continue }
            known[address, default: []].append((file, fields[ConversationRenderer.fingerprintKey] ?? ""))
        }

        for conversation in conversations {
            let address = conversation.url?.absoluteString ?? ""
            let files = known[address] ?? []
            let fingerprint = Fingerprint.short(ConversationSaver.prepare(conversation).0, length: 16)
            if files.contains(where: { $0.fingerprint == fingerprint }) {
                summary.unchanged += 1
                continue
            }
            var saver = ConversationSaver()
            saver.date = conversation.extractedAt
            do {
                let result = try saver.importOne(conversation, into: folder, existing: files.first?.url)
                switch result.action {
                case "unchanged": summary.unchanged += 1
                case "append", "rewrite": summary.updated += 1
                default: summary.added += 1
                }
                if let path = result.path, result.action != "unchanged" {
                    try? FileManager.default.setAttributes(
                        [.modificationDate: conversation.extractedAt], ofItemAtPath: path
                    )
                    if !address.isEmpty { known[address, default: []].append((URL(fileURLWithPath: path), fingerprint)) }
                }
            } catch {
                summary.failed += 1
            }
        }
        return summary
    }
}
