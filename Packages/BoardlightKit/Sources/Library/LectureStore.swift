import Combine
import Foundation

/// The library. It either shows the class folders in the output folder (SPEC 4.7), or six sample
/// lectures with simulated processing (screenshots, previews, Debug menu).
/// With sample data the account and plan are mock ones; otherwise they come from the server.
@MainActor
public final class LectureStore: ObservableObject {
    @Published public var lectures: [Lecture]
    @Published public var account: Account
    @Published public var currency: Currency
    /// The built-in copy until the server's is fetched, so prices change without an app update.
    @Published public var prices: PriceConfig

    private var timers: [UUID: Timer] = [:]
    /// The output folder, or nil while showing sample data.
    public private(set) var root: URL?

    public init(lectures: [Lecture]? = nil, plan: PlanID = .pro, now: Date = Date()) {
        self.lectures = lectures ?? Self.sampleLectures(now: now)
        self.account = Self.mockAccount(plan, now: now)
        self.currency = Currency.detect()
        self.prices = PriceConfig.bundled
    }

    public static var preview: LectureStore { LectureStore() }
    public static var empty: LectureStore { LectureStore(lectures: []) }

    // MARK: Source of the lectures

    /// Shows what is in `root`. `recording` is the folder being written right now, if any.
    public func showFolder(_ root: URL, recording: URL? = nil) {
        if self.root == nil { account = .signedOut }
        self.root = root
        lectures = LectureFolders.scan(root, excluding: recording)
    }

    public func showSampleData() {
        root = nil
        account = Self.mockAccount(.pro, now: Date())
        lectures = Self.sampleLectures()
    }

    // MARK: Queries

    public func lecture(_ id: UUID) -> Lecture? { lectures.first { $0.id == id } }

    public var allReels: [(lecture: Lecture, reel: Reel)] {
        lectures.flatMap { lecture in lecture.reels.map { (lecture, $0) } }
    }

    public var lecturesWithNotes: [Lecture] {
        lectures.filter { !$0.sections.isEmpty }
    }

    // MARK: Edits

    public func update(_ id: UUID, _ change: (inout Lecture) -> Void) {
        guard let index = lectures.firstIndex(where: { $0.id == id }) else { return }
        change(&lectures[index])
        LectureFolders.save(lectures[index])
    }

    public func setDecision(_ decision: KeepDecision, reel reelID: UUID, in lectureID: UUID) {
        update(lectureID) { lecture in
            guard let i = lecture.reels.firstIndex(where: { $0.id == reelID }) else { return }
            lecture.reels[i].decision = lecture.reels[i].decision == decision ? .undecided : decision
        }
    }

    public func switchPlan(_ plan: PlanID) {
        account = Self.mockAccount(plan, now: Date())
    }

    public func setAccountStatus(_ status: AccountStatus) {
        if status == .expired {
            account = Self.mockAccount(.free, now: Date())
        }
        account.status = status
    }

    public func setCredits(left: Int) {
        account.creditsLeft = max(0, min(left, account.creditsTotal))
    }

    // MARK: Simulated recording and processing

    /// Adds a just-recorded lecture and simulates the four processing steps.
    @discardableResult
    public func addRecordedLecture(title: String, duration: TimeInterval) -> UUID {
        let template = Self.sampleLectures(now: Date())[0]
        let lecture = Lecture(
            title: title.isEmpty ? "Untitled class" : title,
            recordedAt: Date(),
            duration: duration,
            status: .processing(step: .transcribing, progress: 0, minutesLeft: max(1, Int(duration / 60 / 4))),
            topic: .recursion,
            sections: template.sections,
            reels: template.reels,
            transcripts: template.transcripts,
            fillerSavings: template.fillerSavings,
            notesPageCount: template.notesPageCount
        )
        lectures.insert(lecture, at: 0)
        simulateProcessing(lecture.id)
        return lecture.id
    }

