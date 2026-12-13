# test-audio

Put real Hinglish lecture recordings here. Nothing in this folder except this file is committed to git, and transcription runs on your Mac.

For each recording, add a hand-corrected transcript with the same name:

```
test-audio/
  recursion.m4a        (wav, mp3, m4a, mp4 and mov all work)
  recursion.txt        the exact words spoken, in Devanagari or Roman letters
```

- 5 to 10 recordings of 2 to 10 minutes each give a useful result. Use your usual mic and room.
- Write every word as spoken, fillers included ("umm", "toh", "matlab"). Keep English words in English letters ("recursion", "function").
- Do not include timestamps or speaker names.

To get a first draft to correct, run the tool without the .txt files: it saves each model's transcript in `test-audio/reports/`. Correct it while listening, not by reading alone, or the reference will copy the model's mistakes.

Run it:

```sh
cd Packages/BoardlightKit
swift run -c release boardlight-asr ../../test-audio
```

The language is detected automatically. Add `--language hi` to compare with Hindi forced.
