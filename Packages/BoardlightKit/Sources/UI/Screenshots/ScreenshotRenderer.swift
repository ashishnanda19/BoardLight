import AppKit
import DesignSystem
import Library
import SwiftUI

/// Renders every screen in light and dark mode to PNG files.
/// Run with `Boardlight.app/Contents/MacOS/Boardlight --screenshots <dir>`.
///
/// Uses an offscreen `NSHostingView` + `cacheDisplay` rather than `ImageRenderer`, because
/// `ImageRenderer` can't draw AppKit-backed controls (text fields, sliders, menus) on macOS.
@MainActor
public enum ScreenshotRenderer {
    public struct Entry {
        let name: String
        /// Height 0 means "fit the content".
        let size: CGSize
        let make: () -> AnyView
    }

    public static func run(outputDirectory: URL, only filter: String? = nil) -> Int {
        FontRegistry.registerAll()
        try? FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
        var count = 0
        for entry in catalog() where filter.map({ entry.name.contains($0) }) ?? true {
            for scheme in [ColorScheme.light, .dark] {
                let url = outputDirectory.appendingPathComponent("\(entry.name)-\(scheme == .light ? "light" : "dark").png")
                if render(entry, scheme: scheme, to: url) { count += 1 } else { print("FAILED \(url.lastPathComponent)") }
            }
        }
        return count
    }

