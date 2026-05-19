import AppKit
import SwiftUI

private enum DictationHUDLayout {
    static let size = CGSize(width: 164, height: 42)
}

@MainActor
final class DictationHUDWindowController: NSWindowController {
    private let model = DictationHUDModel()
    private let onClose: () -> Void
    private var lastInsertionFrame: CGRect?

    init(
        onSubmit: @escaping () -> Void,
        onPauseToggle: @escaping () -> Void,
        onCancel: @escaping () -> Void,
        onClose: @escaping () -> Void
    ) {
        self.onClose = onClose

        let contentView = DictationHUDView(
            model: model,
            onSubmit: onSubmit,
            onPauseToggle: onPauseToggle,
            onCancel: onCancel
        )
        let hostingController = NSHostingController(rootView: contentView)
        let panel = NSPanel(contentViewController: hostingController)

        panel.styleMask = [.borderless, .nonactivatingPanel]
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isMovable = false
        panel.isReleasedWhenClosed = false
        panel.setContentSize(DictationHUDLayout.size)

        super.init(window: panel)
    }

    required init?(coder: NSCoder) {
        nil
    }

    override func close() {
        lastInsertionFrame = nil
        onClose()
        super.close()
    }

    func showRecording(isPaused: Bool) {
        model.mode = isPaused ? .paused : .recording
        model.inputLevel = isPaused ? 0 : model.inputLevel
        showNearInsertionPoint()
    }

    func showTranscribing() {
        model.mode = .transcribing
        model.inputLevel = 0
        showNearInsertionPoint()
    }

    func showFailure(_ message: String) {
        model.mode = .failed(message)
        model.inputLevel = 0
        showNearInsertionPoint()

        if message == "No speech detected" {
            withAnimation(.linear(duration: 0.42)) {
                model.shakeTrigger += 1
            }
        }

        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(2))
            if case .failed = self?.model.mode {
                self?.close()
            }
        }
    }

    func updateInputLevel(_ level: Double) {
        model.inputLevel = min(1, max(0, level))
    }

    private func showNearInsertionPoint() {
        guard let window else { return }

        let insertionFrame = TextCursorLocator.insertionPointFrame()
        if let insertionFrame {
            lastInsertionFrame = insertionFrame
        }

        let frame = Self.windowFrame(near: insertionFrame ?? lastInsertionFrame)
        window.setFrame(frame, display: true)
        window.orderFrontRegardless()
    }

    private static func windowFrame(near insertionFrame: CGRect?) -> CGRect {
        let size = DictationHUDLayout.size
        let anchor = insertionFrame ?? fallbackAnchor()
        let screen = screen(containing: anchor) ?? NSScreen.main
        let visibleFrame = screen?.visibleFrame ?? .zero

        var origin = CGPoint(
            x: anchor.midX - size.width / 2,
            y: anchor.minY - size.height - 10
        )

        if origin.y < visibleFrame.minY + 8 {
            origin.y = anchor.maxY + 10
        }

        origin.x = min(max(origin.x, visibleFrame.minX + 8), visibleFrame.maxX - size.width - 8)
        origin.y = min(max(origin.y, visibleFrame.minY + 8), visibleFrame.maxY - size.height - 8)

        return CGRect(origin: origin, size: size)
    }

    private static func screen(containing rect: CGRect) -> NSScreen? {
        NSScreen.screens.first { screen in
            screen.visibleFrame.intersects(rect) || screen.frame.intersects(rect)
        }
    }

    private static func fallbackAnchor() -> CGRect {
        let visibleFrame = NSScreen.main?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        SpeechyLog.permissions.info("Text cursor bounds unavailable; using visible screen fallback")
        return CGRect(
            x: visibleFrame.midX,
            y: visibleFrame.midY,
            width: 1,
            height: 24
        )
    }
}

