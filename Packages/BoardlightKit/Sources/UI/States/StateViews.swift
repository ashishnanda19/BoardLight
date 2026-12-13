import Capture
import DesignSystem
import Library
import SwiftUI

/// Library-level banners for the states in SPEC 3.9 that aren't tied to one lecture.
struct StateBanners: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var store: LectureStore

    /// Whether any banner would show (so callers don't leave an empty gap).
    @MainActor static func hasAny(model: AppModel, store: LectureStore) -> Bool {
        model.lastRecordingFailed || store.account.status != .active || store.account.isOut
            || model.isDiskAlmostFull || model.simulated.contains(.offline) || showsPermission(model: model)
    }

    /// With classes in the library, a missing permission is a banner rather than a full screen.
    @MainActor static func showsPermission(model: AppModel) -> Bool {
        model.isLive && model.needsScreenPermission
    }

    var body: some View {
        VStack(spacing: Space.sm) {
            if model.lastRecordingFailed {
                RecordingFailedBanner()
            }
            if Self.showsPermission(model: model) {
                Banner("Screen Recording is off", message: "Boardlight can't record until you allow it. You may need to quit and reopen Boardlight afterwards.", kind: .warning, systemImage: "rectangle.dashed.badge.record") {
                    PrimaryButton(model.permission(.screenRecording) == .notAsked ? "Allow" : "Open Settings", size: .small) { model.allow(.screenRecording) }
                }
            }
            switch store.account.status {
            case .paymentFailed:
                Banner("Your payment didn't go through", message: "We'll try again in 3 days. Your \(store.prices.plan(store.account.plan).name) plan keeps working until then.", kind: .warning, systemImage: "creditcard") {
                    PrimaryButton("Update payment", size: .small) {
                        if model.usesRealAccount {
                            Task { await model.openBillingPortal() }
                        } else {
                            model.show("Opening the billing portal in your browser…", kind: .info)
                        }
                    }
                }
            case .expired:
                Banner("Your paid plan has ended", message: "You're on Free now. Every lecture, note and reel you made is still here.", kind: .info, systemImage: "clock.arrow.circlepath") {
                    SecondaryButton("See plans", size: .small) { model.showPlans() }
                }
            case .active:
                EmptyView()
            }
            if store.account.isOut {
                OutOfCreditsBanner(store: store)
            }
            if model.isDiskAlmostFull {
                DiskAlmostFullBanner(freeBytes: model.freeDiskBytes)
            }
            if model.simulated.contains(.offline) {
                OfflineBanner()
            }
        }
    }
}

struct RecordingFailedBanner: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        Banner(model.failureTitle, message: model.failureMessage, kind: .error, systemImage: "exclamationmark.triangle") {
            SecondaryButton("Dismiss", size: .small) { model.lastRecordingFailed = false }
            PrimaryButton("Try again", size: .small) {
                model.lastRecordingFailed = false
                model.startRecording()
            }
        }
    }
}

struct OutOfCreditsBanner: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var store: LectureStore
    var body: some View {
        let pack = store.prices.creditPack
        Banner("You're out of AI credits", message: "New notes are made in basic mode on your Mac until your credits reset. Reels, captions and filler cuts still work.", kind: .warning, systemImage: "sparkles") {
            SecondaryButton("Buy \(pack.credits) for \(store.currency.format(pack.price(store.currency)))", size: .small) { model.showUpgradeSheet = true }
            PrimaryButton("Upgrade", size: .small) { model.showPlans() }
        }
    }
}

enum DiskSpace {
    /// The video is at most about 2.5 GB an hour.
    static let bytesPerHour: Int64 = 2_500_000_000

    static func gigabytes(_ bytes: Int64) -> String { String(format: "%.1f GB", Double(bytes) / 1_000_000_000) }

    static func short(_ bytes: Int64) -> String {
        let minutes = Int(Double(bytes) / Double(bytesPerHour) * 60)
        return "\(gigabytes(bytes)) free: about \(minutes) min of recording"
    }
}

struct DiskAlmostFullBanner: View {
    var freeBytes: Int64 = 3_200_000_000

    var body: some View {
        Banner("Your Mac is almost full", message: "\(DiskSpace.gigabytes(freeBytes)) free. An hour of recording can need about 2.5 GB, so a long class may stop early.", kind: .warning, systemImage: "internaldrive") {
            SecondaryButton("Open Storage Settings", size: .small) {
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.settings.Storage")!)
            }
        }
    }
}

struct OfflineBanner: View {
    var body: some View {
        Banner("You're offline", message: "Recording, captions and reels work as usual. AI notes will wait; we'll make basic notes now and offer AI notes when you're back online.", kind: .info, systemImage: "wifi.slash")
    }
}

struct NoWritingBanner: View {
    var body: some View {
        Banner("No writing found on the board", message: "The screen never changed and then held still, so the notes have no board snapshots. Headings and key points come from what you said.", kind: .info, systemImage: "pencil.slash")
    }
}

