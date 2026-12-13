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

## Milestone 3: Real recording (built; hands-on testing still needed)

Version 0.2.0. Recording is real. Notes, reels and captions are not made from recordings yet, and the app says so.

### What was built
- `EventLog` package target: pause-aware timeline, `events.json` (pointer and pen position, down and up, scroll, and the time of key presses, never which key), listen-only event tap.
- `Capture` package target: permissions, screen, window and microphone lists, HEVC + AAC movie writer, ScreenCaptureKit recorder, global shortcut.
- Library: scans the output folder, one folder per class (`original.mov`, `events.json`, `meta.json`). An interrupted recording is picked up on the next scan. Renaming changes `meta.json` only.
- App: the menu bar, HUD, countdown and library drive the real recorder. Real permission status, source and microphone pickers, level meter, changeable record shortcut, optional webcam bubble, low-disk warning, playback of recorded classes, save-before-quit.
- Screenshots and previews still use sample data. Debug ▸ Sample library shows it in the running app.

### How to run
Build and open the `Boardlight` scheme (`xcodegen generate` first if `project.yml` changed), allow Screen Recording and Microphone, and press ⌥⌘R. Input Monitoring is needed for the pen log. Classes are saved in `~/Movies/Boardlight/`.

### How it was tested
- Unit tests pass, including: timeline and pauses, event coordinates and privacy, `events.json` round trip, movie writer with generated frames and sound (one continuous file across a pause, and a readable file when never finished), folder scanning, and the record, pause, stop, fail and quit flows against a fake recorder.
- Live capture test (`BOARDLIGHT_LIVE_CAPTURE=1 swift test --filter LiveCaptureTests`, add `BOARDLIGHT_LIVE_MIC=1` for the microphone): records a window the test creates, pauses midway, and checks duration, size, picture before and after the pause, and sound length. Passed with and without the microphone.
- Release build launches, shows its window at the normal size and quits cleanly.

### Not tested yet (needs a person at the Mac)
- Recording a whole display, and that Boardlight's HUD and countdown are left out of it.
- The pen and pointer log with real input (Input Monitoring was not granted here), and whether a tablet pen is recognised as a pen.
- The global shortcut, the menu bar panel and its level meter, the HUD, Escape during the countdown, the permission prompts, the webcam bubble, and the shortcut recorder.
- A long class (an hour or more), and unplugging a display or closing the recorded window.

### Known limits
- **No code-signing certificate**, so macOS forgets Screen Recording and Input Monitoring permission after each rebuild.
- The account, plan and AI credits are still mock data.
- "Launch at login" and the transcription and AI settings still do nothing.
- A recorded window that is resized keeps the original video size.
- The webcam bubble is only recorded with a whole display, not with a single window.

## Milestone 4: Real transcription (built; accuracy on real classes NOT measured)

### What was built
- `transcript.json` per class: timed words in each script, filler marks and long pauses.
- Roman Hinglish and Devanagari from Whisper's output, with English technical words in Latin letters. English is a translation, made when you ask for it.
- Fillers from the spec's list and silences over 1.2 s, measured from the sound. Marked only; nothing is cut yet.
- Transcript panel beside the video: click a word to seek, current word highlighted, script toggle, `.srt` export to the class folder.
- Transcription starts after a recording if the model is already on the Mac; otherwise the class offers "Make transcript" and says how big the download is. One class at a time, cancellable, with a notification when done.
- Settings ▸ Transcription shows the two real models (Small, Large v3 turbo) and whether each is downloaded.

### A fault found and fixed
With WhisperKit's default settings, longer Hindi audio lost sentences, sometimes came out in Urdu script and was retried at random (slow). Causes and fixes are in PLAN.md. This also affected the Milestone 2 tool, whose short clips had not shown it; both now share the fixed code.

### How it was tested
- Unit tests for script conversion, fillers, pauses, `.srt`, the panel paragraphs, the file format, audio splitting, and the app's queue with a fake engine.
- Real models on macOS Hindi voice clips (`BOARDLIGHT_LIVE_ASR` / `BOARDLIGHT_LIVE_LONG` with `LiveTranscriptionTests`): a 91 s clip with varied sentences and a 252 s clip. All sentences came through, pauses were found, cancel stopped decoding in about 2 s.
- `boardlight-asr` on the 91 s clip: large-v3 turbo 9.3% lenient word error rate, small 32.1%. **A synthetic voice says nothing about accuracy on real classes.**
- Speed on an M3 Pro: 91 s of audio in 16 s after loading, which extrapolates to roughly 10 minutes for a 60-minute class. The first use by a newly built app adds about 90 s of model preparation. The spec's target (15 minutes on an M1 with 8 GB) is untested and may not be met.

