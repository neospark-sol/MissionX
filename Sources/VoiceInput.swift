import AppKit
import AVFoundation
import Speech
import Accelerate

/// A stalled recognizer is not a pause if the user is still talking. Keep only
/// a smoothed noise estimate and the timestamp of the last audible buffer.
private final class PauseMeter: @unchecked Sendable {
    private let lock = NSLock()
    private var floor: Float = 0.001
    private var latest: Date?
    func observe(_ data: AVAudioPCMBuffer) {
        guard data.frameLength > 0, let samples = data.floatChannelData?[0] else { return }
        var level: Float = 0
        vDSP_rmsqv(samples,vDSP_Stride(data.stride),&level,vDSP_Length(data.frameLength))
        lock.lock()
        defer { lock.unlock() }
        if level > max(0.005,floor * 3) { latest = Date() }
        let rate: Float = level < floor ? 0.15 : 0.012
        floor += rate * (min(level,0.05) - floor)
    }
    var lastSound: Date? { lock.lock(); defer { lock.unlock() }; return latest }
}

/// One request per activation, with no persisted audio and no network recognition fallback.
@MainActor
final class VoiceInput: ObservableObject {
    @Published private(set) var active = false
    @Published private(set) var transcript = ""
    @Published private(set) var error = ""
    /// Uncertain or potentially consequential partial speech needs explicit review.
    @Published private(set) var draft: String?
    @Published private(set) var finishing = false

    /// Optional consumer for stable partial speech. Called after capture/session cancellation.
    /// Without a consumer, recognition continues to final delivery or reviewable recovery.
    var onStableSpeech: ((String) -> Void)?

    @Published private(set) var assessing = ""
    func assess(_ text: String) { assessing = text }
    func finishAssessment(review: Bool) {
        if review { draft = assessing }
        assessing = ""
    }

    private var generation = UUID()
    private var lastChange: Date?
    private var meter: PauseMeter?
    private var engine: AVAudioEngine?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var recognition: SFSpeechRecognitionTask?
    private var recognizer: SFSpeechRecognizer?
    private var completion: ((String) -> Void)?
    private var deadline: Timer?
    private var silence: Timer?
    private var finalDeadline: Timer?

    private func begin(_ onFinal: @escaping (String) -> Void) -> UUID {
        cancel()
        completion = onFinal
        active = true
        return generation
    }

    #if VOICE_TESTING
    func beginTest(onFinal: @escaping (String) -> Void) -> UUID {
        let token = begin(onFinal)
        request = SFSpeechAudioBufferRecognitionRequest()
        return token
    }
    #endif

    func start(onFinal: @escaping (String) -> Void) {
        guard !active else { return }
        let token = begin(onFinal)
        Task { @MainActor [weak self] in
            let speech = await Self.speechPermission()
            guard let self, self.active, self.generation == token else { return }
            guard speech == .authorized else {
                self.fail("Allow Speech Recognition for MissionX in System Settings → Privacy & Security.")
                return
            }
            let microphone = await Self.microphonePermission()
            guard self.active, self.generation == token else { return }
            guard microphone else {
                self.fail("Allow Microphone access for MissionX in System Settings → Privacy & Security.")
                return
            }
            self.listen(token: token)
        }
    }

    /// Stops capture; a registered consumer can handle stable speech after silence.
    /// Other speech waits for a final result and retains normal action confirmations.
    func finish(now: Date = Date()) {
        guard active, !finishing else { return }
        guard request != nil else { cancel(); return }
        finishing = true
        deadline?.invalidate()
        silence?.invalidate()
        stopCapture()
        if deliverStableSpeech(now: now) { return }
        let token = generation
        finalDeadline = Timer.scheduledTimer(withTimeInterval: 5, repeats: false) { [weak self] _ in
            Task { @MainActor in
                self?.timeout(token: token)
            }
        }
    }

    private func stopCapture() {
        engine?.stop()
        engine?.inputNode.removeTap(onBus: 0)
        engine = nil
        request?.endAudio()
        request = nil
    }

    func clearFeedback() {
        draft = nil
        error = ""
    }

    /// Discards partial speech and any pending callback, including authorization replies.
    func cancel() {
        generation = UUID()
        assessing = ""
        completion = nil
        clearFeedback()
        transcript = ""
        lastChange = nil
        meter = nil
        deadline?.invalidate()
        silence?.invalidate()
        finalDeadline?.invalidate()
        deadline = nil
        silence = nil
        finalDeadline = nil
        stopCapture()
        recognition?.cancel()
        recognition = nil
        recognizer = nil
        finishing = false
        active = false
    }

