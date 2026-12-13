import Capture
import DesignSystem
import Library
import SwiftUI

/// Settings, used both in the main window (sidebar) and in the standard Settings window (⌘,).
public struct SettingsView: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var store: LectureStore
    let embedded: Bool

    public init(store: LectureStore, embedded: Bool = false) {
        self.store = store
        self.embedded = embedded
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: Space.lg) {
                if embedded {
                    Text("Settings").textStyle(.h1).foregroundStyle(Palette.ink).accessibilityAddTraits(.isHeader)
                }
                tabBar
            }
            .padding(.horizontal, Space.xl)
            .padding(.top, embedded ? Space.xl : Space.lg)
            .padding(.bottom, Space.lg)
            ScrollView {
                Group {
                    switch model.settingsTab {
                    case .general: GeneralSettings()
                    case .recording: RecordingSettings()
                    case .captions: CaptionSettings()
                    case .account: AccountPanel(store: store)
                    case .ai: AISettings(store: store)
                    case .transcription: TranscriptionSettings()
                    case .about: AboutSettings()
                    }
                }
                .frame(maxWidth: 760, alignment: .leading)
                .padding(.horizontal, Space.xl)
                .padding(.bottom, Space.xl)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .windowBackground()
    }

    private var tabBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Space.xs) {
                ForEach(SettingsTab.allCases) { tab in
                    let selected = model.settingsTab == tab
                    Button { model.settingsTab = tab } label: {
                        Text(tab.title).textStyle(.smallSemibold)
                        .fixedSize()
                        .foregroundStyle(selected ? Palette.onHighlight : Palette.ink)
                        .padding(.horizontal, Space.sm + 2)
                        .frame(height: 32)
                        .background(Capsule().fill(selected ? Palette.highlight : Palette.surface))
                        .overlay(Capsule().strokeBorder(selected ? Palette.onHighlight : Palette.ink, lineWidth: selected ? Stroke.border : 1.5))
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? [.isSelected, .isButton] : .isButton)
                }
            }
            .padding(.vertical, 2)
        }
    }
}

/// A titled group of rows in a bordered card.
struct SettingsGroup<Content: View>: View {
    let title: String?
    let content: Content
    init(_ title: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }
    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            if let title {
                Text(title.uppercased()).textStyle(.captionSemibold).tracking(0.6).foregroundStyle(Palette.muted)
                    .padding(.leading, Space.xxs)
            }
            VStack(alignment: .leading, spacing: 0) { content }
                .padding(.horizontal, Space.md)
                .padding(.vertical, Space.xxs)
                .inkBordered(fill: Palette.surface, cornerRadius: Radius.card)
        }
        .padding(.bottom, Space.lg)
    }
}

struct PrivacyNote: View {
    let text: String
    var body: some View {
        HStack(alignment: .top, spacing: Space.sm) {
            Image(systemName: "lock.shield")
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(Palette.ink)
            Text(text).textStyle(.small).foregroundStyle(Palette.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(Space.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .inkBordered(fill: Palette.highlight.opacity(0.18), cornerRadius: Radius.card, lineWidth: 1.5)
    }
}

// MARK: - Tabs

struct GeneralSettings: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsGroup("Files") {
                SettingRow("Output folder", detail: "Each class gets its own folder with the video, notes, reels and captions.") {
                    FolderPicker(path: $model.outputFolder)
                }
            }
            SettingsGroup("App") {
                SettingRow("Launch at login", detail: "Keeps the menu bar recorder one click away.") {
                    InkSwitch(isOn: $model.launchAtLogin, label: "Launch at login")
                }
                RowDivider()
                SettingRow("Text size", detail: "\(Int(model.typeScale * 100))%") {
                    HStack(spacing: Space.xs) {
                        Text("A").textStyle(.caption).foregroundStyle(Palette.muted)
                        Slider(value: $model.typeScale, in: 0.85...1.3, step: 0.05).frame(width: 180).tint(Palette.accent)
                        Text("A").textStyle(.h3).foregroundStyle(Palette.ink)
                    }
                }
            }
            PrivacyNote(text: "Everything happens on your Mac. Boardlight has no telemetry and needs no account to record, caption, cut reels or make basic notes.")
        }
    }
}

