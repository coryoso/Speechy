import Foundation

@MainActor
final class SettingsStore {
    private enum Keys {
        static let settings = "speechy.settings"
        static let completedOnboarding = "speechy.completedOnboarding"
        static let keyboardShortcutVerified = "speechy.keyboardShortcutVerified"
        static let endpointBase = "speechy.endpointBase"
        static let apiKeyAccount = "azure-openai-api-key"
    }

    private let defaults: UserDefaults
    private let keychain: KeychainStore

    init(defaults: UserDefaults = .standard, keychain: KeychainStore = .shared) {
        self.defaults = defaults
        self.keychain = keychain
    }

    var settings: SpeechySettings {
        get {
            SpeechySettings(
                endpointBase: endpointBase,
                deploymentID: SpeechySettings.defaultDeploymentID,
                apiVersion: SpeechySettings.defaultAPIVersion
            )
        }
        set {
            endpointBase = newValue.endpointBase
        }
    }

    var completedOnboarding: Bool {
        get { defaults.bool(forKey: Keys.completedOnboarding) }
        set { defaults.set(newValue, forKey: Keys.completedOnboarding) }
    }

    var keyboardShortcutVerified: Bool {
        get { defaults.bool(forKey: Keys.keyboardShortcutVerified) }
        set { defaults.set(newValue, forKey: Keys.keyboardShortcutVerified) }
    }

    var hasAPIKey: Bool {
        !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var hasEndpointBase: Bool {
        !endpointBase.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    @discardableResult
    func refreshOnboardingCompletion() -> Bool {
        let isComplete = hasAPIKey
            && hasEndpointBase
            && keyboardShortcutVerified
            && FnKeySystemSettings.isSystemActionDisabled
            && PermissionOpener.isAccessibilityTrusted
            && SpeechRecorder.microphoneAuthorizationStatus == .authorized
        completedOnboarding = isComplete
        return isComplete
    }

    var apiKey: String {
        get {
            let environment = ShellEnvironmentReader.userEnvironment()
            if
                let envKey = CodexConfigReader.azureConfig()?.envKey,
                let value = environment[envKey],
                !value.isEmpty
            {
                return value
            }

            if let value = environment["AZURE_OPENAI_API_KEY"], !value.isEmpty {
                return value
            }

            if let saved = try? keychain.read(account: Keys.apiKeyAccount), !saved.isEmpty {
                return saved
            }

            return ""
        }
        set {
            let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                try? keychain.delete(account: Keys.apiKeyAccount)
            } else {
                try? keychain.save(trimmed, account: Keys.apiKeyAccount)
            }
        }
    }

    var endpointBase: String {
        get {
            if let saved = defaults.string(forKey: Keys.endpointBase), !saved.isEmpty {
                return saved
            }

            return CodexConfigReader.azureConfig()?.baseURL ?? ""
        }
        set {
            let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                defaults.removeObject(forKey: Keys.endpointBase)
            } else {
                defaults.set(trimmed, forKey: Keys.endpointBase)
            }
        }
    }
}
