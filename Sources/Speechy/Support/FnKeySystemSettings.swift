import Foundation

enum FnKeySystemUsage: Int {
    case doNothing = 0
    case changeInputSource = 1
    case showEmojiAndSymbols = 2
    case startDictation = 3

    var title: String {
        switch self {
        case .doNothing:
            "Do Nothing"
        case .changeInputSource:
            "Change Input Source"
        case .showEmojiAndSymbols:
            "Show Emoji & Symbols"
        case .startDictation:
            "Start Dictation"
        }
    }
}

@MainActor
enum FnKeySystemSettings {
    private static let domain = "com.apple.HIToolbox" as CFString
    private static let usageKey = "AppleFnUsageType" as CFString

    static var currentUsage: FnKeySystemUsage? {
        usage(from: CFPreferencesCopyAppValue(usageKey, domain))
    }

    static var isSystemActionDisabled: Bool {
        currentUsage == .doNothing
    }

    @discardableResult
    static func disableSystemAction() -> Bool {
        logDiagnostics(reason: "beforeDisable")

        let value = NSNumber(value: FnKeySystemUsage.doNothing.rawValue)
        CFPreferencesSetAppValue(usageKey, value, domain)
        CFPreferencesSetValue(usageKey, value, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        CFPreferencesSetValue(usageKey, value, domain, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost)

        let appSynchronized = CFPreferencesAppSynchronize(domain)
        let anyHostSynchronized = CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        let currentHostSynchronized = CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost)

        SpeechyLog.permissions.info(
            """
            Set macOS fn key action to Do Nothing \
            appSynchronized=\(appSynchronized, privacy: .public) \
            anyHostSynchronized=\(anyHostSynchronized, privacy: .public) \
            currentHostSynchronized=\(currentHostSynchronized, privacy: .public)
            """
        )

        logDiagnostics(reason: "afterDisable")
        return appSynchronized || anyHostSynchronized || currentHostSynchronized
    }

    static func logDiagnostics(reason: String) {
        let appValue = describe(CFPreferencesCopyAppValue(usageKey, domain))
        let currentUserAnyHost = describe(CFPreferencesCopyValue(usageKey, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost))
        let currentUserCurrentHost = describe(CFPreferencesCopyValue(usageKey, domain, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost))
        let anyUserAnyHost = describe(CFPreferencesCopyValue(usageKey, domain, kCFPreferencesAnyUser, kCFPreferencesAnyHost))
        let suiteValue = describe(UserDefaults(suiteName: domain as String)?.object(forKey: usageKey as String) as CFTypeRef?)

        SpeechyLog.permissions.info(
            """
            Fn key preferences reason=\(reason, privacy: .public) \
            appValue=\(appValue, privacy: .public) \
            currentUserAnyHost=\(currentUserAnyHost, privacy: .public) \
            currentUserCurrentHost=\(currentUserCurrentHost, privacy: .public) \
            anyUserAnyHost=\(anyUserAnyHost, privacy: .public) \
            userDefaultsSuite=\(suiteValue, privacy: .public) \
            resolved=\(currentUsage?.title ?? "nil", privacy: .public)
            """
        )
    }

    private static func usage(from value: CFTypeRef?) -> FnKeySystemUsage? {
        guard let value else { return nil }

        if let number = value as? NSNumber {
            return FnKeySystemUsage(rawValue: number.intValue)
        }

        if let string = value as? String, let intValue = Int(string) {
            return FnKeySystemUsage(rawValue: intValue)
        }

        return nil
    }

    private static func describe(_ value: CFTypeRef?) -> String {
        guard let value else { return "nil" }

        if let usage = usage(from: value) {
            return "\(usage.rawValue):\(usage.title)"
        }

        return String(describing: value)
    }
}
