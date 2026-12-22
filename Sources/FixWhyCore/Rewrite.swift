import Foundation

public struct Change: Codable, Equatable, Sendable {
    public var before: String
    public var after: String
    public var why: String

    public init(before: String, after: String, why: String) {
        self.before = before
        self.after = after
        self.why = why
    }
}

public struct Rewrite: Codable, Equatable, Sendable {
    public var rewritten: String
    public var changes: [Change]

    public init(rewritten: String, changes: [Change]) {
        self.rewritten = rewritten
        self.changes = changes
    }

    static var schema: [String: Any] {
        func object(_ properties: [String: Any]) -> [String: Any] {
            [
                "type": "object", "additionalProperties": false,
                "required": properties.keys.sorted(), "properties": properties,
            ]
        }
        let string = ["type": "string"]
        return object([
            "rewritten": string,
            "changes": ["type": "array", "items": object(["before": string, "after": string, "why": string])],
        ])
    }

    /// Drops explanations that quote words found in neither text, so learners don't study a change that never happened.
    public func grounded(in original: String) -> Rewrite {
        let source = Self.normalize(original)
        let result = Self.normalize(rewritten)
        let real = changes.filter { change in
            let before = Self.normalize(change.before)
            let after = Self.normalize(change.after)
            return change.before != change.after && source.contains(before) && result.contains(after)
        }
        return Rewrite(rewritten: rewritten, changes: real)
    }

    private static func normalize(_ text: String) -> String {
        text.lowercased()
            .replacingOccurrences(of: "[‘’]", with: "'", options: .regularExpression)
            .replacingOccurrences(of: "[“”]", with: "\"", options: .regularExpression)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
    }
}

extension String {
    /// Replaces the text but keeps the spaces and line breaks that surrounded the selection.
    public func replacingCore(with text: String) -> String {
        guard let first = firstIndex(where: { !$0.isWhitespace }),
              let last = lastIndex(where: { !$0.isWhitespace }) else { return text }
        return self[..<first] + text + self[index(after: last)...]
    }

    public var isBlank: Bool { allSatisfy(\.isWhitespace) }
}

/// Reads the "rewritten" value out of JSON that is still arriving.
public func partialRewritten(in json: String) -> String? {
    guard let range = json.range(of: "\"rewritten\"\\s*:\\s*\"", options: .regularExpression) else { return nil }
    var body = ""
    var escaped = false
    for character in json[range.upperBound...] {
        if escaped { escaped = false } else if character == "\\" { escaped = true } else if character == "\"" { break }
        body.append(character)
    }
    // The tail may stop in the middle of an escape such as \u20, so trim until it decodes.
    for _ in 0..<13 {
        if let text = try? JSONDecoder().decode(String.self, from: Data("\"\(body)\"".utf8)) { return text }
        if body.isEmpty { return nil }
        body.removeLast()
    }
    return nil
}

/// Part of the rewritten text. `fix` is set when the words differ from the original.
public struct MarkedPiece: Equatable, Sendable {
    public struct Fix: Equatable, Sendable {
        /// The words this replaced. Empty when the words are new.
        public var old: String
        public var why: String?
    }

    public var text: String
    public var fix: Fix?
}

