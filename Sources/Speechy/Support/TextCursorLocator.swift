import AppKit
import ApplicationServices

@MainActor
enum TextCursorLocator {
    static func insertionPointFrame() -> CGRect? {
        let context = frontmostApplicationContext()
        let candidates = elementCandidates(context: context)

        for candidate in candidates {
            if let rect = textFrame(from: candidate.element, context: context, source: candidate.source) {
                return rect
            }
        }

        for candidate in candidates {
            if let rect = fallbackFrame(from: candidate.element, context: context, source: candidate.source) {
                return rect
            }
        }

        SpeechyLog.permissions.info(
            "Text cursor lookup failed app=\(context.description, privacy: .public) candidates=\(candidates.count, privacy: .public)"
        )
        return nil
    }

    private static func elementCandidates(context: ApplicationContext) -> [ElementCandidate] {
        var candidates: [ElementCandidate] = []
        let systemWideElement = AXUIElementCreateSystemWide()

        var focusedValue: CFTypeRef?
        let focusedStatus = AXUIElementCopyAttributeValue(
            systemWideElement,
            kAXFocusedUIElementAttribute as CFString,
            &focusedValue
        )

        if focusedStatus == .success, let focusedValue {
            append(focusedValue as! AXUIElement, source: "systemFocusedElement", to: &candidates)
        } else {
            SpeechyLog.permissions.info("Text cursor lookup failed focusedStatus=\(focusedStatus.rawValue, privacy: .public)")
        }

        if let pid = context.processIdentifier {
            let appElement = AXUIElementCreateApplication(pid)

            if let appFocusedElement = attributeElement(kAXFocusedUIElementAttribute, from: appElement) {
                append(appFocusedElement, source: "frontmostAppFocusedElement", to: &candidates)
            }

            if let focusedWindow = attributeElement(kAXFocusedWindowAttribute, from: appElement) {
                append(focusedWindow, source: "frontmostAppFocusedWindow", to: &candidates)

                if let windowFocusedElement = attributeElement(kAXFocusedUIElementAttribute, from: focusedWindow) {
                    append(windowFocusedElement, source: "frontmostWindowFocusedElement", to: &candidates)
                }
            }
        }

        let directCandidateCount = candidates.count
        for candidate in candidates.prefix(directCandidateCount) {
            var element = candidate.element
            for depth in 1...6 {
                guard let parent = attributeElement(kAXParentAttribute, from: element) else { break }
                append(parent, source: "\(candidate.source).parent\(depth)", to: &candidates)
                element = parent
            }
        }

        if let focusedDescendant = focusedDescendant(in: candidates.map(\.element), maxDepth: 5, maxVisited: 200) {
            append(focusedDescendant, source: "focusedDescendant", to: &candidates)
        }

        return candidates
    }

    private static func textFrame(
        from element: AXUIElement,
        context: ApplicationContext,
        source: String
    ) -> CGRect? {
        guard let selectedRange = selectedTextRange(from: element, context: context, source: source) else {
            return nil
        }

        let selectedBounds = bounds(for: selectedRange.value, from: element)
        if let rect = validRect(from: selectedBounds.value) {
            return logAndConvert(rect, context: context, source: source, strategy: "selectedRange")
        }

        if let inferredRect = inferredCaretBounds(from: selectedRange.range, element: element) {
            return logAndConvert(inferredRect, context: context, source: source, strategy: "inferredCaret")
        }

        SpeechyLog.permissions.info(
            """
            Text cursor lookup failed boundsStatus=\(selectedBounds.status.rawValue, privacy: .public) \
            app=\(context.description, privacy: .public) source=\(source, privacy: .public) \
            role=\(roleDescription(of: element), privacy: .public) rangeLocation=\(selectedRange.range.location, privacy: .public) \
            rangeLength=\(selectedRange.range.length, privacy: .public)
            """
        )
        return nil
    }

    private static func selectedTextRange(
        from element: AXUIElement,
        context: ApplicationContext,
        source: String
    ) -> SelectedTextRange? {
        var rangeValue: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(
            element,
            kAXSelectedTextRangeAttribute as CFString,
            &rangeValue
        )

        guard
            status == .success,
            let rangeValue,
            CFGetTypeID(rangeValue) == AXValueGetTypeID()
        else {
            SpeechyLog.permissions.info(
                """
                Selected text range lookup failed status=\(status.rawValue, privacy: .public) \
                app=\(context.description, privacy: .public) source=\(source, privacy: .public) \
                role=\(roleDescription(of: element), privacy: .public)
                """
            )
            return nil
        }

        let axValue = rangeValue as! AXValue
        var range = CFRange()
        guard AXValueGetValue(axValue, .cfRange, &range) else {
            SpeechyLog.permissions.info(
                "Selected text range lookup failed invalidRange app=\(context.description, privacy: .public) source=\(source, privacy: .public)"
            )
            return nil
        }

        return SelectedTextRange(value: axValue, range: range)
    }