/// The three permissions with their real status, refreshed while on screen.
struct PermissionList: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(spacing: Space.sm) {
            row(.screenRecording, "Screen Recording", "So Boardlight can record your board, slides or any app you teach in.", "rectangle.dashed.badge.record")
            row(.microphone, "Microphone", "So your voice becomes captions, notes and reels.", "mic")
            row(.inputMonitoring, "Input Monitoring", "So Boardlight can follow your pen and zoom where you write. It never records which keys you press.", "pencil.tip")
        }
        .task {
            // macOS doesn't say when a permission changes in System Settings.
            while !Task.isCancelled {
                model.refreshPermissions()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private func row(_ permission: CapturePermission, _ title: String, _ reason: String, _ image: String) -> some View {
        let missing = permission == .screenRecording && model.simulated.contains(.permissionMissing)
        let state = missing ? PermissionState.notGranted : model.permission(permission)
        let status: PermissionRow.Status = switch state {
        case .granted: .granted
        case .notGranted: .notGranted
        case .notAsked: .unknown
        }
        return PermissionRow(title: title, reason: reason, systemImage: image, status: status,
                             actionTitle: model.isLive && state == .notAsked ? "Allow" : "Open Settings") {
            model.allow(permission)
        }
    }
}

/// Full-screen state when Screen Recording permission is missing.
struct PermissionMissingView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(spacing: Space.lg) {
            Spacer()
            Image(systemName: "rectangle.dashed.badge.record")
                .font(.system(size: 34, weight: .medium))
                .foregroundStyle(Palette.ink)
                .frame(width: 80, height: 80)
                .background(Circle().fill(Palette.highlight))
                .overlay(Circle().strokeBorder(Palette.ink, lineWidth: Stroke.border))
            VStack(spacing: Space.xs) {
                Text("Boardlight can't see your screen yet").textStyle(.h2).foregroundStyle(Palette.ink)
                Text("macOS needs your OK before any app can record the screen. Turn on Boardlight in System Settings, then come back here.")
                    .textStyle(.body).foregroundStyle(Palette.muted)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 480)
            }
            PermissionList()
                // A floor on the width, or the window's minimum height is measured with the
                // text wrapped one letter wide.
                .frame(minWidth: 560, maxWidth: 600)
            Text("After you turn it on, macOS may ask you to quit and reopen Boardlight.")
                .textStyle(.small).foregroundStyle(Palette.muted)
            Spacer()
        }
        .padding(Space.xl)
        .frame(maxWidth: .infinity)
    }
}

/// Every state from SPEC 3.9 on one page (Debug ▸ Show states gallery), for review.
public struct StatesGalleryView: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var store: LectureStore

    public init(store: LectureStore) { self.store = store }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.lg) {
                SectionHeader("States everyone forgets", subtitle: "Every error and edge state, with mock data. In the app they appear where they happen.", style: .h1)
                group("No permission granted") {
                    PermissionRow(title: "Screen Recording", reason: "So Boardlight can record your board and slides.", systemImage: "rectangle.dashed.badge.record", status: .notGranted) {}
                }
                group("Recording failed") { RecordingFailedBanner() }
                group("Disk almost full") { DiskAlmostFullBanner() }
                group("Processing failed, with Retry") {
                    Banner("Cutting your reels failed", message: FailureReason.renderFailed.message, kind: .error, systemImage: "exclamationmark.triangle") {
                        PrimaryButton("Retry", systemImage: "arrow.clockwise", size: .small) {}
                    }
                }
                group("Out of AI credits") { OutOfCreditsBanner(store: store) }
                group("Offline when an AI job starts") { OfflineBanner() }
                group("Payment failed") {
                    Banner("Your payment didn't go through", message: "We'll try again in 3 days. Your Pro plan keeps working until then.", kind: .warning, systemImage: "creditcard") {
                        PrimaryButton("Update payment", size: .small) {}
                    }
                }
                group("Subscription expired") {
                    Banner("Your paid plan has ended", message: "You're on Free now. Every lecture, note and reel you made is still here.", kind: .info, systemImage: "clock.arrow.circlepath") {
                        SecondaryButton("See plans", size: .small) {}
                    }
                }
                group("No writing detected") { NoWritingBanner() }
                group("Very short recording (under 1 minute)") { VeryShortReelsState(duration: 52) }
            }
            .padding(Space.xl)
        }
    }

    private func group<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text(title.uppercased()).textStyle(.captionSemibold).foregroundStyle(Palette.muted).tracking(0.6)
            content()
        }
    }
}

/// Reels tab for a class under a minute.
struct VeryShortReelsState: View {
    let duration: TimeInterval
    var body: some View {
        VStack(spacing: Space.sm) {
            Image(systemName: "timer")
                .font(.system(size: 22, weight: .medium))
                .foregroundStyle(Palette.ink)
                .frame(width: 52, height: 52)
                .background(Circle().fill(Palette.background))
                .overlay(Circle().strokeBorder(Palette.ink, lineWidth: Stroke.border))
            Text("Too short for reels").textStyle(.h3).foregroundStyle(Palette.ink)
            Text("Reels need at least a minute of teaching. This class is \(Int(duration)) seconds, so we made notes and captions only.")
                .textStyle(.body).foregroundStyle(Palette.muted)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)
        }
        .padding(Space.xl)
        .frame(maxWidth: .infinity)
        .inkBordered(fill: Palette.surface, cornerRadius: Radius.panel)
    }
}
