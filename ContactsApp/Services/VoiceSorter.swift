import AVFoundation
import Foundation
import Observation
import Speech

/// Something the user said, emitted once they pause briefly.
struct Utterance: Equatable {
    let id = UUID()
    let text: String
}

/// Listens to the microphone and turns speech into text, on-device when the
/// system supports it. Call `reset()` after each decision to clear the transcript.
@Observable
final class VoiceSorter {
    private(set) var isListening = false
    private(set) var transcript = ""
    private(set) var utterance: Utterance?
    var errorMessage: String?

    /// Words to bias recognition toward (bucket names and keywords).
    @ObservationIgnored var contextualStrings: [String] = []

    @ObservationIgnored private let engine = AVAudioEngine()
    @ObservationIgnored private let sink = BufferSink()
    @ObservationIgnored private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
    @ObservationIgnored private var task: SFSpeechRecognitionTask?
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var debounce: Task<Void, Never>?
    @ObservationIgnored private var startedAt = Date.distantPast
    @ObservationIgnored private var quickFailures = 0

    func toggle() async {
        if isListening { stop() } else { await start() }
    }

    func start() async {
        guard !isListening else { return }
        guard let recognizer, recognizer.isAvailable else {
            errorMessage = "Speech recognition isn't available right now."
            return
        }
        guard await Self.requestSpeechPermission() else {
            errorMessage = "Turn on Speech Recognition for Check In in Settings to sort by voice."
            return
        }
        guard await AVAudioApplication.requestRecordPermission() else {
            errorMessage = "Turn on Microphone access for Check In in Settings to sort by voice."
            return
        }

        do {
            #if os(iOS)
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .measurement, options: .duckOthers)
            try session.setActive(true, options: .notifyOthersOnDeactivation)
            #endif
            Self.installTap(on: engine.inputNode, sink: sink)
            engine.prepare()
            try engine.start()
        } catch {
            engine.inputNode.removeTap(onBus: 0)
            errorMessage = "Couldn't start the microphone: \(error.localizedDescription)"
            return
        }

        errorMessage = nil
        quickFailures = 0
        isListening = true
        beginRecognition()
    }

    func stop() {
        guard isListening else { return }
        isListening = false
        debounce?.cancel()
        task?.cancel()
        task = nil
        sink.set(nil)
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        transcript = ""
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        #endif
    }

    /// Clears what was heard and starts a fresh recognition session.
    func reset() {
        guard isListening else { return }
        beginRecognition()
    }

    // MARK: - Recognition

    private func beginRecognition() {
        guard let recognizer else { return }
        debounce?.cancel()
        task?.cancel()
        generation += 1
        transcript = ""
        startedAt = .now

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.contextualStrings = contextualStrings
        if recognizer.supportsOnDeviceRecognition {
            request.requiresOnDeviceRecognition = true
        }
        sink.set(request)
        task = Self.makeTask(recognizer: recognizer, request: request, generation: generation, owner: self)
    }

    fileprivate func handle(text: String?, isFinal: Bool, failed: Bool, generation: Int) {
        guard isListening, generation == self.generation else { return }

        if let text, !text.isEmpty, text != transcript {
            transcript = text
            quickFailures = 0
            debounce?.cancel()
            debounce = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(600))
                guard !Task.isCancelled, let self else { return }
                self.utterance = Utterance(text: text)
            }
        }

        guard isFinal || failed else { return }

        // Sessions end after a long silence or about a minute. Emit what we
        // have, then keep listening, unless it keeps failing right away.
        debounce?.cancel()
        if !transcript.isEmpty { utterance = Utterance(text: transcript) }
        if failed, transcript.isEmpty, Date.now.timeIntervalSince(startedAt) < 1 {
            quickFailures += 1
            if quickFailures >= 3 {
                stop()
                errorMessage = "Voice sorting stopped because speech recognition kept failing."
                return
            }
        }
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard let self, self.isListening, generation == self.generation else { return }
            self.beginRecognition()
        }
    }

    // MARK: - Off-main-actor helpers

    nonisolated private static func requestSpeechPermission() async -> Bool {
        await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status == .authorized)
            }
        }
    }

    /// The tap runs on the audio thread, so it must not be main-actor isolated.
    nonisolated private static func installTap(on input: AVAudioInputNode, sink: BufferSink) {
        let format = input.outputFormat(forBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            sink.append(buffer)
        }
    }

    nonisolated private static func makeTask(
        recognizer: SFSpeechRecognizer,
        request: SFSpeechAudioBufferRecognitionRequest,
        generation: Int,
        owner: VoiceSorter
    ) -> SFSpeechRecognitionTask {
        recognizer.recognitionTask(with: request) { [weak owner] result, error in
            let text = result?.bestTranscription.formattedString
            let isFinal = result?.isFinal ?? false
            let failed = error != nil
            Task { @MainActor [owner] in
                owner?.handle(text: text, isFinal: isFinal, failed: failed, generation: generation)
            }
        }
    }
}

/// Hands audio buffers from the audio thread to whichever recognition
/// request is current.
nonisolated private final class BufferSink: @unchecked Sendable {
    private let lock = NSLock()
    private var request: SFSpeechAudioBufferRecognitionRequest?

    func set(_ newRequest: SFSpeechAudioBufferRecognitionRequest?) {
        lock.lock()
        let old = request
        request = newRequest
        lock.unlock()
        old?.endAudio()
    }

    func append(_ buffer: AVAudioPCMBuffer) {
        lock.lock()
        defer { lock.unlock() }
        request?.append(buffer)
    }
}
