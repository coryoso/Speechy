import AppKit
import Foundation

@MainActor
final class SpeechyController {
    var onStateChange: ((SpeechyState) -> Void)?
    var onInputLevelChange: ((Double) -> Void)?
    var onSettingsNeeded: (() -> Void)?
    var onErrorAlertNeeded: ((_ title: String, _ message: String) -> Void)?

    private(set) var state: SpeechyState = .idle {
        didSet {
            onStateChange?(state)
        }
    }

    private let settingsStore: SettingsStore
    private let recorder: SpeechRecorder
    private let textInserter: TextInserter
    private var inputMeterTimer: Timer?
    private var prewarmTask: Task<Void, Never>?
    private var recordingStartedAt: Date?
    private var hasDetectedSpeech = false
    private var silenceStartedAt: Date?
    private var isSilenceSubmitting = false

    private let inputMeterInterval: TimeInterval = 0.05
    private let speechDetectionThreshold = 0.10
    private let silenceSubmitThreshold = 0.035
    private let minimumAutoSubmitDuration: TimeInterval = 1.2
    private let silenceSubmitDelay: TimeInterval = 1.0

    init(
        settingsStore: SettingsStore,
        recorder: SpeechRecorder = SpeechRecorder(),
        textInserter: TextInserter = TextInserter()
    ) {
        self.settingsStore = settingsStore
        self.recorder = recorder
        self.textInserter = textInserter
    }

    func toggleDictation() {
        switch state {
        case .idle, .failed:
            Task { await startRecording() }
        case .recording, .paused:
            Task { await stopAndTranscribe() }
        case .transcribing:
            NSSound.beep()
        }
    }

    func submitRecording() {
        switch state {
        case .recording, .paused:
            Task { await stopAndTranscribe() }
        case .idle, .failed:
            NSSound.beep()
        case .transcribing:
            NSSound.beep()
        }
    }

    func toggleRecordingPause() {
        switch state {
        case .recording:
            pauseRecording()
        case .paused:
            resumeRecording()
        case .idle, .failed, .transcribing:
            NSSound.beep()
        }
    }

    func prewarmRecording() {
        guard canUsePrewarm else { return }

        prewarmTask?.cancel()
        prewarmTask = Task { [weak self] in
            await self?.prewarmRecordingIfPossible()
        }
    }

    func confirmPrewarmedRecording() {
        switch state {
        case .idle, .failed:
            Task { await startRecording() }
        case .recording, .paused:
            Task { await stopAndTranscribe() }
        case .transcribing:
            NSSound.beep()
        }
    }

    func discardPrewarmedRecording() {
        prewarmTask?.cancel()
        prewarmTask = nil

        guard canDiscardPrewarm else { return }

        do {
            let audioURL = try recorder.stop()
            try? FileManager.default.removeItem(at: audioURL)
            SpeechyLog.app.info("Discarded prewarmed recording")
        } catch {
            SpeechyLog.app.info("Discard prewarmed recording skipped error=\(error.localizedDescription, privacy: .public)")
        }
    }

    func cancelRecording() {
        guard state == .recording || state == .paused else { return }

        stopInputMeter()
        if let audioURL = try? recorder.stop() {
            try? FileManager.default.removeItem(at: audioURL)
        }
        state = .idle
    }

    private func startRecording() async {
        guard !settingsStore.apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            fail("Add API key")
            onSettingsNeeded?()
            return
        }

        if let prewarmTask {
            await prewarmTask.value
            self.prewarmTask = nil
        }

        let hasMicrophoneAccess = await recorder.requestMicrophoneAccess()
        guard hasMicrophoneAccess else {
            fail("Allow microphone access")
            onSettingsNeeded?()
            return
        }

