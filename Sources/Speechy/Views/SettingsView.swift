import AppKit
import AVFoundation
import SwiftUI

@MainActor
final class SetupViewModel: ObservableObject {
    @Published var apiKey: String
    @Published var endpointBase: String
    @Published var keyboardShortcutVerified: Bool
    @Published var fnKeyUsage: FnKeySystemUsage?
    @Published var didSetFnKeyToDoNothing: Bool
    @Published var microphoneStatus: AVAuthorizationStatus
    @Published var accessibilityTrusted: Bool
    @Published var isComplete: Bool

    private let settingsStore: SettingsStore
    private var lastPermissionSnapshot = ""

    init(settingsStore: SettingsStore) {
        self.settingsStore = settingsStore
        apiKey = settingsStore.apiKey
        endpointBase = settingsStore.endpointBase
        keyboardShortcutVerified = settingsStore.keyboardShortcutVerified
        fnKeyUsage = FnKeySystemSettings.currentUsage
        didSetFnKeyToDoNothing = FnKeySystemSettings.isSystemActionDisabled
        microphoneStatus = SpeechRecorder.microphoneAuthorizationStatus
        accessibilityTrusted = PermissionOpener.isAccessibilityTrusted
        isComplete = settingsStore.completedOnboarding
        refresh(reason: "init", forceLog: true)
    }

