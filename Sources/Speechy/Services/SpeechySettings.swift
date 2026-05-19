import Foundation

struct SpeechySettings: Codable, Equatable {
    var endpointBase: String
    var deploymentID: String
    var apiVersion: String

    static let fallbackEndpointBase = "https://kuro-ai-production-swe.openai.azure.com/openai"
    static let defaultDeploymentID = "gpt-4o-mini-transcribe"
    static let defaultAPIVersion = "2024-10-21"

    static let defaults = SpeechySettings(
        endpointBase: CodexConfigReader.azureConfig()?.baseURL ?? fallbackEndpointBase,
        deploymentID: defaultDeploymentID,
        apiVersion: defaultAPIVersion
    )

    var normalizedEndpointBase: String {
        var value = endpointBase.trimmingCharacters(in: .whitespacesAndNewlines)
        while value.hasSuffix("/") {
            value.removeLast()
        }

        if value.hasSuffix("/openai/v1") {
            value.removeLast(3)
        } else if !value.hasSuffix("/openai") {
            value += "/openai"
        }

        return value
    }

    var transcriptionURL: URL? {
        let deployment = deploymentID.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? deploymentID
        var components = URLComponents(string: "\(normalizedEndpointBase)/deployments/\(deployment)/audio/transcriptions")
        components?.queryItems = [
            URLQueryItem(name: "api-version", value: apiVersion.trimmingCharacters(in: .whitespacesAndNewlines))
        ]
        return components?.url
    }
}