### Not tested yet
- A real class in the app, from recording through to the transcript.
- Downloading a model from scratch inside the app, and cancelling during the download.

### Known limits
- Hinglish spelling comes from rules and a word list, so some words will look odd. Technical words outside the list stay in Devanagari.
- "toh" and "so" are often real words and will be over-marked as fillers.
- English uses the Small model, because Large v3 turbo can't translate; expect weaker results than the other two scripts.
- A transcription already running keeps going if you start recording, which may affect the recording on a slower Mac.
- Changing the spelling rules does not rewrite transcripts already made.

## Milestone 5: Notes PDF (built; Claude path not run with a real key; no real class tried)

### What was built
- Board pictures: taken when new writing has appeared and the screen and pen have rested for 3 s, or just before a wipe. A webcam bubble is ignored and repeated boards are dropped.
- Sections by topic, each with a heading, key points, up to three board pictures and a time range.
- A4 `notes.pdf` (title page, section pages, "Watch this part" times), saved in the class folder.
- Notes tab: PDF preview with zoom, editable headings and key points, board thumbnail and time chip that jumps to the video, Regenerate, Export PDF, Copy as text.
- Two writers behind `NotesProvider`: on the Mac (picks sentences from the transcript) and the server (Claude Haiku 5.5). If the server can't be reached, the Mac one is used.
- `server/`: one `POST /v1/notes` endpoint with prompt caching and token and cost logging.

### How to run
Record or open a class; notes follow the transcript by themselves. To try Claude notes, see `server/README.md`.

### How it was tested
- 80 Swift tests pass, 6 skipped (they need a real recording, model or server). 7 server tests pass with a stand-in for Claude.
- The app's client against the real server with a stand-in Claude: the two agree on the format. A plain `http` request to this Mac is allowed from an app bundle.
- A made-up 80 s class (macOS Hindi voice, drawn board, moving cursor and webcam-like square): two boards, a sensible heading and a readable 3-page PDF.
- That class repeated to 10.7 minutes: notes in 16 s on an M3 Pro, about 90 s for an hour. Transcription takes far longer than this.

### Faults found and fixed
- A change on screen just after a half-second mark, followed by stillness, was never seen.
- A board written out again later in a class was saved twice.
- Reading board titles could stall and leave the notes unfinished.

### Not tested yet
- Claude with a real key, so note quality and cost per class are unknown.
- A real class, an hour-long recording, and an M1 with 8 GB.
- The Notes tab by hand: editing, zoom, the Export panel.

### Known limits
- Without the server, key points are sentences picked from the transcript, not rewritten. Expect them to read like speech and to carry transcription mistakes.
- Some spoken English technical words are still spelled oddly in Roman script.
- The server has no sign-in or credits. Do not deploy it.

## Milestone 6: Reels and smart edit (built; no real class tried, not tested by hand)

### What was built
- Reels: 3 to 5 clips of 20 to 60 s on whole sentences, chosen on the Mac or by Claude through the server (`POST /v1/reels`), with the Mac as fallback.
- Upright 1080x1920 picture that follows the pen with eased moves, fillers and long pauses removed, word-by-word captions with the spoken word highlighted, and a title card for the first 2 s.
- Reels tab: play in place, title, Keep, Discard, export kept reels, find more reels. "Export all" saves the reels, the edited class, its `.srt` and the notes in one folder.
- Full video tab: zoom on writing, a drawn pointer that hides while still, long silent writing sped up 1.5x or 2x, optional filler cuts and burned-in captions, before/after with the time saved.

### How to run
Record or open a class. Reels follow the notes by themselves; classes under a minute get none. Edit settings are on the Full video tab.

### How it was tested
- 111 Swift tests pass, 9 skipped (they need a real recording, model, server or recording permission). 10 server tests pass with a stand-in for Claude.
- The live screen recording test passes with the new start order, without microphone or Input Monitoring.
- The app's client against the real server with a stand-in Claude, for notes and reels.
- A made-up 80 s class: 3 reels of 20 to 23 s picked in 0.3 s, one reel exported in 3.6 s, the full edit in 12.5 s (80.1 s became 76.4 s). Export all produced every file.
- Frames from the exports checked by eye: captions, highlight, title card, pointer, zoom and reel window.
- The release app launches and quits cleanly.

