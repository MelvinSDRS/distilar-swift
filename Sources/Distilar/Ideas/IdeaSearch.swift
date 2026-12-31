import Foundation

/// What a person types to find an idea, matched on the device: its words in
/// any order, begun or slightly misspelt, whatever their case and accents.
struct IdeaSearch {
    /// An idea's words, ready to be searched.
    struct Entry {
        fileprivate let fields: [(words: [String], weight: Double)]

        init(_ idea: Idea) {
            fields = [
                (IdeaSearch.words(of: idea.title), 1),
                (IdeaSearch.words(of: (idea.searchWords ?? []).joined(separator: " ")), 0.8),
                (IdeaSearch.words(of: idea.description), 0.6),
            ]
        }
    }

    private let words: [String]

    init(_ text: String) {
        words = Self.words(of: text)
    }

    /// The ideas that hold every word, the best matches first. When none
    /// does, those that hold at least half of what was typed, by letters: a
    /// word too many should not hide the idea, nor a small one find it.
    func results(in ideas: [Idea], entries: [Idea.ID: Entry]) -> [Idea] {
        guard !words.isEmpty else { return ideas }
        let typed = Double(words.reduce(0) { $0 + $1.count })
        let found = ideas.enumerated().compactMap { place, idea -> (idea: Idea, place: Int, held: Double, score: Double)? in
            let entry = entries[idea.id] ?? Entry(idea)
            var held = 0.0
            var score = 0.0
            for word in words {
                let best = entry.fields.map { field in
                    field.weight * (field.words.lazy.map { Self.likeness(of: word, to: $0) }.max() ?? 0)
                }.max() ?? 0
                guard best > 0 else { continue }
                held += Double(word.count)
                score += best * Double(word.count)
            }
            return held * 2 >= typed ? (idea, place, held, score) : nil
        }
        let most = found.map(\.held).max() ?? 0
        return found
            .filter { most < typed || $0.held == typed }
            .sorted { ($0.held, $0.score, -$0.place) > ($1.held, $1.score, -$1.place) }
            .map(\.idea)
    }

    /// Letters that have no accent to drop, yet that people type otherwise.
    private static let spellings: [Character: String] = [
        "ł": "l", "ø": "o", "đ": "d", "ß": "ss", "œ": "oe", "æ": "ae",
    ]

    private static func words(of text: String) -> [String] {
        let plain = text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil).lowercased()
        return plain.split { !$0.isLetter && !$0.isNumber }.map { word in
            word.reduce(into: "") { $0 += spellings[$1] ?? String($1) }
        }
    }

    /// From 0, unlike, to 1, the same word.
    private static func likeness(of typed: String, to word: String) -> Double {
        if word.hasPrefix(typed) { return word.count == typed.count ? 1 : 0.9 }
        // Japanese writes no spaces, so a word can start anywhere in it.
        if typed.count >= 4 || typed.unicodeScalars.contains(where: { $0.value >= 0x3040 }), word.contains(typed) { return 0.7 }
        guard typed.count >= 5, typed.first == word.first else { return 0 }
        return typos(in: typed, startOf: word) <= (typed.count >= 9 ? 2 : 1) ? 0.5 : 0
    }

    /// How many letters to add, drop, change or swap with the next to turn
    /// `typed` into the start of `word`.
    private static func typos(in typed: String, startOf word: String) -> Int {
        let a = Array(typed), b = Array(word.prefix(typed.count + 2))
        var older: [Int] = []
        var row = Array(0...b.count)
        for i in 1...a.count {
            var next = [i]
            for j in 1..<(b.count + 1) {
                var cost = min(row[j] + 1, next[j - 1] + 1, row[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1))
                if i > 1, j > 1, a[i - 1] == b[j - 2], a[i - 2] == b[j - 1] {
                    cost = min(cost, older[j - 2] + 1)
                }
                next.append(cost)
            }
            (older, row) = (row, next)
        }
        return row.min() ?? 0
    }
}
