import Foundation

/// Writes Whisper's words in the caption scripts. English technical words stay in Latin letters.
public enum CaptionScripts {
    /// Devanagari Hindi, with technical words put back into English.
    public static func hindi(_ word: String) -> String {
        let (core, before, after) = split(word)
        guard let english = technicalWords[key(core)] else { return word }
        return before + english + after
    }

    /// Everyday Roman Hinglish.
    public static func hinglish(_ word: String) -> String {
        let (core, before, after) = split(word)
        guard core.unicodeScalars.contains(where: isDevanagari) else { return latinPunctuation(word) }
        let roman = technicalWords[key(core)] ?? commonWords[key(core)] ?? HinglishText.romanise(core)
        return latinPunctuation(before + roman + after)
    }

    // MARK: Helpers

    private static func isDevanagari(_ scalar: Unicode.Scalar) -> Bool { (0x0900...0x097F).contains(scalar.value) }

    /// Separates the punctuation around a word.
    private static func split(_ word: String) -> (core: String, before: String, after: String) {
        let punctuation = CharacterSet.punctuationCharacters.union(CharacterSet(charactersIn: "।॥"))
        let scalars = Array(word.unicodeScalars)
        var lower = 0, upper = scalars.count
        while lower < upper, punctuation.contains(scalars[lower]) { lower += 1 }
        while upper > lower, punctuation.contains(scalars[upper - 1]) { upper -= 1 }
        func string(_ range: Range<Int>) -> String {
            var view = String.UnicodeScalarView()
            view.append(contentsOf: scalars[range])
            return String(view)
        }
        return (string(lower..<upper), string(0..<lower), string(upper..<scalars.count))
    }

    private static func latinPunctuation(_ word: String) -> String {
        word.replacingOccurrences(of: "।", with: ".").replacingOccurrences(of: "॥", with: ".")
    }

    /// The same word can arrive composed or decomposed, with a chandrabindu or an anusvara.
    static func key(_ word: String) -> String {
        word.decomposedStringWithCanonicalMapping.replacingOccurrences(of: "\u{0901}", with: "\u{0902}")
    }

    private static func table(_ pairs: [String: String]) -> [String: String] {
        Dictionary(pairs.map { (key($0.key), $0.value) }, uniquingKeysWith: { first, _ in first })
    }

    /// Words whose usual Roman spelling the letter-by-letter rules don't produce.
    static let commonWords = table([
        "है": "hai", "हैं": "hain", "हूँ": "hoon", "हो": "ho", "था": "tha", "थी": "thi", "थे": "the",
        "में": "mein", "मैं": "main", "हम": "hum", "हमें": "humein", "हमारा": "humara", "हमारे": "humare",
        "आप": "aap", "आपको": "aapko", "तुम": "tum", "यह": "yeh", "ये": "ye", "वह": "woh", "वो": "wo",
        "और": "aur", "या": "ya", "कि": "ki", "की": "ki", "के": "ke", "का": "ka", "को": "ko", "से": "se",
        "पर": "par", "तो": "toh", "भी": "bhi", "ही": "hi", "न": "na", "ना": "na", "नहीं": "nahi",
        "हाँ": "haan", "जी": "ji", "क्या": "kya", "क्यों": "kyun", "क्योंकि": "kyunki", "कैसे": "kaise",
        "कब": "kab", "कहाँ": "kahan", "यहाँ": "yahan", "वहाँ": "wahan", "कौन": "kaun", "कितना": "kitna",
        "लेकिन": "lekin", "मगर": "magar", "फिर": "phir", "अगर": "agar", "जब": "jab", "तब": "tab",
        "अब": "ab", "बहुत": "bahut", "अच्छा": "achha", "ठीक": "theek", "मतलब": "matlab",
        "चाहिए": "chahiye", "लिए": "liye", "साथ": "saath", "बाद": "baad", "बात": "baat", "आज": "aaj",
        "कल": "kal", "वाला": "wala", "वाले": "wale", "वाली": "wali", "गया": "gaya", "गई": "gayi",
        "गए": "gaye", "हुआ": "hua", "हुई": "hui", "हुए": "hue", "रहा": "raha", "रही": "rahi",
        "रहे": "rahe", "करेंगे": "karenge", "पढ़ेंगे": "padhenge", "देखेंगे": "dekhenge",
        "देखो": "dekho", "समझो": "samjho", "होगा": "hoga", "होगी": "hogi", "होता": "hota",
        "होती": "hoti", "होते": "hote", "ज़्यादा": "zyada", "ज्यादा": "zyada", "थोड़ा": "thoda",
        "कुछ": "kuch", "सब": "sab", "कोई": "koi", "एक": "ek", "दो": "do", "तीन": "teen",
        "अपने": "apne", "अपना": "apna", "इसमें": "ismein", "उसमें": "usmein", "इसे": "ise",
        "उसे": "use", "इसका": "iska", "उसका": "uska", "यानी": "yaani", "सकते": "sakte",
        "सकता": "sakta", "सकती": "sakti", "चलो": "chalo", "बिना": "bina", "कभी": "kabhi",
        "पहले": "pehle", "सिर्फ": "sirf", "सिर्फ़": "sirf", "काफी": "kaafi", "काफ़ी": "kaafi",
        "चीज": "cheez", "चीज़": "cheez", "चीजों": "cheezon", "चीज़ों": "cheezon",
        "फायदा": "fayda", "फ़ायदा": "fayda", "जरूर": "zaroor", "ज़रूर": "zaroor",
    ])

