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
                .keyboardShortcut("r", modifiers: [.option, .command])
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
    }

    private func go(_ item: SidebarItem) {
        model.openLectureID = nil
        model.sidebar = item
        openWindow(id: "library")
    }
}
