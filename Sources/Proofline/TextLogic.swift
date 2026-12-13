import Foundation

/// One thing that should change. `range` is in UTF-16 units of the text it belongs to.
struct Issue: Identifiable, Equatable {
    var id = UUID()
    var range: NSRange
    var original: String
    var replacement: String
    var sentence: String
    var explanation: String?

    /// A label for changes that are easy to miss when comparing the two versions.
    var hint: String? {
        let a = original.lowercased(), b = replacement.lowercased()
        if a == b { return "Capital letters" }
        if a.filter({ !$0.isPunctuation }) == b.filter({ !$0.isPunctuation }) { return "Punctuation" }
        if a.filter({ !$0.isWhitespace }) == b.filter({ !$0.isWhitespace }) { return "Spacing" }
        return nil
    }
}

struct Chunk {
    var location: Int   // UTF-16 offset in the full text
    var text: String
}

enum TextLogic {

    // MARK: Splitting

    /// Splits text into short pieces (never across lines) so the small on-device model
    /// stays accurate and inside its context window. Surrounding whitespace is left out.
    static func chunks(of text: String, limit: Int = 400) -> [Chunk] {
        let ns = text as NSString
        var result: [Chunk] = []

        func add(_ range: NSRange) {
            let piece = ns.substring(with: range)
            let trimmed = piece.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.contains(where: { $0.isLetter }) else { return }
            let lead = (piece as NSString).range(of: trimmed).location
            result.append(Chunk(location: range.location + lead, text: trimmed))
        }

        ns.enumerateSubstrings(in: NSRange(location: 0, length: ns.length), options: .byLines) { _, line, _, _ in
            var current = NSRange(location: line.location, length: 0)
            ns.enumerateSubstrings(in: line, options: .bySentences) { _, sentence, _, _ in
                if current.length > 0 && current.length + sentence.length > limit {
                    add(current)
                    current = NSRange(location: sentence.location, length: 0)
                }
                current.length = NSMaxRange(sentence) - current.location
            }
            if current.length > 0 { add(current) }
        }
        return result
    }

    // MARK: Diffing

    static func tokens(_ s: String) -> [String] {
        var out: [String] = []
        var current = ""
        var kind = 0   // 1 = word, 2 = space
        func flush() {
            if !current.isEmpty { out.append(current) }
            current = ""
            kind = 0
        }
        for c in s {
            let isCJK = c.unicodeScalars.contains {
                (0x3040...0x30FF).contains($0.value) || (0x3400...0x9FFF).contains($0.value)
            }
            let k: Int
            if isCJK { k = 0 }
            else if c.isLetter || c.isNumber || (kind == 1 && (c == "'" || c == "’")) { k = 1 }
            else if c.isWhitespace { k = 2 }
            else { k = 0 }
            if k == 0 { flush(); out.append(String(c)); continue }
            if k != kind { flush() }
            kind = k
            current.append(c)
        }
        flush()
        return out
    }

    /// Removes differences you can't see or that are only typographic: quote and dash styles,
    /// "…" against "...", double or non-breaking spaces and invisible characters.
    static func canonical(_ s: String) -> String {
        var out = s.precomposedStringWithCanonicalMapping
        for (from, to) in [("’", "'"), ("‘", "'"), ("“", "\""), ("”", "\""), ("„", "\""),
                           ("–", "-"), ("—", "-"), ("…", "..."),
                           ("\u{00AD}", ""), ("\u{200B}", ""), ("\u{FEFF}", "")] {
            out = out.replacingOccurrences(of: from, with: to, options: .literal)
        }
        return out.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
    }

    private static func isSameText(_ old: String, _ new: String, punctuation: Bool) -> Bool {
        var a = canonical(old), b = canonical(new)
        if !punctuation {
            // The user turned these fixes off, so drop them even if the model made them anyway.
            a = a.lowercased().filter { !$0.isPunctuation }
            b = b.lowercased().filter { !$0.isPunctuation }
        }
        return a == b
    }

    private static func isWord(_ token: String) -> Bool {
        token.contains { $0.isLetter || $0.isNumber }
    }

    private struct Hunk {
        var old: Range<Int>
        var new: Range<Int>
    }

