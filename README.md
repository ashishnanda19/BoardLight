# Boardlight

**Teach once. Light it up.** A Mac app that records a class and turns it into study notes and short vertical reels, with captions in Hinglish, Hindi or English.

Made for Indian teachers, tutors and educator-creators who teach on screen with a whiteboard and pen tablet, and don't want to edit video.

![The Boardlight library on a Mac](screenshots/readme/library.png)

## What you get from one class

- **Notes PDF:** section headings, key points, board pictures and "watch this part" times.
- **Reels:** short vertical clips with word-by-word captions, ready for Instagram and YouTube Shorts.
- **Full video:** fillers and long pauses cut, captions burned in if you want them, plus an `.srt` file.

![A class with its notes PDF and editable sections](screenshots/readme/notes.png)

![Three exported reels](screenshots/readme/reels.png)

## Also in the app

- Records screen, pen and voice, with an optional webcam bubble, from the menu bar or with `⌥⌘R`.
- Sign-in by emailed link (required), with each class labelled by who recorded it.
- Delete classes, notes or reels; deleted files go to the Trash.
- Recording and transcription happen on your Mac. Video and audio never leave it.

## Status: preview

| Works today | Not live yet |
|---|---|
| Recording, captions, basic notes, reels, export | Lectures synced between Macs |
| Email sign-in, with AI notes and reels for 3 classes a month | Payments and paid plans |
| | A notarized download |

Not yet tested on a full-length real class, and caption accuracy is not yet measured. The screenshots use demo classes.

## Run it

Needs an Apple silicon Mac, macOS 14 or later, Xcode and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```sh
xcodegen generate
open Boardlight.xcodeproj   # then run the Boardlight scheme
```

The first transcription downloads a speech model. To run the server on your own Mac, double-click `server/start-local.command` (needs PostgreSQL). Details: [server](server/README.md) · [progress](PROGRESS.md) · [spec](SPEC.md)
