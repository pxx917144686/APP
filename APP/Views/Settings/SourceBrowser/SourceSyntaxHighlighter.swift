import Highlightr
import SwiftUI
import UIKit

@MainActor
enum SourceSyntaxHighlighter {
    private static let engine = Engine()
    private static let cache = LineCache()

    static func lines(text: String, fileName: String, isDark: Bool) -> [AttributedString] {
        let language = languageName(forFileName: fileName)
        let key = "\(language ?? "plain")|\(isDark)|\(text.count)|\(text.hashValue)" as NSString

        if let cached = cache.value(forKey: key) {
            return cached
        }

        let result = render(text: text, language: language, isDark: isDark)
        cache.setValue(result, forKey: key)
        return result
    }

    private static func render(text: String, language: String?, isDark: Bool) -> [AttributedString] {
        guard let highlighter = engine.highlighter(isDark: isDark),
              let attributed = highlighter.highlight(text, as: language) else {
            return text
                .split(separator: "\n", omittingEmptySubsequences: false)
                .map { AttributedString(String($0)) }
        }
        return splitLines(attributed)
    }

    private static func splitLines(_ attributed: NSAttributedString) -> [AttributedString] {
        let source = attributed.string as NSString
        guard source.length > 0 else { return [AttributedString()] }

        var result: [AttributedString] = []
        var location = 0

        while location < source.length {
            let lineRange = source.lineRange(for: NSRange(location: location, length: 0))
            var length = lineRange.length
            while length > 0 {
                let character = source.character(at: lineRange.location + length - 1)
                guard character == 0x0A || character == 0x0D else { break }
                length -= 1
            }
            let contentRange = NSRange(location: lineRange.location, length: length)
            result.append(convert(attributed.attributedSubstring(from: contentRange)))
            location = lineRange.location + lineRange.length
        }

        return result
    }

    private static func convert(_ attributed: NSAttributedString) -> AttributedString {
        guard attributed.length > 0 else { return AttributedString() }

        var output = AttributedString()
        attributed.enumerateAttributes(in: NSRange(location: 0, length: attributed.length)) { attributes, range, _ in
            var piece = AttributedString(attributed.attributedSubstring(from: range).string)
            if let color = attributes[.foregroundColor] as? UIColor {
                piece.foregroundColor = Color(uiColor: color)
            }
            if let font = attributes[.font] as? UIFont,
               font.fontDescriptor.symbolicTraits.contains(.traitItalic) {
                piece.inlinePresentationIntent = .emphasized
            }
            output += piece
        }
        return output
    }

    private static func languageName(forFileName fileName: String) -> String? {
        switch (fileName as NSString).pathExtension.lowercased() {
        case "swift": return "swift"
        case "py", "pyw": return "python"
        case "rb", "rake": return "ruby"
        case "js", "jsx", "mjs", "cjs": return "javascript"
        case "ts", "tsx": return "typescript"
        case "java": return "java"
        case "kt", "kts": return "kotlin"
        case "cs": return "csharp"
        case "go": return "go"
        case "c", "h": return "c"
        case "cpp", "hpp", "cc", "hh", "cxx": return "cpp"
        case "m", "mm": return "objectivec"
        case "sh", "zsh", "bash", "command": return "bash"
        case "yml", "yaml": return "yaml"
        case "json": return "json"
        case "toml", "ini", "cfg": return "ini"
        case "xml", "plist", "entitlements", "html", "htm": return "xml"
        case "css": return "css"
        case "scss": return "scss"
        case "less": return "less"
        case "md", "markdown": return "markdown"
        case "sql": return "sql"
        case "php": return "php"
        case "lua": return "lua"
        case "dart": return "dart"
        case "rs": return "rust"
        case "scala": return "scala"
        case "pl": return "perl"
        case "r": return "r"
        case "diff", "patch": return "diff"
        case "graphql", "gql": return "graphql"
        case "dockerfile": return "dockerfile"
        default: return nil
        }
    }

    private final class Engine {
        private var highlighters: [Bool: Highlightr] = [:]

        func highlighter(isDark: Bool) -> Highlightr? {
            if let existing = highlighters[isDark] {
                return existing
            }
            guard let highlighter = Highlightr() else { return nil }
            highlighter.ignoreIllegals = true
            highlighter.setTheme(to: isDark ? "github-dark" : "github")
            highlighters[isDark] = highlighter
            return highlighter
        }
    }

    private final class LineCache {
        private let cache = NSCache<NSString, Box>()

        init() {
            cache.countLimit = 12
        }

        func value(forKey key: NSString) -> [AttributedString]? {
            cache.object(forKey: key)?.lines
        }

        func setValue(_ lines: [AttributedString], forKey key: NSString) {
            let box = Box()
            box.lines = lines
            cache.setObject(box, forKey: key)
        }

        private final class Box {
            var lines: [AttributedString] = []
        }
    }
}
