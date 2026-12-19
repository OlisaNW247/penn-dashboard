import Foundation

/// "who took cis 2400?" in the degree chat, answered on the phone with no model
/// call. A model would have to be handed the friends' names to answer, and the
/// proposed privacy text does not allow that: names stay between the server's
/// `took` answer and this file. The matcher is deliberately narrow (a trigger
/// phrase and a course code); everything else goes to the advisor as before.
public enum FriendsQuestion {
    /// What the chat shows: one lowercase sentence per class, and the names
    /// for the chips under it.
    public struct Answer: Equatable, Sendable {
        public let text: String
        public let names: [String]
    }

    private static let triggers = [
        "who took", "who has taken", "who have taken", "who's taken", "whos taken", "who is taking",
        "who's taking", "whos taking", "who's in", "whos in", "who is in", "who are in", "anyone in",
        "anybody in", "anyone taking", "anybody taking", "anyone take", "anyone took",
        "does anyone i know", "do any of my friends",
    ]

    /// Words that sit before a number without being a subject.
    private static let notSubjects: Set<String> = [
        "class", "course", "the", "and", "for", "from", "with", "section", "sec", "in", "of", "a", "an",
    ]

    /// Normalised codes when `question` asks who took / who is in / is taking a
    /// course, else nil. Without a code there is nothing to look up, so a
    /// trigger alone is nil too.
    public static func codes(in question: String) -> [String]? {
        let text = question.lowercased().replacingOccurrences(of: "\u{2019}", with: "'")
        guard triggers.contains(where: { text.contains($0) }), !text.contains("in charge") else { return nil }

        guard let regex = try? NSRegularExpression(pattern: #"\b([a-z]{2,5})[\s\-]*(\d{3,4}[a-z]?)\b"#) else { return nil }
        let ns = text as NSString
        var out: [String] = []
        func add(_ prefix: String, _ number: String) {
            guard !notSubjects.contains(prefix), let code = FriendsCourseCode.normalize(prefix + number),
                  !out.contains(code) else { return }
            out.append(code)
        }
        for match in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            let prefix = ns.substring(with: match.range(at: 1))
            let number = ns.substring(with: match.range(at: 2))
            add(prefix, number)
            // "cis 2400 and 2620": bare numbers after a joiner reuse the prefix.
            var tail = ns.substring(from: match.range.upperBound)
            while let joined = try? NSRegularExpression(pattern: #"^\s*(?:,|&|and|or)\s*(\d{3,4}[a-z]?)\b"#)
                .firstMatch(in: tail, range: NSRange(location: 0, length: (tail as NSString).length)) {
                let t = tail as NSString
                add(prefix, t.substring(with: joined.range(at: 1)))
                tail = t.substring(from: joined.range.upperBound)
            }
        }
        return out.isEmpty ? nil : out
    }

    /// The answer from what the server's `took` said, topped up with the
    /// snapshot's friends who are in the class now (so an answer still reads
    /// right offline). One sentence group per code:
    /// "alex took it in fall 2025. priya is in it now." or
    /// "nobody you know yet." With several codes each group is led by its code.
    public static func answer(codes: [String], took: [FriendsTookCourse], snapshot: FriendsSnapshot) -> Answer {
        var pool: [FriendsPerson] = snapshot.friends.map(\.person)
        for course in took {
            pool += course.took.map { FriendsPerson(id: $0.id, firstName: $0.firstName, lastName: $0.lastName) }
            pool += course.taking
        }
        var names: [String] = []
        var parts: [String] = []
        for code in codes {
            let entry = took.first { FriendsCourseCode.normalize($0.code) == code }
            var taking = entry?.taking ?? []
            for friend in snapshot.friends(in: code) where !taking.contains(where: { $0.id == friend.id }) {
                taking.append(friend.person)
            }
            let sentence = sentences(took: entry?.took ?? [], taking: taking, pool: pool, names: &names)
            parts.append(codes.count > 1 ? "\(code.lowercased()): \(sentence)" : sentence)
        }
        var seen = Set<String>()
        return Answer(text: parts.joined(separator: " "), names: names.filter { seen.insert($0).inserted })
    }

    private static func sentences(took: [FriendsTook], taking: [FriendsPerson],
                                  pool: [FriendsPerson], names: inout [String]) -> String {
        var lines: [String] = []
        // Group by term, in the order the terms first appear.
        var termOrder: [String] = []
        var byTerm: [String: [FriendsTook]] = [:]
        for person in took {
            let term = person.term?.trimmingCharacters(in: .whitespaces) ?? ""
            if byTerm[term] == nil { termOrder.append(term) }
            byTerm[term, default: []].append(person)
        }
        for term in termOrder {
            let people = byTerm[term] ?? []
            let shown = people.map { FriendsNames.short(FriendsPerson(id: $0.id, firstName: $0.firstName, lastName: $0.lastName), among: pool) }
            names += shown
            let when = term.isEmpty ? "" : " in \(term)"
            lines.append("\(FriendsNames.list(shown)) took it\(when).")
        }
        if !taking.isEmpty {
            let shown = taking.map { FriendsNames.short($0, among: pool) }
            names += shown
            lines.append("\(FriendsNames.list(shown)) \(shown.count == 1 ? "is" : "are") in it now.")
        }
        return lines.isEmpty ? "nobody you know yet." : lines.joined(separator: " ")
    }
}
