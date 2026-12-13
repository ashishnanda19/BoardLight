import DesignSystem
import Library
import SwiftUI

/// The first letters of the name, so two creators can be told apart at a glance.
struct Initials: View {
    let creator: Creator
    var size: CGFloat = 32

    var body: some View {
        Text(letters)
            .font(.system(size: size * 0.38, weight: .bold))
            .foregroundStyle(Palette.onHighlight)
            .frame(width: size, height: size)
            .background(Circle().fill(Palette.highlight))
            .overlay(Circle().strokeBorder(Palette.ink, lineWidth: 1.5))
            .accessibilityHidden(true)
    }

    private var letters: String {
        creator.displayName.split(separator: " ").prefix(2).compactMap(\.first).map(String.init).joined().uppercased()
    }
}

/// Asks before signing out, wherever the button is.
private struct SignOutConfirmation: ViewModifier {
    @EnvironmentObject var model: AppModel
    @Binding var asking: Bool

    func body(content: Content) -> some View {
        content.confirmationDialog("Sign out of Boardlight?", isPresented: $asking, titleVisibility: .visible) {
            Button("Sign out", role: .destructive) { Task { await model.signOut() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Your classes stay on this Mac. New recordings won't carry your name until you sign in again.")
        }
    }
}

extension View {
    func confirmsSignOut(_ asking: Binding<Bool>) -> some View { modifier(SignOutConfirmation(asking: asking)) }
}

/// In the sidebar: who is signed in, and the way in and out.
struct AccountCard: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var store: LectureStore
    @State private var confirmingSignOut = false

    var body: some View {
        if model.usesRealAccount {
            VStack(alignment: .leading, spacing: Space.xs) {
                if let me = store.account.creator {
                    HStack(spacing: Space.xs) {
                        Initials(creator: me)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(me.displayName).textStyle(.smallSemibold).foregroundStyle(Palette.ink)
                            if me.displayName != me.email {
                                Text(me.email).textStyle(.caption).foregroundStyle(Palette.muted)
                            }
                        }
                        .lineLimit(1)
                        .truncationMode(.middle)
                        Spacer(minLength: 0)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("Signed in as \(me.displayName)")
                    HStack {
                        Button(me.name == nil ? "Add your name" : "Account") { model.showAccount() }.buttonStyle(.inlineLink)
                        Spacer()
                        Button("Sign out") { confirmingSignOut = true }.buttonStyle(.inlineLink)
                    }
                } else if model.hasSession {
                    Text("Signed in").textStyle(.smallSemibold).foregroundStyle(Palette.ink)
                    HStack {
                        Button("Account") { model.showAccount() }.buttonStyle(.inlineLink)
                        Spacer()
                        Button("Sign out") { confirmingSignOut = true }.buttonStyle(.inlineLink)
                    }
                } else {
                    Text("Not signed in").textStyle(.smallSemibold).foregroundStyle(Palette.ink)
                    SecondaryButton("Sign in", systemImage: "person.crop.circle", size: .small) { model.showAccount() }
                }
            }
            .padding(Space.sm)
            .frame(maxWidth: .infinity, alignment: .leading)
            .inkBordered(fill: Palette.surface, cornerRadius: Radius.inner)
            .confirmsSignOut($confirmingSignOut)
        }
    }
}
