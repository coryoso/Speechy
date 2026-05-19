import AppKit
import ApplicationServices

@MainActor
enum PermissionOpener {
    static func requestAccessibility() {
        SpeechyLog.permissions.info("Accessibility prompt requested")
        _ = checkAccessibility(prompt: true)
    }

    static var isAccessibilityTrusted: Bool {
        checkAccessibility(prompt: false)
    }

    static func checkAccessibility(prompt: Bool) -> Bool {
        let options = ["AXTrustedCheckOptionPrompt": prompt] as CFDictionary
        let trusted = AXIsProcessTrustedWithOptions(options)
        if prompt {
            SpeechyLog.permissions.info("Accessibility prompt check result trusted=\(trusted, privacy: .public)")
        }
        return trusted
    }

    static func openAccessibilitySettings() {
        SpeechyLog.permissions.info("Opening Accessibility System Settings")
        openSystemSettings("x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
    }

    static func openKeyboardSettings() {
        openSystemSettings("x-apple.systempreferences:com.apple.Keyboard-Settings.extension")
    }

    private static func openSystemSettings(_ string: String) {
        guard let url = URL(string: string) else { return }
        NSWorkspace.shared.open(url)
    }
}
