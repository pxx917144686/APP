import Splash
import SwiftUI
import UIKit

@MainActor
enum SourceSyntaxHighlighter {
    enum Language {
        case swift, python, c, plain
    }

    private static let engine = Engine()
    private static let cache = LineCache()

    static func lines(text: String, fileName: String, isDark: Bool) -> [AttributedString] {
        let language = language(for: fileName)
        let key = "\(language)|\(isDark)|\(text.count)|\(text.hashValue)" as NSString

        if let cached = cache.value(forKey: key) {
            return cached
        }

        let result: [AttributedString]
        if language == .swift {
            result = engine.swiftLines(text: text, isDark: isDark)
        } else {
            result = plainLines(text: text, language: language, isDark: isDark)
        }
        cache.setValue(result, forKey: key)
        return result
    }

    private static func language(for fileName: String) -> Language {
        switch (fileName as NSString).pathExtension.lowercased() {
        case "swift":
            return .swift
        case "py", "pyw":
            return .python
        case "c", "h", "m", "mm", "cc", "cpp", "cxx", "hpp", "hh":
            return .c
        default:
            return .plain
        }
    }

    private static let pythonKeywords: Set<String> = [
        "and", "as", "assert", "async", "await", "break", "class", "continue",
        "def", "del", "elif", "else", "except", "False", "finally", "for",
        "from", "global", "if", "import", "in", "is", "lambda", "None",
        "nonlocal", "not", "or", "pass", "raise", "return", "True", "try",
        "while", "with", "yield"
    ]

    private static let pythonBuiltins: Set<String> = [
        "print", "len", "open", "range", "int", "str", "bytes", "dict",
        "list", "tuple", "set", "self", "super", "enumerate", "zip", "map",
        "filter", "isinstance", "getattr", "setattr", "hasattr", "type",
        "Exception", "ValueError", "TypeError", "KeyError", "closing"
    ]

    private static let cKeywords: Set<String> = [
        "auto", "break", "case", "char", "const", "continue", "default", "do",
        "double", "else", "enum", "extern", "float", "for", "goto", "if",
        "inline", "int", "long", "register", "restrict", "return", "short",
        "signed", "sizeof", "static", "struct", "switch", "typedef", "union",
        "unsigned", "void", "volatile", "while", "bool", "true", "false",
        "NULL", "NULL_MUT"
    ]

    private static let cTypes: Set<String> = [
        "size_t", "ssize_t", "off_t", "uint8_t", "uint16_t", "uint32_t",
        "uint64_t", "int8_t", "int16_t", "int32_t", "int64_t", "bool",
        "FILE", "mach_port_t", "kern_return_t", "vm_address_t",
        "vm_size_t", "vm_offset_t", "mach_msg_header_t", "mach_msg_body_t",
        "mach_msg_ool_descriptor_t", "NDR_record_t", "fsignatures_t",
        "fp_slice_t", "fp_attempt_t", "id", "SEL", "dispatch_queue_t",
        "NSString", "NSData", "NSDictionary", "NSArray", "NSFileManager"
    ]

    private static func plainLines(text: String, language: Language, isDark: Bool) -> [AttributedString] {
        var all = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        if all.last?.isEmpty == true { all.removeLast() }
        return all.map { highlightLine($0, language: language, isDark: isDark) }
    }

    private static func highlightLine(_ line: String, language: Language, isDark: Bool) -> AttributedString {
        guard !line.isEmpty else { return AttributedString() }
        let palette = Palette(isDark: isDark, language: language)
        var output = AttributedString()
        let ns = line as NSString
        let full = NSRange(location: 0, length: ns.length)

        let pattern = "(\\\"\\\"\\\"[\\s\\S]*?\\\"\\\"\\\"|\"(?:\\\\.|[^\"\\\\])*\"|'(?:\\\\.|[^'\\\\])*')|(#.*$)|(//.*$)|([A-Za-z_][A-Za-z0-9_]*)|(0[xX][0-9A-Fa-f]+|\\d+(?:\\.\\d+)?)"
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            var plain = AttributedString(line)
            plain.foregroundColor = palette.plain
            return plain
        }