    static func render(_ entry: Entry, scheme: ColorScheme, to url: URL) -> Bool {
        let root = entry.make()
            .environment(\.colorScheme, scheme)
        let hosting = NSHostingView(rootView: AnyView(root))
        var size = entry.size
        if size.height == 0 {
            hosting.frame = CGRect(x: 0, y: 0, width: size.width, height: 2000)
            hosting.layoutSubtreeIfNeeded()
            size.height = ceil(hosting.fittingSize.height)
        }
        let window = NSWindow(contentRect: CGRect(origin: CGPoint(x: -20000, y: -20000), size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
        window.isReleasedWhenClosed = false
        window.contentView = hosting
        hosting.frame = CGRect(origin: .zero, size: size)
        window.orderFrontRegardless()
        // Let SwiftUI lay out, load fonts and settle onAppear state.
        for _ in 0..<6 {
            RunLoop.main.run(until: Date().addingTimeInterval(0.06))
            hosting.layoutSubtreeIfNeeded()
            hosting.display()
        }
        let rep: NSBitmapImageRep
        if let image = windowServerImage(window) {
            rep = NSBitmapImageRep(cgImage: image)
        } else {
            // Fallback. Known issue: cacheDisplay draws pill borders with small vertical bars
            // (see Tools/repro/snapshot-artifact.swift).
            guard let cached = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else { return false }
            hosting.cacheDisplay(in: hosting.bounds, to: cached)
            rep = cached
        }
        window.orderOut(nil)
        guard let data = rep.representation(using: .png, properties: [:]) else { return false }
        do {
            try data.write(to: url)
            return true
        } catch {
            print("write failed: \(error)")
            return false
        }
    }

    /// The window's pixels as composited by the window server, which matches what users see.
    /// `cacheDisplay` and `CALayer.render(in:)` don't: they mis-draw SwiftUI's GPU-rendered shapes.
    /// `CGWindowListCreateImage` is obsoleted in the current SDK, so it's looked up at runtime;
    /// capturing our own windows needs no Screen Recording permission. Debug tooling only.
    static func windowServerImage(_ window: NSWindow) -> CGImage? {
        typealias CreateImage = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        guard let symbol = dlsym(dlopen(nil, RTLD_NOW), "CGWindowListCreateImage") else { return nil }
        let create = unsafeBitCast(symbol, to: CreateImage.self)
        let includingWindow: UInt32 = 1 << 3
        let boundsIgnoreFraming: UInt32 = 1 << 0, bestResolution: UInt32 = 1 << 3
        return create(.null, includingWindow, UInt32(window.windowNumber), boundsIgnoreFraming | bestResolution)?.takeRetainedValue()
    }

    // MARK: - Catalog

    static let window = CGSize(width: 1280, height: 820)
    static let settingsWindow = CGSize(width: 860, height: 680)

    static func model(plan: PlanID = .pro, empty: Bool = false, configure: (AppModel) -> Void = { _ in }) -> AppModel {
        let store = empty ? MockLectureStore.empty : MockLectureStore(plan: plan)
        store.currency = .inr
        let model = AppModel(store: store, onboardingComplete: true)
        configure(model)
        return model
    }

    static func main(_ model: AppModel) -> AnyView {
        AnyView(MainWindowView(store: model.store).environmentObject(model))
    }

    static func lecture(_ model: AppModel, _ index: Int) -> Lecture {
        model.store.lectures[index]
    }

    public static func catalog() -> [Entry] {
        var e: [Entry] = []

        // Onboarding
        for (i, name) in ["welcome", "permissions", "setup"].enumerated() {
            e.append(Entry(name: "01-onboarding-\(i + 1)-\(name)", size: Size.onboardingWindow) {
                let m = model { $0.onboardingStep = i }
                return AnyView(OnboardingView().environmentObject(m))
            })
        }

        // Menu bar
        e.append(Entry(name: "02-menubar-1-ready", size: CGSize(width: Size.menuBarPanelWidth, height: 0)) {
            AnyView(MenuBarPanel(openLibrary: {}, openSettings: {}).environmentObject(model()))
        })
        e.append(Entry(name: "02-menubar-2-recording", size: CGSize(width: Size.menuBarPanelWidth, height: 0)) {
            AnyView(MenuBarPanel(openLibrary: {}, openSettings: {}).environmentObject(model {
                $0.phase = .recording
                $0.elapsed = 1724
                $0.lectureTitle = "Recursion: notes for tomorrow"
            }))
        })

        // Recording
        e.append(Entry(name: "03-recording-1-countdown", size: CGSize(width: 1100, height: 640)) {
            AnyView(ZStack {
                BoardThumbnail(.recursionTree)
                CountdownOverlay(number: 3) {}
            })
        })
        e.append(Entry(name: "03-recording-2-hud", size: CGSize(width: 560, height: 200)) {
            let m = model {
                $0.phase = .recording
                $0.elapsed = 724
                $0.penActive = true
            }
            return AnyView(ZStack(alignment: .topTrailing) {
                BoardThumbnail(.recursionTree, showsPen: true)
                RecordingHUD().environmentObject(m).padding(Space.md)
            })
        })
        e.append(Entry(name: "03-recording-3-hud-paused", size: CGSize(width: 560, height: 200)) {
            let m = model {
                $0.phase = .paused
                $0.elapsed = 1381
            }
            return AnyView(ZStack(alignment: .topTrailing) {
                BoardThumbnail(.sqlJoin)
                RecordingHUD().environmentObject(m).padding(Space.md)
            })
        })

        // Library
        e.append(Entry(name: "04-library-1-grid", size: window) { main(model()) })
        e.append(Entry(name: "04-library-2-empty", size: window) { main(model(empty: true)) })
        e.append(Entry(name: "04-library-3-notes-index", size: window) { main(model { $0.sidebar = .notes }) })
        e.append(Entry(name: "04-library-4-reels-index", size: window) { main(model { $0.sidebar = .reels }) })

        // Processing
        e.append(Entry(name: "05-processing-1-in-progress", size: window) {
            main(model { $0.openLectureID = lecture($0, 1).id })
        })
        e.append(Entry(name: "05-processing-2-failed", size: window) {
            main(model { $0.openLectureID = lecture($0, 4).id })
        })

        // Lecture detail
        e.append(Entry(name: "06-detail-1-notes", size: window) {
            main(model { $0.openLectureID = lecture($0, 0).id; $0.detailTab = .notes })
        })
        e.append(Entry(name: "06-detail-2-reels", size: window) {
            main(model { $0.openLectureID = lecture($0, 0).id; $0.detailTab = .reels })
        })
        e.append(Entry(name: "06-detail-3-full-video", size: window) {
            main(model { $0.openLectureID = lecture($0, 0).id; $0.detailTab = .video })
        })
        e.append(Entry(name: "06-detail-4-reels-hindi", size: window) {
            main(model {
                $0.openLectureID = lecture($0, 0).id
                $0.detailTab = .reels
                $0.store.update(lecture($0, 0).id) { $0.script = .hindi }
            })
        })
        e.append(Entry(name: "06-detail-5-video-hindi", size: window) {
            main(model {
                $0.openLectureID = lecture($0, 0).id
                $0.detailTab = .video
                $0.store.update(lecture($0, 0).id) { $0.script = .hindi }
            })
        })

        // Settings (standalone Settings window)
        for tab in SettingsTab.allCases {
            let index = SettingsTab.allCases.firstIndex(of: tab)! + 1
            e.append(Entry(name: "07-settings-\(index)-\(tab.rawValue)", size: settingsWindow) {
                let m = model { $0.settingsTab = tab }
                return AnyView(SettingsView(store: m.store).environmentObject(m))
            })
        }

        // Plans
        e.append(Entry(name: "08-plans-1-inr-monthly", size: CGSize(width: 1280, height: 900)) {
            main(model(plan: .free) { $0.sidebar = .plans })
        })
        e.append(Entry(name: "08-plans-2-usd", size: CGSize(width: 1280, height: 900)) {
            main(model(plan: .free) { $0.sidebar = .plans; $0.store.currency = .usd })
        })
        e.append(Entry(name: "08-plans-3-upgrade-sheet", size: window) {
            let m = model(plan: .free) {
                $0.openLectureID = lecture($0, 3).id
                $0.store.setCredits(left: 0)
            }
            return AnyView(ZStack {
                MainWindowView(store: m.store).environmentObject(m)
                Palette.captionOutline.opacity(0.35)
                UpgradeSheet(store: m.store).environmentObject(m)
                    .clipShape(RoundedRectangle(cornerRadius: Radius.panel, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: Radius.panel, style: .continuous).strokeBorder(Palette.ink, lineWidth: Stroke.border))
                    .hardShadow(cornerRadius: Radius.panel)
            })
        })
        e.append(Entry(name: "08-plans-4-account-free", size: settingsWindow) {
            let m = model(plan: .free) { $0.settingsTab = .account }
            return AnyView(SettingsView(store: m.store).environmentObject(m))
        })
        e.append(Entry(name: "08-plans-5-account-institute", size: settingsWindow) {
            let m = model(plan: .institute) { $0.settingsTab = .account }
            return AnyView(SettingsView(store: m.store).environmentObject(m))
        })
        e.append(Entry(name: "08-plans-6-free-reels-watermark", size: window) {
            main(model(plan: .free) { $0.openLectureID = lecture($0, 0).id; $0.detailTab = .reels })
        })

        // States everyone forgets
        e.append(Entry(name: "09-states-1-gallery", size: CGSize(width: 1000, height: 0)) {
            let m = model()
            return AnyView(StatesGalleryView(store: m.store).environmentObject(m).windowBackground())
        })
        e.append(Entry(name: "09-states-2-library-banners", size: window) {
            main(model(plan: .pro) {
                $0.store.setAccountStatus(.paymentFailed)
                $0.store.setCredits(left: 0)
                $0.simulated = [.diskAlmostFull]
                $0.lastRecordingFailed = true
            })
        })
        e.append(Entry(name: "09-states-3-permission-missing", size: window) {
            main(model { $0.simulated = [.permissionMissing] })
        })
        e.append(Entry(name: "09-states-4-expired-out-of-credits", size: window) {
            main(model(plan: .pro) {
                $0.store.setAccountStatus(.expired)
                $0.store.setCredits(left: 0)
                $0.openLectureID = lecture($0, 3).id
                $0.detailTab = .notes
            })
        })
        e.append(Entry(name: "09-states-5-no-writing", size: window) {
            main(model {
                $0.simulated = [.noWritingDetected]
                $0.openLectureID = lecture($0, 2).id
                $0.detailTab = .notes
            })
        })
        e.append(Entry(name: "09-states-6-very-short", size: window) {
            main(model { $0.openLectureID = lecture($0, 5).id; $0.detailTab = .reels })
        })
        e.append(Entry(name: "09-states-7-offline-processing", size: window) {
            main(model { $0.simulated = [.offline]; $0.openLectureID = lecture($0, 1).id })
        })

        // Design system sheet
        e.append(Entry(name: "00-design-system", size: CGSize(width: 1100, height: 0)) {
            AnyView(DesignSystemSheet().windowBackground())
        })
        return e
    }
}