### Not tested yet
- A real class, an hour-long recording, and an M1 with 8 GB. An hour's full export is extrapolated at about 10 minutes on an M3 Pro.
- Claude with a real key.
- Clicking through the Reels and Full video tabs by hand.
- A recording with Input Monitoring allowed, where the pointer is left out and drawn back.

### Known limits
- Without the server, clips and titles come from simple scoring of the transcript, and can be rough.
- A webcam bubble can fall outside the picture when zoomed or cropped for a reel.
- The title card covers the top of the board for 2 s.
- Exporting while recording may affect the recording.
- The free-plan watermark and 720p follow the sample account until Milestone 7.


## Milestone 7: Backend, plans and payments (built in test mode; stopped for review)

### What was built
- `server/`: sign-in by emailed link (2 Macs at once), an append-only credit ledger, one credit per class, limits per account and per Mac, a daily spending cap with an email alert, Razorpay and Paddle checkout and webhooks, a daily credit job and the owner dashboard. PostgreSQL.
- App: sign-in, plans, buying, cancelling, the credit meter, the upgrade sheet, the account panel and Institute teachers now use the server. Without a server, the app says so and works as Free with basic notes. Sample data stays a mock.

### How to run
See `server/README.md`, which also lists what to set up in Razorpay and Paddle.

### Test results
- Server: 61 pass, 2 expected failures (the margin rule below).
- App: 126 pass, 10 skipped (they need a real recording, model, server or recording permission).
- The app's client against the real server and database with a stand-in Claude: notes, reels and account agree.
- End to end, once with Razorpay events and once with Paddle events: buy Pro, process a class (1 credit), use all 60, get refused, buy a pack, carry on, cancel. The providers are stand-ins; their webhooks are signed the way the real ones are.
- Owner dashboard with made-up data: `screenshots/owner-dashboard-test-data.png`.

### Margin rule (your call)
At $0.01 per class and ₹90 to the dollar, Pro yearly in rupees (₹2,499) earns about 3.8x its AI cost and Institute yearly (₹19,990, a placeholder) about 4.5x. The spec asks for 5x. ₹3,320 and ₹22,130 or more would pass. These two tests are marked as expected failures until you decide. The real cost per class is unmeasured, because there is no API key yet.

### Not tested yet
- Anything against Razorpay, Paddle, a real email server or Claude. No account or key exists yet.
- A deployed server. Nothing is deployed, and the app has no server address built in.
- Signing in from a real email link, and the new screens by hand.

### Known limits
- The plan cards promise priority processing, notes templates, custom caption styles, the institute's logo, GST invoice details and extra seats. None are built. Build them or remove the lines before selling.
- At the daily cap, the Mac writes basic notes; nothing queues on the server.
- Redoing notes or reels more than twice costs a credit, and the app doesn't warn first.
- Razorpay has no billing page, so changing a card goes through Razorpay's own emails.
- After the app is replaced, macOS may ask again for permissions and for access to the saved sign-in, until the app is signed with your Apple ID.

## Delete, sign-in and creators (13 Dec 2026)

### Done
- Delete a class, its notes, one section or key point, or one reel. Buttons are on the class page, the notes and reels tabs, and a "⋯" or right-click menu on cards. Files go to the Trash; a key point is removed straight away.
- Who is signed in is shown in the sidebar, with Sign in and Sign out there and under Settings.
- Creators: a name is asked for at sign-in and can be changed. Each class recorded while signed in carries it (library, class page, notes list, notes PDF; never the email on the PDF). Older classes have an "Add my name" link. Search finds classes by creator.
- `server/start-local.command` runs the server on this Mac and opens sign-in links in the browser, because there is no mail service yet.

### Test results
- Server: 63 pass, 2 expected failures (the yearly-price margin rule, still your call).
- App: 134 pass, 10 skipped. The app and a real local server agree on notes, reels, account and name.
- A small stand-in app confirmed macOS hands sign-in links to an app of this structure.

### Not tested yet
- Clicking through the new buttons and dialogs by hand, and a real sign-in from the installed app.
- Sign-in by real email: needs a deployed server and a mail service.

### Known limits
- Signing out, or signing in as someone else, hides nothing: every class on this Mac stays visible to whoever uses it.
- A class recorded while signed out has no creator until someone adds their name.