        var cursor = 0
        let matches = regex.matches(in: line, range: full)
        for match in matches {
            if match.range.location > cursor {
                let gap = ns.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
                var piece = AttributedString(gap)
                piece.foregroundColor = palette.plain
                output += piece
            }
            let token = ns.substring(with: match.range)
            var piece = AttributedString(token)
            piece.foregroundColor = color(for: token, match: match, line: ns, palette: palette, language: language)
            output += piece
            cursor = match.range.location + match.range.length
        }
        if cursor < ns.length {
            var piece = AttributedString(ns.substring(from: cursor))
            piece.foregroundColor = palette.plain
            output += piece
        }
        return output
    }

    private static func color(for token: String, match: NSTextCheckingResult, line: NSString,
                              palette: Palette, language: Language) -> SwiftUI.Color {
        if match.range(at: 1).location != NSNotFound { return palette.string }
        if match.range(at: 2).location != NSNotFound {
            return language == .c ? palette.preprocessor : palette.comment
        }
        if match.range(at: 3).location != NSNotFound { return palette.comment }
        if match.range(at: 5).location != NSNotFound { return palette.number }

        if token.hasPrefix("@") && language == .python { return palette.keyword }

        switch language {
        case .python:
            if pythonKeywords.contains(token) { return palette.keyword }
            if pythonBuiltins.contains(token) { return palette.call }
        case .c:
            if cKeywords.contains(token) { return palette.keyword }
            if cTypes.contains(token) { return palette.type }
            if token.hasPrefix("k") && token.dropFirst().first?.isUppercase == true { return palette.constant }
        default:
            break
        }

        let end = match.range.location + match.range.length
        if end < line.length, line.character(at: end) == 40 {
            return palette.call
        }
        if token.count > 1, token.first?.isUppercase == true, token.dropFirst().contains(where: { $0.isLowercase }) {
            return palette.type
        }
        return palette.plain
    }

    private struct Palette {
        let plain: SwiftUI.Color
        let keyword: SwiftUI.Color
        let type: SwiftUI.Color
        let string: SwiftUI.Color
        let number: SwiftUI.Color
        let comment: SwiftUI.Color
        let call: SwiftUI.Color
        let preprocessor: SwiftUI.Color
        let constant: SwiftUI.Color

        init(isDark: Bool, language: Language) {
            if isDark {
                plain = SwiftUI.Color(red: 0.84, green: 0.87, blue: 0.91)
                keyword = SwiftUI.Color(red: 0.78, green: 0.55, blue: 0.98)
                type = SwiftUI.Color(red: 0.35, green: 0.78, blue: 0.98)
                string = SwiftUI.Color(red: 0.69, green: 0.86, blue: 0.56)
                number = SwiftUI.Color(red: 0.97, green: 0.72, blue: 0.42)
                comment = SwiftUI.Color(red: 0.47, green: 0.52, blue: 0.59)
                call = SwiftUI.Color(red: 0.52, green: 0.72, blue: 1.0)
                preprocessor = SwiftUI.Color(red: 0.95, green: 0.52, blue: 0.52)
                constant = SwiftUI.Color(red: 0.95, green: 0.62, blue: 0.78)
            } else {
                plain = SwiftUI.Color(red: 0.12, green: 0.14, blue: 0.18)
                keyword = SwiftUI.Color(red: 0.56, green: 0.15, blue: 0.70)
                type = SwiftUI.Color(red: 0.03, green: 0.42, blue: 0.65)
                string = SwiftUI.Color(red: 0.13, green: 0.45, blue: 0.22)
                number = SwiftUI.Color(red: 0.72, green: 0.33, blue: 0.03)
                comment = SwiftUI.Color(red: 0.46, green: 0.51, blue: 0.57)
                call = SwiftUI.Color(red: 0.05, green: 0.33, blue: 0.72)
                preprocessor = SwiftUI.Color(red: 0.68, green: 0.12, blue: 0.12)
                constant = SwiftUI.Color(red: 0.62, green: 0.18, blue: 0.45)
            }
        }
    }

    @MainActor
    private final class Engine {
        private var highlighters: [String: SyntaxHighlighter<AttributedStringOutputFormat>] = [:]

        func swiftLines(text: String, isDark: Bool) -> [AttributedString] {
            let key = "swift|\(isDark)"
            let highlighter: SyntaxHighlighter<AttributedStringOutputFormat>
            if let existing = highlighters[key] {
                highlighter = existing
            } else {
                let format = AttributedStringOutputFormat(theme: theme(isDark: isDark))
                let made = SyntaxHighlighter(format: format)
                highlighters[key] = made
                highlighter = made
            }
            let attributed = highlighter.highlight(text)
            return splitLines(attributed)
        }

        private func splitLines(_ attributed: NSAttributedString) -> [AttributedString] {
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
                result.append(AttributedString(attributed.attributedSubstring(from: contentRange)))
                location = lineRange.location + lineRange.length
            }
            return result
        }

        private func theme(isDark: Bool) -> Theme {
            let color: (Double, Double, Double) -> Splash.Color = { r, g, b in
                Splash.Color(red: r, green: g, blue: b, alpha: 1)
            }
            if isDark {
                return Theme(
                    font: Font(size: 12),
                    plainTextColor: color(0.84, 0.87, 0.91),
                    tokenColors: [
                        .keyword: color(0.78, 0.55, 0.98),
                        .string: color(0.69, 0.86, 0.56),
                        .number: color(0.97, 0.72, 0.42),
                        .comment: color(0.47, 0.52, 0.59),
                        .type: color(0.35, 0.78, 0.98),
                        .call: color(0.52, 0.72, 1.0),
                        .dotAccess: color(0.52, 0.72, 1.0),
                        .property: color(0.52, 0.72, 1.0),
                        .preprocessing: color(0.95, 0.52, 0.52)
                    ]
                )
            }
            return Theme(
                font: Font(size: 12),
                plainTextColor: color(0.12, 0.14, 0.18),
                tokenColors: [
                    .keyword: color(0.56, 0.15, 0.70),
                    .string: color(0.13, 0.45, 0.22),
                    .number: color(0.72, 0.33, 0.03),
                    .comment: color(0.46, 0.51, 0.57),
                    .type: color(0.03, 0.42, 0.65),
                    .call: color(0.05, 0.33, 0.72),
                    .dotAccess: color(0.05, 0.33, 0.72),
                    .property: color(0.05, 0.33, 0.72),
                    .preprocessing: color(0.68, 0.12, 0.12)
                ]
            )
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
