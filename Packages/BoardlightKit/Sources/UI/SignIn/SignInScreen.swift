import DesignSystem
import Library
import SwiftUI

/// What the main window shows until somebody signs in: a short introduction once per launch,
/// then the way in.
struct SignInGate: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            // A sign-in link that opened the app goes straight to its result.
            if model.introShown || model.signIn != .idle {
                SignInScreen().transition(.opacity)
            } else {
                LaunchIntro(done: finish).transition(.opacity)
            }
        }
    }

    private func finish() {
        withAnimation(reduceMotion ? Motion.fade : .easeOut(duration: 0.45)) { model.introShown = true }
    }
}

// MARK: - Introduction

/// The logo, the name and what the app does. Click or press Return to move on.
struct LaunchIntro: View {
    let done: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// How much has arrived: the mark, then the name, then the explanation.
    @State var step = 0

    var body: some View {
        VStack(spacing: Space.lg) {
            BrandMark(size: 132)
                .scaleEffect(step > 0 || reduceMotion ? 1 : 0.82)
                .opacity(step > 0 ? 1 : 0)
            VStack(spacing: Space.sm) {
                Text("Boardlight")
                    .font(.bl(.bricolageExtraBold, size: 64)).tracking(-1.6)
                    .foregroundStyle(Palette.ink)
                Tagline(size: 24)
            }
            .opacity(step > 1 ? 1 : 0)
            .offset(y: step > 1 || reduceMotion ? 0 : 10)
            Text("Record a class on your Mac and turn it into study notes, short reels and captions.")
                .textStyle(.body).foregroundStyle(Palette.muted)
                .multilineTextAlignment(.center)
                .opacity(step > 2 ? 1 : 0)
                .offset(y: step > 2 || reduceMotion ? 0 : 10)
        }
        .padding(Space.xl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .onTapGesture(perform: done)
        .background {
            Button("Continue", action: done).keyboardShortcut(.defaultAction).opacity(0).accessibilityHidden(true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAction(named: "Continue", done)
        .task {
            for (next, pause) in [(1, 120), (2, 380), (3, 300)] {
                try? await Task.sleep(for: .milliseconds(pause))
                if Task.isCancelled { return }
                withAnimation(reduceMotion ? Motion.fade : .spring(response: 0.55, dampingFraction: 0.82)) { step = next }
            }
            try? await Task.sleep(for: .milliseconds(1900))
            if !Task.isCancelled { done() }
        }
    }
}

private struct Tagline: View {
    let size: CGFloat
    var body: some View {
        HStack(spacing: size * 0.3) {
            Text("Teach once.")
            Text("Light it up.")
                .padding(.horizontal, size * 0.25)
                .background(Palette.highlight, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .font(.bl(.bricolageBold, size: size))
        .foregroundStyle(Palette.ink)
    }
}

// MARK: - Sign-in

struct SignInScreen: View {
    var body: some View {
        HStack(spacing: Space.xl) {
            VStack(alignment: .leading, spacing: 0) {
                Wordmark(size: 20)
                Spacer(minLength: Space.xl)
                SignInForm()
                Spacer(minLength: Space.xl)
                Label("Your videos and audio stay on your Mac. For AI notes, only the transcript text is sent.",
                      systemImage: "lock.shield")
                    .textStyle(.small).foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(width: 388)
            .padding(.leading, Space.xl)
            .padding(.top, 52) // room for the traffic lights
            .padding(.bottom, Space.xl)

            Showcase()
                // Without a floor the wrapping caption is measured one word wide, and the window grows to fit it.
                .frame(minWidth: 520)
                .padding([.top, .trailing, .bottom], Space.lg)
        }
    }
}

/// What a recorded class turns into, drawn with the app's own board art.
private struct Showcase: View {
    var body: some View {
        VStack(spacing: Space.xl) {
            Spacer(minLength: 0)
            GeometryReader { geo in
                let board = min(geo.size.width * 0.76, geo.size.height * 1.15, 620)
                let reel = board * 0.3
                ZStack(alignment: .bottomTrailing) {
                    VStack(spacing: 0) {
                        HStack(spacing: 6) {
                            ForEach(0..<3, id: \.self) { _ in
                                Circle().strokeBorder(Palette.ink, lineWidth: 1.5).frame(width: 10, height: 10)
                            }
                            Spacer()
                        }
                        .padding(.horizontal, Space.sm)
                        .frame(height: 30)
                        .background(Palette.surface)
                        Rectangle().fill(Palette.ink).frame(height: Stroke.border)
                        BoardThumbnail(.recursionTree, showsPen: true)
                            .aspectRatio(16 / 10, contentMode: .fit)
                    }
                    .frame(width: board)
                    .clipShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(Palette.ink, lineWidth: Stroke.border))
                    .hardShadow(cornerRadius: Radius.card)
                    .padding(.trailing, reel * 0.9)
                    .padding(.bottom, reel * 0.55)

                    ReelBoard(.recursionTree, focus: 0.5, zoom: 2.9)
                        .overlay(alignment: .bottom) {
                            Text("base case ke bina\nrukega nahi")
                                .font(.bl(.bricolageExtraBold, size: max(10, reel * 0.075)))
                                .multilineTextAlignment(.center)
                                .foregroundStyle(Palette.onHighlight)
                                .padding(.horizontal, 8).padding(.vertical, 3)
                                .background(Palette.highlight, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                .padding(.bottom, reel * 0.04)
                        }
                        .frame(width: reel, height: reel * 16 / 9)
                        .clipShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(Palette.ink, lineWidth: Stroke.border))
                        .hardShadow(cornerRadius: Radius.card)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            VStack(spacing: Space.sm) {
                Tagline(size: 34)
                Text("One recording becomes study notes, short reels and captions in Hinglish, हिंदी or English.")
                    .textStyle(.body).foregroundStyle(Palette.muted)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, Space.lg)
            .padding(.bottom, Space.xl)
        }
        .padding(Space.lg)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .inkBordered(fill: Palette.surface, cornerRadius: Radius.panel)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Teach once. Light it up. One recording becomes study notes, short reels and captions.")
    }
}

// MARK: - The form

/// Name and email, and everything that can happen after pressing the button.
struct SignInForm: View {
    @EnvironmentObject var model: AppModel
    var compact = false
    @State private var name = ""
    @State private var email = ""
    @FocusState private var focus: Field?

    private enum Field { case name, email }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.lg) {
            switch model.signIn {
            case .sent(let address): sent(to: address)
            case .chooseMac(let token, let macs): chooseMac(token: token, macs: macs)
            case .idle, .working, .failed: fields
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func heading(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text(title).textStyle(compact ? .h2 : .h1).foregroundStyle(Palette.ink)
            Text(text).textStyle(.body).foregroundStyle(Palette.muted)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private var fields: some View {
        heading("Sign in to Boardlight",
                "We email you a link, so there's no password to remember. 3 AI lectures a month are free.")
        VStack(alignment: .leading, spacing: Space.md) {
            field("Your name", prompt: "Asha Rao", text: $name, as: .name) { focus = .email }
            field("Email address", prompt: "you@example.com", text: $email, as: .email, submit: send)
        }
        VStack(alignment: .leading, spacing: Space.sm) {
            Button(action: send) {
                HStack(spacing: Space.xs) {
                    if model.signIn == .working { ProgressView().controlSize(.small) }
                    Text(model.signIn == .working ? "Working…" : "Email me a sign-in link")
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.primary(.large))
            .disabled(model.signIn == .working)
            .padding(.trailing, HardShadow.offset)
            if case .failed(let message) = model.signIn {
                Label(message, systemImage: "exclamationmark.circle")
                    .textStyle(.smallMedium).foregroundStyle(Palette.danger)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .onAppear { if !compact { focus = .name } }
    }

    private func field(_ label: String, prompt: String, text: Binding<String>, as field: Field,
                       submit: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).textStyle(.smallSemibold).foregroundStyle(Palette.ink)
            TextField("", text: text, prompt: Text(verbatim: prompt).foregroundStyle(Palette.muted))
                .textFieldStyle(.plain)
                .textStyle(.body)
                .foregroundStyle(Palette.ink)
                .focused($focus, equals: field)
                .onSubmit(submit)
                .padding(.horizontal, Space.md)
                .frame(height: 46)
                .inkBordered(fill: Palette.surface, cornerRadius: Radius.inner)
                .focusRing(focus == field, cornerRadius: Radius.inner)
                .accessibilityLabel(label)
        }
    }

    @ViewBuilder private func sent(to address: String) -> some View {
        Image(systemName: "envelope.badge")
            .font(.system(size: 24, weight: .semibold))
            .foregroundStyle(Palette.onHighlight)
            .frame(width: 56, height: 56)
            .inkBordered(fill: Palette.highlight, cornerRadius: Radius.card)
            .accessibilityHidden(true)
        heading("Check your email", "We sent a link to \(address).")
        VStack(alignment: .leading, spacing: Space.xs) {
            Label("Open it on this Mac within 15 minutes.", systemImage: "laptopcomputer")
            Label("Click Open Boardlight on the page that appears.", systemImage: "cursorarrow.click")
            Label("Nothing there? Look in your spam folder.", systemImage: "tray")
        }
        .textStyle(.body).foregroundStyle(Palette.ink)
        Button("Use a different email") { model.signIn = .idle }
            .buttonStyle(.inlineLink)
    }

    @ViewBuilder private func chooseMac(token: String, macs: [SignedInMac]) -> some View {
        heading("You're signed in on 2 Macs", "Sign one of them out to use this one.")
        VStack(alignment: .leading, spacing: Space.sm) {
            ForEach(macs) { mac in
                SecondaryButton("Sign out \(mac.name)", size: .large) {
                    Task { await model.finishSignIn(token: token, replacing: mac.id) }
                }
            }
        }
    }

    private func send() {
        // The button stays lit; pressed too early, it points at what is missing.
        guard !email.trimmingCharacters(in: .whitespaces).isEmpty else {
            focus = .email
            return
        }
        Task { await model.sendSignInLink(to: email, name: name) }
    }
}
