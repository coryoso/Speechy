import Foundation

struct CodexAzureConfig: Equatable {
    var baseURL: String
    var envKey: String
}

enum CodexConfigReader {
    static func azureConfig() -> CodexAzureConfig? {
        let configURL = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".codex")
            .appendingPathComponent("config.toml")

        guard let contents = try? String(contentsOf: configURL, encoding: .utf8) else {
            return nil
        }

        var inAzureProvider = false
        var values: [String: String] = [:]

        for rawLine in contents.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)

            if line.hasPrefix("[") && line.hasSuffix("]") {
                inAzureProvider = line == "[model_providers.azure]"
                continue
            }

            guard inAzureProvider, let separatorRange = line.range(of: "=") else {
                continue
            }

            let key = String(line[..<separatorRange.lowerBound]).trimmingCharacters(in: .whitespaces)
            let rawValue = String(line[separatorRange.upperBound...]).trimmingCharacters(in: .whitespaces)
            values[key] = unquote(rawValue)
        }

        guard let baseURL = values["base_url"], !baseURL.isEmpty else {
            return nil
        }

        return CodexAzureConfig(
            baseURL: baseURL,
            envKey: values["env_key"] ?? "AZURE_OPENAI_API_KEY"
        )
    }

    private static func unquote(_ value: String) -> String {
        var result = value
        if let commentStart = result.firstIndex(of: "#") {
            result = String(result[..<commentStart]).trimmingCharacters(in: .whitespaces)
        }

        guard result.count >= 2, result.first == "\"", result.last == "\"" else {
            return result
        }

        result.removeFirst()
        result.removeLast()
        return result
    }
}
