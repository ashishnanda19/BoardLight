import Foundation

/// Telling the words that carry a topic from the ones that only hold a sentence together,
/// in all three caption scripts.
public enum Words {
    public static func key(_ word: String) -> String {
        word.lowercased().trimmingCharacters(in: CharacterSet.punctuationCharacters.union(.symbols).union(.whitespaces))
    }

    /// The word if it says something about the topic, else nil.
    public static func content(_ word: String) -> String? {
        let key = key(word)
        let devanagari = key.unicodeScalars.contains { (0x0900...0x097F).contains($0.value) }
        guard key.count >= (devanagari ? 2 : 3), !common.contains(key),
              key.contains(where: \.isLetter) else { return nil }
        return key
    }

    static let common: Set<String> = Set("""
    the and for are but not you all any can had her was one our out has him his how its may new now old see two way who
    did get let say she too use that with have this will your from they know want been good much some time very when come
    here just like long make many more most over such take than them then well were what which where there these those their
    would could should end start about after again also because before being between both does doing down during each few further into
    off once only other own same through under until while why going gonna okay yes right actually basically really thing things

    hai hain tha thi the ho hoga hogi honge hona hota hoti hote hun hoon ka ki ke ko se me mein par pe aur ya bhi hi toh to
    na nahi nahin mat kya kyu kyun kaise kab kahan kaun koi kuch yeh ye woh wo vo is us in un iska uska iske uske inka unka
    main mai hum ham aap ap tum tu mera meri mere hamara hamare apna apni apne aapko humko hume usko isko unko inko jisko
    kar karo karna karte karta karti karenge karega karke kiya kiye gaya gayi gaye jata jati jate jayega jaata raha rahe rahi
    liya liye lete leta lenge lena dete deta denge dena diya diye wala wale wali sab sabse bahut bohot thoda zyada kam ek do
    teen phir fir ab abhi jab tab agar magar lekin kyunki isliye matlab matalab haan han achha accha theek thik chalo dekho
    dekhte dekhenge dekhna dekhne parta parna namaste bachon bacchon bacho students class today agle agla agli humein har samjho samajh baat cheez cheezon tarah saath liye baad pehle upar neeche andar bahar yahan wahan aise waise
    jaise jo jis jin unhe inhe sakte sakta sakti chahiye padega padta milega milta dekh bol bolte kehte aaj kal

    है हैं था थी थे हो होगा होगी होंगे होना होता होती होते हूँ का की के को से में पर पे और या भी ही तो ना नहीं मत क्या क्यों
    कैसे कब कहाँ कौन कोई कुछ यह ये वह वो इस उस इन उन इसका उसका इसके उसके मैं हम आप तुम तू मेरा मेरी मेरे हमारा हमारे अपना
    अपनी अपने आपको हमको हमें उसको इसको कर करो करना करते करता करती करेंगे करेगा करके किया किए गया गई गए जाता जाती जाते जाएगा
    रहा रहे रही लिया लिए लेते लेता लेंगे लेना देते देता देंगे देना दिया दिए वाला वाले वाली सब सबसे बहुत थोड़ा ज्यादा कम एक दो
    तीन फिर अब अभी जब तब अगर मगर लेकिन क्योंकि इसलिए मतलब हाँ हां अच्छा ठीक चलो देखो देखते देखेंगे नमस्ते बच्चों अगले अगला अगली हर समझो समझ बात चीज़ चीज
    तरह साथ बाद पहले ऊपर नीचे अंदर बाहर यहाँ वहाँ ऐसे वैसे जैसे जो जिस जिन सकते सकता सकती चाहिए पड़ेगा मिलेगा देख बोल आज कल
    """.split(whereSeparator: \.isWhitespace).map(String.init))
}