    private static func bounds(for rangeValue: AXValue, from element: AXUIElement) -> BoundsLookup {
        var boundsValue: CFTypeRef?
        let status = AXUIElementCopyParameterizedAttributeValue(
            element,
            kAXBoundsForRangeParameterizedAttribute as CFString,
            rangeValue,
            &boundsValue
        )

        guard
            status == .success,
            let boundsValue,
            CFGetTypeID(boundsValue) == AXValueGetTypeID()
        else {
            return BoundsLookup(status: status, value: nil)
        }

        return BoundsLookup(status: status, value: (boundsValue as! AXValue))
    }

    private static func validRect(from value: AXValue?) -> CGRect? {
        guard let value else { return nil }

        var rect = CGRect.zero
        guard AXValueGetValue(value, .cgRect, &rect), rect.isFinite, !rect.isEmpty else {
            return nil
        }

        return rect
    }

    private static func inferredCaretBounds(from range: CFRange, element: AXUIElement) -> CGRect? {
        guard range.length == 0 else { return nil }

        if let nextRange = axRange(location: range.location, length: 1),
           let nextBounds = validRect(from: bounds(for: nextRange, from: element).value) {
            return CGRect(x: nextBounds.minX, y: nextBounds.minY, width: 1, height: nextBounds.height)
        }

        if range.location > 0,
           let previousRange = axRange(location: range.location - 1, length: 1),
           let previousBounds = validRect(from: bounds(for: previousRange, from: element).value) {
            return CGRect(x: previousBounds.maxX, y: previousBounds.minY, width: 1, height: previousBounds.height)
        }

        return nil
    }

    private static func fallbackFrame(
        from element: AXUIElement,
        context: ApplicationContext,
        source: String
    ) -> CGRect? {
        guard let rect = elementFrame(element), rect.isFinite, !rect.isEmpty else {
            return nil
        }

        let appKitRect = convertAccessibilityBoundsToAppKit(rect)
        SpeechyLog.permissions.info(
            """
            Text cursor using element fallback app=\(context.description, privacy: .public) \
            source=\(source, privacy: .public) role=\(roleDescription(of: element), privacy: .public) \
            axX=\(rect.origin.x, privacy: .public) axY=\(rect.origin.y, privacy: .public) \
            appKitX=\(appKitRect.origin.x, privacy: .public) appKitY=\(appKitRect.origin.y, privacy: .public) \
            width=\(appKitRect.width, privacy: .public) height=\(appKitRect.height, privacy: .public)
            """
        )
        return appKitRect
    }

    private static func logAndConvert(
        _ rect: CGRect,
        context: ApplicationContext,
        source: String,
        strategy: String
    ) -> CGRect {
        let appKitRect = convertAccessibilityBoundsToAppKit(rect)
        SpeechyLog.permissions.info(
            """
            Text cursor bounds app=\(context.description, privacy: .public) source=\(source, privacy: .public) \
            strategy=\(strategy, privacy: .public) axX=\(rect.origin.x, privacy: .public) axY=\(rect.origin.y, privacy: .public) \
            appKitX=\(appKitRect.origin.x, privacy: .public) appKitY=\(appKitRect.origin.y, privacy: .public) \
            width=\(appKitRect.width, privacy: .public) height=\(appKitRect.height, privacy: .public)
            """
        )
        return appKitRect
    }

    private static func convertAccessibilityBoundsToAppKit(_ rect: CGRect) -> CGRect {
        for screen in NSScreen.screens {
            let converted = CGRect(
                x: rect.origin.x,
                y: screen.frame.maxY - rect.maxY,
                width: rect.width,
                height: rect.height
            )

            if screen.frame.insetBy(dx: -80, dy: -80).intersects(converted) {
                return converted
            }
        }

        guard let mainScreen = NSScreen.main else { return rect }
        return CGRect(
            x: rect.origin.x,
            y: mainScreen.frame.maxY - rect.maxY,
            width: rect.width,
            height: rect.height
        )
    }