    /// Advances progress about 1% every `tick` seconds until ready.
    public func simulateProcessing(_ id: UUID, tick: TimeInterval = 0.08) {
        timers[id]?.invalidate()
        let timer = Timer(timeInterval: tick, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self else { timer.invalidate(); return }
                self.advance(id, timer: timer)
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        timers[id] = timer
    }

    public func cancelProcessing(_ id: UUID) {
        timers[id]?.invalidate()
        timers[id] = nil
        lectures.removeAll { $0.id == id }
    }

    /// Takes a class off the list. Its folder is the caller's business.
    public func remove(_ id: UUID) { cancelProcessing(id) }

    public func retry(_ id: UUID) {
        update(id) { $0.status = .processing(step: .transcribing, progress: 0, minutesLeft: 6) }
        simulateProcessing(id)
    }

    private func advance(_ id: UUID, timer: Timer) {
        guard let lecture = lecture(id), case .processing(_, let progress, _) = lecture.status else {
            timer.invalidate()
            timers[id] = nil
            return
        }
        let next = min(1, progress + 0.01)
        if next >= 1 {
            update(id) { $0.status = .ready }
            timer.invalidate()
            timers[id] = nil
            NotificationCenter.default.post(name: .lectureProcessingFinished, object: id)
            return
        }
        let step = ProcessingStep(rawValue: min(3, Int(next * 4))) ?? .cuttingReels
        let minutes = max(1, Int(((1 - next) * 10).rounded(.up)))
        update(id) { $0.status = .processing(step: step, progress: next, minutesLeft: minutes) }
    }
}

public extension Notification.Name {
    static let lectureProcessingFinished = Notification.Name("BoardlightLectureProcessingFinished")
}

// MARK: - Sample data

extension LectureStore {
    public static func mockAccount(_ plan: PlanID, now: Date) -> Account {
        let renewal = Calendar.current.date(byAdding: .day, value: 18, to: now)
        switch plan {
        case .free:
            return Account(email: "you@example.com", plan: .free, creditsLeft: 2, creditsTotal: 3, renewalDate: renewal)
        case .creator:
            return Account(email: "you@example.com", plan: .creator, creditsLeft: 14, creditsTotal: 20, renewalDate: nil)
        case .pro:
            return Account(email: "you@example.com", plan: .pro, creditsLeft: 53, creditsTotal: 60, renewalDate: renewal, period: .monthly)
        case .institute:
            return Account(email: "admin@sharma-classes.example", plan: .institute, creditsLeft: 312, creditsTotal: 400, renewalDate: renewal, period: .monthly, seatsUsed: 4)
        }
    }

    public static func sampleLectures(now: Date = Date()) -> [Lecture] {
        let cal = Calendar.current
        func at(daysAgo: Int, _ hour: Int, _ minute: Int) -> Date {
            let day = cal.date(byAdding: .day, value: -daysAgo, to: now) ?? now
            return cal.date(bySettingHour: hour, minute: minute, second: 0, of: day) ?? day
        }

        return [
            Lecture(
                title: "Recursion: notes for tomorrow",
                recordedAt: at(daysAgo: 0, 10, 30),
                duration: 45 * 60 + 12,
                status: .ready,
                topic: .recursion,
                sections: recursionSections,
                reels: recursionReels,
                transcripts: [
                    .hinglish: SampleTranscript.parse(recursionHinglish, starts: [0, 412, 960, 1450]),
                    .hindi: SampleTranscript.parse(recursionHindi, starts: [0, 412, 960, 1450]),
                    .english: SampleTranscript.parse(recursionEnglish, starts: [0, 412, 960, 1450]),
                ],
                fillerSavings: 3 * 60 + 40,
                notesPageCount: 6
            ),
            Lecture(
                title: "Class 11 Physics: Newton's laws",
                recordedAt: at(daysAgo: 0, 8, 5),
                duration: 52 * 60 + 40,
                status: .processing(step: .findingBoard, progress: 0.42, minutesLeft: 6),
                topic: .physics,
                transcripts: [.hinglish: SampleTranscript.parse(physicsHinglish, starts: [0, 380])]
            ),
            Lecture(
                title: "SQL joins in 20 minutes",
                recordedAt: at(daysAgo: 1, 18, 5),
                duration: 21 * 60 + 18,
                status: .ready,
                topic: .sql,
                sections: sqlSections,
                reels: sqlReels,
                transcripts: [.hinglish: SampleTranscript.parse(sqlHinglish, starts: [0, 300])],
                fillerSavings: 1 * 60 + 52,
                notesPageCount: 3
            ),
            Lecture(
                title: "Trigonometry basics",
                recordedAt: at(daysAgo: 3, 9, 15),
                duration: 38 * 60 + 5,
                status: .ready,
                topic: .trigonometry,
                notesMode: .basic,
                sections: trigSections,
                reels: trigReels,
                transcripts: [.hinglish: SampleTranscript.parse(trigHinglish, starts: [0, 420])],
                fillerSavings: 2 * 60 + 58,
                notesPageCount: 4
            ),
            Lecture(
                title: "Big-O for interview prep",
                recordedAt: at(daysAgo: 4, 20, 40),
                duration: 31 * 60 + 44,
                status: .failed(step: .cuttingReels, reason: .renderFailed),
                topic: .complexity,
                sections: [],
                transcripts: [.hinglish: SampleTranscript.parse(bigOHinglish, starts: [0, 260])]
            ),
            Lecture(
                title: "Chemical bonding: one quick doubt",
                recordedAt: at(daysAgo: 6, 17, 0),
                duration: 52,
                status: .ready,
                topic: .chemistry,
                notesMode: .basic,
                sections: [
                    NotesSection(heading: "Why water is bent", keyPoints: [
                        "Oxygen has two lone pairs that push the bonds closer.",
                        "The H–O–H angle is about 104.5°, not 180°.",
                    ], start: 0, end: 52, topic: .chemistry),
                ],
                transcripts: [.hinglish: SampleTranscript.parse("Achha toh _haan_ yeh doubt tha ki water bent kyun hai. Do lone pairs hain oxygen pe, wahi bonds ko push karte hain. Angle 104.5 degree aata hai.", starts: [0])],
                notesPageCount: 1
            ),
        ]
    }