struct RecordingSettings: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsGroup("Start and stop") {
                SettingRow("Record shortcut", detail: "Starts and stops recording from any app.") { ShortcutField() }
                RowDivider()
                SettingRow("3-2-1 countdown", detail: "Gives you a moment to get your pen ready.") {
                    InkSwitch(isOn: $model.countdownEnabled, label: "3-2-1 countdown")
                }
            }
            SettingsGroup("Sources") {
                SettingRow("Default display") {
                    PillMenu(model.currentSource?.name ?? "No screen found", systemImage: "display") {
                        ForEach(model.sources) { s in Button(s.name) { model.selectedSourceID = s.id } }
                    }
                }
                RowDivider()
                SettingRow("Microphone") {
                    PillMenu(model.currentMicrophone?.name ?? "No microphone", systemImage: "mic") {
                        ForEach(model.microphones) { mic in Button(mic.name) { model.chooseMicrophone(mic.id) } }
                    }
                }
                RowDivider()
                SettingRow("Webcam", detail: "Adds a small round webcam bubble when you record a whole display.") {
                    InkSwitch(isOn: $model.webcamEnabled, label: "Webcam")
                }
            }
            SettingsGroup("Smart edit") {
                SettingRow("Speed up silent writing", detail: "When you write for more than 8 seconds without speaking.") {
                    SegmentedPills(selection: $model.speedUpFactor, options: [.init(1.5, title: "1.5x"), .init(2.0, title: "2x")])
                }
            }
        }
        .task { await model.refreshSources() }
    }
}

struct CaptionSettings: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsGroup("Script") {
                SettingRow("Default caption script", detail: "English technical words like recursion and array stay in English letters in every script.") {
                    ScriptToggle(selection: $model.defaultScript)
                }
            }
            SettingsGroup("Style") {
                VStack(alignment: .leading, spacing: Space.md) {
                    ZStack {
                        BoardThumbnail(.recursionTree).scaleEffect(1.5, anchor: .center).clipped()
                        VStack {
                            Spacer()
                            CaptionLine(words: preview, current: 3, fontSize: 26 * model.captionSize)
                                .padding(.horizontal, Space.xl)
                                .padding(.bottom, Space.lg)
                        }
                    }
                    .frame(height: 200)
                    .clipShape(RoundedRectangle(cornerRadius: Radius.inner, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: Radius.inner, style: .continuous).strokeBorder(Palette.ink, lineWidth: Stroke.border))
                    .accessibilityLabel("Caption style preview")
                    SettingRow("Caption size") {
                        SegmentedPills(selection: $model.captionSize, options: [.init(0.85, title: "Small"), .init(1.0, title: "Medium"), .init(1.2, title: "Large")])
                    }
                    RowDivider()
                    SettingRow("Burn captions into the full video", detail: "Off: you get a separate .srt file only.") {
                        InkSwitch(isOn: $model.burnInCaptions, label: "Burn captions into the full video")
                    }
                }
                .padding(.vertical, Space.sm)
            }
        }
    }

    private var preview: [String] {
        switch model.defaultScript {
        case .hinglish: ["Base", "case", "ke", "bina", "recursion", "rukega", "nahi"]
        case .hindi: ["base", "case", "के", "बिना", "recursion", "रुकेगा", "नहीं"]
        case .english: ["Without", "a", "base", "case,", "recursion", "never", "stops"]
        }
    }
}

struct AISettings: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var store: LectureStore
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsGroup("What uses AI credits") {
                CreditUseRow(systemImage: "doc.richtext", title: "AI notes", detail: "Headings and key points for one lecture up to 90 minutes.", cost: "1 credit")
                RowDivider()
                CreditUseRow(systemImage: "rectangle.portrait.on.rectangle.portrait", title: "AI reel picking", detail: "Finds the most self-contained explanations.", cost: "Included")
                RowDivider()
                CreditUseRow(systemImage: "arrow.clockwise", title: "Regenerating notes", detail: "Free twice per lecture, then 1 credit.", cost: "Free ×2")
                RowDivider()
                CreditUseRow(systemImage: "clock", title: "Lectures over 90 minutes", detail: "Long classes need more text sent for notes.", cost: "2 credits")
                RowDivider()
                CreditUseRow(systemImage: "waveform", title: "Recording, captions, filler cuts, reels", detail: "Always on your Mac.", cost: "Free")
            }
            SettingsGroup {
                SettingRow("Use basic notes only", detail: "Never spends credits. Notes are made on your Mac from what you said and wrote.") {
                    InkSwitch(isOn: $model.basicNotesOnly, label: "Use basic notes only")
                }
            }
            PrivacyNote(text: "For AI notes, only the transcript text of a lecture is sent, never your video or audio. Everything else works offline.")
        }
    }
}

