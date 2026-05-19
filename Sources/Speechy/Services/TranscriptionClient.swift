import Foundation

struct TranscriptionClient {
    let settings: SpeechySettings
    let apiKey: String

    func transcribeAudio(at audioURL: URL) async throws -> String {
        let languageHint = TranscriptionLanguageHint.current

        guard let url = settings.transcriptionURL else {
            throw TranscriptionError.invalidEndpoint
        }

        let boundary = "SpeechyBoundary-\(UUID().uuidString)"
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue(apiKey, forHTTPHeaderField: "api-key")
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")

        let body = try multipartBody(
            audioURL: audioURL,
            boundary: boundary,
            languageCode: languageHint.primaryLanguageCode
        )
        let (data, response) = try await URLSession.shared.upload(for: request, from: body)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw TranscriptionError.invalidResponse
        }

        guard (200..<300).contains(httpResponse.statusCode) else {
            let message = String(data: data, encoding: .utf8) ?? "HTTP \(httpResponse.statusCode)"
            throw TranscriptionError.requestFailed(message)
        }

        return try Self.transcriptionText(from: data)
    }

    private func multipartBody(audioURL: URL, boundary: String, languageCode: String?) throws -> Data {
        var data = Data()
        let lineBreak = "\r\n"

        if let languageCode {
            appendFormField(name: "language", value: languageCode, to: &data, boundary: boundary)
        }

        data.append("--\(boundary)\(lineBreak)")
        data.append("Content-Disposition: form-data; name=\"file\"; filename=\"speechy.m4a\"\(lineBreak)")
        data.append("Content-Type: audio/m4a\(lineBreak)\(lineBreak)")
        data.append(try Data(contentsOf: audioURL))
        data.append(lineBreak)
        data.append("--\(boundary)--\(lineBreak)")

        return data
    }

    private func appendFormField(name: String, value: String, to data: inout Data, boundary: String) {
        let lineBreak = "\r\n"
        data.append("--\(boundary)\(lineBreak)")
        data.append("Content-Disposition: form-data; name=\"\(name)\"\(lineBreak)\(lineBreak)")
        data.append(value)
        data.append(lineBreak)
    }

    private static func transcriptionText(from data: Data) throws -> String {
        if let json = try? JSONDecoder().decode(TranscriptionResponse.self, from: data) {
            return json.text
        }

        if let jsonObject = try? JSONSerialization.jsonObject(with: data) {
            guard let text = transcriptionText(fromJSONObject: jsonObject) else {
                throw TranscriptionError.unsupportedResponseFormat(responsePreview(from: data))
            }

            return text
        }

        if
            let plainText = String(data: data, encoding: .utf8),
            let text = nonEmpty(plainText)
        {
            return text
        }

        throw TranscriptionError.unsupportedResponseFormat(responsePreview(from: data))
    }

    private static func transcriptionText(fromJSONObject jsonObject: Any) -> String? {
        if let text = jsonObject as? String {
            return nonEmpty(text)
        }

        if let values = jsonObject as? [Any] {
            return joinedText(from: values)
        }

        guard let dictionary = jsonObject as? [String: Any] else {
            return nil
        }

        for key in ["text", "transcript", "transcription", "content", "displayText", "DisplayText"] {
            if let value = dictionary[key], let text = transcriptionText(fromJSONObject: value) {
                return text
            }
        }

        for key in ["choices", "combinedPhrases", "phrases", "recognizedPhrases", "segments", "results"] {
            if let value = dictionary[key], let text = transcriptionText(fromJSONObject: value) {
                return text
            }
        }

        for key in ["message", "delta", "alternatives", "nBest", "NBest"] {
            if let value = dictionary[key], let text = transcriptionText(fromJSONObject: value) {
                return text
            }
        }

        return nil
    }

    private static func joinedText(from values: [Any]) -> String? {
        let parts = values.compactMap { transcriptionText(fromJSONObject: $0) }
        return nonEmpty(parts.joined(separator: " "))
    }

    private static func nonEmpty(_ text: String) -> String? {
        let trimmedText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmedText.isEmpty ? nil : trimmedText
    }

    private static func responsePreview(from data: Data) -> String {
        guard let text = String(data: data, encoding: .utf8) else {
            return "<\(data.count) bytes of non-UTF-8 data>"
        }

        let trimmedText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmedText.count > 500 else {
            return trimmedText
        }

        return "\(trimmedText.prefix(500))..."
    }
}

private struct TranscriptionResponse: Decodable {
    let text: String
}

enum TranscriptionError: LocalizedError {
    case invalidEndpoint
    case invalidResponse
    case requestFailed(String)
    case unsupportedResponseFormat(String)

    var errorDescription: String? {
        switch self {
        case .invalidEndpoint:
            "The transcription endpoint is invalid."
        case .invalidResponse:
            "The transcription response was not readable."
        case .requestFailed(let message):
            "Transcription failed: \(message)"
        case .unsupportedResponseFormat:
            "Unsupported transcription response format."
        }
    }

    var failureReason: String? {
        switch self {
        case .unsupportedResponseFormat(let preview):
            "Speechy could not find transcription text in the service response.\n\nResponse preview:\n\(preview)"
        case .invalidEndpoint, .invalidResponse, .requestFailed:
            nil
        }
    }
}

private extension Data {
    mutating func append(_ string: String) {
        append(Data(string.utf8))
    }
}