    // MARK: Recursion

    static let recursionSections: [NotesSection] = [
        NotesSection(heading: "What recursion means", keyPoints: [
            "A recursive function solves a problem by calling itself on a smaller version of the same problem.",
            "Each call waits for the smaller call to finish, then combines the result.",
            "Every recursive solution needs two parts: a base case and a recursive case.",
        ], start: 0, end: 400, topic: .recursion),
        NotesSection(heading: "Factorial, step by step", keyPoints: [
            "fact(n) = n × fact(n − 1), so fact(4) = 4 × 3 × 2 × 1 = 24.",
            "The problem gets smaller on every call: 4, 3, 2, 1.",
            "Write the trace on paper once; it makes the call order obvious.",
            "fact(0) is defined as 1, which keeps the formula consistent.",
        ], start: 400, end: 920, topic: .recursion),
        NotesSection(heading: "The base case", keyPoints: [
            "The base case is the input where the function returns without calling itself.",
            "Without a base case the calls never stop.",
            "Check the base case first in the function, before the recursive call.",
        ], start: 920, end: 1445, topic: .recursion),
        NotesSection(heading: "Call stack and stack overflow", keyPoints: [
            "Each call is pushed on the call stack until it returns.",
            "Too many waiting calls fill the stack: that is a stack overflow.",
            "Deep recursion (thousands of calls) may need an iterative version instead.",
            "Common exam question: trace the stack for fact(3).",
        ], start: 1445, end: 2010, topic: .complexity),
        NotesSection(heading: "The trick: base case first", keyPoints: [
            "Write the base case, then trust the recursive call for the smaller input.",
            "Ask: what is the smallest input, and how does n relate to n − 1?",
            "Practise with sum of digits, power(x, n) and reversing a string.",
        ], start: 2010, end: 2712, topic: .recursion),
    ]

    static let recursionReels: [Reel] = [
        Reel(title: "Why the base case matters", start: 1012, duration: 38, captions: [
            .hinglish: "Base case ke bina recursion kabhi rukega nahi",
            .hindi: "base case के बिना recursion कभी रुकेगा नहीं",
            .english: "Without a base case recursion never stops",
        ], highlightedWord: 4, decision: .kept, topic: .recursion, cropFocus: 0.78),
        Reel(title: "fact(4) in 40 seconds", start: 455, duration: 44, captions: [
            .hinglish: "fact(4) ka matlab hai 4 into fact(3)",
            .hindi: "fact(4) का मतलब है 4 गुणा fact(3)",
            .english: "fact(4) means 4 times fact(3)",
        ], highlightedWord: 0, decision: .kept, topic: .recursion, cropFocus: 0.45),
        Reel(title: "The one trick for recursion", start: 2051, duration: 31, captions: [
            .hinglish: "Trick yeh hai: pehle base case likho",
            .hindi: "trick यह है: पहले base case लिखो",
            .english: "The trick is: write the base case first",
        ], highlightedWord: 0, topic: .recursion, cropFocus: 0.3),
        Reel(title: "Stack overflow, explained", start: 1530, duration: 49, captions: [
            .hinglish: "Stack overflow tab aata hai jab calls rukti nahi",
            .hindi: "stack overflow तब आता है जब calls रुकती नहीं",
            .english: "Stack overflow happens when calls never stop",
        ], highlightedWord: 1, topic: .complexity, cropFocus: 0.6),
    ]

