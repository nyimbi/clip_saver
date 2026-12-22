import AppKit
import CryptoKit
import Foundation

/// Turns images carried inside a document into files beside it.
///
/// A `data:` URI puts megabytes of base64 into a note that is meant to be read.
/// Files are named by their content, so saving twice writes nothing new and the
/// rewritten text is the same every time.
enum ImageAssets {

    static let folder = "assets"

    private static let dataLink = try! NSRegularExpression(
        pattern: #"\]\(data:image/([A-Za-z0-9.+-]+);base64,([^)\s]+)\)"#
    )

    /// The text with links pointing at files, and the files by relative path.
    static func extract(from markdown: String) -> (text: String, files: [String: Data]) {
        var text = markdown
        var files: [String: Data] = [:]
        let matches = dataLink.matches(in: markdown, range: NSRange(markdown.startIndex..., in: markdown))
        // Back to front, so earlier ranges stay valid.
        for match in matches.reversed() {
            guard let whole = Range(match.range, in: text),
                  let type = Range(match.range(at: 1), in: text),
                  let payload = Range(match.range(at: 2), in: text),
                  let data = Data(base64Encoded: String(text[payload]).removingPercentEncoding ?? "")
            else { continue }
            let subtype = text[type].lowercased()
            let suffix = subtype == "jpeg" ? "jpg" : subtype == "svg+xml" ? "svg" : subtype.filter(\.isLetter)
            let digest = SHA256.hash(data: data).prefix(8).map { String(format: "%02x", $0) }.joined()
            let path = "\(folder)/\(digest).\(suffix)"
            files[path] = data
            text.replaceSubrange(whole, with: "](\(path))")
        }
        return (text, files)
    }

    static func write(_ files: [String: Data], in directory: URL) throws {
        guard !files.isEmpty else { return }
        try FileManager.default.createDirectory(
            at: directory.appendingPathComponent(folder), withIntermediateDirectories: true
        )
        for (path, data) in files {
            let url = directory.appendingPathComponent(path)
            if !FileManager.default.fileExists(atPath: url.path) {
                try data.write(to: url, options: .atomic)
            }
        }
    }

    /// The clipboard's picture as PNG.
    static func png(from pasteboard: NSPasteboard) -> Data? {
        if let data = pasteboard.data(forType: .png) { return data }
        guard let tiff = pasteboard.data(forType: .tiff) else { return nil }
        return NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])
    }

    /// Copying a picture in a browser also offers a link to it as HTML, so
    /// text that is nothing but one image link does not count as text.
    static func isLoneImageLink(_ text: String) -> Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
            .range(of: #"^!\[[^\]]*\]\([^)\s]+\)$"#, options: .regularExpression) != nil
    }

    static func filename(now: Date = Date()) -> String {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd HH.mm.ss"
        return "Image \(format.string(from: now)).png"
    }
}