    private static func attributeElement(_ attribute: String, from element: AXUIElement) -> AXUIElement? {
        var value: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        guard status == .success, let value, CFGetTypeID(value) == AXUIElementGetTypeID() else {
            return nil
        }

        return (value as! AXUIElement)
    }

    private static func attributeBool(_ attribute: String, from element: AXUIElement) -> Bool? {
        var value: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        guard status == .success, let value, CFGetTypeID(value) == CFBooleanGetTypeID() else {
            return nil
        }

        return CFBooleanGetValue((value as! CFBoolean))
    }

    private static func attributeString(_ attribute: String, from element: AXUIElement) -> String? {
        var value: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        guard status == .success, let value else { return nil }
        return value as? String
    }

    private static func attributeArray(_ attribute: String, from element: AXUIElement) -> [AXUIElement] {
        var value: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        guard status == .success, let value, CFGetTypeID(value) == CFArrayGetTypeID() else {
            return []
        }

        return value as! [AXUIElement]
    }

    private static func elementFrame(_ element: AXUIElement) -> CGRect? {
        var position = CGPoint.zero
        var size = CGSize.zero

        guard
            let positionValue = attributeAXValue(kAXPositionAttribute, from: element),
            AXValueGetValue(positionValue, .cgPoint, &position),
            let sizeValue = attributeAXValue(kAXSizeAttribute, from: element),
            AXValueGetValue(sizeValue, .cgSize, &size)
        else {
            return nil
        }

        return CGRect(origin: position, size: size)
    }

    private static func attributeAXValue(_ attribute: String, from element: AXUIElement) -> AXValue? {
        var value: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        guard status == .success, let value, CFGetTypeID(value) == AXValueGetTypeID() else {
            return nil
        }

        return (value as! AXValue)
    }

    private static func axRange(location: CFIndex, length: CFIndex) -> AXValue? {
        var range = CFRange(location: location, length: length)
        return AXValueCreate(.cfRange, &range)
    }

    private static func append(_ element: AXUIElement, source: String, to candidates: inout [ElementCandidate]) {
        guard !candidates.contains(where: { CFEqual($0.element, element) }) else {
            return
        }

        candidates.append(ElementCandidate(element: element, source: source))
    }

    private static func focusedDescendant(in roots: [AXUIElement], maxDepth: Int, maxVisited: Int) -> AXUIElement? {
        var visited: [AXUIElement] = []

        func search(_ element: AXUIElement, depth: Int) -> AXUIElement? {
            guard
                depth <= maxDepth,
                visited.count < maxVisited,
                !visited.contains(where: { CFEqual($0, element) })
            else {
                return nil
            }

            visited.append(element)

            if attributeBool(kAXFocusedAttribute, from: element) == true {
                return element
            }

            for child in attributeArray(kAXChildrenAttribute, from: element).prefix(40) {
                if let focused = search(child, depth: depth + 1) {
                    return focused
                }
            }

            return nil
        }

        for root in roots {
            if let focused = search(root, depth: 0) {
                return focused
            }
        }

        return nil
    }

    private static func roleDescription(of element: AXUIElement) -> String {
        let role = attributeString(kAXRoleAttribute, from: element) ?? "unknown"
        guard let subrole = attributeString(kAXSubroleAttribute, from: element) else {
            return role
        }

        return "\(role)/\(subrole)"
    }

    private static func frontmostApplicationContext() -> ApplicationContext {
        guard let app = NSWorkspace.shared.frontmostApplication else {
            return ApplicationContext(processIdentifier: nil, bundleIdentifier: nil, localizedName: nil)
        }

        return ApplicationContext(
            processIdentifier: app.processIdentifier,
            bundleIdentifier: app.bundleIdentifier,
            localizedName: app.localizedName
        )
    }
}

private struct ElementCandidate {
    let element: AXUIElement
    let source: String
}

private struct SelectedTextRange {
    let value: AXValue
    let range: CFRange
}

private struct BoundsLookup {
    let status: AXError
    let value: AXValue?
}

private struct ApplicationContext {
    let processIdentifier: pid_t?
    let bundleIdentifier: String?
    let localizedName: String?

    var description: String {
        let name = localizedName ?? "unknown"
        let bundle = bundleIdentifier ?? "unknown"

        if let processIdentifier {
            return "\(name) pid=\(processIdentifier) bundle=\(bundle)"
        }

        return "\(name) pid=unknown bundle=\(bundle)"
    }
}

private extension CGRect {
    var isFinite: Bool {
        origin.x.isFinite && origin.y.isFinite && width.isFinite && height.isFinite
    }
}