    /// English words a teacher says mid-Hindi that Whisper tends to write in Devanagari.
    static let technicalWords = table([
        "रिकर्शन": "recursion", "रिकर्सन": "recursion", "रीकर्शन": "recursion", "रिकर्सिव": "recursive",
        "ऐरे": "array", "एरे": "array", "अरै": "array", "फंक्शन": "function", "फ़ंक्शन": "function",
        "लूप": "loop", "वेरिएबल": "variable", "वैरिएबल": "variable", "पॉइंटर": "pointer",
        "स्टैक": "stack", "क्यू": "queue", "ट्री": "tree", "ग्राफ": "graph", "ग्राफ़": "graph",
        "नोड": "node", "लिस्ट": "list", "लिंक्ड": "linked", "सॉर्ट": "sort", "सॉर्टिंग": "sorting",
        "सर्च": "search", "बाइनरी": "binary", "लीनियर": "linear", "इंडेक्स": "index",
        "एलिमेंट": "element", "स्ट्रिंग": "string", "इंटीजर": "integer", "बूलियन": "boolean",
        "क्लास": "class", "ऑब्जेक्ट": "object", "मेथड": "method", "रिटर्न": "return",
        "बेस": "base", "केस": "case", "कंडीशन": "condition", "एल्गोरिदम": "algorithm",
        "एल्गोरिथम": "algorithm", "कॉम्प्लेक्सिटी": "complexity", "टाइम": "time", "स्पेस": "space",
        "कोड": "code", "प्रोग्राम": "program", "कंपाइलर": "compiler", "इनपुट": "input",
        "आउटपुट": "output", "एरर": "error", "डेटा": "data", "डाटा": "data", "डेटाबेस": "database",
        "टेबल": "table", "रो": "row", "कॉलम": "column", "क्वेरी": "query", "जॉइन": "join",
        "इनर": "inner", "आउटर": "outer", "लेफ्ट": "left", "राइट": "right", "सिलेक्ट": "select",
        "सर्वर": "server", "क्लाइंट": "client", "नेटवर्क": "network", "प्रोटोकॉल": "protocol",
        "फोर्स": "force", "फ़ोर्स": "force", "मास": "mass", "एक्सेलरेशन": "acceleration",
        "वेलोसिटी": "velocity", "एनर्जी": "energy", "मोमेंटम": "momentum", "फ्रिक्शन": "friction",
        "ग्रेविटी": "gravity", "एंगल": "angle", "ट्रायंगल": "triangle", "साइन": "sine",
        "कोसाइन": "cosine", "थीटा": "theta", "इक्वेशन": "equation", "फॉर्मूला": "formula",
        "डेरिवेटिव": "derivative", "इंटीग्रल": "integral", "मैट्रिक्स": "matrix",
        "वेक्टर": "vector", "रिएक्शन": "reaction", "मॉलिक्यूल": "molecule", "एटम": "atom",
        "इलेक्ट्रॉन": "electron", "बॉन्ड": "bond", "एग्जांपल": "example", "एग्ज़ाम्पल": "example",
        "कॉन्सेप्ट": "concept", "टॉपिक": "topic", "क्वेश्चन": "question", "आंसर": "answer",
        "प्रॉब्लम": "problem", "सॉल्यूशन": "solution", "स्टेप": "step", "वैल्यू": "value",
        "स्ट्रक्चर": "structure", "बबल": "bubble", "मर्ज": "merge", "डाउट": "doubt",
        "एलेमेंट": "element", "टॉपिक्स": "topics",
        "सोर्ट": "sort", "सोर्टिंग": "sorting", "एलीमेंट": "element", "एलमेंट": "element", "एलमंट": "element",
        "एलिमेंट्स": "elements", "एलीमेंट्स": "elements", "एलमेंट्स": "elements", "एलमंट्स": "elements",
        "स्वैप": "swap", "स्वाप": "swap", "कंपेयर": "compare", "कंपेर": "compare", "कम्पेयर": "compare",
        "कंपेरिजन": "comparison", "कंपेरिजंस": "comparisons", "कंपेरिसंस": "comparisons",
        "कंपलेक्सिटी": "complexity", "कामप्लेक्सिटी": "complexity", "लिनियर": "linear", "लिनेर": "linear",
        "वर्स्ट": "worst", "बेस्ट": "best", "एवरेज": "average", "स्क्वेयर": "square", "स्क्वायर": "square",
        "एडजेसेंट": "adjacent", "एजेसेंट": "adjacent", "अजेसंट": "adjacent",
    ])
}