    static let recursionHinglish = [
        "Okay toh _umm_ aaj hum recursion padhenge. _Matlab_ ek function jo khud ko call karta hai. [2.4] Simple hai, darna nahi hai.",
        "Ab dekho, factorial lete hain. fact(4) ka matlab hai 4 into fact(3). _Toh_ har baar problem chhoti hoti jaati hai. [1.8]",
        "_Basically_ sabse important cheez hai base case. Base case ke bina recursion kabhi rukega nahi, aur stack overflow aa jayega. _Haan_ yeh exam mein zaroor aata hai.",
        "_So_ trick yeh hai: pehle base case likho, phir recursive call. [3.1] Ek baar yeh aadat ban gayi, toh recursion se dar khatam.",
    ]

    static let recursionHindi = [
        "ठीक है तो _उम्म_ आज हम recursion पढ़ेंगे। _मतलब_ एक function जो ख़ुद को call करता है। [2.4] आसान है, डरना नहीं है।",
        "अब देखो, factorial लेते हैं। fact(4) का मतलब है 4 गुणा fact(3)। _तो_ हर बार problem छोटी होती जाती है। [1.8]",
        "_बेसिकली_ सबसे ज़रूरी चीज़ है base case। base case के बिना recursion कभी रुकेगा नहीं, और stack overflow आ जाएगा। _हाँ_ यह exam में ज़रूर आता है।",
        "_सो_ trick यह है: पहले base case लिखो, फिर recursive call। [3.1] एक बार यह आदत बन गई, तो recursion से डर ख़त्म।",
    ]

    static let recursionEnglish = [
        "Okay _umm_ today we will study recursion. _Basically_ a function that calls itself. [2.4] It is simple, nothing to be scared of.",
        "Now look, let's take factorial. fact(4) means 4 times fact(3). _So_ every time the problem gets smaller. [1.8]",
        "The most important thing is the base case. Without a base case recursion never stops, and you get a stack overflow. _Yeah_ this always comes in the exam.",
        "_So_ the trick is: write the base case first, then the recursive call. [3.1] Once this becomes a habit, the fear of recursion is gone.",
    ]

    // MARK: Other lectures

    static let physicsHinglish = [
        "Good morning _umm_ aaj Newton ke teen laws dekhenge. Pehla law, inertia. _Matlab_ jab tak force nahi lagega, object apni state nahi chhodega. [2.2]",
        "Second law sabse important hai: F equals m a. _Toh_ mass double karo, same force pe acceleration aadha.",
    ]

    static let sqlHinglish = [
        "_Toh_ joins ka simple idea hai: do tables ko ek common column se jodna. [1.6] INNER JOIN sirf matching rows deta hai.",
        "LEFT JOIN mein left table ki saari rows aati hain, _basically_ match na ho toh NULL aata hai. _Haan_ interview mein yeh pakka poochenge.",
    ]

    static let trigHinglish = [
        "Right angle triangle lo. _Umm_ sin theta matlab perpendicular upon hypotenuse. [2.0] Isko yaad rakhne ka trick hai: Pandit Badri Prasad.",
        "Cos theta base upon hypotenuse, _aur_ tan theta perpendicular upon base. _Toh_ teeno ek hi triangle se aate hain.",
    ]

    static let bigOHinglish = [
        "Big-O _matlab_ input badhne pe time kitna badhta hai. [1.9] Loop ke andar loop, toh n square.",
        "Recursion mein har call do calls banaye, toh 2 to the power n. _Basically_ yeh bahut slow hai.",
    ]

    static let sqlSections: [NotesSection] = [
        NotesSection(heading: "What a join does", keyPoints: [
            "A join combines rows from two tables using a shared column.",
            "Most joins match a primary key (users.id) to a foreign key (orders.user_id).",
            "Always say which column links the tables with ON.",
        ], start: 0, end: 420, topic: .sql),
        NotesSection(heading: "INNER JOIN vs LEFT JOIN", keyPoints: [
            "INNER JOIN returns only rows that match in both tables.",
            "LEFT JOIN returns every row from the left table; missing matches become NULL.",
            "Use LEFT JOIN to find users with no orders: WHERE o.id IS NULL.",
            "Interviewers often ask you to draw the Venn diagram.",
        ], start: 420, end: 1278, topic: .sql),
    ]

    static let sqlReels: [Reel] = [
        Reel(title: "INNER JOIN in one diagram", start: 312, duration: 42, captions: [
            .hinglish: "INNER JOIN sirf matching rows deta hai",
            .hindi: "INNER JOIN सिर्फ़ matching rows देता है",
            .english: "INNER JOIN only returns matching rows",
        ], highlightedWord: 1, decision: .kept, topic: .sql, cropFocus: 0.5),
        Reel(title: "LEFT JOIN and NULLs", start: 640, duration: 36, captions: [
            .hinglish: "Match na ho toh NULL aata hai",
            .hindi: "match न हो तो NULL आता है",
            .english: "No match means you get NULL",
        ], highlightedWord: 5, topic: .sql, cropFocus: 0.25),
        Reel(title: "The interview question", start: 980, duration: 53, captions: [
            .hinglish: "Interview mein yeh pakka poochenge",
            .hindi: "interview में यह पक्का पूछेंगे",
            .english: "They will surely ask this in interviews",
        ], highlightedWord: 0, decision: .discarded, topic: .sql, cropFocus: 0.7),
    ]