    private static func speechPermission() async -> SFSpeechRecognizerAuthorizationStatus {
        let status = SFSpeechRecognizer.authorizationStatus()
        guard status == .notDetermined else { return status }
        return await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0) }
        }
    }

    private static func microphonePermission() async -> Bool {
        let status = AVCaptureDevice.authorizationStatus(for: .audio)
        if status == .authorized { return true }
        guard status == .notDetermined else { return false }
        return await AVCaptureDevice.requestAccess(for: .audio)
    }

    private func listen(token: UUID) {
        var locales = [Locale(identifier: "en_AU"), Locale(identifier: "en_US")]
        if Locale.current.language.languageCode?.identifier == "en" { locales.insert(.current, at: 0) }
        guard let recognizer = locales.compactMap({ SFSpeechRecognizer(locale: $0) })
            .first(where: { $0.supportsOnDeviceRecognition && $0.isAvailable }) else {
            fail("On-device English speech recognition is unavailable. Download speech assets in macOS settings or type your command.")
            return
        }
        self.recognizer = recognizer
        let audio = AVAudioEngine()
        let input = audio.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            fail("No microphone input is available. Check your audio input in System Settings.")
            return
        }
        let buffer = SFSpeechAudioBufferRecognitionRequest()
        buffer.requiresOnDeviceRecognition = true
        buffer.shouldReportPartialResults = true
        buffer.taskHint = .confirmation
        request = buffer
        let levels = PauseMeter()
        meter = levels
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { data, _ in
            levels.observe(data)
            buffer.append(data)
        }
        engine = audio
        recognition = recognizer.recognitionTask(with: buffer) { [weak self] result, failure in
            // Snapshot the string and final flag before leaving Speech's callback queue.
            let text = result?.bestTranscription.formattedString
            let final = result?.isFinal == true
            let failed = failure != nil
            Task { @MainActor in
                self?.receive(text, final: final, failed: failed, token: token)
            }
        }
        do {
            audio.prepare()
            try audio.start()
            deadline = Timer.scheduledTimer(withTimeInterval: 20, repeats: false) { [weak self] _ in
                Task { @MainActor in
                    guard let self, self.generation == token else { return }
                    self.finish()
                }
            }
        } catch {
            fail("Couldn’t start the microphone. Check your audio input and try again.")
        }
    }

    /// Some recognizers send an empty final transcription after a useful
    /// partial. Remember only non-blank updates within the current utterance.
    func receive(_ text: String?, final: Bool, failed: Bool, token: UUID, now: Date = Date()) {
        guard active, generation == token else { return }
        let phrase = (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let changed = !phrase.isEmpty && phrase != transcript
        if changed { transcript = phrase; lastChange = now }
        if failed {
            fail("Speech recognition stopped. Please try again or type your request.")
        } else if final {
            guard !phrase.isEmpty else {
                fail("No speech detected. Please try again.")
                return
            }
            let callback = completion
            cancel()
            callback?(phrase)
        } else if changed && !finishing {
            schedulePause(token,after:1.5)
        }
    }

    private func schedulePause(_ token: UUID, after delay: TimeInterval) {
        silence?.invalidate()
        silence = Timer.scheduledTimer(withTimeInterval:max(0.01,delay), repeats:false) { [weak self] _ in
            Task { @MainActor in self?.stableSilence(token:token) }
        }
    }

    func timeout(token: UUID, now: Date = Date()) {
        guard active, generation == token else { return }
        fail("Speech did not finish. Please try again or type your request.")
    }

    /// The timer and tests share this generation guard. Cancellation, retry and
    /// final delivery invalidate pending timers before the consumer can run.
    func stableSilence(token: UUID, now: Date = Date()) {
        guard active, !finishing, generation == token, let lastChange else { return }
        let remaining = 1.5 - now.timeIntervalSince(max(lastChange,meter?.lastSound ?? lastChange))
        if remaining > 0 { schedulePause(token,after:remaining); return }
        finish(now: now)
    }

    private func deliverStableSpeech(now: Date) -> Bool {
        guard let lastChange, now.timeIntervalSince(max(lastChange,meter?.lastSound ?? lastChange)) >= 1.5,
              !transcript.isEmpty, let callback = onStableSpeech else { return false }
        let text = transcript
        cancel()
        callback(text)
        return true
    }

    private func fail(_ message: String) {
        let heard = transcript
        cancel()
        if heard.isEmpty { error = message }
        else { draft = heard }
    }
}