    /// Compares the original with the corrected version and returns the differences.
    static func issues(original: String, corrected: String, punctuation: Bool = true) -> [Issue] {
        let a = tokens(original), b = tokens(corrected)
        var removed = Set<Int>(), inserted = Set<Int>()
        for change in b.map(canonical).difference(from: a.map(canonical)) {
            switch change {
            case .remove(let i, _, _): removed.insert(i)
            case .insert(let j, _, _): inserted.insert(j)
            }
        }

        var hunks: [Hunk] = []
        var i = 0, j = 0
        while i < a.count || j < b.count {
            if removed.contains(i) || inserted.contains(j) {
                let i0 = i, j0 = j
                while removed.contains(i) { i += 1 }
                while inserted.contains(j) { j += 1 }
                hunks.append(Hunk(old: i0..<i, new: j0..<j))
            } else {
                i += 1
                j += 1
            }
        }

        hunks.removeAll {
            isSameText(a[$0.old].joined(), b[$0.new].joined(), punctuation: punctuation)
        }

        // Join changes that only have a space between them.
        func merge(_ list: [Hunk]) -> [Hunk] {
            var out: [Hunk] = []
            for h in list {
                if let last = out.last,
                   h.old.lowerBound <= last.old.upperBound
                    || a[last.old.upperBound..<h.old.lowerBound].allSatisfy({ $0.allSatisfy(\.isWhitespace) }) {
                    out[out.count - 1] = Hunk(
                        old: last.old.lowerBound..<max(last.old.upperBound, h.old.upperBound),
                        new: last.new.lowerBound..<max(last.new.upperBound, h.new.upperBound))
                } else {
                    out.append(h)
                }
            }
            return out
        }
        hunks = merge(hunks)

        // A missing comma or a doubled word needs a neighbouring word to be visible and clickable.
        for n in hunks.indices {
            var h = hunks[n]
            if a[h.old].contains(where: isWord) && b[h.new].contains(where: isWord) { continue }
            let floor = n > 0 ? hunks[n - 1].old.upperBound : 0
            let ceiling = n + 1 < hunks.count ? hunks[n + 1].old.lowerBound : a.count
            var found = false
            while !found && h.old.lowerBound > floor {
                h = Hunk(old: (h.old.lowerBound - 1)..<h.old.upperBound,
                         new: (h.new.lowerBound - 1)..<h.new.upperBound)
                found = isWord(a[h.old.lowerBound])
            }
            while !found && h.old.upperBound < ceiling {
                h = Hunk(old: h.old.lowerBound..<(h.old.upperBound + 1),
                         new: h.new.lowerBound..<(h.new.upperBound + 1))
                found = isWord(a[h.old.upperBound - 1])
            }
            hunks[n] = h
        }
        hunks = merge(hunks)

        return hunks.compactMap { h -> Issue? in
            let before = a[..<h.old.lowerBound].joined()
            let old = a[h.old].joined()
            let new = b[h.new].joined()
            if isSameText(old, new, punctuation: punctuation) { return nil }
            return Issue(
                range: NSRange(location: before.utf16.count, length: old.utf16.count),
                original: old,
                replacement: new,
                sentence: original)
        }
    }

    /// Rejects replies where the model answered or rewrote the text instead of proofreading it.
    static func isPlausible(original: String, corrected: String) -> Bool {
        if corrected.isEmpty { return false }
        if corrected.count > original.count * 8 / 5 + 40 { return false }
        let old = tokens(original).filter(isWord).map { $0.lowercased() }
        let new = tokens(corrected).filter(isWord).map { $0.lowercased() }
        if old.count < 6 { return new.count <= old.count * 2 + 2 }
        let kept = old.count - new.difference(from: old).removals.count
        return Double(kept) / Double(old.count) >= 0.4
    }

    // MARK: Applying and editing

    /// Applies all issues. Returns the new text and the issues with ranges pointing into it.
    static func apply(_ issues: [Issue], to text: String) -> (String, [Issue]) {
        let result = NSMutableString(string: text)
        var moved: [Issue] = []
        var shift = 0
        for issue in issues.sorted(by: { $0.range.location < $1.range.location }) {
            let target = NSRange(location: issue.range.location + shift, length: issue.range.length)
            result.replaceCharacters(in: target, with: issue.replacement)
            var copy = issue
            copy.range = NSRange(location: target.location, length: issue.replacement.utf16.count)
            shift += copy.range.length - target.length
            moved.append(copy)
        }
        return (result as String, moved)
    }

    /// Keeps highlights in place while the user types. Issues that were edited are dropped.
    static func shift(_ issues: [Issue], from old: String, to new: String) -> [Issue] {
        let a = Array(old.utf16), b = Array(new.utf16)
        var start = 0
        while start < a.count && start < b.count && a[start] == b[start] { start += 1 }
        var end = 0
        while end < a.count - start && end < b.count - start && a[a.count - 1 - end] == b[b.count - 1 - end] { end += 1 }
        let oldEnd = a.count - end
        let delta = b.count - a.count
        return issues.compactMap { issue in
            var copy = issue
            if NSMaxRange(issue.range) <= start { return copy }
            if issue.range.location >= oldEnd {
                copy.range.location += delta
                return copy
            }
            return nil
        }
    }
}
