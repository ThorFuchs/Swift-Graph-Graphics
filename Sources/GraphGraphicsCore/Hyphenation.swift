// SPDX-License-Identifier: Apache-2.0

/// Where a word that is wider than its line may be divided, without a dictionary.
///
/// A joint of a German compound comes first ("Redaktions-schluss"), then the start of a syllable ("Win-terheft"). A line
/// breaker with the rules of a language would find more places, but it is not on every platform and a drawing must not
/// depend on the platform.
enum Hyphenation {
    private static let joints = ["ungs", "ions", "heits", "keits", "schafts", "fahrts", "täts"]
    private static let vowels = Set("aeiouyäöüáàâéèêëíìîïóòôúùû")
    /// Consonants that begin a syllable together.
    private static let onsets: Set<String> = [
        "sch", "schl", "schm", "schn", "schr", "schw", "ch", "ph", "th", "qu", "st", "str", "sp", "spr", "bl", "br", "dr", "fl", "fr", "gl", "gr", "kl", "kn", "kr", "pf", "pfl", "pl", "pr", "tr", "zw",
    ]

    /// The longest good first part with at most `limit` characters. At least three characters stay on each side.
    static func place(in word: String, upTo limit: Int) -> Int? {
        let letters = Array(word.lowercased()), last = min(limit, letters.count - 3)
        guard letters.count == word.count, last >= 3 else { return nil }
        let places = (3...last).reversed()
        return places.first { end in end >= 6 && joints.contains { letters[..<end].reversed().starts(with: $0.reversed()) } && letters[end].isLetter }
            ?? places.first { begins($0, letters) }
    }
    private static func begins(_ start: Int, _ letters: [Character]) -> Bool {
        guard !vowels.contains(letters[start]), letters[start].isLetter, letters[..<start].contains(where: vowels.contains) else { return false }
        var end = start
        while end < letters.count, letters[end].isLetter, !vowels.contains(letters[end]) { end += 1 }
        guard end < letters.count, vowels.contains(letters[end]) || end - start == 1 && letters[start] == "q" else { return false }
        func opens(_ from: Int) -> Bool { end - from == 1 || onsets.contains(String(letters[from..<end])) }
        // The longest group that can open a syllable belongs together.
        return opens(start) && !(1...4).contains { back in
            start - back >= 0 && letters[(start - back)..<start].allSatisfy { $0.isLetter && !vowels.contains($0) } && opens(start - back)
        }
    }
}
