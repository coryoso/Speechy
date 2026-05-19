import Foundation

enum SpeechyState: Equatable {
    case idle
    case recording
    case paused
    case transcribing
    case failed(String)

    var menuTitle: String {
        switch self {
        case .idle:
            "Ready"
        case .recording:
            "Recording..."
        case .paused:
            "Paused"
        case .transcribing:
            "Transcribing..."
        case .failed(let message):
            message
        }
    }

    var isBusy: Bool {
        if case .transcribing = self {
            return true
        }
        return false
    }
}
