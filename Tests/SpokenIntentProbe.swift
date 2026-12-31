import AVFoundation
import Speech

/// Run on synthetic audio from the local speech synthesizer. Deliberately omit
/// the final to reproduce a recognizer that gives words but never finalizes.
@main struct SpokenIntentProbe {
    @MainActor static func main() async throws {
        guard CommandLine.arguments.count == 2, let recognizer = SFSpeechRecognizer(locale:Locale(identifier:"en_US")),
              recognizer.isAvailable, recognizer.supportsOnDeviceRecognition else { exit(2) }
        let file = try AVAudioFile(forReading:URL(fileURLWithPath:CommandLine.arguments[1]))
        let voice = VoiceInput()
        var phrase = ""
        var timerStart = Date()
        var calls = 0
        voice.onStableSpeech = { text in
            calls += 1; phrase = text
            print("Stable speech after",Date().timeIntervalSince(timerStart),"seconds:",text)
        }
        let token = voice.beginTest { _ in fatalError("Unexpected final") }
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = true
        request.taskHint = .confirmation
        let task = recognizer.recognitionTask(with:request) { result, _ in
            guard let text = result?.bestTranscription.formattedString, !text.isEmpty else { return }
            Task { @MainActor in
                if text != voice.transcript { timerStart = Date() }
                voice.receive(text,final:false,failed:false,token:token)
            }
        }
        while file.framePosition < file.length {
            guard let buffer = AVAudioPCMBuffer(pcmFormat:file.processingFormat,frameCapacity:1024) else { exit(2) }
            try file.read(into:buffer)
            if buffer.frameLength == 0 { break }
            request.append(buffer)
        }
        request.endAudio()
        for _ in 0..<120 where phrase.isEmpty { try await Task.sleep(for:.milliseconds(100)) }
        task.cancel()
        guard !phrase.isEmpty, calls == 1, !voice.active else { print("No stable callback"); exit(3) }
        let spoken = phrase
        let intent = await Task.detached { VoiceIntent.resolve(spoken) }.value
        guard case .launch(let app) = intent, app.id == "com.microsoft.teams2" else { print("No unique Teams launch"); exit(4) }
        print("PASS  One Teams launch intent without a final or click. No app action executed.")
    }
}