    static let trigSections: [NotesSection] = [
        NotesSection(heading: "Sides of a right triangle", keyPoints: [
            "The hypotenuse is the side opposite the right angle.",
            "Perpendicular and base depend on which angle θ you pick.",
            "sin θ = P / H, cos θ = B / H, tan θ = P / B.",
        ], start: 0, end: 900, topic: .trigonometry),
        NotesSection(heading: "Remembering the ratios", keyPoints: [
            "Memory trick: Pandit Badri Prasad / Har Har Bole.",
            "tan θ = sin θ / cos θ.",
            "Practise with the 3-4-5 triangle.",
        ], start: 900, end: 2285, topic: .trigonometry),
    ]

    static let trigReels: [Reel] = [
        Reel(title: "sin, cos, tan in 30 seconds", start: 140, duration: 33, captions: [
            .hinglish: "Sin theta matlab perpendicular upon hypotenuse",
            .hindi: "sin theta मतलब perpendicular upon hypotenuse",
            .english: "Sin theta is perpendicular over hypotenuse",
        ], highlightedWord: 0, decision: .kept, topic: .trigonometry, cropFocus: 0.5),
        Reel(title: "The memory trick", start: 410, duration: 27, captions: [
            .hinglish: "Yaad rakhne ka trick: Pandit Badri Prasad",
            .hindi: "याद रखने का trick: पंडित बद्री प्रसाद",
            .english: "The memory trick: Pandit Badri Prasad",
        ], highlightedWord: 3, topic: .trigonometry, cropFocus: 0.2),
        Reel(title: "Why tan is sin over cos", start: 1210, duration: 45, captions: [
            .hinglish: "Teeno ek hi triangle se aate hain",
            .hindi: "तीनों एक ही triangle से आते हैं",
            .english: "All three come from the same triangle",
        ], highlightedWord: 4, topic: .trigonometry, cropFocus: 0.8),
        Reel(title: "The 3-4-5 triangle", start: 1702, duration: 38, captions: [
            .hinglish: "3 4 5 wala triangle sabse easy hai",
            .hindi: "3 4 5 वाला triangle सबसे easy है",
            .english: "The 3 4 5 triangle is the easiest",
        ], highlightedWord: 4, topic: .trigonometry, cropFocus: 0.55),
        Reel(title: "Hypotenuse, always opposite 90°", start: 1990, duration: 24, captions: [
            .hinglish: "Hypotenuse hamesha 90 degree ke saamne",
            .hindi: "hypotenuse हमेशा 90 degree के सामने",
            .english: "The hypotenuse is always opposite 90 degrees",
        ], highlightedWord: 0, topic: .trigonometry, cropFocus: 0.35),
    ]
}

// MARK: - Transcript parsing for mock data

/// Turns marked-up text into transcript tokens: `_word_` is a filler, `[2.4]` is a 2.4 s pause.
public enum SampleTranscript {
    public static let secondsPerWord: TimeInterval = 0.38

    public static func parse(_ paragraphs: [String], starts: [TimeInterval]) -> [TranscriptParagraph] {
        var index = 0
        return paragraphs.enumerated().map { p, text in
            var t = starts.indices.contains(p) ? starts[p] : Double(p) * 300
            let start = t
            var tokens: [TranscriptToken] = []
            for raw in text.split(separator: " ") {
                let piece = String(raw)
                if piece.hasPrefix("["), piece.hasSuffix("]"), let d = Double(piece.dropFirst().dropLast()) {
                    tokens.append(.pause(index: index, start: t, duration: d))
                    t += d
                } else {
                    let isFiller = piece.hasPrefix("_") && piece.dropFirst().contains("_")
                    let clean = piece.replacingOccurrences(of: "_", with: "")
                    tokens.append(.word(index: index, text: clean, start: t, end: t + secondsPerWord, isFiller: isFiller))
                    t += secondsPerWord
                }
                index += 1
            }
            return TranscriptParagraph(id: p, start: start, tokens: tokens)
        }
    }

    public static func parse(_ text: String, starts: [TimeInterval]) -> [TranscriptParagraph] {
        parse([text], starts: starts)
    }
}