private struct CreditUseRow: View {
    let systemImage: String
    let title: String
    let detail: String
    let cost: String
    var body: some View {
        HStack(spacing: Space.md) {
            Image(systemName: systemImage).font(.system(size: 15, weight: .medium)).foregroundStyle(Palette.ink).frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).textStyle(.bodyMedium).foregroundStyle(Palette.ink)
                Text(detail).textStyle(.small).foregroundStyle(Palette.muted)
            }
            Spacer()
            Chip(cost, tone: cost == "Free" || cost == "Included" ? .neutral : .highlight)
        }
        .padding(.vertical, Space.sm)
        .accessibilityElement(children: .combine)
    }
}

struct TranscriptionSettings: View {
    @EnvironmentObject var model: AppModel

    /// Screenshots and previews have no transcriber; show both as ready.
    private func installed(_ choice: WhisperModel) -> Bool {
        model.transcriber?.isDownloaded(model: choice.repositoryName) ?? true
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Whisper model").textStyle(.h3).foregroundStyle(Palette.ink).padding(.bottom, Space.xxs)
            Text("Transcription runs on your Mac. Bigger models understand Hinglish better but take longer.")
                .textStyle(.small).foregroundStyle(Palette.muted).padding(.bottom, Space.md)
            HStack(alignment: .top, spacing: Space.md) {
                ModelCard(model: .small, title: "Small", size: "480 MB", speed: "Faster", accuracy: "Weak on Hindi in our test clips", selected: model.whisperModel == .small, installed: installed(.small)) { model.whisperModel = .small }
                ModelCard(model: .largeV3, title: "Large v3 turbo", size: "610 MB", speed: "Slower", accuracy: "Better with Hinglish", selected: model.whisperModel == .largeV3, installed: installed(.largeV3), recommended: true) { model.whisperModel = .largeV3 }
            }
            .padding(.bottom, Space.lg)
            PrivacyNote(text: "Your audio never leaves this Mac. Models are downloaded once and work offline. English captions always use the Small model.")
        }
    }
}

private struct ModelCard: View {
    let model: WhisperModel
    let title: String
    let size: String
    let speed: String
    let accuracy: String
    let selected: Bool
    let installed: Bool
    var recommended = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: Space.sm) {
                HStack {
                    Image(systemName: selected ? "largecircle.fill.circle" : "circle")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(selected ? Palette.accent : Palette.ink)
                    Spacer()
                    if recommended { Chip("Recommended", tone: .highlight) }
                }
                Text(title).textStyle(.h3).foregroundStyle(Palette.ink)
                VStack(alignment: .leading, spacing: 6) {
                    Label(speed, systemImage: "hare")
                    Label(accuracy, systemImage: "target")
                    Label(installed ? "\(size), downloaded" : "\(size) download", systemImage: installed ? "checkmark.circle" : "arrow.down.circle")
                }
                .labelStyle(TightLabelStyle())
                .textStyle(.small)
                .foregroundStyle(Palette.muted)
            }
            .padding(Space.md)
            .frame(maxWidth: .infinity, alignment: .leading)
            .inkBordered(fill: Palette.surface, cornerRadius: Radius.card, lineWidth: selected ? 3 : Stroke.border, stroke: selected ? Palette.accent : Palette.ink)
            .contentShape(RoundedRectangle(cornerRadius: Radius.card))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? [.isSelected, .isButton] : .isButton)
    }
}

