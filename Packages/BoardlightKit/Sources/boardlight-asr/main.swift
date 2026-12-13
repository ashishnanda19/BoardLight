import Foundation
import Transcription

let usage = """
Usage: boardlight-asr <folder> [--models a,b] [--language auto|hi|en] [--out <dir>]

Transcribes every recording in <folder> on this Mac with each model and compares the result with
<name>.txt (the hand-corrected transcript) where there is one.
"""

let audioExtensions: Set<String> = ["wav", "mp3", "m4a", "mp4", "mov", "aac", "flac", "caf", "aiff"]
var models = ["openai_whisper-small", "openai_whisper-large-v3-v20240930_626MB"]
var language: String? = nil
var folderPath: String?
var outPath: String?

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

var arguments = Array(CommandLine.arguments.dropFirst())
while !arguments.isEmpty {
    let argument = arguments.removeFirst()
    func value() -> String {
        guard !arguments.isEmpty else { fail("\(argument) needs a value.\n\n\(usage)") }
        return arguments.removeFirst()
    }
    switch argument {
    case "--models": models = value().split(separator: ",").map(String.init)
    case "--language":
        let code = value()
        language = code == "auto" ? nil : code
    case "--out": outPath = value()
    case "--help", "-h":
        print(usage)
        exit(0)
    default:
        guard folderPath == nil, !argument.hasPrefix("-") else { fail("Unknown argument \(argument).\n\n\(usage)") }
        folderPath = argument
    }
}
guard let folderPath, !models.isEmpty else { fail(usage) }

let folder = URL(filePath: folderPath, directoryHint: .isDirectory)
guard let entries = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) else {
    fail("Can't read the folder \(folder.path).")
}
let recordings = entries
    .filter { audioExtensions.contains($0.pathExtension.lowercased()) }
    .sorted { $0.lastPathComponent < $1.lastPathComponent }
guard !recordings.isEmpty else {
    print("No recordings in \(folder.path). See test-audio/README.md for what to put there.")
    exit(0)
}

let outDirectory = outPath.map { URL(filePath: $0, directoryHint: .isDirectory) }
    ?? folder.appending(path: "reports", directoryHint: .isDirectory)
do {
    try FileManager.default.createDirectory(at: outDirectory, withIntermediateDirectories: true)
} catch {
    fail("Can't create \(outDirectory.path): \(error.localizedDescription)")
}

struct Row {
    let file: String
    let model: String
    let strict: WordErrorRate?
    let lenient: WordErrorRate?
    let audioSeconds: Double
    let processingSeconds: Double
}

var rows: [Row] = []
var failures: [String] = []

for model in models {
    print("Loading \(model) (downloads on first use)...")
    let transcriber: WhisperTranscriber
    do {
        transcriber = try await WhisperTranscriber(model: model, language: language)
    } catch {
        fail("Couldn't load \(model): \(error.localizedDescription)")
    }
    for recording in recordings {
        let name = recording.lastPathComponent
        print("  \(name)")
        do {
            let result = try await transcriber.transcribe(recording)
            let base = recording.deletingPathExtension().lastPathComponent
            try result.text.write(to: outDirectory.appending(path: "\(base).\(model).txt"), atomically: true, encoding: .utf8)
            let referenceURL = recording.deletingPathExtension().appendingPathExtension("txt")
            let reference = try? String(contentsOf: referenceURL, encoding: .utf8)
            rows.append(Row(
                file: name,
                model: model,
                strict: reference.map { .between(reference: HinglishText.strictWords($0), hypothesis: HinglishText.strictWords(result.text)) },
                lenient: reference.map { .between(reference: HinglishText.lenientWords($0), hypothesis: HinglishText.lenientWords(result.text)) },
                audioSeconds: result.audioSeconds,
                processingSeconds: result.processingSeconds
            ))
        } catch {
            failures.append("\(name) with \(model): \(error.localizedDescription)")
        }
    }
}

func percent(_ rate: Double?) -> String {
    rate.map { String(format: "%.1f%%", $0 * 100) } ?? "no reference"
}

var report = """
# Transcription accuracy

Language setting: \(language ?? "auto-detect"). Word error rate (WER): lower is better.
Lenient ignores script and common spelling differences; strict compares words as written.

| File | Model | Lenient WER | Strict WER | Audio | Took |
|---|---|---|---|---|---|

"""
for row in rows.sorted(by: { ($0.file, $0.model) < ($1.file, $1.model) }) {
    report += "| \(row.file) | \(row.model) | \(percent(row.lenient?.rate)) | \(percent(row.strict?.rate)) "
    report += "| \(Int(row.audioSeconds.rounded())) s | \(String(format: "%.0f", row.processingSeconds)) s |\n"
}

var anyModelPasses = false
var scoredFiles = 0
report += "\n## Result (target: lenient WER of 20% or less on at least three quarters of the files)\n\n"
for model in models {
    let scored = rows.filter { $0.model == model }.compactMap(\.lenient)
    guard !scored.isEmpty else {
        report += "- \(model): not scored (no reference transcripts).\n"
        continue
    }
    let gate = AccuracyGate(rates: scored.map(\.rate))
    let words = scored.reduce(0) { $0 + $1.referenceCount }
    let overall = words == 0 ? 0 : Double(scored.reduce(0) { $0 + $1.errors }) / Double(words)
    anyModelPasses = anyModelPasses || gate.passes
    scoredFiles = max(scoredFiles, scored.count)
    report += "- \(model): \(gate.passes ? "PASS" : "FAIL"). Overall \(percent(overall)); above 20% on \(gate.failingFiles) of \(gate.totalFiles) files.\n"
}
if !failures.isEmpty {
    report += "\n## Failed to transcribe\n\n" + failures.map { "- \($0)\n" }.joined()
}

print("\n" + report)
do {
    try report.write(to: outDirectory.appending(path: "report.md"), atomically: true, encoding: .utf8)
} catch {
    fail("Couldn't save the report: \(error.localizedDescription)")
}
print("Saved to \(outDirectory.path)")
if !failures.isEmpty { exit(1) }
if scoredFiles > 0 && !anyModelPasses { exit(2) }
