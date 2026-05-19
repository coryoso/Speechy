import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let settingsStore = SettingsStore()
    private let fnMonitor = FnDoublePressMonitor()
    private var controller: SpeechyController?
    private var statusItem: NSStatusItem?
    private var settingsWindowController: SettingsWindowController?
    private var statusMenuItem: NSMenuItem?
    private var toggleMenuItem: NSMenuItem?
    private var cancelMenuItem: NSMenuItem?
    private var dictationHUDWindowController: DictationHUDWindowController?
    private var escapeGlobalMonitor: Any?
    private var escapeLocalMonitor: Any?

    func applicationDidFinishLaunching(_ notification: Notification) {
        logLaunchIdentity()
        CodeSignatureInspector.logCurrentProcess()
        FnKeySystemSettings.logDiagnostics(reason: "launch")

        let controller = SpeechyController(settingsStore: settingsStore)
        controller.onStateChange = { [weak self] state in
            self?.updateMenu(for: state)
            self?.updateDictationHUD(for: state)
        }
        controller.onInputLevelChange = { [weak self] level in
            self?.dictationHUDWindowController?.updateInputLevel(level)
        }
        controller.onSettingsNeeded = { [weak self] in
            self?.showSettings()
        }
        controller.onErrorAlertNeeded = { [weak self] title, message in
            self?.showErrorAlert(title: title, message: message)
        }
        self.controller = controller

        configureStatusItem()

        if settingsStore.refreshOnboardingCompletion() {
            SpeechyLog.app.info("Launch path entering menu bar mode")
            enterMenuBarMode()
        } else {
            SpeechyLog.app.info("Launch path entering onboarding mode")
            enterOnboardingMode()
            showSettings()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        fnMonitor.stop()
        stopEscapeMonitor()
    }

    private func configureStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.image = MenuBarIcon.image(for: .idle)
        item.button?.toolTip = "Speechy"
        item.menu = makeMenu()
        statusItem = item
    }

    private func makeMenu() -> NSMenu {
        let menu = NSMenu()

        let status = NSMenuItem(title: SpeechyState.idle.menuTitle, action: nil, keyEquivalent: "")
        status.isEnabled = false
        statusMenuItem = status
        menu.addItem(status)

        menu.addItem(.separator())

        let toggle = NSMenuItem(title: "Start Recording", action: #selector(toggleDictation), keyEquivalent: "")
        toggle.target = self
        toggleMenuItem = toggle
        menu.addItem(toggle)

        let cancel = NSMenuItem(title: "Cancel Recording", action: #selector(cancelRecording), keyEquivalent: "")
        cancel.target = self
        cancel.isHidden = true
        cancelMenuItem = cancel
        menu.addItem(cancel)

        menu.addItem(.separator())

        let settings = NSMenuItem(title: "Setup...", action: #selector(showSettingsFromMenu), keyEquivalent: ",")
        settings.target = self
        menu.addItem(settings)

        let about = NSMenuItem(title: "About Speechy", action: #selector(showAbout), keyEquivalent: "")
        about.target = self
        menu.addItem(about)

        menu.addItem(.separator())

        let quit = NSMenuItem(title: "Quit Speechy", action: #selector(quit), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)

        return menu
    }

    private func updateMenu(for state: SpeechyState) {
        statusItem?.button?.image = MenuBarIcon.image(for: state)
        statusMenuItem?.title = state.menuTitle

        switch state {
        case .idle, .failed:
            toggleMenuItem?.title = "Start Recording"
            toggleMenuItem?.isEnabled = true
            cancelMenuItem?.isHidden = true
        case .recording, .paused:
            toggleMenuItem?.title = "Submit Recording"
            toggleMenuItem?.isEnabled = true
            cancelMenuItem?.isHidden = false
        case .transcribing:
            toggleMenuItem?.title = "Transcribing..."
            toggleMenuItem?.isEnabled = false
            cancelMenuItem?.isHidden = true
        }
    }

    private func updateDictationHUD(for state: SpeechyState) {
        switch state {
        case .idle:
            fnMonitor.resetPressState()
            dictationHUDWindowController?.close()
        case .recording:
            dictationHUD().showRecording(isPaused: false)
        case .paused:
            dictationHUD().showRecording(isPaused: true)
        case .transcribing:
            fnMonitor.resetPressState()
            dictationHUD().showTranscribing()
        case .failed(let message):
            fnMonitor.resetPressState()
            dictationHUD().showFailure(message)
        }
    }

    private func dictationHUD() -> DictationHUDWindowController {
        if let dictationHUDWindowController {
            return dictationHUDWindowController
        }

        let controller = DictationHUDWindowController(
            onSubmit: { [weak self] in
                self?.controller?.submitRecording()
            },
            onPauseToggle: { [weak self] in
                self?.controller?.toggleRecordingPause()
            },
            onCancel: { [weak self] in
                self?.controller?.cancelRecording()
            },
            onClose: { [weak self] in
                self?.fnMonitor.resetPressState()
            }
        )
        dictationHUDWindowController = controller
        return controller
    }

    private func showSettings() {
        if settingsWindowController == nil {
            settingsWindowController = SettingsWindowController(
                settingsStore: settingsStore,
                onSetupFinished: { [weak self] in
                    self?.enterMenuBarMode()
                }
            )
        }

        settingsWindowController?.showWindow(nil)
        settingsWindowController?.window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func showErrorAlert(title: String, message: String) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: "OK")
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    private func enterOnboardingMode() {
        SpeechyLog.app.info("Entering onboarding mode activationPolicy=regular")
        NSApp.setActivationPolicy(.regular)
        startFnMonitor(includeGlobalMonitor: false)
        startEscapeMonitor(includeGlobalMonitor: false)
    }

    private func enterMenuBarMode() {
        SpeechyLog.app.info("Entering menu bar mode activationPolicy=accessory accessibilityTrusted=\(PermissionOpener.isAccessibilityTrusted, privacy: .public)")
        NSApp.setActivationPolicy(.accessory)
        startFnMonitor(includeGlobalMonitor: PermissionOpener.isAccessibilityTrusted)
        startEscapeMonitor(includeGlobalMonitor: PermissionOpener.isAccessibilityTrusted)
    }

    private func startFnMonitor(includeGlobalMonitor: Bool) {
        SpeechyLog.app.info("Starting fn monitor includeGlobalMonitor=\(includeGlobalMonitor, privacy: .public)")
        fnMonitor.start(
            includeGlobalMonitor: includeGlobalMonitor,
            firstPressAction: { [weak self] in
                self?.handleFnFirstPress()
            },
            doublePressAction: { [weak self] in
                self?.handleFnDoublePress()
            },
            singlePressAction: { [weak self] in
                self?.handleFnSinglePress()
            }
        )
    }

    private func handleFnFirstPress() {
        guard settingsWindowController?.window?.isVisible != true, !isRecording, !isTranscribing else { return }
        controller?.prewarmRecording()
    }

    private func handleFnDoublePress() {
        if settingsWindowController?.window?.isVisible == true {
            settingsWindowController?.handleFnDoublePress()
            return
        }

        if isRecording {
            controller?.cancelRecording()
        } else if isTranscribing {
            fnMonitor.resetPressState()
        } else {
            controller?.confirmPrewarmedRecording()
        }
    }

    private func handleFnSinglePress() {
        if isRecording {
            controller?.toggleDictation()
        } else if isTranscribing {
            fnMonitor.resetPressState()
        } else {
            controller?.discardPrewarmedRecording()
            NSApp.orderFrontCharacterPalette(nil)
        }
    }

    private var isRecording: Bool {
        guard let state = controller?.state else { return false }
        if case .recording = state {
            return true
        }
        if case .paused = state {
            return true
        }
        return false
    }

    private var isTranscribing: Bool {
        guard let state = controller?.state else { return false }
        if case .transcribing = state {
            return true
        }
        return false
    }

    private func startEscapeMonitor(includeGlobalMonitor: Bool) {
        stopEscapeMonitor()
        SpeechyLog.app.info("Starting escape monitor includeGlobalMonitor=\(includeGlobalMonitor, privacy: .public)")

        if includeGlobalMonitor {
            escapeGlobalMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
                Task { @MainActor in
                    _ = self?.handleEscape(event, source: "global")
                }
            }
        }

        escapeLocalMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if self?.handleEscape(event, source: "local") == true {
                return nil
            }
            return event
        }
    }

    private func stopEscapeMonitor() {
        if let escapeGlobalMonitor {
            NSEvent.removeMonitor(escapeGlobalMonitor)
        }

        if let escapeLocalMonitor {
            NSEvent.removeMonitor(escapeLocalMonitor)
        }

        escapeGlobalMonitor = nil
        escapeLocalMonitor = nil
    }

    private func handleEscape(_ event: NSEvent, source: String) -> Bool {
        guard event.keyCode == 53, isRecording, isDictationHUDVisible else {
            return false
        }

        SpeechyLog.app.info("Escape cancel detected source=\(source, privacy: .public)")
        controller?.cancelRecording()
        return true
    }

    private var isDictationHUDVisible: Bool {
        dictationHUDWindowController?.window?.isVisible == true
    }

    @objc private func toggleDictation() {
        controller?.toggleDictation()
    }

    @objc private func cancelRecording() {
        controller?.cancelRecording()
    }

    @objc private func showSettingsFromMenu() {
        showSettings()
    }

    @objc private func showAbout() {
        NSApp.orderFrontStandardAboutPanel(options: [
            .applicationName: "Speechy",
            .applicationVersion: "0.1.0",
            .version: "1",
            .credits: NSAttributedString(string: "Double-press fn to start dictation. While recording, press fn once to submit or twice to cancel.")
        ])
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    private func logLaunchIdentity() {
        let bundle = Bundle.main
        SpeechyLog.app.info(
            """
            Launch identity bundleIdentifier=\(bundle.bundleIdentifier ?? "nil", privacy: .public) \
            bundlePath=\(bundle.bundlePath, privacy: .public) \
            executablePath=\(bundle.executableURL?.path ?? "nil", privacy: .public) \
            processExecutable=\(CommandLine.arguments.first ?? "nil", privacy: .public)
            """
        )
    }
}