/// Marks what changed in the rewritten text and finds the explanation for each place.
/// The marks come from comparing both texts, so they are right even when an explanation is missing.
public func markedPieces(original: String, rewrite: Rewrite) -> [MarkedPiece] {
    let new = rewrite.rewritten
    let oldTokens = tokens(original), newTokens = tokens(new)
    var removed = Set<Int>(), inserted = Set<Int>()
    for change in newTokens.map({ new[$0] }).difference(from: oldTokens.map { original[$0] }) {
        switch change {
        case .remove(let offset, _, _): removed.insert(offset)
        case .insert(let offset, _, _): inserted.insert(offset)
        }
    }

    // Walk both texts together. Neighbouring changes become one hunk.
    var hunks: [(old: Range<Int>, new: Range<Int>)] = []
    var o = 0, n = 0
    while o < oldTokens.count || n < newTokens.count {
        let start = (o, n)
        while removed.contains(o) { o += 1 }
        while inserted.contains(n) { n += 1 }
        if start == (o, n) {
            o += 1
            n += 1
            continue
        }
        var hunk = (old: start.0..<o, new: start.1..<n)
        // A removed word or a new full stop is hard to see alone, so show it with the word next to it.
        let visible = hunk.new.contains { new[newTokens[$0]].contains { $0.isWordPart } }
        if !visible {
            if let last = hunks.last, last.new.upperBound == hunk.new.lowerBound, last.old.upperBound == hunk.old.lowerBound {
                hunk = (last.old.lowerBound..<o, last.new.lowerBound..<n)
                hunks.removeLast()
            } else if hunk.new.lowerBound > 0, hunk.old.lowerBound > 0 {
                hunk = (hunk.old.lowerBound - 1..<o, hunk.new.lowerBound - 1..<n)
                if let last = hunks.last, last.new.upperBound > hunk.new.lowerBound {
                    hunk = (last.old.lowerBound..<o, last.new.lowerBound..<n)
                    hunks.removeLast()
                }
            } else if n < newTokens.count, o < oldTokens.count {
                o += 1
                n += 1
                hunk = (hunk.old.lowerBound..<o, hunk.new.lowerBound..<n)
            }
        }
        hunks.append(hunk)
    }

    let explained = rewrite.changes.map { change in
        (old: find(change.before, in: original), new: find(change.after, in: new), why: change.why)
    }
    var pieces: [MarkedPiece] = []
    var position = new.startIndex
    for hunk in hunks where !hunk.new.isEmpty {
        let range = newTokens[hunk.new.lowerBound].lowerBound..<newTokens[hunk.new.upperBound - 1].upperBound
        let oldRange = hunk.old.isEmpty ? nil : oldTokens[hunk.old.lowerBound].lowerBound..<oldTokens[hunk.old.upperBound - 1].upperBound
        // The shortest matching quote is the most exact one.
        let match = explained.filter { item in
            item.new.contains { $0.overlaps(range) } || (oldRange.map { r in item.old.contains { $0.overlaps(r) } } ?? false)
        }.min { length($0.new, new) < length($1.new, new) }
        if position < range.lowerBound { pieces.append(MarkedPiece(text: String(new[position..<range.lowerBound]))) }
        pieces.append(MarkedPiece(
            text: String(new[range]), fix: .init(old: oldRange.map { String(original[$0]) } ?? "", why: match?.why)))
        position = range.upperBound
    }
    if position < new.endIndex { pieces.append(MarkedPiece(text: String(new[position...]))) }
    return pieces
}

private func length(_ ranges: [Range<String.Index>], _ text: String) -> Int {
    ranges.first.map { text.distance(from: $0.lowerBound, to: $0.upperBound) } ?? .max
}

/// Every place the quote appears as whole words, ignoring case and quote style.
private func find(_ quote: String, in text: String) -> [Range<String.Index>] {
    let words = tokens(quote).map { plain(quote[$0]) }
    let all = tokens(text)
    guard !words.isEmpty, all.count >= words.count else { return [] }
    return (0...(all.count - words.count)).compactMap { start in
        let slice = all[start..<start + words.count]
        guard slice.map({ plain(text[$0]) }) == words else { return nil }
        return slice.first!.lowerBound..<slice.last!.upperBound
    }
}

private func plain(_ word: Substring) -> String {
    word.lowercased().replacingOccurrences(of: "’", with: "'")
}

/// Words and single punctuation marks, without spaces.
private func tokens(_ text: String) -> [Range<String.Index>] {
    var result: [Range<String.Index>] = []
    var index = text.startIndex
    while index < text.endIndex {
        let start = index
        let isWord = text[index].isWordPart
        index = text.index(after: index)
        while isWord, index < text.endIndex, text[index].isWordPart { index = text.index(after: index) }
        if !text[start].isWhitespace { result.append(start..<index) }
    }
    return result
}

private extension Character {
    var isWordPart: Bool { isLetter || isNumber || self == "'" || self == "’" }
}
