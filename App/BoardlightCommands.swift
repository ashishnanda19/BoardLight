import AppKit
import Capture
import Library
import SwiftUI
import UI

/// Menu bar commands: recording, navigation, and a Debug menu for switching mock states.
struct BoardlightCommands: Commands {
    @ObservedObject var model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button(model.isRecordingActive ? "Stop Recording" : "Start Recording") { model.toggleRecording() }
                .keyboardShortcut(menuShortcut)
            Button(model.phase == .paused ? "Resume Recording" : "Pause Recording") { model.togglePause() }
                .keyboardShortcut("p", modifiers: [.option, .command])
                .disabled(!model.isRecordingActive)
        }

        CommandMenu("Go") {
            Button("Library") { go(.library) }.keyboardShortcut("1")
            Button("Notes") { go(.notes) }.keyboardShortcut("2")
            Button("Reels") { go(.reels) }.keyboardShortcut("3")
            Button("Plans") { go(.plans) }.keyboardShortcut("4")
        }

        #if DEBUG
        CommandMenu("Debug") {
            Menu("Mock plan") {
                ForEach(PlanID.allCases) { plan in
                    Button(model.store.account.plan == plan ? "✓ \(plan.rawValue.capitalized)" : plan.rawValue.capitalized) {
                        model.store.switchPlan(plan)
                    }
                }
            }
            Menu("Account status") {
                Button("Active") { model.store.setAccountStatus(.active) }
                Button("Payment failed") { model.store.setAccountStatus(.paymentFailed) }
                Button("Subscription expired (drops to Free)") { model.store.setAccountStatus(.expired) }
            }
            Menu("Credits") {
                Button("Out of credits") { model.store.setCredits(left: 0) }
                Button("2 left (low)") { model.store.setCredits(left: 2) }
                Button("Full") { model.store.setCredits(left: model.store.account.creditsTotal) }
            }
            Menu("Currency") {
                Button("INR") { model.store.currency = .inr }
                Button("USD") { model.store.currency = .usd }
            }
            Divider()
            ForEach(SimulatedState.allCases) { state in
                Button((model.simulated.contains(state) ? "✓ " : "") + state.menuTitle) {
                    if model.simulated.contains(state) { model.simulated.remove(state) } else { model.simulated.insert(state) }
                }
            }
            Button((model.showsEmptyLibrary ? "✓ " : "") + "Empty library") { model.showsEmptyLibrary.toggle() }
            Button((model.showsSampleData ? "✓ " : "") + "Sample library") { model.showsSampleData.toggle() }
                .disabled(model.phase != .idle)
            Divider()
            Button("Show upgrade sheet") {
                go(.library)
                model.showUpgradeSheet = true
            }
            Button("Show states gallery") { openWindow(id: "states") }
            Button("Reset onboarding") {
                model.onboardingStep = 0
                model.onboardingComplete = false
                openWindow(id: "onboarding")
            }
        }
        #endif
    }

    /// The record shortcut as shown in the menu, when it is a plain character.
    private var menuShortcut: KeyboardShortcut? {
        let shortcut = model.recordShortcut
        guard shortcut.keyLabel.count == 1, let key = shortcut.keyLabel.lowercased().first else { return nil }
        let flags = NSEvent.ModifierFlags(rawValue: shortcut.modifiers)
        var modifiers: EventModifiers = []
        if flags.contains(.command) { modifiers.insert(.command) }
        if flags.contains(.option) { modifiers.insert(.option) }
        if flags.contains(.control) { modifiers.insert(.control) }
        if flags.contains(.shift) { modifiers.insert(.shift) }
        return KeyboardShortcut(KeyEquivalent(key), modifiers: modifiers)
    }

    private func go(_ item: SidebarItem) {
        model.openLectureID = nil
        model.sidebar = item
        openWindow(id: "library")
    }
}
