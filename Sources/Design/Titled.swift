import Foundation

extension String {
    /// The words that stay lower case inside a label; the same list is in scripts/label-check.py.
    private static let smallWords: Set<String> = ["a", "an", "the", "and", "or", "but", "of", "to", "in", "on", "at",
                                                  "by", "for", "from", "with"]

    /// A name as a label: every word starts with a capital, except small words in the middle ("Free Time",
    /// "Medication and Supplements Routine"). For names and words the server sends; words written in the
    /// app are typed that way, and scripts/label-check.py checks them. Never for a title he typed himself.
    /// A full sentence stays as it is.
    var titled: String {
        if hasSuffix(".") || hasSuffix("…") { return self }
        let words = components(separatedBy: " ")
        return words.enumerated().map { index, word in
            let inside = index > 0 && index < words.count - 1
            if inside, String.smallWords.contains(word.lowercased()) { return word.lowercased() }
            // "To-Dos", "(Free Time)", but "7am".
            return word.components(separatedBy: "-").map { part in
                let bracket = part.prefix { $0 == "(" }
                let rest = part.dropFirst(bracket.count)
                return bracket + rest.prefix(1).uppercased() + rest.dropFirst()
            }.joined(separator: "-")
        }.joined(separator: " ")
    }
}
