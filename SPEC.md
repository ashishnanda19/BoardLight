# Build prompt: Boardlight, a macOS app (end to end, UI first)

You are a senior macOS engineer and product designer. Build Boardlight end to end, from an empty folder to an installable, notarized DMG.

**Build the front end first.** Every screen must exist, look finished and be clickable with realistic mock data before any capture, AI or rendering code is written. Then replace the mock data with real features, one milestone at a time.

## How to work

- Start by creating the Xcode project (SwiftUI app target, macOS 14+, Apple silicon) and save this whole prompt in the repo as `SPEC.md`.
- Before each milestone, write a short plan in `PLAN.md`. Flag any decision that would be expensive to change later.
- Go from one milestone to the next without waiting for me, unless a milestone says to stop.
- Commit after each milestone with a clear English commit message.
- At the end of each milestone, write in `PROGRESS.md`: what was built, how to run it, how you tested it, and the known limits.
- Don't add features outside this spec without asking me. Prefer boring, well-supported Apple APIs. If an API behaves differently from what you expect, show me a minimal reproduction instead of guessing.
- All user-facing text is in English (captions excepted: those follow the user's chosen script).

---

## 1. The product

**One line:** Record a class on your Mac and automatically get (1) study notes as a PDF and (2) short vertical reels, with captions in Hinglish, Hindi or English.

**Name and tagline:** the product is called **Boardlight**: it puts the best moments of your board in the spotlight and turns them into notes and reels. Tagline: "Teach once. Light it up." Always write the name as one word with a capital B. The app icon idea: a simple rounded board shape with a small spark of light at one corner, in `accent` on `background`, drawn as vector art (no emoji, no stock art).

**Who it is for:** Indian teachers, tutors and educator-creators who teach on screen. A typical user opens Excalidraw or another whiteboard app, writes with a pen tablet, and explains while mixing Hindi and English in one sentence, for example: "Kal class mein hum recursion padhenge." They are not video editors and will never open a timeline.

**Example of the full flow:** A tutor presses the record shortcut, teaches recursion for 45 minutes, and presses stop. Twelve minutes later Boardlight shows:
- a 6-page notes PDF with section headings, key points, board screenshots and "watch this part" timestamps,
- four 30 to 50 second vertical reels with word-by-word Hinglish captions, ready for Instagram and YouTube Shorts,
- the full video with an optional "cut fillers" version and an .srt captions file.

**Scope for v1:** screen and pen-tablet lectures only. Lectures filmed with a camera on a physical whiteboard are out of scope (see section 8).

**Positioning: why this is not just another screen recorder.** Screen recording with auto-zoom, vertical export and captions already exists (Screen Studio, Cap, Reframed, FocuSee and others), and captions alone are available on many websites. Boardlight must not compete on those. Its difference is the combination of:
1. **Teaching-aware output:** a finished lecture turns into study notes and reels automatically, which is what teachers otherwise spend hours on every week.
2. **Hinglish understanding:** filler words like "matlab", "toh" and "haan" are cut, and captions and notes work for speech that mixes Hindi and English in one sentence.
3. **Indian pricing and payments:** a free plan, a one-time licence, UPI payments and plans for coaching institutes.

Treat auto-zoom, cursor smoothing and captions as expected basics that must work well, not as the selling point. All copy in the app should sell the outcome: "Record a class. Get notes and reels automatically."

**Validation context:** a landing page with a 30-second concept video and a waitlist (which asks "Would you pay ₹999 once for this today?") is being used to test demand before launch. Keep the app's name, tagline, colours and pricing consistent with it.

---

## 2. Design system (build this first, use it everywhere)

The app must look professional and native to macOS, but with a bold, warm, memorable personality. It should not look like a generic SwiftUI demo. Put all tokens in one `DesignSystem` module. No view should hard-code a colour, font or spacing value.

### Colours

| Token | Light | Dark | Use |
|---|---|---|---|
| `background` | #FFF4E3 (cream) | #15110E | Window background |
| `surface` | #FFFBF3 | #221C17 | Cards, panels |
| `ink` | #15110E | #FFF4E3 | Main text, borders, hard shadows |
| `muted` | #5E544B | #C9BBA8 | Secondary text (must pass 4.5:1 contrast) |
| `line` | #E4D9C8 | #3A312A | Dividers, inactive bars |
| `accent` | #FF5A1F (orange) | #FF6B33 | Primary actions, record button, progress |
| `highlight` | #FFC83D (yellow) | #FFC83D | Current caption word, chips, highlighter marks |
| `success` | #2E8B57 | #4CC38A | "Ready" states |
| `danger` | #D7263D | #FF5468 | Errors, discard |

Support light and dark mode and follow the system setting. Check every text/background pair for at least 4.5:1 contrast and write a unit test that verifies the token pairs.

### Typography

- Display and headings: **Bricolage Grotesque** (ExtraBold 800 and Bold 700), with slightly tight letter spacing (-2% to -3%).
- Body and UI: **Inter** (Regular, Medium, SemiBold).
- Devanagari: **Noto Sans Devanagari** SemiBold.
- Bundle all three fonts in the app (they are under the SIL Open Font License; include the licence files) and register them at launch.
- Type scale: Display 56, H1 36, H2 26, H3 20, Body 15, Small 13, Caption 12. Headings use Bricolage; everything else uses Inter.
- Support Dynamic Type-style scaling through a single scale setting.

### Shape, depth and style

- Borders: 2 pt `ink` on cards, buttons and inputs.
- Signature "hard shadow": a solid `ink` shadow offset 4 pt right and 4 pt down, with no blur. On hover the element moves up and left by 2 pt and the shadow grows to 6 pt (spring animation, 0.15 s). This is the app's signature look. Use it on primary buttons and cards, not on everything.
- Corner radius: 999 (pills) for buttons and chips, 18 pt for cards, 24 pt for large panels.
- Spacing: an 8 pt grid (4, 8, 12, 16, 24, 32, 48).
- Highlighter mark: the yellow band behind the lower 40% of a word, used in the main empty-state headline and in captions.
- Icons: SF Symbols only, medium weight. No emoji anywhere.
- No gradients, no glassmorphism, no stock illustrations. Personality comes from colour, type, borders and motion.

### Motion

- Spring animations (response 0.3, damping 0.8) for layout changes.
- A 3-2-1 countdown before recording, with big Bricolage numerals in `accent`.
- Processing steps tick off one by one with a small check animation.
- Respect "Reduce motion": replace movement with simple fades.

### Components to build (each with a SwiftUI preview in light and dark)

`PrimaryButton`, `SecondaryButton`, `IconButton`, `RecordButton` (large round orange button with a pulsing ring while recording), `Chip` / `StatusChip` (Processing, Notes ready, 4 reels, Failed), `Card`, `LectureCard`, `ReelCard` (9:16 thumbnail, duration, caption preview), `ProgressSteps`, `ScriptToggle` (Hinglish | हिंदी | English segmented pills), `SectionHeader`, `EmptyState`, `Toast`, `KeyboardShortcutHint`, `PermissionRow`.

---

## 3. Screens (build all of them in Milestone 1 with mock data)

### 3.1 Onboarding (first launch)

Three steps in one window, 720 × 520:
1. **Welcome:** headline "Teach once. Light it up." with a highlighter mark on "Light it up", a one-line explanation, and a looping preview area that shows a sample reel frame.
2. **Permissions:** `PermissionRow`s for Screen Recording, Microphone and Input Monitoring. Each row has a plain-language reason (for example, "So Boardlight can follow your pen and zoom where you write"), a status icon and an "Open Settings" button.
3. **Your setup:** choose the default caption script (`ScriptToggle`), choose the output folder (default `~/Movies/Boardlight`), and set the record shortcut (default ⌥⌘R).

### 3.2 Menu bar extra

A compact menu bar panel (320 wide):
- the `RecordButton`,
- the chosen display or window (a dropdown with small thumbnails),
- a microphone picker with a live level meter,
- a "Lecture title" field (optional),
- links to "Open library" and "Settings".

### 3.3 Recording HUD

A small floating pill in a screen corner (draggable, always on top, excluded from the capture): red dot, timer, pause, stop, and a pen-activity indicator. A 3-2-1 countdown overlay appears before recording starts.

### 3.4 Library (main window)

- A sidebar with Library, Notes, Reels and Settings.
- The main area is a grid of `LectureCard`s: thumbnail, title, date, duration and status chips. Lectures that are still processing show a thin progress bar.
- A search field and a sort control (Newest, Oldest, Longest).
- **Empty state:** a big Bricolage headline "Record your first class." with a highlighter mark, a short line of help, a `RecordButton`, and the shortcut hint.

### 3.5 Processing view

Shown right after stopping a recording, and when a processing lecture is opened. `ProgressSteps` with friendly copy:
1. "Listening to your class" (transcribing)
2. "Finding the board moments"
3. "Writing your notes"
4. "Cutting your reels"

Each step shows a check when done, plus an overall estimate ("About 6 minutes left") and Cancel. The user can close the window, and processing continues in the background with a system notification when it finishes.

### 3.6 Lecture detail

A header with the title (editable inline), date, duration, the `ScriptToggle`, and an "Export all" primary button. Three tabs:

**Notes tab**
- Left: a PDF page preview (scrollable, zoomable).
- Right: a section list. Each section shows its heading (editable), key points (editable), a board snapshot thumbnail, and a timestamp chip that jumps to that moment in the Full video tab.
- Buttons: Regenerate notes, Export PDF, Copy as text.

**Reels tab**
- A row of `ReelCard`s at 9:16. Clicking one plays it in place.
- Under each card: duration, the first caption line, a title field, and Keep / Discard.
- Buttons: Export kept reels, Find more reels.

**Full video tab**
- A video player on the left.
- A transcript panel on the right: click a word to seek. Filler words are underlined in `muted`, and long pauses show as small "pause 2.4s" chips.
- A toggle "Cut fillers and long pauses" with the time saved ("Saves 3 min 40 s").
- Buttons: Export video, Export .srt.

### 3.7 Settings

Tabs: General (output folder, launch at login, appearance), Recording (shortcut, default display, countdown on/off, webcam on/off), Captions (default script, caption style preview, font size), Account and plan (see 3.8), AI (which features use credits, and a "Use basic notes only" switch that never spends credits), Transcription (Whisper model size with speed/accuracy hints), and About (version, licences, check for updates).

### 3.8 Plans, credits and upgrade

- **Credit meter** at the bottom of the sidebar: plan name and "AI lectures left this month: 7 of 10", with a thin progress bar in `accent`. It turns `danger` when 2 or fewer are left.
- **Plans screen** (from the sidebar, Settings, or any upgrade prompt): plan cards for Free, Creator, Pro and Institute from section 4.6, side by side, with the recommended plan marked by a yellow "Most popular" chip and the hard shadow. Show prices in INR for Indian users and USD for everyone else (detect from the system region, and allow switching). Monthly/yearly toggle for Pro and Institute, with the yearly saving shown.
- **Upgrade sheet:** when a user starts an AI job without credits, don't fail. Show a sheet with three choices: buy a credit pack, upgrade the plan, or "Make basic notes for free" (on-device extractive notes, no AI cost).
- **Account panel** in Settings: email, plan, renewal date, credits, "Manage billing" (opens the payment provider's customer portal in the browser), restore purchase, sign out.
- **Watermark preview:** on the Free plan, reels show a small "Made with Boardlight" tag in the corner of the preview, with an "Remove watermark" link to the Plans screen.

### 3.9 States everyone forgets

Design and build all of these: no permission granted, recording failed, disk almost full, processing failed with a Retry button, out of AI credits (the notes still work in basic mode, and a small banner offers a credit pack or an upgrade), offline when an AI job starts, payment failed or subscription expired (the app drops to Free, and nothing the user already made is lost), a lecture with no writing detected, and a very short recording (under 1 minute).

### Mock data for Milestone 1

Create a `MockLectureStore` with 6 realistic lectures, for example "Recursion: notes for tomorrow", "Class 11 Physics: Newton's laws", "SQL joins in 20 minutes" and "Trigonometry basics". Use different statuses (processing at 42%, ready, failed). Include sample notes sections, sample transcripts in Hinglish with fillers marked, and generated placeholder thumbnails drawn in code (no images from the web).

---

## 4. Features behind the UI

### 4.1 Recording
- Capture a chosen display or window, plus the microphone, with ScreenCaptureKit. The webcam is optional.
- Log input events with timestamps: pointer and pen position, pen-down and pen-up, clicks, scroll, and key presses (only that a key was pressed, never which key). Save them as JSON next to the video.
- Global shortcut, menu bar control and the HUD. Pause and resume must produce one continuous file.

### 4.2 Transcription
- Transcribe on the device with WhisperKit (fall back to whisper.cpp if WhisperKit fails the accuracy test), with word-level timestamps.
- Provide three caption scripts: Roman Hinglish, Devanagari Hindi and English. Keep English technical words (recursion, array, function) in Latin script in every mode.
- Detect filler words ("umm", "matlab", "toh", "haan", "basically", "you know", "so") and silences longer than 1.2 seconds. Store them as cut candidates. Never change the original file.

### 4.3 Feature A: auto notes PDF
- **Board snapshots:** moments where the pen has been idle for at least 3 seconds after a writing burst and the screen has stopped changing. Use frame differencing on downscaled frames. Remove near-duplicates.
- **Sections:** split the lecture at topic changes, using the transcript and snapshot timing.
- **Per section:** a heading, 3 to 6 key points, the board snapshot(s) and a timestamp range.
- Generate headings and key points with an LLM behind a `NotesProvider` protocol. The main implementation calls the Boardlight backend (section 4.6), which calls Claude Haiku 5.5 and charges one credit. Without credits, or offline, fall back to an extractive summary built on the device, which costs nothing.
- Export a clean A4 PDF with PDFKit, using the app's design system: a title page (lecture title, date, duration, the Boardlight wordmark small at the bottom), section pages, and "watch this part" timestamps.

### 4.4 Feature B: auto reels
- Pick 3 to 5 clips of 20 to 60 seconds. Score segments by how self-contained the explanation is (LLM, with a heuristic fallback), how much writing happens, and whether there is a clear question-and-answer or "the trick is" moment. Clips start and end on sentence boundaries.
- Render each clip at 1080 × 1920:
  - The crop follows pen and pointer activity with eased motion: no jitter, and no more than one reframe every 1.5 seconds.
  - Fillers and long pauses are removed.
  - Word-by-word captions are burned in: Bricolage ExtraBold in white with a dark outline, and the current word on a yellow highlight. Captions sit in the lower third.
  - An optional title card shows for the first 2 seconds.

### 4.5 Smart edit of the full video (no timeline)

The full lecture also gets an automatic edit, so a teacher can upload the whole class as well:
- **Zoom where the pen writes:** use the pen and pointer event log (no AI needed). Zoom in smoothly (1.6x to 2.2x) on the area being written in, hold while writing continues, and zoom back out when the pen moves far away or stays idle for more than 4 seconds. Never zoom in and out more than once every 2 seconds.
- **Clean cursor:** smooth the pointer path and hide it while it stays still.
- **Speed up long silent writing:** when the teacher writes for more than 8 seconds without speaking, speed that stretch up to 1.5x or 2x (a setting), and show a small "2x" chip on screen.
- **Cut fillers and long pauses:** from the transcript (4.2), as an optional version. The original is always kept.
- **Captions:** burned in (optional) or as an .srt file, in the chosen script.
- Show a before/after toggle in the Full video tab, with the time saved.

### 4.6 Plans, pricing and billing (the business model)

**Goal:** the owner must never pay for users' AI usage out of pocket. Every AI call is paid for by a plan or a credit, and every plan earns a margin after AI and payment costs.

**Where the costs are.** Recording, transcription, filler cutting and reel rendering all run on the user's Mac, so they cost the owner nothing. The only per-use cost is the LLM call for notes and reel picking. Use **Claude Haiku 5.5** for both: it costs $0.10 per million input tokens and $0.50 per million output tokens for prompts up to 100,000 tokens, and five times that above 100,000. A one-hour lecture is roughly 20,000 tokens of transcript, so notes plus reel picking cost about $0.01 (about ₹1) per lecture. Always split transcripts into requests well under 100,000 tokens.

**Unit of billing: the AI lecture credit.** One credit = AI notes plus AI reel picking for one lecture up to 90 minutes. Longer lectures cost 2 credits. Regenerating notes for the same lecture costs nothing the first 2 times, then 1 credit.

**Plans** (show these exact plans in the UI; keep prices in one remote config file so they can change without an app update):

| Plan | Price (India) | Price (global) | What's included |
|---|---|---|---|
| **Free** | ₹0 | $0 | Unlimited recording, captions in all three scripts, .srt, filler cuts, basic (on-device) notes. 3 AI lecture credits per month. Reels export at 720p with a small "Made with Boardlight" watermark. |
| **Creator** (one-time licence) | ₹999 once | $19 once | Everything on-device forever: no watermark, 1080p reels, custom caption styles. Includes 20 AI lecture credits once. More credits via packs. |
| **Pro** (subscription) | ₹299/month or ₹2,499/year | $7/month or $59/year | Everything in Creator, plus 60 AI lecture credits every month, priority processing and notes templates. |
| **Institute** (coaching centres) | ₹1,999/month for 5 teachers | $39/month for 5 teachers | Everything in Pro for 5 seats, 400 shared credits per month, the institute's logo on reels and notes, one invoice with GST details. Extra seats ₹349/month. |
| **Credit pack** (any plan) | ₹149 for 25 credits | $3 for 25 credits | Credits don't expire for 12 months. |

**Margin check (write this as a unit test against the config):** for every plan, (price minus payment fees) must be at least 5 times the maximum AI cost of its included credits. Example: Pro monthly earns about ₹280 after fees, and 60 credits cost about ₹60 at most, so it passes. If a price or model change breaks the rule, the test fails.

**Guardrails so costs can never run away:**
- The Anthropic API key lives only on the server. Never ship it inside the app.
- Every AI request goes through the Boardlight backend, which checks the user's licence and credits **before** calling Claude, and deducts the credit only when the job succeeds.
- Hard monthly caps on every plan. No automatic overage charges.
- Rate limits per account (for example 10 AI lectures per day) and per device, to block abuse and shared logins (a licence can be active on 2 Macs at once).
- A global daily spending cap on the server. If AI spend for the day passes it, new jobs queue until the next day and the owner gets an email alert.
- Use prompt caching for the fixed instructions, and the Batch API for regeneration jobs the user didn't ask to be fast.
- Log the token count and cost of every request, so the owner can see cost per user and per plan.

**Payments:**
- India: Razorpay (UPI, cards, net banking), with subscriptions for Pro and Institute.
- Everyone else: Lemon Squeezy or Paddle as the merchant of record, so they handle international sales tax.
- Webhooks from both providers update the user's plan and credits on the backend. The app never trusts its own copy of the plan: it asks the backend.
- Offer a 7-day refund on the Creator licence and credit packs, handled through the provider.

**Backend (keep it small and cheap):**
- Python FastAPI (or Node with Express) with PostgreSQL, deployed on a small managed host.
- Tables: `users`, `licenses`, `devices`, `subscriptions`, `credit_ledger` (every grant and spend as a row, never just a balance), `ai_jobs` (tokens, cost, status), `price_config`.
- Endpoints: sign in by email magic link, get account and credits, activate and deactivate a device, start an AI job (returns the result or a "not enough credits" error), payment webhooks, and an owner-only dashboard with revenue, AI cost, margin per plan and top users by cost.
- Monthly credit reset via a scheduled job, based on each subscription's renewal date.

**Offline and privacy:** the app works fully offline for everything on-device. Only the transcript text of a lecture is sent for AI notes, never the video or audio. Say this on the Plans screen and in Settings.

### 4.7 Storage
Each lecture gets its own folder in the output folder: `original.mov`, `events.json`, `transcript.json`, `notes.pdf`, `reels/`, `captions.srt`, `meta.json`. The library is built by scanning these folders, so the user can move or back them up freely.

---

## 5. Technical requirements

- Swift 5.10+, SwiftUI, with AppKit only where SwiftUI falls short (the floating HUD, the menu bar extra details).
- Modules: `DesignSystem`, `UI`, `Capture`, `EventLog`, `Transcription`, `Snapshots`, `Sections`, `NotesExport`, `ReelPicker`, `ReelRenderer`, `Library`, `Settings`.
- Rendering with AVFoundation and Core Image or Metal.
- Use Vision only where it clearly helps, for example OCR on board snapshots to improve section headings.
- Transcription and rendering run as background tasks with progress and can be cancelled. Target: a 60-minute lecture finishes processing in under 15 minutes on an M1 with 8 GB of RAM.
- Privacy: all processing on the device except the optional LLM call. No telemetry. (Changed 13 Dec 2026 at the owner's request: signing in is now required, so there is an account.) Say this clearly in onboarding and in Settings.
- Accessibility: VoiceOver labels on every control, full keyboard navigation, visible focus rings, Reduce Motion support, and contrast checks.
- Tests: unit tests for colour contrast, snapshot detection, filler cutting, caption timing and reel crop smoothing. Add SwiftUI previews for every screen and component in light and dark mode.
- Packaging: a notarized DMG with a custom background (cream, with the wordmark and an arrow to Applications) and Sparkle for updates. Licences and credits are checked through the backend in section 4.6.
- Secrets: no API keys, payment keys or webhook secrets in the app or in the repo. Use environment variables on the server and a `.env.example` file listing their names only.

---

## 6. Milestones (in this order)

**Milestone 1: Front end and design system (no real features yet)**
- The design system module, every component and every screen from section 3, all wired to `MockLectureStore`.
- Navigation works end to end: onboarding → menu bar → fake recording with HUD and countdown → processing (simulated progress) → lecture detail with all three tabs → settings → plans screen and upgrade sheet (with a mock account on each plan, switchable from a debug menu).
- Export each screen in light and dark mode as PNG screenshots into `/screenshots` (use `ImageRenderer` or a UI test). Review them yourself against this spec and fix anything that looks unbalanced, cramped, misaligned or generic before moving on.
- **Stop here** and show me the screenshots. Wait for my approval of the look before Milestone 2.

**Milestone 2: Accuracy spike (command-line tool)**
- A CLI that transcribes a folder of Hinglish lecture recordings, reports word error rate per file against hand-corrected transcripts, and compares two Whisper model sizes.
- If I have put recordings in `test-audio/`, run it and report. If the error rate is above 20% on more than a quarter of the files, stop and tell me plainly. If the folder is empty, keep the CLI ready and continue.

**Milestone 3: Real recording**
- ScreenCaptureKit capture, the event log, pause and resume, the HUD and the menu bar wired to the real recorder, and permission handling.

**Milestone 4: Real transcription**
- Word timestamps, the three caption scripts, filler and pause detection, the transcript panel and .srt export.

**Milestone 5: Notes PDF**
- Board snapshots, sections, the `NotesProvider` (Claude API plus fallback) and PDF export, shown in the Notes tab.

**Milestone 6: Reels and smart edit**
- Clip picking, vertical rendering with burned-in captions, and the Reels tab with play, keep and discard, and export.
- The smart edit of the full video from 4.5 (pen-following zoom, clean cursor, sped-up silent writing, filler cuts) with the before/after toggle in the Full video tab.

**Milestone 7: Backend, plans and payments**
- The backend from section 4.6 with the credit ledger, AI job endpoint, licence and device checks, spending cap and owner dashboard.
- Razorpay and Lemon Squeezy (or Paddle) in test mode, with webhooks, plus the Plans screen, upgrade sheet, credit meter and account panel wired to real data.
- The margin test from 4.6 passes. Run an end-to-end test in test mode: buy Pro, process a lecture, see a credit deducted, run out of credits, buy a pack, and cancel.
- **Stop here** and show me the owner dashboard and the test results before switching anything to live mode. I will create the payment and Anthropic accounts and add the live keys myself.

**Milestone 8: Polish and release**
- All error and empty states from 3.9 on real data, performance against the 15-minute target, the DMG, Sparkle and a README that explains how to build, sign, notarize and release.

---

## 7. Done means

I can install the app from the DMG, go through onboarding, record a 10-minute pen-tablet lecture in Hinglish, and without touching a timeline get:
- a notes PDF with sections, key points and board screenshots,
- at least 3 vertical reels with word-by-word captions in the script I chose,
- the full video with an optional filler-cut version and an .srt file.

The full video comes back with zoom where the pen writes, sped-up silent writing and optional filler cuts.

A Free user gets 3 AI lectures a month and then basic notes. A paying user is charged correctly, credits go down per lecture, and the owner dashboard shows that revenue covers AI and payment costs on every plan.

The app looks consistent in light and dark mode, and every screen matches the design system above.

---

## 8. Later, not in v1 (do not build now)

Keep the architecture open for these, but do not build them until I ask:
- **Camera-filmed whiteboard lectures:** detect the board, straighten it (perspective correction), find newly written areas by comparing frames and zoom there, and fix brightness and white balance automatically. This is the hard case because there is no pen event log.
- **Auto quiz:** 5 or 6 questions generated from what was taught in a lecture.
- **Dubbing into other languages:** for example, a Hindi lecture voiced in Tamil or Bengali.
- **Windows version.**

## 9. Risks to keep in mind

- **Hinglish transcription accuracy** is the biggest risk, because notes, reels and filler cuts all depend on it. That is why Milestone 2 tests it early.
- **The screen-recorder market is crowded,** with free and open-source options. Every feature decision should strengthen the teacher outcome (notes and reels), not add generic editing tools.
- **AI cost** must stay below plan revenue. The credit system and margin test in 4.6 exist for this.