    var hasAPIKey: Bool {
        !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var hasEndpointBase: Bool {
        !endpointBase.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var connectionReady: Bool {
        hasAPIKey && hasEndpointBase
    }

    func saveConnection() {
        settingsStore.apiKey = apiKey
        settingsStore.endpointBase = endpointBase
        refresh(reason: "saveConnection", forceLog: true)
    }

    func requestMicrophone() {
        Task {
            _ = await SpeechRecorder().requestMicrophoneAccess()
            refresh(reason: "requestMicrophone", forceLog: true)
        }
    }

    func requestAccessibility() {
        PermissionOpener.requestAccessibility()
        PermissionOpener.openAccessibilitySettings()
        refresh(reason: "requestAccessibility", forceLog: true)
    }

    func verifyKeyboardShortcut() {
        keyboardShortcutVerified = true
        settingsStore.keyboardShortcutVerified = true
        refresh(reason: "verifyKeyboardShortcut", forceLog: true)
    }

    func disableSystemFnAction() {
        _ = FnKeySystemSettings.disableSystemAction()
        didSetFnKeyToDoNothing = true
        refresh(reason: "disableSystemFnAction", forceLog: true)
    }

    func refresh(reason: String = "refresh", forceLog: Bool = false) {
        microphoneStatus = SpeechRecorder.microphoneAuthorizationStatus
        accessibilityTrusted = PermissionOpener.isAccessibilityTrusted
        keyboardShortcutVerified = settingsStore.keyboardShortcutVerified
        fnKeyUsage = FnKeySystemSettings.currentUsage
        didSetFnKeyToDoNothing = didSetFnKeyToDoNothing || FnKeySystemSettings.isSystemActionDisabled

        if apiKey.isEmpty {
            apiKey = settingsStore.apiKey
        }

        if endpointBase.isEmpty {
            endpointBase = settingsStore.endpointBase
        }

        isComplete = settingsStore.refreshOnboardingCompletion()
        logPermissionSnapshot(reason: reason, force: forceLog)
    }

    private func logPermissionSnapshot(reason: String, force: Bool) {
        let snapshot = [
            "microphone=\(microphoneStatus.speechyDescription)",
            "accessibility=\(accessibilityTrusted)",
            "shortcut=\(keyboardShortcutVerified)",
            "fnSystemActionDisabled=\(didSetFnKeyToDoNothing)",
            "fnSystemUsage=\(fnKeyUsage?.title ?? "System Default")",
            "connection=\(connectionReady)",
            "apiKeyPresent=\(hasAPIKey)",
            "endpointPresent=\(hasEndpointBase)",
            "completed=\(isComplete)"
        ].joined(separator: " ")

        guard force || snapshot != lastPermissionSnapshot else { return }
        lastPermissionSnapshot = snapshot

        SpeechyLog.setup.info("Setup refresh reason=\(reason, privacy: .public) \(snapshot, privacy: .public)")
    }
}

struct SettingsView: View {
    @ObservedObject var model: SetupViewModel
    let onFinish: () -> Void

    @State private var page: SetupPage = .welcome

    var body: some View {
        ZStack {
            VisualEffectBackground()
                .ignoresSafeArea()

            VStack(alignment: .leading, spacing: 0) {
                stepHeader

                Divider()
                    .opacity(0.45)

                pageContent
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .padding(28)

                Divider()
                    .opacity(0.45)

                footer
            }
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .stroke(.white.opacity(0.22), lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.12), radius: 28, y: 14)
            .padding(18)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { _ in
            model.refresh(reason: "timer")
        }
    }

    private var stepHeader: some View {
        HStack {
            Label(page.title, systemImage: icon(for: page))
                .font(.headline)
                .foregroundStyle(isCurrentStepComplete ? .green : .primary)

            Spacer()

            Text("Step \(page.rawValue + 1) of \(SetupPage.allCases.count)")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 16)
    }

    @ViewBuilder
    private var pageContent: some View {
        switch page {
        case .welcome:
            VStack(alignment: .leading, spacing: 14) {
                Text("Speechy")
                    .font(.largeTitle.bold())
                Text("Double-press fn to record. While recording, press fn once to transcribe and paste, or double-press fn to cancel.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        case .connect:
            VStack(alignment: .leading, spacing: 16) {
                Text("Connection")
                    .font(.title.bold())
                Text("Speechy reads AZURE_OPENAI_API_KEY from your login shell and the base URL from Codex config. Fill in only what is missing.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                VStack(alignment: .leading, spacing: 6) {
                    Text("API key")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    SecureField("AZURE_OPENAI_API_KEY", text: $model.apiKey)
                        .textFieldStyle(.roundedBorder)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Base URL")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    TextField("https://...openai.azure.com/openai/v1", text: $model.endpointBase)
                        .textFieldStyle(.roundedBorder)
                }

                StatusLabel(
                    isDone: model.connectionReady,
                    doneText: "Connection ready",
                    pendingText: "Missing connection value"
                )
            }
        case .microphone:
            VStack(alignment: .leading, spacing: 16) {
                Text("Microphone")
                    .font(.title.bold())
                Text(microphoneDetail)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                if model.microphoneStatus == .authorized {
                    StatusLabel(
                        isDone: true,
                        doneText: "Already allowed",
                        pendingText: ""
                    )
                } else {
                    Button("Allow Microphone") {
                        model.requestMicrophone()
                    }

                    StatusLabel(
                        isDone: false,
                        doneText: "",
                        pendingText: "Waiting for microphone access"
                    )
                }
            }
        case .accessibility:
            VStack(alignment: .leading, spacing: 16) {
                Text("Accessibility")
                    .font(.title.bold())
                Text(accessibilityDetail)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                if model.accessibilityTrusted {
                    StatusLabel(
                        isDone: true,
                        doneText: "Already allowed",
                        pendingText: ""
                    )
                } else {
                    HStack {
                        Button("Open Accessibility Settings") {
                            model.requestAccessibility()
                        }

                        Button("Check Again") {
                            model.refresh(reason: "accessibilityCheckAgain", forceLog: true)
                        }
                    }

                    StatusLabel(
                        isDone: false,
                        doneText: "",
                        pendingText: "Waiting for Accessibility access"
                    )
                }
            }
        case .shortcut:
            VStack(alignment: .leading, spacing: 16) {
                Text("Shortcut")
                    .font(.title.bold())
                Text("Set the macOS fn key action to Do Nothing, then double-press fn in this window.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Button("Disable macOS fn Action") {
                            model.disableSystemFnAction()
                        }

                        Button("Log fn Diagnostics") {
                            FnKeySystemSettings.logDiagnostics(reason: "shortcutStepDiagnostics")
                            model.refresh(reason: "shortcutStepDiagnostics", forceLog: true)
                        }

                        Button("Open Keyboard Settings") {
                            PermissionOpener.openKeyboardSettings()
                        }
                    }

                    Text("Current macOS fn action: \(model.fnKeyUsage?.title ?? "System Default")")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                StatusLabel(
                    isDone: model.didSetFnKeyToDoNothing,
                    doneText: "macOS fn action disabled",
                    pendingText: "Disable the macOS fn action"
                )

                StatusLabel(
                    isDone: model.keyboardShortcutVerified,
                    doneText: "Double-fn detected",
                    pendingText: "Waiting for double-fn"
                )
            }
        case .done:
            VStack(alignment: .leading, spacing: 14) {
                Text("Ready")
                    .font(.title.bold())
                Text("Speechy will stay in the menu bar.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var footer: some View {
        HStack {
            Button("Back") {
                page = page.previous
            }
            .disabled(page == .welcome)

            Spacer()

            Button(page == .done ? "Close" : "Continue") {
                if page == .connect {
                    model.saveConnection()
                }

                if page == .done {
                    onFinish()
                    NSApp.keyWindow?.close()
                } else {
                    page = page.next
                }
            }
            .disabled(!canContinue)
            .keyboardShortcut(.defaultAction)
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 16)
    }

    private var canContinue: Bool {
        switch page {
        case .welcome, .done:
            true
        case .connect:
            model.connectionReady
        case .microphone:
            model.microphoneStatus == .authorized
        case .accessibility:
            model.accessibilityTrusted
        case .shortcut:
            model.didSetFnKeyToDoNothing && model.keyboardShortcutVerified
        }
    }

    private var isCurrentStepComplete: Bool {
        switch page {
        case .welcome:
            false
        case .connect:
            model.connectionReady
        case .microphone:
            model.microphoneStatus == .authorized
        case .accessibility:
            model.accessibilityTrusted
        case .shortcut:
            model.didSetFnKeyToDoNothing && model.keyboardShortcutVerified
        case .done:
            true
        }
    }

    private var microphoneDetail: String {
        switch model.microphoneStatus {
        case .authorized:
            "Microphone access is allowed."
        case .notDetermined:
            "macOS will ask for microphone access."
        case .denied:
            "Microphone access is denied in System Settings."
        case .restricted:
            "Microphone access is restricted on this Mac."
        @unknown default:
            "Microphone access is unknown."
        }
    }

    private var accessibilityDetail: String {
        model.accessibilityTrusted
            ? "Accessibility access is already allowed."
            : "Speechy needs Accessibility permission to paste transcription into the active app."
    }

    private func icon(for page: SetupPage) -> String {
        switch page {
        case .welcome:
            "sparkle"
        case .connect:
            "key"
        case .microphone:
            "mic"
        case .accessibility:
            "accessibility"
        case .shortcut:
            "keyboard"
        case .done:
            "checkmark.circle"
        }
    }
}

private struct StatusLabel: View {
    let isDone: Bool
    let doneText: String
    let pendingText: String

    var body: some View {
        Label(isDone ? doneText : pendingText, systemImage: isDone ? "checkmark.circle.fill" : "circle")
            .foregroundStyle(isDone ? .green : .secondary)
    }
}

private struct VisualEffectBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

private enum SetupPage: Int, CaseIterable, Identifiable {
    case welcome
    case connect
    case microphone
    case accessibility
    case shortcut
    case done

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .welcome:
            "Intro"
        case .connect:
            "Connection"
        case .microphone:
            "Microphone"
        case .accessibility:
            "Accessibility"
        case .shortcut:
            "Shortcut"
        case .done:
            "Done"
        }
    }

    var next: SetupPage {
        SetupPage(rawValue: min(rawValue + 1, Self.allCases.count - 1)) ?? .done
    }

    var previous: SetupPage {
        SetupPage(rawValue: max(rawValue - 1, 0)) ?? .welcome
    }
}
