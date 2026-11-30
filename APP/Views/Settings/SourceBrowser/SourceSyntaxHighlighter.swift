import Splash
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

        let result = render(text: text, isSwift: language == "swift", isDark: isDark)
        cache.setValue(result, forKey: key)
        return result
    }

    private static func render(text: String, isSwift: Bool, isDark: Bool) -> [AttributedString] {
        let highlighter = engine.highlighter(isDark: isDark, isSwift: isSwift)
        let attributed = highlighter.highlight(text)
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
            output += piece
        }
        return output
    }

    private static func languageName(forFileName fileName: String) -> String? {
        switch (fileName as NSString).pathExtension.lowercased() {
        case "swift": return "swift"
        case "py", "pyw", "rb", "rake", "js", "jsx", "mjs", "cjs", "ts", "tsx",
             "java", "kt", "kts", "cs", "go", "c", "h", "cpp", "hpp", "cc", "hh",
             "cxx", "m", "mm", "sh", "zsh", "bash", "command", "yml", "yaml",
             "json", "toml", "ini", "cfg", "xml", "plist", "entitlements",
             "html", "htm", "css", "scss", "less", "md", "markdown", "sql",
             "php", "lua", "dart", "rs", "scala", "pl", "r", "diff", "patch",
             "graphql", "gql", "dockerfile":
            return (fileName as NSString).pathExtension.lowercased()
        default:
            return nil
        }
    }

    private static func theme(isDark: Bool) -> Theme {
        let color: (Double, Double, Double) -> Splash.Color = { r, g, b in
            Splash.Color(red: r, green: g, blue: b, alpha: 1)
        }
        if isDark {
            return Theme(
                font: Font(size: 11),
                plainTextColor: color(0.86, 0.88, 0.92),
                tokenColors: [
                    .keyword: color(0.79, 0.53, 0.98),
                    .string: color(0.65, 0.83, 0.55),
                    .number: color(0.95, 0.72, 0.45),
                    .comment: color(0.48, 0.53, 0.60),
                    .type: color(0.42, 0.79, 0.95),
                    .call: color(0.55, 0.72, 1.0),
                    .dotAccess: color(0.62, 0.78, 1.0),
                    .property: color(0.62, 0.78, 1.0),
                    .preprocessing: color(0.95, 0.55, 0.55)
                ]
            )
        }
        return Theme(
            font: Font(size: 11),
            plainTextColor: color(0.14, 0.16, 0.20),
            tokenColors: [
                .keyword: color(0.58, 0.18, 0.72),
                .string: color(0.10, 0.46, 0.24),
                .number: color(0.72, 0.35, 0.05),
                .comment: color(0.42, 0.46, 0.52),
                .type: color(0.03, 0.40, 0.62),
                .call: color(0.06, 0.34, 0.70),
                .dotAccess: color(0.06, 0.34, 0.70),
                .property: color(0.06, 0.34, 0.70),
                .preprocessing: color(0.70, 0.12, 0.12)
            ]
        )
    }

    private struct GenericGrammar: Grammar {
        var delimiters: CharacterSet {
            CharacterSet(charactersIn: " \t\n\r\"'{}[]().,:;/=#<>")
        }

        var syntaxRules: [SyntaxRule] {
            [CommentRule(), StringRule(), NumberRule()]
        }

        private struct CommentRule: SyntaxRule {
            var tokenType: TokenType { .comment }
            func matches(_ segment: Segment) -> Bool {
                let token = segment.tokens.current
                return token.hasPrefix("//") || token.hasPrefix("/*") || token.hasPrefix("#")
            }
        }

        private struct StringRule: SyntaxRule {
            var tokenType: TokenType { .string }
            func matches(_ segment: Segment) -> Bool {
                let token = segment.tokens.current
                return token.hasPrefix("\"") || token.hasPrefix("'")
            }
        }

        private struct NumberRule: SyntaxRule {
            var tokenType: TokenType { .number }
            func matches(_ segment: Segment) -> Bool {
                let token = segment.tokens.current
                return !token.isEmpty && token.allSatisfy { $0.isNumber || $0 == "." }
            }
        }
    }

    @MainActor
    private final class Engine {
        private var highlighters: [String: SyntaxHighlighter<AttributedStringOutputFormat>] = [:]

        func highlighter(isDark: Bool, isSwift: Bool) -> SyntaxHighlighter<AttributedStringOutputFormat> {
            let key = "\(isDark)|\(isSwift)"
            if let existing = highlighters[key] {
                return existing
            }
            let format = AttributedStringOutputFormat(theme: theme(isDark: isDark))
            let highlighter = isSwift
                ? SyntaxHighlighter(format: format)
                : SyntaxHighlighter(format: format, grammar: GenericGrammar())
            highlighters[key] = highlighter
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