        do {
            if !recorder.isRecording {
                try recorder.start()
            }
            state = .recording
            startInputMeter()
        } catch {
            fail(error.localizedDescription)
        }
    }

    private func stopAndTranscribe() async {
        do {
            stopInputMeter()
            let audioURL = try recorder.stop()
            await transcribeAudio(at: audioURL)
        } catch let error as TranscriptionError {
            fail(error.localizedDescription)
            if case .unsupportedResponseFormat = error {
                onErrorAlertNeeded?(
                    "Unsupported Transcription Response",
                    error.failureReason ?? "Speechy could not find transcription text in the service response."
                )
            }
        } catch {
            fail(error.localizedDescription)
        }
    }

    private func pauseRecording() {
        guard case .recording = state else { return }
        stopInputMeter()
        recorder.pause()
        state = .paused
    }

    private func resumeRecording() {
        guard case .paused = state else { return }

        do {
            try recorder.resume()
            state = .recording
            startInputMeter()
        } catch {
            fail(error.localizedDescription)
        }
    }

    private func transcribeAudio(at audioURL: URL) async {
        state = .transcribing

        defer {
            try? FileManager.default.removeItem(at: audioURL)
        }

        do {
            let client = TranscriptionClient(
                settings: settingsStore.settings,
                apiKey: settingsStore.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
            )
            let transcription = try await client.transcribeAudio(at: audioURL)
            let cleanText = transcription.trimmingCharacters(in: .whitespacesAndNewlines)

            guard !cleanText.isEmpty else {
                fail("No speech detected")
                return
            }

            try textInserter.insert(cleanText)
            state = .idle
        } catch let error as TranscriptionError {
            fail(error.localizedDescription)
            if case .unsupportedResponseFormat = error {
                onErrorAlertNeeded?(
                    "Unsupported Transcription Response",
                    error.failureReason ?? "Speechy could not find transcription text in the service response."
                )
            }
        } catch {
            fail(error.localizedDescription)
        }
    }

    private func fail(_ message: String) {
        stopInputMeter()
        state = .failed(message)
        NSSound.beep()
    }

    private func startInputMeter() {
        stopInputMeter()
        onInputLevelChange?(0)
        recordingStartedAt = Date()
        hasDetectedSpeech = false
        silenceStartedAt = nil
        isSilenceSubmitting = false

        inputMeterTimer = Timer.scheduledTimer(withTimeInterval: inputMeterInterval, repeats: true) { [weak self] _ in
            guard let self else { return }
            Task { @MainActor in
                let inputLevel = self.recorder.inputLevel
                self.onInputLevelChange?(inputLevel)
                self.updateSilenceSubmit(with: inputLevel)
            }
        }
    }

    private func stopInputMeter() {
        inputMeterTimer?.invalidate()
        inputMeterTimer = nil
        onInputLevelChange?(0)
        recordingStartedAt = nil
        hasDetectedSpeech = false
        silenceStartedAt = nil
        isSilenceSubmitting = false
    }

    private func updateSilenceSubmit(with inputLevel: Double) {
        guard case .recording = state,
              let recordingStartedAt,
              !isSilenceSubmitting else {
            return
        }

        let now = Date()
        guard now.timeIntervalSince(recordingStartedAt) >= minimumAutoSubmitDuration else {
            return
        }

        if inputLevel >= speechDetectionThreshold {
            hasDetectedSpeech = true
            silenceStartedAt = nil
            return
        }

        guard hasDetectedSpeech, inputLevel <= silenceSubmitThreshold else {
            silenceStartedAt = nil
            return
        }

        if let silenceStartedAt {
            guard now.timeIntervalSince(silenceStartedAt) >= silenceSubmitDelay else { return }
            isSilenceSubmitting = true
            SpeechyLog.app.info("Silence submit detected")
            Task { await stopAndTranscribe() }
        } else {
            silenceStartedAt = now
        }
    }

    private var canUsePrewarm: Bool {
        switch state {
        case .idle, .failed:
            canAttemptPrewarm
        case .recording, .paused, .transcribing:
            false
        }
    }

    private var canAttemptPrewarm: Bool {
        !settingsStore.apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && SpeechRecorder.microphoneAuthorizationStatus == .authorized
            && !recorder.hasActiveRecording
    }

    private var canDiscardPrewarm: Bool {
        switch state {
        case .idle, .failed:
            recorder.isRecording
        case .recording, .paused, .transcribing:
            false
        }
    }

    private func prewarmRecordingIfPossible() async {
        guard canAttemptPrewarm, !Task.isCancelled else {
            prewarmTask = nil
            return
        }

        do {
            try recorder.start()
            if Task.isCancelled {
                let audioURL = try recorder.stop()
                try? FileManager.default.removeItem(at: audioURL)
            } else {
                SpeechyLog.app.info("Prewarmed recording")
            }
        } catch {
            SpeechyLog.app.info("Prewarm recording failed error=\(error.localizedDescription, privacy: .public)")
        }

        prewarmTask = nil
    }
}
