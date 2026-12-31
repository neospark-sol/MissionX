import AVFoundation
import Speech

/// Feed a local, synthetic audio file through on-device recognition. This test
/// never requests microphone permission, starts a device or executes commands.
@main struct SpeechProbe {
    static func main() throws {
        guard CommandLine.arguments.count == 2,
              let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en_US")),
              recognizer.isAvailable, recognizer.supportsOnDeviceRecognition else { exit(2) }
        let input = try AVAudioFile(forReading: URL(fileURLWithPath: CommandLine.arguments[1]))
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = true
        request.taskHint = .confirmation
        let task = recognizer.recognitionTask(with: request) { result, error in
            if let result, result.isFinal {
                let phrase = result.bestTranscription.formattedString
                let ok = AssistantRoute.parse(phrase) == .command(phrase) &&
                    WindowCommand.parse(phrase) == .close("chrome", all: true)
                print(ok ? "PASS" : "FAIL", "synthetic speech:", phrase)
                exit(ok ? 0 : 1)
            }
            if let error { print(error.localizedDescription); exit(1) }
        }
        while input.framePosition < input.length {
            guard let buffer = AVAudioPCMBuffer(pcmFormat: input.processingFormat, frameCapacity: 1024) else { exit(2) }
            try input.read(into: buffer)
            guard buffer.frameLength > 0 else { break }
            request.append(buffer)
        }
        request.endAudio()
        withExtendedLifetime(task) { RunLoop.main.run(until: Date().addingTimeInterval(12)) }
        task.cancel()
        exit(3)
    }
}
