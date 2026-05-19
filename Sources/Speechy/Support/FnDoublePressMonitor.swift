import AppKit

@MainActor
final class FnDoublePressMonitor {
    private static let doublePressInterval: TimeInterval = 0.4

    private var globalMonitor: Any?
    private var localMonitor: Any?
    private var singlePressFallbackTimer: Timer?
    private var lastFunctionPressTime: TimeInterval = 0
    private var wasFunctionDown = false

    func start(
        includeGlobalMonitor: Bool = true,
        firstPressAction: @escaping @MainActor () -> Void,
        doublePressAction: @escaping @MainActor () -> Void,
        singlePressAction: @escaping @MainActor () -> Void
    ) {
        stop()
        SpeechyLog.app.info("Fn monitor start includeGlobalMonitor=\(includeGlobalMonitor, privacy: .public)")

        if includeGlobalMonitor {
            globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
                Task { @MainActor in
                    self?.handle(
                        event,
                        source: "global",
                        firstPressAction: firstPressAction,
                        doublePressAction: doublePressAction,
                        singlePressAction: singlePressAction
                    )
                }
            }
        }

        localMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            self?.handle(
                event,
                source: "local",
                firstPressAction: firstPressAction,
                doublePressAction: doublePressAction,
                singlePressAction: singlePressAction
            )
            return event
        }
    }

    func stop() {
        SpeechyLog.app.info("Fn monitor stop")

        resetPressState()

        if let globalMonitor {
            NSEvent.removeMonitor(globalMonitor)
        }

        if let localMonitor {
            NSEvent.removeMonitor(localMonitor)
        }

        globalMonitor = nil
        localMonitor = nil
    }

    func resetPressState() {
        singlePressFallbackTimer?.invalidate()
        singlePressFallbackTimer = nil
        lastFunctionPressTime = 0
        wasFunctionDown = false
    }

    private func handle(
        _ event: NSEvent,
        source: String,
        firstPressAction: @escaping @MainActor () -> Void,
        doublePressAction: @escaping @MainActor () -> Void,
        singlePressAction: @escaping @MainActor () -> Void
    ) {
        let isFunctionDown = event.modifierFlags.contains(.function)
        defer { wasFunctionDown = isFunctionDown }

        guard isFunctionDown, !wasFunctionDown else { return }

        let now = ProcessInfo.processInfo.systemUptime
        let interval = now - lastFunctionPressTime
        SpeechyLog.app.info(
            """
            Fn key down edge source=\(source, privacy: .public) \
            keyCode=\(event.keyCode, privacy: .public) \
            modifierRaw=\(event.modifierFlags.rawValue, privacy: .public) \
            interval=\(interval, privacy: .public)
            """
        )

        if interval <= Self.doublePressInterval {
            SpeechyLog.app.info("Fn double press detected source=\(source, privacy: .public)")
            singlePressFallbackTimer?.invalidate()
            singlePressFallbackTimer = nil
            lastFunctionPressTime = 0
            doublePressAction()
        } else {
            lastFunctionPressTime = now
            firstPressAction()
            scheduleSinglePressFallback(source: source, action: singlePressAction)
        }
    }

    private func scheduleSinglePressFallback(source: String, action: @escaping @MainActor () -> Void) {
        singlePressFallbackTimer?.invalidate()
        singlePressFallbackTimer = Timer.scheduledTimer(withTimeInterval: Self.doublePressInterval, repeats: false) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }

                SpeechyLog.app.info("Fn single press fallback fired source=\(source, privacy: .public)")
                self.singlePressFallbackTimer = nil
                self.lastFunctionPressTime = 0
                action()
            }
        }
    }
}
