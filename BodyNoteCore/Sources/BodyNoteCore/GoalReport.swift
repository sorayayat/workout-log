import Foundation

public extension JournalEntry {
    /// Reads the free text saved with this session. Exercise names and reusable notes are not match inputs.
    var reportsPersonalGoal: Bool {
        guard let matcher = GoalReportMatcher.bundled else { return false }
        return [note, after, before].contains(where: matcher.recognizes)
            || exercises.contains { matcher.recognizes($0.note) }
    }
}

private struct GoalReportMatcher {
    private struct Rules: Decodable {
        let statement, actor, ignoredPrefix, ignoredSuffix, pastEnding: String
        let reports: [String]
    }

    static let bundled: Self? = {
        guard let url = Bundle.module.url(forResource: "goal-report", withExtension: "json") else {
            assertionFailure("Missing bundled goal-report rules")
            return nil
        }
        do {
            let rules = try JSONDecoder().decode(Rules.self, from: Data(contentsOf: url))
            return try Self(rules)
        } catch {
            assertionFailure("Invalid bundled goal-report rules: \(error)")
            return nil
        }
    }()

    private let statements, reports, actors, ignoredPrefix, ignoredSuffix: NSRegularExpression

    private init(_ rules: Rules) throws {
        func pattern(_ source: String) throws -> NSRegularExpression {
            try NSRegularExpression(pattern: source, options: .caseInsensitive)
        }
        let phrases = rules.reports.map { $0.replacingOccurrences(of: "{past}", with: rules.pastEnding) }
        statements = try pattern(rules.statement)
        reports = try pattern("(?:" + phrases.joined(separator: "|") + ")(?![가-힣a-z0-9])")
        actors = try pattern(rules.actor)
        ignoredPrefix = try pattern(rules.ignoredPrefix)
        ignoredSuffix = try pattern(rules.ignoredSuffix)
    }

    func recognizes(_ input: String) -> Bool {
        guard !input.isEmpty else { return false }
        let text = input.precomposedStringWithCompatibilityMapping
        return statements.matches(in: text, range: NSRange(text.startIndex..., in: text)).contains { match in
            let sentence = (text as NSString).substring(with: match.range)
            guard !sentence.hasSuffix("?") else { return false }
            let range = NSRange(sentence.startIndex..., in: sentence)
            return reports.matches(in: sentence, range: range).contains { report in
                let prefix = (sentence as NSString).substring(to: report.range.location)
                let suffix = (sentence as NSString).substring(from: NSMaxRange(report.range))
                let before = NSRange(prefix.startIndex..., in: prefix)
                let after = NSRange(suffix.startIndex..., in: suffix)
                guard ignoredPrefix.firstMatch(in: prefix, range: before) == nil,
                      ignoredSuffix.firstMatch(in: suffix, range: after) == nil else { return false }
                // A journal's implicit speaker is its author. Group 1 marks an explicit other player.
                let lastActor = actors.matches(in: prefix, range: before).last
                return lastActor == nil || lastActor?.range(at: 1).location == NSNotFound
            }
        }
    }
}
