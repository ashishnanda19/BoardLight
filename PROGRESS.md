# Boardlight progress

## Milestone 1: Front end and design system (done, waiting for approval)

### What was built
- **Project:** XcodeGen `project.yml` → `Boardlight.xcodeproj` (macOS 14+, Apple silicon, Hardened Runtime, no sandbox). Code lives in a local Swift package, `Packages/BoardlightKit`, with three modules so far:
  - `DesignSystem`: colour tokens (light/dark, plus `onAccent`/`onHighlight`), type scale with one scale setting, spacing/radius/stroke/shadow/motion tokens, the hard-shadow and highlighter modifiers, and every component from SPEC section 2: `PrimaryButton`, `SecondaryButton`, `IconButton`, `RecordButton`, `Chip`, `StatusChip`, `Card`, `LectureCard`, `ReelCard`, `ProgressSteps`, `SegmentedPills` (behind `ScriptToggle`), `SectionHeader`, `EmptyState`, `Toast`, `Banner`, `KeyboardShortcutHint`, `PermissionRow`, plus inputs, switches, level meter, board placeholder art, brand mark and wordmark. The bundled fonts (Bricolage Grotesque, Inter, Noto Sans Devanagari, all with OFL licence files) are registered at launch.
  - `Library`: domain models, `MockLectureStore` (6 lectures: ready, processing at 42%, failed, basic notes, a 52-second class), Hinglish/Hindi/English transcripts with fillers and pauses marked, and `price_config.json` with the plans from SPEC 4.6.
  - `UI`: every screen from SPEC section 3: onboarding (3 steps), menu bar panel, recording HUD and 3-2-1 countdown, library (grid, search, sort, empty state, credit meter), Notes and Reels pages, processing view (in progress and failed with Retry), lecture detail (Notes with PDF preview and editable sections, Reels with in-place play/keep/discard, Full video with clickable transcript, filler/pause marks, cut toggle, before/after), Settings (7 tabs, account panel), Plans (INR/USD, monthly/yearly), upgrade sheet, watermark preview, and all the states in 3.9.
- **App target:** main window, onboarding window, `MenuBarExtra`, Settings window, floating HUD and countdown in `NSPanel`s with `sharingType = .none` (so screen capture skips them), and system notifications when simulated processing finishes.
- **Fake flow:** Record (library button, menu bar, or ⌥⌘R while the app is active) → 3-2-1 → HUD with timer, pause, stop → processing with simulated progress → lecture detail.
- **Debug menu:** switch the mock plan (Free/Creator/Pro/Institute), account status (payment failed, expired), credits (out, low, full), currency, each 3.9 state, empty library, upgrade sheet, states gallery, reset onboarding.

### How to run
```
xcodegen generate            # only needed if project.yml changes
xcodebuild -project Boardlight.xcodeproj -scheme Boardlight -derivedDataPath build/DerivedData build
open build/DerivedData/Build/Products/Debug/Boardlight.app
```
Or open `Boardlight.xcodeproj` in Xcode and run. Unit tests: `cd Packages/BoardlightKit && swift test`.

Screenshots: `build/DerivedData/Build/Products/Debug/Boardlight.app/Contents/MacOS/Boardlight --screenshots screenshots` (add `--only <name>` to render one). App icon: `... --icon App/Assets.xcassets/AppIcon.appiconset`.

### How it was tested
- 12 unit tests pass: every colour token pair against its contrast minimum in light and dark mode (4.5:1 for text, 3:1 for graphics), spec hex values, bundled fonts register and resolve by name, price config matches SPEC 4.6, yearly saving maths, currency detection and formatting, mock data mix, filler/pause parsing, duration formatting.
- 40 screens rendered in light and dark (80 PNGs in `/screenshots`) and reviewed against the spec. Fixed after review: truncated buttons in the Notes tab, title card colliding with the duration chip on reels, muddy caption outlines (now 3-4 words at a time, thinner outline), menu bar panel overflowing 320 pt, Settings tabs overflowing, switches touching the card edge, credit meter wrapping mid-number, a library gap, 12-hour times without AM/PM, a repeated "your recording is safe" message.
- Not yet tested by hand: the live click-through (record → countdown → HUD → processing → detail), the menu bar extra, the floating HUD panels and notifications. They build, but I have only rendered the screens, not driven the running app. Please try the flow when you review.

### Known limits
- Everything is mock data. No capture, transcription, AI, rendering, payments or file export yet; export buttons show a toast.
- ⌥⌘R works only while Boardlight is the active app. A true global shortcut and shortcut recording land in Milestone 3.
- The video player and reel playback are simulated (an animated board frame and cycling caption words).
- Notes PDF pages are drawn with SwiftUI; Milestone 5 replaces them with PDFKit output.
- Permission rows show mock statuses; real checks land in Milestone 3.
- Plan switching is mock checkout only.
- **Institute yearly price is a placeholder I chose:** ₹19,990 / $390 per year ("2 months free"). The spec only gives monthly Institute prices but asks for a yearly toggle on Institute. It lives in `price_config.json`; please confirm or replace it.
- In dark mode the highlighter mark draws the part of the word inside the yellow band in near-black (cream on yellow would be about 1.3:1). Please check that you like this two-tone look on "Light it up." in `01-onboarding-1-welcome-dark.png`.
- Screenshots use the window server's capture API because `cacheDisplay` mis-draws SwiftUI shapes (repro in `Tools/repro/snapshot-artifact.swift`).
