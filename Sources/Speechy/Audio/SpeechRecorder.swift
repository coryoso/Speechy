import AVFoundation
import Foundation

@MainActor
final class SpeechRecorder: NSObject, AVAudioRecorderDelegate {
    private var recorder: AVAudioRecorder?
    private var currentURL: URL?

    static var microphoneAuthorizationStatus: AVAuthorizationStatus {
        AVCaptureDevice.authorizationStatus(for: .audio)
    }

    var isRecording: Bool {
        recorder?.isRecording == true
    }

    var hasActiveRecording: Bool {
        recorder != nil
    }

    var inputLevel: Double {
        guard let recorder, recorder.isRecording else { return 0 }

        recorder.updateMeters()
        let decibels = Double(max(-60, min(0, recorder.averagePower(forChannel: 0))))
        let linearLevel = pow(10, decibels / 20)
        return min(1.0, max(0.0, linearLevel * 3.0))
    }

    func requestMicrophoneAccess() async -> Bool {
        let status = Self.microphoneAuthorizationStatus
        SpeechyLog.permissions.info("Microphone request started currentStatus=\(status.speechyDescription, privacy: .public)")

        switch status {
        case .authorized:
            SpeechyLog.permissions.info("Microphone already authorized")
            return true
        case .notDetermined:
            let granted = await withCheckedContinuation { continuation in
                AVCaptureDevice.requestAccess(for: .audio) { granted in
                    continuation.resume(returning: granted)
                }
            }
            let newStatus = Self.microphoneAuthorizationStatus
            SpeechyLog.permissions.info("Microphone prompt completed granted=\(granted, privacy: .public) newStatus=\(newStatus.speechyDescription, privacy: .public)")
            return granted
        case .denied, .restricted:
            SpeechyLog.permissions.info("Microphone unavailable status=\(status.speechyDescription, privacy: .public)")
            return false
        @unknown default:
            SpeechyLog.permissions.info("Microphone unavailable status=unknown")
            return false
        }
    }

    func start() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("Speechy-\(UUID().uuidString)")
            .appendingPathExtension("m4a")

        let settings: [String: Any] = [
            AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
            AVSampleRateKey: 44_100,
            AVNumberOfChannelsKey: 1,
            AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue
        ]

        let recorder = try AVAudioRecorder(url: url, settings: settings)
        recorder.delegate = self
        recorder.isMeteringEnabled = true
        recorder.prepareToRecord()

        guard recorder.record() else {
            throw SpeechRecorderError.couldNotStart
        }

        self.recorder = recorder
        currentURL = url
    }

    func stop() throws -> URL {
        guard let recorder, let currentURL else {
            throw SpeechRecorderError.notRecording
        }

        recorder.stop()
        self.recorder = nil
        self.currentURL = nil

        return currentURL
    }

    func pause() {
        recorder?.pause()
    }

    func resume() throws {
        guard let recorder else {
            throw SpeechRecorderError.notRecording
        }

        guard recorder.record() else {
            throw SpeechRecorderError.couldNotStart
        }
    }
}

extension AVAuthorizationStatus {
    var speechyDescription: String {
        switch self {
        case .notDetermined:
            "notDetermined"
        case .restricted:
            "restricted"
        case .denied:
            "denied"
        case .authorized:
            "authorized"
        @unknown default:
            "unknown"
        }
    }
}

enum SpeechRecorderError: LocalizedError {
    case couldNotStart
    case notRecording

    var errorDescription: String? {
        switch self {
        case .couldNotStart:
            "Could not start recording."
        case .notRecording:
            "Speechy is not recording."
        }
    }
}