struct AboutSettings: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Space.lg) {
            HStack(spacing: Space.lg) {
                BrandMark(size: 84)
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Text("Boardlight").textStyle(.h1).foregroundStyle(Palette.ink)
                    HighlightedText("Teach once. Light it up.", style: .h3)
                    Text("Version \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1.0") (\(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"))")
                        .textStyle(.small).foregroundStyle(Palette.muted)
                        .padding(.top, Space.xxs)
                }
                Spacer()
                SecondaryButton("Check for updates", systemImage: "arrow.triangle.2.circlepath") {}
            }
            SettingsGroup("Licences") {
                LicenceRow(name: "Bricolage Grotesque", detail: "SIL Open Font License 1.1")
                RowDivider()
                LicenceRow(name: "Inter", detail: "SIL Open Font License 1.1")
                RowDivider()
                LicenceRow(name: "Noto Sans Devanagari", detail: "SIL Open Font License 1.1")
            }
            PrivacyNote(text: "No telemetry and no tracking. Recording, transcription and reels stay on your Mac. Only the transcript text is sent when you use AI notes.")
        }
    }
}

private struct LicenceRow: View {
    let name: String
    let detail: String
    var body: some View {
        SettingRow(name, detail: detail) {
            Button("View licence") {
                if let url = FontRegistry.licenseURLs.first(where: { $0.lastPathComponent.hasPrefix(name.replacingOccurrences(of: " ", with: "")) }) {
                    NSWorkspace.shared.open(url)
                }
            }
            .buttonStyle(.inlineLink)
        }
    }
}

// MARK: - Account panel

