# Boardlight progress

## Milestone 1: Front end and design system (done; approved 13 Dec 2026)

### What was built
- **Project:** XcodeGen `project.yml` → `Boardlight.xcodeproj` (macOS 14+, Apple silicon, Hardened Runtime, no sandbox). Code lives in a local Swift package, `Packages/BoardlightKit`, with three modules so far:
  - `DesignSystem`: colour tokens (light only, plus `onAccent`/`onHighlight`), type scale with one scale setting, spacing/radius/stroke/shadow/motion tokens, the hard-shadow and highlighter modifiers, and every component from SPEC section 2: `PrimaryButton`, `SecondaryButton`, `IconButton`, `RecordButton`, `Chip`, `StatusChip`, `Card`, `LectureCard`, `ReelCard`, `ProgressSteps`, `SegmentedPills` (behind `ScriptToggle`), `SectionHeader`, `EmptyState`, `Toast`, `Banner`, `KeyboardShortcutHint`, `PermissionRow`, plus inputs, switches, level meter, board placeholder art, brand mark and wordmark. The bundled fonts (Bricolage Grotesque, Inter, Noto Sans Devanagari, all with OFL licence files) are registered at launch.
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
- 12 unit tests pass: every colour token pair against its contrast minimum (4.5:1 for text, 3:1 for graphics), spec hex values, bundled fonts register and resolve by name, price config matches SPEC 4.6, yearly saving maths, currency detection and formatting, mock data mix, filler/pause parsing, duration formatting.
- 40 screens rendered (40 PNGs in `/screenshots`; 80 before dark mode was removed) and reviewed against the spec. Fixed after review: truncated buttons in the Notes tab, title card colliding with the duration chip on reels, muddy caption outlines (now 3-4 words at a time, thinner outline), menu bar panel overflowing 320 pt, Settings tabs overflowing, switches touching the card edge, credit meter wrapping mid-number, a library gap, 12-hour times without AM/PM, a repeated "your recording is safe" message.
- Not yet tested by hand: the live click-through (record → countdown → HUD → processing → detail), the menu bar extra, the floating HUD panels and notifications. They build, but I have only rendered the screens, not driven the running app. Please try the flow when you review.

### Known limits
- Everything is mock data. No capture, transcription, AI, rendering, payments or file export yet; export buttons show a toast.
- ⌥⌘R works only while Boardlight is the active app. A true global shortcut and shortcut recording land in Milestone 3.
- The video player and reel playback are simulated (an animated board frame and cycling caption words).
- Notes PDF pages are drawn with SwiftUI; Milestone 5 replaces them with PDFKit output.
- Permission rows show mock statuses; real checks land in Milestone 3.
- Plan switching is mock checkout only.
- **Institute yearly price is a placeholder I chose:** ₹19,990 / $390 per year ("2 months free"). The spec only gives monthly Institute prices but asks for a yearly toggle on Institute. It lives in `price_config.json`; please confirm or replace it.
- Dark mode was removed at your request (13 Dec 2026): the app is light only. Colour tokens are fixed light values, the Info.plist sets `NSRequiresAquaSystemAppearance`, every scene uses `.preferredColorScheme(.light)`, and the Appearance setting is gone. SPEC section 2 still describes dark tokens; this is a deliberate change from it.
- Screenshots use the window server's capture API because `cacheDisplay` mis-draws SwiftUI shapes (repro in `Tools/repro/snapshot-artifact.swift`).

## Review changes (13 Dec 2026)

- Reel cards: the board art was scaled to the card's full height (about 3x too big), so drawings were cropped and ran into the captions. A shared `ReelBoard` view now fits the board to the reel's width with a 1.3x zoom that follows the pen, sitting above the captions, which moved down to 8% from the bottom. Used by the Reels index, the Reels tab, onboarding and the design-system sheet.
- Light mode only (see Known limits).
- Settings switches had wrong accessibility labels (Launch at login read "Output folder", the countdown read "Appearance", Webcam read "Default display", Burn captions read "Speed up silent writing"). Fixed.
- Download website in `website/` (see `website/README.md`).

## Milestone 2: Accuracy spike (tool ready; accuracy NOT yet measured)

`test-audio/` did not exist, so per SPEC the tool is built and ready, and no accuracy claim is made.

### What was built
- `Transcription` package target: WhisperKit 1.1.1 wrapper, Hinglish-aware text normalisation, word error rate, and the SPEC gate (above 20% on more than a quarter of files).
- `boardlight-asr` command-line tool: runs `openai_whisper-small` and `openai_whisper-large-v3-v20240930_626MB`, saves each transcript and a report in `<folder>/reports/`. Exit code 2 means both models failed the gate.
- `test-audio/README.md`: how to add recordings. Everything else in that folder is ignored by git.

### How to run
```
cd Packages/BoardlightKit
swift run -c release boardlight-asr ../../test-audio        # --models a,b  --language hi  --out dir
```
Models (about 1.1 GB) download once to `~/Library/Application Support/Boardlight/models`.

### How it was tested
- 18 unit tests pass (6 new: normalisation, romanisation, lenient matching, error counting, gate).
- Smoke test on two 6-7 second synthetic clips (macOS voices), language auto-detected: `large-v3 turbo` 0% (Hindi with English words) and 5.9% (English); `small` 45% and 5.9%. A `.mov` screen-style file, a file with no reference, an empty folder and a missing folder behave correctly. **These are synthetic, clean, tiny clips. They say nothing about accuracy on real classes.**

### Known limits
- Lenient scoring folds spelling variants with a few rules and a short word list; unlisted variants count as errors, and a few different words could fold together. Strict WER is shown next to it.
- Stock Whisper writes Hindi in Devanagari. Roman Hinglish captions (Milestone 4) still need a decision: a Hinglish-tuned model converted to Core ML, or transliteration. The romaniser here is for scoring only and is not caption quality.
- Filler words and pauses are not measured (Milestone 4).
