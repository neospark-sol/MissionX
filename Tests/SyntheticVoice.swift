import Foundation
import AVFoundation
import Speech

// The input is generated directly to a file. No audio device or app control is used.
@MainActor func syntheticVoice(_ temp: URL, _ check: (String, Bool) -> Void) async {
    enum Expected {
        case command(WindowCommand), search(String), workspace(String), apps, spaces
        func matches(_ transcript: String) -> Bool {
            let route = AssistantRoute.parse(transcript)
            switch (self, route) {
            case (.command(let expected), .command(let value)): return WindowCommand.parse(value) == expected
            case (.search(let text), .search(let result)):
                return result.lowercased().trimmingCharacters(in: .punctuationCharacters) == text
            case (.workspace(let text), .resume(let result)): return result.lowercased() == text
            case (.apps, .apps), (.spaces, .workspaces): return true
            default: return false
            }
        }
    }
    let cases: [(String, Expected)] = [
        ("Show Safari", .command(.show("safari"))),
        ("Switch to calendar", .command(.show("calendar"))),
        ("Close all Safari windows", .command(.close("safari", all: true))),
        ("Minimize all Safari windows", .command(.size("safari", all: true, minimize: true))),
        ("Maximize all Safari windows", .command(.size("safari", all: true, minimize: false))),
        ("Resume Blue Harbor", .workspace("blue harbor")),
        ("Search for summer travel", .search("summer travel")),
        ("Find my vacation photos", .search("my vacation photos")),
        ("Open apps", .apps),
        ("Open workspaces", .spaces)
    ]
    for (i, pair) in cases.enumerated() {
        let (phrase, expected) = pair
        let url = temp.appendingPathComponent("voice-\(i).aiff")
        defer { try? FileManager.default.removeItem(at: url) }
        do {
            let generator = Process()
            generator.executableURL = URL(fileURLWithPath: "/usr/bin/say")
            generator.arguments = ["-v", "Samantha", "-r", "155", "-o", url.path, phrase + "."]
            try generator.run()
            generator.waitUntilExit()
            guard generator.terminationStatus == 0,
                  let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en_US")),
                  recognizer.isAvailable, recognizer.supportsOnDeviceRecognition else {
                check(phrase, false); print("  No synthetic audio or on-device recognizer"); continue
            }
            let audio = try AVAudioFile(forReading: url)
            let request = SFSpeechAudioBufferRecognitionRequest()
            request.requiresOnDeviceRecognition = true
            request.shouldReportPartialResults = true
            request.taskHint = .confirmation
            let stream = AsyncStream<String>.makeStream()
            let recognition = recognizer.recognitionTask(with: request) { result, error in
                if let result, result.isFinal {
                    stream.continuation.yield(result.bestTranscription.formattedString)
                    stream.continuation.finish()
                } else if error != nil { stream.continuation.finish() }
            }
            defer { recognition.cancel(); stream.continuation.finish() }
            while audio.framePosition < audio.length {
                guard let buffer = AVAudioPCMBuffer(pcmFormat: audio.processingFormat, frameCapacity: 1024) else { break }
                try audio.read(into: buffer)
                guard buffer.frameLength > 0 else { break }
                request.append(buffer)
            }
            request.endAudio()
            let timeout = Task {
                try? await Task.sleep(nanoseconds: 12_000_000_000)
                if !Task.isCancelled { stream.continuation.finish() }
            }
            var iterator = stream.stream.makeAsyncIterator()
            let transcript = await iterator.next() ?? ""
            timeout.cancel()
            let ok = expected.matches(transcript)
            check(phrase, ok)
            if !ok { print("  Recognized:", transcript.isEmpty ? "(no final result)" : transcript) }
        } catch { check(phrase, false); print("  Speech fixture failed", error.localizedDescription) }
    }
}