struct AccountPanel: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var store: LectureStore
    @State private var confirmingCancel = false
    @State private var confirmingSignOut = false

    var body: some View {
        if model.usesRealAccount && !store.account.isSignedIn {
            SignInPanel()
        } else {
            signedIn
        }
    }

    @ViewBuilder private var signedIn: some View {
        let account = store.account
        let plan = store.prices.plan(account.plan)
        VStack(alignment: .leading, spacing: 0) {
            if account.status != .active {
                StateBanners(store: store).padding(.bottom, Space.lg)
            }
            VStack(alignment: .leading, spacing: Space.md) {
                if let me = account.creator {
                    HStack(spacing: Space.md) {
                        Initials(creator: me, size: 44)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(me.displayName).textStyle(.h3).foregroundStyle(Palette.ink)
                            Text("Signed in as \(me.email)").textStyle(.small).foregroundStyle(Palette.muted)
                        }
                        .lineLimit(1)
                        Spacer()
                        SecondaryButton("Sign out", systemImage: "rectangle.portrait.and.arrow.right", size: .small) {
                            confirmingSignOut = true
                        }
                    }
                    RowDivider()
                }
                HStack(spacing: Space.sm) {
                    Text("\(plan.name) plan").textStyle(.h2).foregroundStyle(Palette.ink)
                    Chip(statusText(account), tone: account.status == .active ? .neutral : .highlight)
                    Spacer()
                    PrimaryButton(account.plan == .free ? "Upgrade" : "See plans", systemImage: "sparkles") { model.showPlans() }
                }
            }
            .padding(Space.lg)
            .inkBordered(fill: Palette.surface, cornerRadius: Radius.panel)
            .hardShadow(cornerRadius: Radius.panel)
            .padding(.bottom, Space.lg)

            if model.hasSession {
                NameGroup(saved: account.name ?? "")
            }
            SettingsGroup("Plan") {
                SettingRow(account.endsAt == nil ? "Renews" : "Ends", detail: renewalDetail(account, plan: plan)) {
                    Text((account.endsAt ?? account.renewalDate).map(Format.longDate) ?? "Never").textStyle(.bodySemibold).foregroundStyle(Palette.ink)
                }
                RowDivider()
                SettingRow("AI lecture credits", detail: plan.creditsPeriod == .month ? "Resets on your renewal date. No automatic overage charges." : "Included once with your licence. Top up any time.") {
                    VStack(alignment: .trailing, spacing: 6) {
                        Text("\(account.creditsLeft) of \(account.creditsTotal) left").textStyle(.bodySemibold).foregroundStyle(account.isLow ? Palette.danger : Palette.ink)
                        ThinProgressBar(value: Double(account.creditsLeft) / Double(max(account.creditsTotal, 1)), tint: account.isLow ? Palette.danger : Palette.accent)
                            .frame(width: 160)
                    }
                }
                if account.plan == .institute {
                    RowDivider()
                    SettingRow("Teacher seats", detail: model.usesRealAccount ? "You and up to \(plan.seats - 1) more teachers share the credits." : "Extra seats \(store.currency.format(store.currency == .inr ? plan.extraSeat?.inr ?? 349 : plan.extraSeat?.usd ?? 7))/month") {
                        Text("\(account.seatsUsed) of \(plan.seats) used").textStyle(.bodySemibold).foregroundStyle(Palette.ink)
                    }
                }
            }
            if model.usesRealAccount, account.plan == .institute, account.billing != nil {
                TeachersGroup(members: account.members, seats: plan.seats)
            }
            SettingsGroup("Billing") {
                billingRows(account)
            }
            PrivacyNote(text: "Payments are handled by Razorpay in India and by our merchant of record elsewhere. Boardlight never sees your card or UPI details.")
        }
        .confirmationDialog("Cancel your subscription?", isPresented: $confirmingCancel) {
            Button("Cancel subscription", role: .destructive) { Task { await model.cancelSubscription() } }
            Button("Keep it", role: .cancel) {}
        } message: {
            Text("You keep your plan until the time you have paid for ends. Your classes, notes and reels stay.")
        }
        .confirmsSignOut($confirmingSignOut)
    }

    @ViewBuilder private func billingRows(_ account: Account) -> some View {
        // Razorpay has no billing page of its own, so cancelling is here instead.
        if !model.usesRealAccount || account.billing == "paddle" {
            SettingRow("Manage billing", detail: "Change your card, download invoices, or cancel. Opens in your browser.") {
                SecondaryButton("Manage billing", systemImage: "arrow.up.right.square", size: .small) {
                    if model.usesRealAccount {
                        Task { await model.openBillingPortal() }
                    } else {
                        model.show("Opening the billing portal in your browser…", kind: .info)
                    }
                }
            }
            RowDivider()
        }
        if model.usesRealAccount, account.billing != nil, account.endsAt == nil {
            SettingRow("Cancel subscription", detail: "Stops the next payment. Your plan lasts until the paid time ends.") {
                SecondaryButton("Cancel", size: .small, tone: .danger) { confirmingCancel = true }
            }
            RowDivider()
        }
        SettingRow("Restore purchase", detail: "Already bought Creator on another Mac? Your licence works on 2 Macs at once.") {
            SecondaryButton("Restore", size: .small) {
                if model.usesRealAccount {
                    Task {
                        await model.refreshAccount()
                        model.show("Your account is up to date.", kind: .info)
                    }
                } else {
                    model.show("Licence restored", kind: .success)
                }
            }
        }
    }

    private func statusText(_ account: Account) -> String {
        switch account.status {
        case .active: "Active"
        case .paymentFailed: "Payment failed"
        case .expired: "Expired"
        }
    }

    private func renewalDetail(_ account: Account, plan: PlanConfig) -> String {
        switch plan.billing {
        case .free: "Free credits refresh every month."
        case .once: "One-time licence. Yours forever."
        case .subscription: "Billed \(account.period == .yearly ? "yearly" : "monthly"). Cancel any time."
        }
    }
}

// MARK: - Sign-in

/// The name on this person's classes and notes.
private struct NameGroup: View {
    @EnvironmentObject var model: AppModel
    let saved: String
    @State private var name = ""

    var body: some View {
        SettingsGroup("You") {
            SettingRow("Your name", detail: "Shown on the classes you record, and on their notes PDF.") {
                HStack(spacing: Space.xs) {
                    TextField("", text: $name, prompt: Text(verbatim: "Asha Rao"))
                        .textFieldStyle(.ink)
                        .frame(width: 220)
                        .onSubmit(save)
                        .accessibilityLabel("Your name")
                    SecondaryButton("Save", size: .small, action: save)
                        .disabled(name.trimmingCharacters(in: .whitespaces) == saved)
                }
            }
        }
        .onAppear { name = saved }
        .onChange(of: saved) { _, value in name = value }
    }

    private func save() {
        Task { await model.setName(name) }
    }
}

