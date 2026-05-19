import AppKit
import SwiftUI

@MainActor
final class SettingsWindowController: NSWindowController, NSWindowDelegate {
    private let setupModel: SetupViewModel
    private let onSetupFinished: () -> Void
    private var notificationObservers: [NSObjectProtocol] = []

    init(settingsStore: SettingsStore, onSetupFinished: @escaping () -> Void) {
        let setupModel = SetupViewModel(settingsStore: settingsStore)
        self.setupModel = setupModel
        self.onSetupFinished = onSetupFinished

        let view = SettingsView(
            model: setupModel,
            onFinish: onSetupFinished
        )

        let hostingController = NSHostingController(rootView: view)
        let window = NSWindow(contentViewController: hostingController)
        window.title = "Speechy Setup"
        window.setContentSize(NSSize(width: 640, height: 520))
        window.minSize = NSSize(width: 560, height: 480)
        window.styleMask = [.titled, .closable, .miniaturizable, .fullSizeContentView]
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.toolbarStyle = .unified
        window.isMovableByWindowBackground = true
        window.isOpaque = false
        window.backgroundColor = .clear
        window.isReleasedWhenClosed = false
        window.center()

        super.init(window: window)
        window.delegate = self
        observePermissionRefreshEvents()
    }

    required init?(coder: NSCoder) {
        nil
    }

    func handleFnDoublePress() {
        setupModel.verifyKeyboardShortcut()
    }

    func windowWillClose(_ notification: Notification) {
        if setupModel.isComplete {
            onSetupFinished()
        }
    }

    private func observePermissionRefreshEvents() {
        let appObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.setupModel.refresh(reason: "appDidBecomeActive", forceLog: true)
            }
        }

        let windowObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didBecomeKeyNotification,
            object: window,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.setupModel.refresh(reason: "setupWindowDidBecomeKey", forceLog: true)
            }
        }

        let workspaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.setupModel.refresh(reason: "workspaceDidActivateApplication", forceLog: true)
            }
        }

        notificationObservers = [appObserver, windowObserver, workspaceObserver]
    }
}
