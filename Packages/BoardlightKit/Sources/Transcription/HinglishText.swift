import Foundation

/// Turns transcript text into comparable words.
///
/// Hinglish has no single written form: the same sentence can be typed in Devanagari or in Roman
/// letters, and Roman spellings vary. `strictWords` compares text as written; `lenientWords`
/// converts Devanagari to Roman and folds common spelling variants.
public enum HinglishText {
    /// Lowercased words with punctuation removed and Devanagari digits turned into 0-9.
    public static func strictWords(_ text: String) -> [String] {
        var cleaned = String.UnicodeScalarView()
        for scalar in text.precomposedStringWithCanonicalMapping.lowercased().unicodeScalars {
            switch scalar.value {
            case 0x0966...0x096F:
                cleaned.append(Unicode.Scalar(UInt8(scalar.value - 0x0966) + UInt8(ascii: "0")))
            case 0x0964, 0x0965:          // danda, double danda
                cleaned.append(" ")
            case 0x200C, 0x200D:          // zero-width (non-)joiner
                continue
            default:
                let isWordPart = CharacterSet.alphanumerics.contains(scalar)
                    || CharacterSet.nonBaseCharacters.contains(scalar)
                if isWordPart {
                    cleaned.append(scalar)
                } else if scalar != "'" && scalar != "’" {
                    cleaned.append(" ")
                }
            }
        }
        return String(cleaned).split(whereSeparator: \.isWhitespace).map(String.init)
    }

    /// `strictWords`, romanised and spelling-folded.
    public static func lenientWords(_ text: String) -> [String] {
        strictWords(text).map { fold(romanise($0)) }
    }

    // MARK: Romanisation

    private static let consonants: [UInt32: String] = [
        0x0915: "k", 0x0916: "kh", 0x0917: "g", 0x0918: "gh", 0x0919: "n",
        0x091A: "ch", 0x091B: "chh", 0x091C: "j", 0x091D: "jh", 0x091E: "n",
        0x091F: "t", 0x0920: "th", 0x0921: "d", 0x0922: "dh", 0x0923: "n",
        0x0924: "t", 0x0925: "th", 0x0926: "d", 0x0927: "dh", 0x0928: "n",
        0x092A: "p", 0x092B: "ph", 0x092C: "b", 0x092D: "bh", 0x092E: "m",
        0x092F: "y", 0x0930: "r", 0x0932: "l", 0x0933: "l", 0x0935: "v",
        0x0936: "sh", 0x0937: "sh", 0x0938: "s", 0x0939: "h",
    ]
    /// Consonants whose sound changes with a nukta (dot below).
    private static let nuktaForms: [UInt32: String] = [
        0x0915: "k", 0x0916: "kh", 0x0917: "g", 0x091C: "z", 0x0921: "d", 0x0922: "dh", 0x092B: "f",
    ]
    private static let independentVowels: [UInt32: String] = [
        0x0905: "a", 0x0906: "aa", 0x0907: "i", 0x0908: "ee", 0x0909: "u", 0x090A: "oo",
        0x090B: "ri", 0x090D: "e", 0x090F: "e", 0x0910: "ai", 0x0911: "o", 0x0913: "o", 0x0914: "au",
    ]
    private static let vowelSigns: [UInt32: String] = [
        0x093E: "aa", 0x093F: "i", 0x0940: "ee", 0x0941: "u", 0x0942: "oo", 0x0943: "ri",
        0x0945: "e", 0x0947: "e", 0x0948: "ai", 0x0949: "o", 0x094B: "o", 0x094C: "au",
    ]

    private struct Syllable {
        var onset = ""
        var vowel = ""
        /// The unwritten "a" after a consonant, which Hindi often leaves silent.
        var isInherent = false
        var coda = ""
    }

    /// Devanagari to everyday Roman Hindi. Text in other scripts is returned unchanged.
    public static func romanise(_ word: String) -> String {
        guard word.unicodeScalars.contains(where: { (0x0900...0x097F).contains($0.value) }) else { return word }
        var syllables: [Syllable] = []
        var lastConsonant: UInt32 = 0
        for scalar in word.decomposedStringWithCanonicalMapping.unicodeScalars {
            let v = scalar.value
            if let c = consonants[v] {
                syllables.append(Syllable(onset: c, vowel: "a", isInherent: true))
                lastConsonant = v
            } else if v == 0x093C, let form = nuktaForms[lastConsonant], !syllables.isEmpty {
                syllables[syllables.count - 1].onset = form
            } else if let sign = vowelSigns[v], !syllables.isEmpty {
                syllables[syllables.count - 1].vowel = sign
                syllables[syllables.count - 1].isInherent = false
            } else if v == 0x094D, !syllables.isEmpty {          // virama: no vowel
                syllables[syllables.count - 1].vowel = ""
                syllables[syllables.count - 1].isInherent = false
            } else if let vowel = independentVowels[v] {
                syllables.append(Syllable(vowel: vowel))
            } else if v == 0x0901 || v == 0x0902, !syllables.isEmpty {   // nasal marks
                syllables[syllables.count - 1].coda = "n"
            } else if v == 0x0903, !syllables.isEmpty {
                syllables[syllables.count - 1].coda = "h"
            } else if !(0x0900...0x097F).contains(v) {
                syllables.append(Syllable(onset: String(scalar)))
            }
        }

        // Schwa deletion, right to left: drop a final unwritten "a", and a medial one that sits
        // between two voiced syllables (करता -> karta, समझना -> samajhna).
        if syllables.count > 1 {
            for i in stride(from: syllables.count - 1, through: 1, by: -1) {
                guard syllables[i].isInherent, syllables[i].coda.isEmpty else { continue }
                let isLast = i == syllables.count - 1
                let isMedial = !isLast && !syllables[i - 1].vowel.isEmpty && syllables[i - 1].coda.isEmpty
                    && !syllables[i + 1].vowel.isEmpty && !syllables[i + 1].onset.isEmpty
                if isLast || isMedial {
                    syllables[i].vowel = ""
                    syllables[i].isInherent = false
                }
            }
        }
        // A long vowel at the end of a word is normally typed short: करता "karta", लड़की "ladki".
        if syllables.count > 1, syllables[syllables.count - 1].coda.isEmpty,
           let short = ["aa": "a", "ee": "i", "oo": "u"][syllables[syllables.count - 1].vowel] {
            syllables[syllables.count - 1].vowel = short
        }
        return syllables.map { $0.onset + $0.vowel + $0.coda }.joined()
    }

    // MARK: Folding

    private static let foldingRules: [(String, String)] = [
        ("aa", "a"), ("ee", "i"), ("ii", "i"), ("oo", "u"), ("uu", "u"),
        ("w", "v"), ("ph", "f"), ("z", "j"), ("chh", "ch"), ("cch", "ch"), ("nb", "mb"), ("np", "mp"),
    ]

    /// Frequent Hinglish words whose spellings differ by more than the rules above.
    private static let aliases: [String: String] = [
        "men": "me", "mein": "me",
        "he": "hai",
        "nahin": "nahi", "nhi": "nahi", "nai": "nahi",
        "yah": "ye", "yeh": "ye",
        "voh": "vo", "vah": "vo",
        "toh": "to",
        "hun": "hu",
        "ham": "hum",
        "bahot": "bahut", "bohot": "bahut",
        "kyon": "kyun", "kyu": "kyun",
    ]

    static func fold(_ word: String) -> String {
        var out = word
        for (from, to) in foldingRules {
            out = out.replacingOccurrences(of: from, with: to)
        }
        return aliases[out] ?? out
    }
}