@MainActor
private final class DictationHUDModel: ObservableObject {
    @Published var mode: DictationHUDMode = .recording
    @Published var inputLevel: Double = 0
    @Published var shakeTrigger: CGFloat = 0
}

private enum DictationHUDMode: Equatable {
    case recording
    case paused
    case transcribing
    case failed(String)

    var showsRecordingControls: Bool {
        switch self {
        case .recording, .paused:
            return true
        case .transcribing, .failed:
            return false
        }
    }

    var isPaused: Bool {
        if case .paused = self {
            return true
        }
        return false
    }
}

private struct DictationHUDView: View {
    @ObservedObject var model: DictationHUDModel
    let onSubmit: () -> Void
    let onPauseToggle: () -> Void
    let onCancel: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            if model.mode.showsRecordingControls {
                iconButton(
                    systemName: "xmark",
                    help: "Cancel dictation",
                    foregroundStyle: .secondary,
                    action: onCancel
                )
                divider
            }

            listeningIndicator
                .frame(width: 40, height: DictationHUDLayout.size.height)

            if model.mode.showsRecordingControls {
                divider
                iconButton(
                    systemName: model.mode.isPaused ? "play.fill" : "pause.fill",
                    help: model.mode.isPaused ? "Resume dictation" : "Pause dictation",
                    foregroundStyle: .primary,
                    action: onPauseToggle
                )
                divider
                iconButton(
                    systemName: "checkmark",
                    help: "Submit dictation",
                    foregroundStyle: .primary,
                    action: onSubmit
                )
            }
        }
        .frame(width: DictationHUDLayout.size.width, height: DictationHUDLayout.size.height)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(.white.opacity(0.22), lineWidth: 1)
        )
        .modifier(HorizontalShakeEffect(animatableData: model.shakeTrigger))
    }

    private var divider: some View {
        Rectangle()
            .fill(.white.opacity(0.16))
            .frame(width: 1, height: 20)
    }

    private func iconButton(
        systemName: String,
        help: String,
        foregroundStyle: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 14, weight: .semibold))
                .frame(width: 40, height: DictationHUDLayout.size.height)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(foregroundStyle)
        .help(help)
        .accessibilityLabel(help)
    }

    @ViewBuilder
    private var listeningIndicator: some View {
        switch model.mode {
        case .recording:
            let inputLevel = model.inputLevel
            let dotScale = 0.9 + inputLevel * 0.85
            let haloScale = 0.8 + inputLevel * 0.28

            ZStack {
                Circle()
                    .fill(.red.opacity(0.18))
                    .frame(width: 26, height: 26)
                    .scaleEffect(haloScale)
                    .opacity(0.55 + inputLevel * 0.45)
                Circle()
                    .fill(.red)
                    .frame(width: 10, height: 10)
                    .scaleEffect(dotScale)
                    .shadow(color: .red.opacity(0.22 + inputLevel * 0.28), radius: 3 + inputLevel * 4)
            }
            .animation(.interactiveSpring(response: 0.12, dampingFraction: 0.72), value: inputLevel)
        case .paused:
            ZStack {
                Circle()
                    .fill(.secondary.opacity(0.16))
                    .frame(width: 26, height: 26)
                Circle()
                    .fill(.secondary.opacity(0.72))
                    .frame(width: 10, height: 10)
            }
        case .transcribing:
            ProgressView()
                .controlSize(.small)
                .frame(width: 26, height: 26)
        case .failed:
            Image(systemName: "exclamationmark.circle.fill")
                .font(.system(size: 22, weight: .medium))
                .foregroundStyle(.orange)
                .frame(width: 26, height: 26)
        }
    }
}

private struct HorizontalShakeEffect: GeometryEffect {
    var travelDistance: CGFloat = 8
    var shakesPerUnit: CGFloat = 3
    var animatableData: CGFloat

    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(
            CGAffineTransform(
                translationX: travelDistance * sin(animatableData * .pi * shakesPerUnit),
                y: 0
            )
        )
    }
}