/// Shown until somebody signs in. Recording and basic notes don't need it.
private struct SignInPanel: View {
    @EnvironmentObject var model: AppModel
    @State private var name = ""
    @State private var email = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: Space.md) {
                Text(model.hasSession ? "Can't reach the server" : "Sign in to Boardlight").textStyle(.h2).foregroundStyle(Palette.ink)
                Text(explanation).textStyle(.body).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
                if model.hasSession {
                    HStack(spacing: Space.sm) {
                        PrimaryButton("Try again") { Task { await model.refreshAccount() } }
                        SecondaryButton("Sign out") { Task { await model.signOut() } }
                    }
                } else if model.hasServer {
                    signInControls
                }
            }
            .padding(Space.lg)
            .frame(maxWidth: .infinity, alignment: .leading)
            .inkBordered(fill: Palette.surface, cornerRadius: Radius.panel)
            .hardShadow(cornerRadius: Radius.panel)
            .padding(.bottom, Space.lg)
            PrivacyNote(text: "Your email is used to keep your plan and credits. For AI notes, only the transcript text of a lecture is sent, never your video or audio.")
        }
    }

    private var explanation: String {
        if model.hasSession { return "You're signed in. Your plan and AI notes return when the server answers." }
        guard model.hasServer else {
            return "Sign-in isn't available yet: there is no Boardlight server. Recording, captions, reels and basic notes all work without it."
        }
        return "Your name goes on the classes you record, so each creator's work is easy to tell apart. 3 AI lectures a month are free."
    }

    @ViewBuilder private var signInControls: some View {
        TextField("", text: $name, prompt: Text(verbatim: "Your name"))
            .textFieldStyle(.ink)
            .frame(maxWidth: 300)
            .accessibilityLabel("Your name")
        HStack(spacing: Space.sm) {
            TextField("", text: $email, prompt: Text(verbatim: "you@example.com"))
                .textFieldStyle(.ink)
                .frame(maxWidth: 300)
                .onSubmit(send)
                .accessibilityLabel("Email address")
            PrimaryButton("Email me a link", action: send)
                .disabled(email.isEmpty || model.signIn == .working)
        }
        switch model.signIn {
        case .idle:
            EmptyView()
        case .working:
            ProgressView().controlSize(.small)
        case .sent(let address):
            Text("Check \(address). Open the link on this Mac within 15 minutes.")
                .textStyle(.bodySemibold).foregroundStyle(Palette.ink)
        case .chooseMac(let token, let macs):
            Text("You're already signed in on 2 Macs. Sign one out to use this one:")
                .textStyle(.bodySemibold).foregroundStyle(Palette.ink)
            ForEach(macs) { mac in
                SecondaryButton("Sign out \(mac.name)", size: .small) {
                    Task { await model.finishSignIn(token: token, replacing: mac.id) }
                }
            }
        case .failed(let message):
            Text(message).textStyle(.small).foregroundStyle(Palette.danger)
        }
    }

    private func send() {
        Task { await model.sendSignInLink(to: email, name: name) }
    }
}

/// The owner of an Institute plan adds the teachers who share it.
private struct TeachersGroup: View {
    @EnvironmentObject var model: AppModel
    let members: [String]
    let seats: Int
    @State private var email = ""

    var body: some View {
        SettingsGroup("Teachers") {
            ForEach(members, id: \.self) { member in
                SettingRow(member, detail: "Signs in with this address.") {
                    SecondaryButton("Remove", size: .small, tone: .danger) {
                        Task { await model.setMember(member, remove: true) }
                    }
                }
                RowDivider()
            }
            SettingRow("Add a teacher", detail: members.count + 1 >= seats ? "All \(seats) seats are taken." : "They sign in with this address to share your credits.") {
                HStack(spacing: Space.xs) {
                    TextField("", text: $email, prompt: Text(verbatim: "teacher@example.com"))
                        .textFieldStyle(.ink)
                        .frame(width: 220)
                        .accessibilityLabel("Teacher's email address")
                    SecondaryButton("Add", size: .small) {
                        Task {
                            if await model.setMember(email, remove: false) { email = "" }
                        }
                    }
                    .disabled(email.isEmpty || members.count + 1 >= seats)
                }
            }
        }
    }
}
