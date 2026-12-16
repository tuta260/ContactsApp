import Foundation

enum VoiceCommand: Equatable {
    /// Index into the buckets sorted by `sortOrder`.
    case bucket(Int)
    case skip
    case undo
}

/// Turns a spoken transcript into a sorting command by looking for bucket
/// keywords, bucket names, bucket numbers ("three"), "skip" or "undo".
nonisolated enum VoiceMatcher {
    struct Phrase {
        let words: String
        let command: VoiceCommand
    }

    private static let numberWords = ["one", "two", "three", "four", "five", "six", "seven", "eight", "nine"]

    static func vocabulary(names: [String], keywords: [[String]]) -> [Phrase] {
        var phrases: [Phrase] = []
        for (index, name) in names.enumerated() {
            var words = Set((keywords[safe: index] ?? []).map(normalize))
            words.insert(normalize(name))
            if index < numberWords.count {
                words.insert(numberWords[index])
                words.insert(String(index + 1))
            } else if index == 9 {
                words.insert("ten")
                words.insert("zero")
                words.insert("10")
            }
            phrases += words.filter { !$0.isEmpty }.map { Phrase(words: $0, command: .bucket(index)) }
        }
        phrases += ["skip", "next", "pass", "not sure"].map { Phrase(words: $0, command: .skip) }
        phrases += ["undo", "go back"].map { Phrase(words: $0, command: .undo) }
        return phrases
    }

    /// The command for the phrase said most recently. If two phrases end at
    /// the same spot, the longer one wins ("close friend" over "friend").
    static func match(_ transcript: String, in vocabulary: [Phrase]) -> VoiceCommand? {
        let text = " " + normalize(transcript) + " "
        var best: (end: Int, length: Int, command: VoiceCommand)?
        for phrase in vocabulary {
            guard let range = text.range(of: " \(phrase.words) ", options: .backwards) else { continue }
            let end = text.distance(from: text.startIndex, to: range.upperBound)
            let length = phrase.words.count
            if let current = best, end < current.end || (end == current.end && length <= current.length) {
                continue
            }
            best = (end, length, phrase.command)
        }
        return best?.command
    }

    static func normalize(_ text: String) -> String {
        let lowered = text.lowercased().replacingOccurrences(of: "&", with: " and ")
        let cleaned = lowered.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? Character($0) : " " }
        return String(cleaned).split(separator: " ").joined(separator: " ")
    }
}

extension Array {
    nonisolated subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
