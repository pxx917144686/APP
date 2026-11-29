import Foundation

enum SpeculationRuleAction: String, CaseIterable {
    case prefetch
    case prerender
}

enum SpeculationRuleSource: String {
    case list
    case document
}

enum SpeculationRuleTarget: String {
    case selfTarget = "self"
    case blank
}

struct SpeculationRule {
    var action: SpeculationRuleAction
    var source: SpeculationRuleSource = .list
    var urls: [URL] = []
    var hrefMatches: [String] = []
    var eagerness: SpeculationEagerness = .conservative
    var requiresAnonymousClientIPWhenCrossOrigin = false
    var score: Double = 0
    var tag: String?
    var target: SpeculationRuleTarget = .selfTarget
    var noVarySearchHint = false

    func matches(_ url: URL) -> Bool {
        switch source {
        case .list:
            if urls.contains(where: { $0.absoluteString == url.absoluteString }) { return true }
            return hrefMatches.contains { SpeculationURLPattern.matches($0, url: url) }
        case .document:
            guard !hrefMatches.isEmpty else { return false }
            return hrefMatches.contains { SpeculationURLPattern.matches($0, url: url) }
        }
    }
}

struct SpeculationRuleSet {
    var prefetch: [SpeculationRule] = []
    var prerender: [SpeculationRule] = []
    var prefetchWithSubresources = false

    var isEmpty: Bool {
        prefetch.isEmpty && prerender.isEmpty
    }

    func rules(for action: SpeculationRuleAction) -> [SpeculationRule] {
        switch action {
        case .prefetch: return prefetch
        case .prerender: return prerender
        }
    }

    func candidates(for url: URL) -> [SpeculationRule] {
        (prefetch + prerender).filter { $0.matches(url) }
    }

    static func parse(_ json: Any) -> SpeculationRuleSet? {
        guard let dictionary = json as? [String: Any] else { return nil }
        var ruleSet = SpeculationRuleSet()
        ruleSet.prefetchWithSubresources = dictionary["prefetch_with_subresources"] as? Bool ?? false
        for action in SpeculationRuleAction.allCases {
            guard let entries = dictionary[action.rawValue] as? [[String: Any]] else { continue }
            var rules: [SpeculationRule] = []
            for entry in entries {
                if let rule = parseRule(entry, action: action) {
                    rules.append(rule)
                }
            }
            switch action {
            case .prefetch: ruleSet.prefetch = rules
            case .prerender: ruleSet.prerender = rules
            }
        }
        return ruleSet.isEmpty ? nil : ruleSet
    }

    static func parse(_ data: Data) -> SpeculationRuleSet? {
        guard let json = try? JSONSerialization.jsonObject(with: data) else { return nil }
        return parse(json)
    }

    static func parse(_ text: String) -> SpeculationRuleSet? {
        guard let data = text.data(using: .utf8) else { return nil }
        return parse(data)
    }

    private static func parseRule(_ entry: [String: Any], action: SpeculationRuleAction) -> SpeculationRule? {
        var rule = SpeculationRule(action: action)
        let sourceString = entry["source"] as? String ?? SpeculationRuleSource.list.rawValue
        guard let source = SpeculationRuleSource(rawValue: sourceString) else { return nil }
        rule.source = source

        if let rawURLs = entry["urls"] {
            let strings = stringList(rawURLs)
            rule.urls = strings.compactMap { URL(string: $0) }
            guard rule.urls.count == strings.count else { return nil }
        }

        if let whereClause = entry["where"] as? [String: Any] {
            rule.hrefMatches = hrefMatches(from: whereClause)
        }

        if source == .list && rule.urls.isEmpty && rule.hrefMatches.isEmpty { return nil }
        if source == .document && rule.hrefMatches.isEmpty { return nil }

        if let eagernessString = entry["eagerness"] as? String,
           let eagerness = SpeculationEagerness(rawValue: eagernessString) {
            rule.eagerness = eagerness
        }

        if let requires = entry["requires"] as? [String],
           requires.contains("anonymous-client-ip-when-cross-origin") {
            rule.requiresAnonymousClientIPWhenCrossOrigin = true
        }

        if let score = entry["score"] as? Double {
            rule.score = score
        } else if let score = entry["score"] as? Int {
            rule.score = Double(score)
        }

        rule.tag = entry["tag"] as? String

        if let targetString = entry["target_browsing_context_name_hint"] as? String,
           let target = SpeculationRuleTarget(rawValue: targetString) {
            rule.target = target
        }

        rule.noVarySearchHint = entry["no_vary_search_hint"] as? Bool ?? false
        return rule
    }

    private static func stringList(_ value: Any) -> [String] {
        if let single = value as? String { return [single] }
        if let list = value as? [String] { return list }
        return []
    }

    private static func hrefMatches(from clause: [String: Any]) -> [String] {
        if let matches = clause["href_matches"] {
            return stringList(matches)
        }
        if let andClauses = clause["and"] as? [[String: Any]] {
            return andClauses.flatMap { hrefMatches(from: $0) }
        }
        if let orClauses = clause["or"] as? [[String: Any]] {
            return orClauses.flatMap { hrefMatches(from: $0) }
        }
        if let notClause = clause["not"] as? [String: Any] {
            return hrefMatches(from: notClause)
        }
        return []
    }
}

enum SpeculationURLPattern {
    static func matches(_ pattern: String, url: URL) -> Bool {
        guard let regex = regex(for: pattern) else { return false }
        let candidates = [
            url.absoluteString,
            "\(url.path)\(url.query.map { "?\($0)" } ?? "")"
        ]
        return candidates.contains { candidate in
            regex.firstMatch(in: candidate, options: [], range: NSRange(candidate.startIndex..., in: candidate)) != nil
        }
    }

    static func regex(for pattern: String) -> NSRegularExpression? {
        var body = ""
        var index = pattern.startIndex
        while index < pattern.endIndex {
            let character = pattern[index]
            switch character {
            case "*":
                let next = pattern.index(after: index)
                if next < pattern.endIndex, pattern[next] == "*" {
                    body += ".*"
                    index = pattern.index(after: next)
                    continue
                }
                body += "[^/]*"
            case "{":
                body += "("
            case "}":
                body += ")"
            case "\\":
                body += "\\\\"
            default:
                body += NSRegularExpression.escapedPattern(for: String(character))
            }
            index = pattern.index(after: index)
        }
        return try? NSRegularExpression(pattern: "^\(body)$", options: [.caseInsensitive])
    }
}
