import AppKit
import Carbon.HIToolbox

@MainActor
struct TextInserter {
    func insert(_ text: String) throws {
        guard PermissionOpener.isAccessibilityTrusted else {
            PermissionOpener.requestAccessibility()
            throw TextInsertionError.accessibilityPermissionRequired
        }

        let pasteboard = NSPasteboard.general
        let snapshot = PasteboardSnapshot(pasteboard: pasteboard)
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        let speechyPasteboardChange = pasteboard.changeCount

        try sendPasteShortcut()

        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
            guard pasteboard.changeCount == speechyPasteboardChange else { return }
            snapshot.restore(to: pasteboard)
        }
    }

    private func sendPasteShortcut() throws {
        guard let source = CGEventSource(stateID: .hidSystemState) else {
            throw TextInsertionError.couldNotCreateEvent
        }

        let keyCode = CGKeyCode(kVK_ANSI_V)
        let keyDown = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true)
        let keyUp = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false)

        keyDown?.flags = .maskCommand
        keyUp?.flags = .maskCommand

        keyDown?.post(tap: .cghidEventTap)
        keyUp?.post(tap: .cghidEventTap)
    }
}

enum TextInsertionError: LocalizedError {
    case accessibilityPermissionRequired
    case couldNotCreateEvent

    var errorDescription: String? {
        switch self {
        case .accessibilityPermissionRequired:
            "Grant Accessibility permission so Speechy can paste into the active text field."
        case .couldNotCreateEvent:
            "Could not create the paste keyboard event."
        }
    }
}
