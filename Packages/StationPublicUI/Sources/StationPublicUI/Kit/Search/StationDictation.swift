import Foundation
import Observation
#if os(iOS)
import AVFAudio
import Speech
#endif

/// The search field's microphone: speech turned into text on this device, never sent anywhere.
@Observable final class StationDictation {
    enum Phase: Hashable {
        case idle, asking, listening, denied, unavailable
    }

    private(set) var phase: Phase = .idle

    var isListening: Bool { phase == .listening || phase == .asking }

    #if os(iOS)
    @ObservationIgnored private var engine: AVAudioEngine?
    @ObservationIgnored private var request: SFSpeechAudioBufferRecognitionRequest?
    @ObservationIgnored private var task: SFSpeechRecognitionTask?
    @ObservationIgnored private var quiet: Task<Void, Never>?
    @ObservationIgnored private var heard = false
    #endif

    private static let silence: Duration = .seconds(2)

    /// Reads whether dictation can run, without asking for anything.
    func refresh() {
        guard !isListening else { return }
        phase = Self.standing()
    }

    /// Starts listening, asking for the microphone and speech recognition first if they were never asked. `write`
    /// gets the whole transcript so far each time it grows.
    func start(write: @escaping (String) -> Void) async {
        #if os(iOS)
        guard phase == .idle else { return }
        phase = .asking
        guard await Self.requestSpeech() == .authorized, await AVAudioApplication.requestRecordPermission() else {
            if phase == .asking { phase = .denied }
            return
        }
        guard phase == .asking else { return }
        guard let recognizer = Self.recognizer(), recognizer.supportsOnDeviceRecognition, recognizer.isAvailable else {
            phase = .unavailable
            return
        }
        do {
            try listen(with: recognizer, write: write)
            phase = .listening
            hush()
        } catch {
            teardown()
            phase = .idle
        }
        #endif
    }

    func stop() {
        guard isListening else { return }
        #if os(iOS)
        teardown()
        #endif
        phase = .idle
        refresh()
    }

    private static func standing() -> Phase {
        #if os(iOS)
        guard let recognizer = recognizer(), recognizer.supportsOnDeviceRecognition else { return .unavailable }
        switch SFSpeechRecognizer.authorizationStatus() {
        case .denied, .restricted: return .denied
        default: break
        }
        return AVAudioApplication.shared.recordPermission == .denied ? .denied : .idle
        #else
        return .unavailable
        #endif
    }

    #if os(iOS)
    private static func recognizer() -> SFSpeechRecognizer? {
        SFSpeechRecognizer(locale: .current) ?? SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
    }

    private func listen(with recognizer: SFSpeechRecognizer, write: @escaping (String) -> Void) throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.record, mode: .measurement, options: .duckOthers)
        try session.setActive(true, options: .notifyOthersOnDeactivation)

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = true
        request.taskHint = .search

        let engine = AVAudioEngine()
        let input = engine.inputNode
        input.installTap(onBus: 0, bufferSize: 1024, format: input.outputFormat(forBus: 0), block: Self.feed(request))
        self.engine = engine
        self.request = request
        heard = false
        engine.prepare()
        try engine.start()
        task = recognizer.recognitionTask(with: request, resultHandler: Self.report { [weak self] transcript, done, failed in
            guard let self, self.phase == .listening else { return }
            if let transcript {
                self.heard = true
                write(transcript)
                self.hush()
            }
            if done { failed && !self.heard ? self.fail() : self.stop() }
        })
    }

    /// The recognizer gave up before hearing anything, for example while its on-device model is missing, so the
    /// field says dictation can't run instead of quietly going back to idle.
    private func fail() {
        teardown()
        phase = .unavailable
    }

    /// Always ends the session and removes the tap, however far listening got.
    private func teardown() {
        quiet?.cancel()
        quiet = nil
        task?.cancel()
        request?.endAudio()
        engine?.stop()
        engine?.inputNode.removeTap(onBus: 0)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        engine = nil
        request = nil
        task = nil
    }

    /// Stops listening once nothing new has been heard for a while.
    private func hush() {
        quiet?.cancel()
        quiet = Task { [weak self] in
            try? await Task.sleep(for: Self.silence)
            guard !Task.isCancelled else { return }
            self?.stop()
        }
    }

    // Speech and the audio engine call back off the main thread, so these closures are made outside the main actor.

    private nonisolated static func requestSpeech() async -> SFSpeechRecognizerAuthorizationStatus {
        await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0) }
        }
    }

    private nonisolated static func feed(_ request: SFSpeechAudioBufferRecognitionRequest) -> AVAudioNodeTapBlock {
        nonisolated(unsafe) let request = request
        return { buffer, _ in request.append(buffer) }
    }

    private nonisolated static func report(_ deliver: @escaping @MainActor @Sendable (String?, Bool, Bool) -> Void)
        -> @Sendable (SFSpeechRecognitionResult?, (any Error)?) -> Void
    {
        { result, error in
            let transcript = result?.bestTranscription.formattedString
            let failed = error != nil
            let done = failed || result?.isFinal == true
            Task { @MainActor in deliver(transcript, done, failed) }
        }
    }
    #endif
}
