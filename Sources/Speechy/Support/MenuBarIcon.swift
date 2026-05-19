import AppKit

enum MenuBarIcon {
    static func image(for state: SpeechyState) -> NSImage {
        let symbolName: String

        switch state {
        case .idle:
            symbolName = "waveform"
        case .recording:
            symbolName = "mic.fill"
        case .paused:
            symbolName = "pause.circle.fill"
        case .transcribing:
            symbolName = "waveform.badge.magnifyingglass"
        case .failed:
            symbolName = "exclamationmark.triangle.fill"
        }

        if let image = NSImage(systemSymbolName: symbolName, accessibilityDescription: "Speechy") {
            image.isTemplate = true
            return image
        }

        return fallbackImage()
    }

    private static func fallbackImage() -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size)

        image.lockFocus()
        NSColor.labelColor.setStroke()
        let path = NSBezierPath()
        path.lineWidth = 1.8
        path.move(to: NSPoint(x: 3, y: 9))
        path.curve(
            to: NSPoint(x: 15, y: 9),
            controlPoint1: NSPoint(x: 6, y: 15),
            controlPoint2: NSPoint(x: 12, y: 3)
        )
        path.stroke()
        image.unlockFocus()

        image.isTemplate = true
        return image
    }
}
