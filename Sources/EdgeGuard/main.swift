import AppKit
import ApplicationServices
import ServiceManagement

private struct WindowGeometry {
    let x: CGFloat
    let y: CGFloat
    let width: CGFloat
    let height: CGFloat
}

private func axPoint(_ element: AXUIElement, _ attribute: CFString) -> CGPoint? {
    var raw: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, attribute, &raw) == .success,
          let raw,
          CFGetTypeID(raw) == AXValueGetTypeID() else { return nil }
    let value = unsafeBitCast(raw, to: AXValue.self)
    guard AXValueGetType(value) == .cgPoint else { return nil }
    var point = CGPoint.zero
    return AXValueGetValue(value, .cgPoint, &point) ? point : nil
}

private func axSize(_ element: AXUIElement, _ attribute: CFString) -> CGSize? {
    var raw: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, attribute, &raw) == .success,
          let raw,
          CFGetTypeID(raw) == AXValueGetTypeID() else { return nil }
    let value = unsafeBitCast(raw, to: AXValue.self)
    guard AXValueGetType(value) == .cgSize else { return nil }
    var size = CGSize.zero
    return AXValueGetValue(value, .cgSize, &size) ? size : nil
}

private func geometry(of window: AXUIElement) -> WindowGeometry? {
    guard let point = axPoint(window, kAXPositionAttribute as CFString),
          let size = axSize(window, kAXSizeAttribute as CFString) else { return nil }
    return WindowGeometry(x: point.x, y: point.y, width: size.width, height: size.height)
}

private func role(of element: AXUIElement) -> String? {
    var raw: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &raw) == .success else { return nil }
    return raw as? String
}

// A hit test must retain the original element, not just its AXWindow.
// Windows with custom tab bars often expose their controls as descendants
// of the window in the same area as the native title bar.
private let noninteractiveDragContainers: Set<String> = ["AXTitleBar", "AXGroup", "AXSplitGroup", "AXToolbar"]

private func isWindowDragRolePath(_ roles: [String]) -> Bool {
    guard roles.last == "AXWindow", roles.count <= 10 else { return false }
    if roles == ["AXStaticText", "AXTitleBar", "AXWindow"] || roles == ["AXStaticText", "AXWindow"] { return true }
    // A custom/unified title region may be a chain of noninteractive
    // containers. Interactive or unknown roles anywhere reject the drag.
    return roles.dropLast().allSatisfy { noninteractiveDragContainers.contains($0) }
}

// Opaque native provider groups are ambiguous. Never capture them until
// the original window is observed moving without resizing.
private func isObservedWindowDragRolePath(_ roles: [String]) -> Bool {
    guard roles.last == "AXWindow", roles.count <= 10,
          roles.contains(where: { $0 == "AXOpaqueProviderGroup" || $0 == "AXScrollArea" }) else { return false }
    return roles.dropLast().allSatisfy {
        noninteractiveDragContainers.contains($0) || $0 == "AXOpaqueProviderGroup" || $0 == "AXScrollArea"
    }
}

// Geometry of descendants of the original hit, not of the whole app.
// A container is eligible only when no interactive or unknown child
// occupies the exact point. Fail open if accessibility data is ambiguous.
private func hasObstructingChild(at point: CGPoint, in element: AXUIElement,
                                 depth: Int = 0, budget: inout Int) -> Bool {
    guard depth < 8, budget > 0 else { return true }
    var raw: CFTypeRef?
    let result = AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &raw)
    if result == .noValue { return false }
    guard result == .success, let children = raw as? [AXUIElement] else { return true }
    for child in children {
        budget -= 1
        guard budget >= 0, let childRole = role(of: child),
              let position = axPoint(child, kAXPositionAttribute as CFString),
              let size = axSize(child, kAXSizeAttribute as CFString) else { return true }
        guard CGRect(origin: position, size: size).contains(point) else { continue }
        if noninteractiveDragContainers.contains(childRole) {
            if hasObstructingChild(at: point, in: child, depth: depth + 1, budget: &budget) { return true }
        } else {
            return true
        }
    }
    return false
}

// Browser accessibility hit testing can return a generic sibling group
// instead of the tab actually under the pointer. Cross-check tab controls
// in the containing window's native accessibility tree. No titles or values
// are read. This is limited to browser window chrome, never web content.
private let browserBundleIDs: Set<String> = [
    "com.google.Chrome", "com.google.Chrome.beta", "com.google.Chrome.dev",
    "com.microsoft.edgemac", "com.microsoft.edgemac.Beta",
    "com.apple.Safari", "com.apple.SafariTechnologyPreview",
    "org.mozilla.firefox", "com.brave.Browser", "com.operasoftware.Opera"
]

private func isBrowserWindow(_ window: AXUIElement) -> Bool {
    var pid: pid_t = 0
    guard AXUIElementGetPid(window, &pid) == .success,
          let bundleID = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier else { return false }
    return browserBundleIDs.contains(bundleID)
}

private enum BrowserTabHit {
    case clear, blocked, uncertain
}

private func browserTabHit(at point: CGPoint, in element: AXUIElement,
                           insideTabGroup: Bool = false, depth: Int = 0,
                           budget: inout Int) -> BrowserTabHit {
    guard depth < 12, budget > 0 else { return .uncertain }
    budget -= 1
    guard let elementRole = role(of: element) else { return insideTabGroup ? .uncertain : .clear }
    if elementRole == "AXWebArea" || elementRole == "AXScrollArea" || elementRole == "AXMenu" {
        return .clear
    }
    let insideTabs = insideTabGroup || elementRole == "AXTabGroup" || elementRole == "AXOpaqueProviderGroup"
    let rect: CGRect? = {
        guard let position = axPoint(element, kAXPositionAttribute as CFString),
              let size = axSize(element, kAXSizeAttribute as CFString) else { return nil }
        return CGRect(origin: position, size: size)
    }()
    if let rect, !rect.isEmpty, !rect.contains(point) { return .clear }

    let tabControl = elementRole == "AXTab" || (insideTabs &&
        ["AXRadioButton", "AXButton", "AXPopUpButton", "AXMenuButton", "AXCheckBox"].contains(elementRole))
    if tabControl {
        guard let rect, !rect.isEmpty else { return .uncertain }
        return rect.contains(point) ? .blocked : .clear
    }

    // Only traverse native containers and tab groups, never controls/web data.
    guard elementRole == "AXWindow" || insideTabs || noninteractiveDragContainers.contains(elementRole)
        else { return .clear }

    var raw: CFTypeRef?
    let childResult = AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &raw)
    if childResult == .noValue { return .clear }
    guard childResult == .success, let children = raw as? [AXUIElement] else {
        return insideTabs ? .uncertain : .clear
    }
    var uncertain = false
    for child in children {
        switch browserTabHit(at: point, in: child, insideTabGroup: insideTabs,
                             depth: depth + 1, budget: &budget) {
        case .blocked: return .blocked
        case .uncertain: uncertain = true
        case .clear: break
        }
    }
    return uncertain ? .uncertain : .clear
}

private struct WindowDragHit {
    let window: AXUIElement
    let originalHit: AXUIElement
    let roles: [String]
    let needsObservedMovement: Bool
}

private func windowDragHit(at point: CGPoint, diagnostic: ((String) -> Void)? = nil) -> WindowDragHit? {
    let system = AXUIElementCreateSystemWide()
    var hit: AXUIElement?
    let hitResult = AXUIElementCopyElementAtPosition(system, Float(point.x), Float(point.y), &hit)
    guard hitResult == .success, let originalHit = hit else {
        diagnostic?("hitError:\(hitResult.rawValue)")
        return nil
    }

    var current = originalHit
    var roles: [String] = []
    for _ in 0..<16 {
        guard let currentRole = role(of: current) else {
            diagnostic?("roleUnavailable")
            return nil
        }
        roles.append(currentRole)
        if currentRole == "AXWindow" {
            let accepted = isWindowDragRolePath(roles)
            let observe = isObservedWindowDragRolePath(roles)
            if let diagnostic {
                // Only standard role identifiers; never read title, value,
                // description, app identity, coordinates or control text.
                let safeRoles = roles.map { role in
                    role.range(of: #"^AX[A-Za-z0-9]{1,40}$"#, options: .regularExpression) != nil ? role : "OtherRole"
                }
                diagnostic((accepted ? "accepted:" : observe ? "observe:" : "rejected:") + safeRoles.joined(separator: ">"))
            }
            guard accepted || observe else { return nil }
            return WindowDragHit(window: current, originalHit: originalHit, roles: roles,
                                 needsObservedMovement: observe)
        }
        // Interactive controls, toolbars, groups, web content, tabs and
        // unknown AX roles are never captured, even at the window top.
        guard diagnostic != nil || noninteractiveDragContainers.contains(currentRole)
                || currentRole == "AXStaticText" || currentRole == "AXOpaqueProviderGroup" || currentRole == "AXScrollArea" else { return nil }
        var parentRaw: CFTypeRef?
        guard AXUIElementCopyAttributeValue(current, kAXParentAttribute as CFString, &parentRaw) == .success,
              let parentRaw, CFGetTypeID(parentRaw) == AXUIElementGetTypeID() else {
            diagnostic?("parentUnavailable")
            // A safe partial role chain can expose its original window
            // through AXWindow. Never use it for a tab/control/content role;
            // and avoid immediate interception when ancestry is incomplete.
            let provisional = roles + ["AXWindow"]
            guard isWindowDragRolePath(provisional) || isObservedWindowDragRolePath(provisional) else { return nil }
            var fallback: CFTypeRef?
            guard AXUIElementCopyAttributeValue(originalHit, kAXWindowAttribute as CFString, &fallback) == .success,
                  let fallback, CFGetTypeID(fallback) == AXUIElementGetTypeID() else { return nil }
            let window = unsafeBitCast(fallback, to: AXUIElement.self)
            guard role(of: window) == "AXWindow" else { return nil }
            diagnostic?("windowAttributeObserveFallback")
            return WindowDragHit(window: window, originalHit: originalHit, roles: provisional,
                                 needsObservedMovement: true)
        }
        current = unsafeBitCast(parentRaw, to: AXUIElement.self)
    }
    return nil
}

// AX hit testing can "see through" custom title bars, including native
// system windows. Resolve the topmost normal WindowServer frame independently
// of the accessibility hit before choosing a drag target.
private struct VisibleWindowIdentity {
    let pid: pid_t
    let frame: CGRect
}

private func sameVisibleWindow(_ candidate: VisibleWindowIdentity,
                               _ front: VisibleWindowIdentity,
                               tolerance: CGFloat = 3) -> Bool {
    candidate.pid == front.pid &&
        abs(candidate.frame.minX - front.frame.minX) <= tolerance &&
        abs(candidate.frame.minY - front.frame.minY) <= tolerance &&
        abs(candidate.frame.width - front.frame.width) <= tolerance &&
        abs(candidate.frame.height - front.frame.height) <= tolerance
}

private func visibleIdentity(of window: AXUIElement) -> VisibleWindowIdentity? {
    var pid: pid_t = 0
    guard AXUIElementGetPid(window, &pid) == .success,
          let g = geometry(of: window) else { return nil }
    return VisibleWindowIdentity(pid: pid,
                                 frame: CGRect(x: g.x, y: g.y, width: g.width, height: g.height))
}

private func frontmostNormalWindow(at point: CGPoint) -> VisibleWindowIdentity? {
    guard AXIsProcessTrusted(),
          let rows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                              kCGNullWindowID) as? [[String: Any]] else { return nil }
    for row in rows {
        guard (row[kCGWindowLayer as String] as? NSNumber)?.intValue == 0,
              let pid = (row[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value,
              let rawBounds = row[kCGWindowBounds as String] as? [String: CGFloat],
              let x = rawBounds["X"], let y = rawBounds["Y"],
              let w = rawBounds["Width"], let h = rawBounds["Height"],
              w > 0, h > 0 else { continue }
        if let alpha = row[kCGWindowAlpha as String] as? NSNumber, alpha.doubleValue <= 0 { continue }
        let frame = CGRect(x: x, y: y, width: w, height: h)
        if frame.contains(point) { return VisibleWindowIdentity(pid: pid, frame: frame) }
    }
    return nil
}

// Choose exactly the topmost normal window; never fall through to another
// process or another window from the same app. Browser tabs retain their
// strict AX hit path. Other ambiguous hits require observed real movement.
private func observedCustomWindow(_ front: VisibleWindowIdentity,
                                  diagnostic: ((String) -> Void)? = nil) -> WindowDragHit? {
    guard front.pid != ProcessInfo.processInfo.processIdentifier else { return nil }
    if let id = NSRunningApplication(processIdentifier: front.pid)?.bundleIdentifier,
       browserBundleIDs.contains(id) { return nil }
    let app = AXUIElementCreateApplication(front.pid)
    guard AXUIElementSetMessagingTimeout(app, 0.06) == .success else { return nil }
    var raw: CFTypeRef?
    guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &raw) == .success,
          let windows = raw as? [AXUIElement] else { return nil }
    let matches = windows.prefix(32).filter { window in
        guard AXUIElementSetMessagingTimeout(window, 0.04) == .success,
              role(of: window) == "AXWindow",
              let identity = visibleIdentity(of: window) else { return false }
        return sameVisibleWindow(identity, front)
    }
    guard matches.count == 1, let window = matches.first,
          !isBrowserWindow(window) else { diagnostic?("fallbackNoUniqueWindow"); return nil }
    diagnostic?("fallbackMatchedWindow")
    return WindowDragHit(window: window, originalHit: window,
                         roles: ["AXWindow"], needsObservedMovement: true)
}

private func verifiedWindowDragHit(at point: CGPoint,
                                   diagnostic: ((String) -> Void)? = nil) -> WindowDragHit? {
    let front = frontmostNormalWindow(at: point)
    let hit = windowDragHit(at: point, diagnostic: diagnostic)
    // If window-server information is unavailable, preserve the strict
    // accessibility hit path rather than disabling all normal title bars.
    guard let front else { return hit }
    if let hit, let identity = visibleIdentity(of: hit.window),
       sameVisibleWindow(identity, front) { return hit }
    if hit != nil { diagnostic?("hitBehindVisibleWindow") }
    return observedCustomWindow(front, diagnostic: diagnostic)
}

private func observedMotionTracksPointer(initial: WindowGeometry, current: WindowGeometry,
                                         start: CGPoint, cursor: CGPoint) -> Bool {
    guard sameWindowSize(initial, current), movedWindow(initial, current) else { return false }
    let dx = current.x - initial.x, dy = current.y - initial.y
    let px = cursor.x - start.x, py = cursor.y - start.y
    let windowTravel = hypot(dx, dy), pointerTravel = hypot(px, py)
    guard pointerTravel >= 2, windowTravel >= 1 else { return false }
    // Require the same direction and a displacement plausibly belonging
    // to this drag, tolerating asynchronous application geometry updates.
    return dx * px + dy * py > 0 && windowTravel <= pointerTravel + 24
}

private func cgFrame(for screen: NSScreen, visible: Bool) -> CGRect {
    let source = visible ? screen.visibleFrame : screen.frame
    let primaryTop = NSScreen.screens.first?.frame.maxY ?? NSScreen.main?.frame.maxY ?? source.maxY
    return CGRect(x: source.minX,
                  y: primaryTop - source.maxY,
                  width: source.width,
                  height: source.height)
}

private func screen(containing point: CGPoint) -> NSScreen? {
    NSScreen.screens.first { cgFrame(for: $0, visible: false).contains(point) }
}

private func clampedDragLocation(startCursor: CGPoint,
                                 window: WindowGeometry,
                                 bounds: CGRect,
                                 proposed: CGPoint) -> CGPoint {
    var result = proposed
    if window.width <= bounds.width {
        // If the window already extends beyond a wall, don't pull it back
        // on mouse-down. Allow recovery inward but prevent further escape.
        let minimum = startCursor.x + min(bounds.minX, window.x) - window.x
        let maximum = startCursor.x + max(bounds.maxX, window.x + window.width) - window.x - window.width
        result.x = max(minimum, min(result.x, maximum))
    }
    if window.height <= bounds.height {
        // The menu-bar/top edge is macOS's responsibility.
        // EdgeGuard only adds a bottom wall.
        let maximum = startCursor.y + max(bounds.maxY, window.y + window.height) - window.y - window.height
        result.y = min(result.y, maximum)
    }
    return result
}

// Quartz stores an event's absolute location and its relative motion
// independently. Keep both consistent when the wall clips movement.
// The correction is incremental: once held at the wall, repeated motion
// beyond it must not produce a relative drag in the blocked direction.
private func correctedDragDelta(rawDelta: CGPoint,
                                previousRaw: CGPoint,
                                previousDelivered: CGPoint,
                                raw: CGPoint,
                                delivered: CGPoint) -> CGPoint {
    // When an axis is clipped, derive that relative field from the actual
    // delivered positions, even if the hardware delta and raw cursor
    // displacement differ (e.g. a single high-speed event at the edge).
    let clippedX = delivered.x != raw.x || previousDelivered.x != previousRaw.x
    let clippedY = delivered.y != raw.y || previousDelivered.y != previousRaw.y
    return CGPoint(x: clippedX ? delivered.x - previousDelivered.x : rawDelta.x,
                   y: clippedY ? delivered.y - previousDelivered.y : rawDelta.y)
}

private func sameWindowSize(_ a: WindowGeometry, _ b: WindowGeometry) -> Bool {
    abs(a.width - b.width) < 0.5 && abs(a.height - b.height) < 0.5
}

private func movedWindow(_ a: WindowGeometry, _ b: WindowGeometry) -> Bool {
    abs(a.x - b.x) >= 0.5 || abs(a.y - b.y) >= 0.5
}

private func fitsProtectedEdges(_ window: WindowGeometry, _ bounds: CGRect) -> Bool {
    let horizontal = window.width > bounds.width ||
        (window.x >= bounds.minX && window.x + window.width <= bounds.maxX)
    let bottom = window.height > bounds.height || window.y + window.height <= bounds.maxY
    return horizontal && bottom
}

// Offset measured from the same original window and the last event
// actually delivered, not from raw hardware deltas.
private func measuredDragOffset(window: WindowGeometry, cursor: CGPoint) -> CGPoint {
    CGPoint(x: cursor.x - window.x, y: cursor.y - window.y)
}

private struct WallIntent {
    var left = false
    var right = false
    var bottom = false

    init(raw: CGPoint, delivered: CGPoint) {
        left = raw.x < delivered.x
        right = raw.x > delivered.x
        bottom = raw.y > delivered.y
    }
}

private func retainedWallIntent(previous: WallIntent, raw: CGPoint,
                                constrained: CGPoint, start: CGPoint,
                                window: WindowGeometry, bounds: CGRect) -> WallIntent {
    var next = WallIntent(raw: raw, delivered: constrained)
    let low = start.x + min(bounds.minX, window.x) - window.x
    let high = start.x + max(bounds.maxX, window.x + window.width) - window.x - window.width
    let bottom = start.y + max(bounds.maxY, window.y + window.height) - window.y - window.height
    if window.width <= bounds.width {
        if previous.left && raw.x <= low + 2 { next.left = true }
        if previous.right && raw.x >= high - 2 { next.right = true }
        if abs(low-high) < 0.5 {
            if next.left { next.right = false }
        }
    }
    if window.height <= bounds.height && previous.bottom && raw.y >= bottom - 2 {
        next.bottom = true
    }
    return next
}

private func releaseCorrection(initial: WindowGeometry, actual: WindowGeometry,
                               bounds: CGRect, intent: WallIntent,
                               residualTolerance: CGFloat = 12) -> CGPoint? {
    guard sameWindowSize(initial, actual), movedWindow(initial, actual),
          !bounds.isEmpty else { return nil }
    var target = CGPoint(x: actual.x, y: actual.y)
    // Only correct a residual gap when there was a real wall-bound drag.
    // This is a tolerance for deciding whether to correct, not an offset.
    if actual.width <= bounds.width {
        let minX = bounds.minX
        let maxX = bounds.maxX - actual.width
        if actual.x < minX {
            // An already-outside window moving inward is allowed to recover
            // naturally rather than being yanked back unexpectedly.
            if initial.x >= minX || actual.x < initial.x || intent.left { target.x = minX }
        } else if actual.x > maxX {
            if initial.x <= maxX || actual.x > initial.x || intent.right { target.x = maxX }
        } else if intent.left && actual.x - minX <= residualTolerance {
            target.x = minX
        } else if intent.right && maxX - actual.x <= residualTolerance {
            target.x = maxX
        }
    }
    if actual.height <= bounds.height {
        let maxY = bounds.maxY - actual.height
        if actual.y > maxY {
            if initial.y <= maxY || actual.y > initial.y || intent.bottom { target.y = maxY }
        } else if intent.bottom && maxY - actual.y <= residualTolerance {
            target.y = maxY
        }
    }
    // No top correction, no size change, and no redundant AX write.
    return target == CGPoint(x: actual.x, y: actual.y) ? nil : target
}

private func isFullscreenWindow(_ window: AXUIElement) -> Bool {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(window, "AXFullScreen" as CFString, &value) == .success
        else { return false }
    return (value as? Bool) == true
}

private struct ReleaseCandidate {
    let window: AXUIElement
    let initial: WindowGeometry
    let startCursor: CGPoint
    let bounds: CGRect
    var intent: WallIntent
    var requiresPointerCorrelation = false
    var confirmedCustomMove = false
    var lastRawCursor: CGPoint = .zero
}

// A snapshot is acknowledged only after its side effect succeeds. In normal
// operation repeated permission checks do not recreate unchanged menus or
// write unchanged health status. Diagnostic mode can explicitly force refresh.
private struct RefreshGate<State: Equatable> {
    private var last: State?
    func needsRefresh(_ state: State, force: Bool = false) -> Bool {
        force || last != state
    }
    mutating func didRefresh(_ state: State) { last = state }
}

private struct HealthSnapshot: Equatable {
    let accessibilityGranted: Bool
    let eventTapActive: Bool
}

private struct MenuSnapshot: Equatable {
    let enabled: Bool
    let health: HealthSnapshot
    let startup: SMAppService.Status
}

private func runSelfTests() -> Bool {
    let window = WindowGeometry(x: 100, y: 80, width: 400, height: 300)
    let cursor = CGPoint(x: 150, y: 100)
    let bounds = CGRect(x: 0, y: 24, width: 1000, height: 700)
    let cases: [(String, CGPoint, CGPoint)] = [
        ("inside", CGPoint(x: 250, y: 200), CGPoint(x: 250, y: 200)),
        ("left wall", CGPoint(x: -1000, y: 200), CGPoint(x: 50, y: 200)),
        ("right wall", CGPoint(x: 2000, y: 200), CGPoint(x: 650, y: 200)),
        ("top passes through", CGPoint(x: 250, y: -1000), CGPoint(x: 250, y: -1000)),
        ("top-right only horizontal wall", CGPoint(x: 2000, y: -1000), CGPoint(x: 650, y: -1000)),
        ("bottom wall", CGPoint(x: 250, y: 2000), CGPoint(x: 250, y: 444)),
        ("corner", CGPoint(x: 2000, y: 2000), CGPoint(x: 650, y: 444))
    ]
    var passed = true
    for (name, proposed, expected) in cases {
        let actual = clampedDragLocation(startCursor: cursor, window: window, bounds: bounds, proposed: proposed)
        let ok = abs(actual.x - expected.x) < 0.001 && abs(actual.y - expected.y) < 0.001
        print("[\(ok ? "PASS" : "FAIL")] \(name): \(actual.x), \(actual.y)")
        passed = passed && ok
    }
    let fullWidthWindow = WindowGeometry(x: bounds.minX, y: 100, width: bounds.width, height: 400)
    let fullWidthCursor = CGPoint(x: 500, y: 120)
    let fullWidthResult = clampedDragLocation(startCursor: fullWidthCursor, window: fullWidthWindow,
                                             bounds: bounds, proposed: CGPoint(x: 900, y: 170))
    let fullWidthOK = fullWidthResult == CGPoint(x: 500, y: 170)
    print("[\(fullWidthOK ? "PASS" : "FAIL")] full-width window wall")
    passed = passed && fullWidthOK

    let sidecarBounds = CGRect(x: -1200, y: -100, width: 1200, height: 780)
    let sidecarWindow = WindowGeometry(x: -1000, y: 0, width: 400, height: 300)
    let sidecarCursor = CGPoint(x: -900, y: 20)
    let sidecarResult = clampedDragLocation(startCursor: sidecarCursor, window: sidecarWindow,
                                           bounds: sidecarBounds, proposed: CGPoint(x: -1600, y: 900))
    let sidecarOK = sidecarResult == CGPoint(x: -1100, y: 400)
    print("[\(sidecarOK ? "PASS" : "FAIL")] negative-origin display wall")
    passed = passed && sidecarOK
    let sidecarTop = clampedDragLocation(startCursor: sidecarCursor, window: sidecarWindow,
                                        bounds: sidecarBounds, proposed: CGPoint(x: -900, y: -500))
    let sidecarTopOK = sidecarTop == CGPoint(x: -900, y: -500)
    print("[\(sidecarTopOK ? "PASS" : "FAIL")] negative-origin display top unchanged")
    passed = passed && sidecarTopOK

    let deltaCases: [(String, CGPoint, CGPoint, CGPoint, CGPoint, CGPoint, CGPoint)] = [
        ("normal motion", CGPoint(x: 10,y: 5), CGPoint(x: 0,y: 0), CGPoint(x: 0,y: 0), CGPoint(x: 10,y: 5), CGPoint(x: 10,y: 5), CGPoint(x: 10,y: 5)),
        ("first right-wall event", CGPoint(x: 50,y: 5), CGPoint(x: 620,y: 100), CGPoint(x: 620,y: 100), CGPoint(x: 670,y: 105), CGPoint(x: 650,y: 105), CGPoint(x: 30,y: 5)),
        ("hold right wall", CGPoint(x: 20,y: 0), CGPoint(x: 670,y: 105), CGPoint(x: 650,y: 105), CGPoint(x: 690,y: 105), CGPoint(x: 650,y: 105), CGPoint(x: 0,y: 0)),
        ("return while still beyond wall", CGPoint(x: -20,y: 0), CGPoint(x: 690,y: 105), CGPoint(x: 650,y: 105), CGPoint(x: 670,y: 105), CGPoint(x: 650,y: 105), CGPoint(x: 0,y: 0)),
        ("reenter from wall", CGPoint(x: -30,y: 0), CGPoint(x: 670,y: 105), CGPoint(x: 650,y: 105), CGPoint(x: 640,y: 105), CGPoint(x: 640,y: 105), CGPoint(x: -10,y: 0)),
        ("top-left event: only horizontal correction", CGPoint(x: -50,y: -40), CGPoint(x: 70,y: 70), CGPoint(x: 70,y: 70), CGPoint(x: 20,y: 30), CGPoint(x: 50,y: 30), CGPoint(x: -20,y: -40)),
        ("unrestricted top delta unchanged", CGPoint(x: 0,y: -80), CGPoint(x: 300,y: 80), CGPoint(x: 300,y: 80), CGPoint(x: 300,y: 0), CGPoint(x: 300,y: 0), CGPoint(x: 0,y: -80)),
        ("first bottom wall event", CGPoint(x: 0,y: 80), CGPoint(x: 300,y: 400), CGPoint(x: 300,y: 400), CGPoint(x: 300,y: 480), CGPoint(x: 300,y: 444), CGPoint(x: 0,y: 44))
    ]
    for (name, delta, previousRaw, previousDelivered, raw, delivered, expected) in deltaCases {
        let actual = correctedDragDelta(rawDelta: delta, previousRaw: previousRaw,
                                        previousDelivered: previousDelivered, raw: raw, delivered: delivered)
        let ok = actual == expected
        print("[\(ok ? "PASS" : "FAIL")] \(name): \(actual.x), \(actual.y)")
        passed = passed && ok
    }

    let clippedStart = WindowGeometry(x: -10, y: 80, width: 400, height: 300)
    let clippedCursor = CGPoint(x: 40, y: 100)
    let clippedRemain = clampedDragLocation(startCursor: clippedCursor, window: clippedStart,
                                            bounds: bounds, proposed: CGPoint(x: -500, y: 200))
    let clippedRecover = clampedDragLocation(startCursor: clippedCursor, window: clippedStart,
                                             bounds: bounds, proposed: CGPoint(x: 65, y: 200))
    let clippedOK = clippedRemain == CGPoint(x: 40, y: 200) && clippedRecover == CGPoint(x: 65, y: 200)
    print("[\(clippedOK ? "PASS" : "FAIL")] partially offscreen start recovers without snapback")
    passed = passed && clippedOK
    let fastDelta = correctedDragDelta(rawDelta: CGPoint(x: 9999, y: 5),
                                       previousRaw: CGPoint(x: 620, y: 100),
                                       previousDelivered: CGPoint(x: 620, y: 100),
                                       raw: CGPoint(x: 670, y: 105), delivered: CGPoint(x: 650, y: 105))
    let fastOK = fastDelta == CGPoint(x: 30, y: 5)
    print("[\(fastOK ? "PASS" : "FAIL")] high-speed delta cannot overshoot wall")
    passed = passed && fastOK
    let measuredFrame = WindowGeometry(x: 180, y: 100, width: 400, height: 300)
    let measuredAnchor = CGPoint(x: 240, y: 120)
    let measuredResult = clampedDragLocation(startCursor: measuredAnchor, window: measuredFrame,
                                             bounds: bounds, proposed: CGPoint(x: 2000, y: 200))
    let measuredOK = measuredResult == CGPoint(x: 660, y: 200)
        && sameWindowSize(window, measuredFrame) && movedWindow(window, measuredFrame)
        && fitsProtectedEdges(measuredFrame, bounds)
        && measuredDragOffset(window: measuredFrame, cursor: measuredAnchor) == CGPoint(x: 60, y: 20)
    print("[\(measuredOK ? "PASS" : "FAIL")] measured window anchor exact right wall")
    passed = passed && measuredOK
    let observedRoleCases = [
        (["AXOpaqueProviderGroup", "AXWindow"], true),
        (["AXGroup", "AXOpaqueProviderGroup", "AXWindow"], true),
        (["AXRadioButton", "AXOpaqueProviderGroup", "AXWindow"], false),
        (["AXTab", "AXOpaqueProviderGroup", "AXWindow"], false),
        (["AXUnknown", "AXWindow"], false),
        (["AXScrollArea", "AXGroup", "AXWindow"], true),
        (["AXScrollArea", "AXWebArea", "AXWindow"], false)
    ]
    for (roles, expected) in observedRoleCases {
        let ok = isObservedWindowDragRolePath(roles) == expected
        print("[\(ok ? "PASS" : "FAIL")] observed-only role path \(roles.joined(separator: ">"))")
        passed = passed && ok
    }

    let motionChecks: [(String, WindowGeometry, CGPoint, Bool)] = [
        ("custom title window follows pointer", WindowGeometry(x: 140,y: 100,width: 400,height: 300), CGPoint(x: 190,y: 120), true),
        ("custom title window stationary", WindowGeometry(x: 100,y: 100,width: 400,height: 300), CGPoint(x: 190,y: 120), false),
        ("custom title window resized", WindowGeometry(x: 140,y: 100,width: 450,height: 300), CGPoint(x: 190,y: 120), false),
        ("unrelated opposite move", WindowGeometry(x: 60,y: 100,width: 400,height: 300), CGPoint(x: 190,y: 120), false),
        ("unrelated excessive move", WindowGeometry(x: 400,y: 100,width: 400,height: 300), CGPoint(x: 190,y: 120), false)
    ]
    let motionOrigin = WindowGeometry(x: 100,y: 100,width: 400,height: 300)
    for (name, frame, cursor, expected) in motionChecks {
        let ok = observedMotionTracksPointer(initial: motionOrigin, current: frame,
                                            start: CGPoint(x: 150,y: 120), cursor: cursor) == expected
        print("[\(ok ? "PASS" : "FAIL")] \(name)")
        passed = passed && ok
    }

    let releaseBounds = CGRect(x: 0, y: 30, width: 1600, height: 890)
    let leftIntent = WallIntent(raw: CGPoint(x: -10, y: 0), delivered: CGPoint(x: 0, y: 0))
    let bottomIntent = WallIntent(raw: CGPoint(x: 0, y: 20), delivered: CGPoint(x: 0, y: 10))
    let noIntent = WallIntent(raw: .zero, delivered: .zero)
    let releaseCases: [(String, WindowGeometry, WindowGeometry, WallIntent, CGPoint?)] = [
        ("synthetic left and bottom overflow", WindowGeometry(x: 30,y: 200,width: 800,height: 600),
         WindowGeometry(x: -140,y: 500,width: 800,height: 600), noIntent, CGPoint(x: 0,y: 320)),
        ("synthetic residual left gap and bottom overflow", WindowGeometry(x: 150,y: 120,width: 1100,height: 750),
         WindowGeometry(x: 6,y: 173,width: 1100,height: 750), leftIntent, CGPoint(x: 0,y: 170)),
        ("synthetic full-height window bottom overflow", WindowGeometry(x: 850,y: 30,width: 650,height: 890),
         WindowGeometry(x: 920,y: 60,width: 650,height: 890), bottomIntent, CGPoint(x: 920,y: 30)),
        ("no window movement: tab reorder", WindowGeometry(x: 6,y: 173,width: 1100,height: 750),
         WindowGeometry(x: 6,y: 173,width: 1100,height: 750), leftIntent, nil),
        ("window resize never corrected", WindowGeometry(x: 20,y: 100,width: 400,height: 300),
         WindowGeometry(x: -10,y: 100,width: 450,height: 300), leftIntent, nil),
        ("top never corrected", WindowGeometry(x: 100,y: 80,width: 400,height: 300),
         WindowGeometry(x: 100,y: -80,width: 400,height: 300), noIntent, nil),
        ("near edge without wall intent", WindowGeometry(x: 100,y: 80,width: 400,height: 300),
         WindowGeometry(x: 7,y: 100,width: 400,height: 300), noIntent, nil),
        ("far inside despite wall intent", WindowGeometry(x: 100,y: 80,width: 400,height: 300),
         WindowGeometry(x: 60,y: 100,width: 400,height: 300), leftIntent, nil),
        ("already outside recovering inward", WindowGeometry(x: -30,y: 80,width: 400,height: 300),
         WindowGeometry(x: -10,y: 100,width: 400,height: 300), noIntent, nil),
        ("already outside moved farther out", WindowGeometry(x: -10,y: 80,width: 400,height: 300),
         WindowGeometry(x: -30,y: 100,width: 400,height: 300), noIntent, CGPoint(x: 0,y: 100))
    ]
    for (name, initial, actual, intent, expected) in releaseCases {
        let result = releaseCorrection(initial: initial, actual: actual, bounds: releaseBounds, intent: intent)
        let ok = result == expected
        print("[\(ok ? "PASS" : "FAIL")] release correction: \(name)")
        passed = passed && ok
    }

    let edgeStart = WindowGeometry(x: 100,y: 100,width: 400,height: 300)
    let edgeBox = CGRect(x: 0,y: 0,width: 1000,height: 800)
    let edgeCursor = CGPoint(x: 150,y: 120)
    let heldIntent = retainedWallIntent(previous: leftIntent, raw: CGPoint(x: 50,y: 120),
                                        constrained: CGPoint(x: 50,y: 120),
                                        start: edgeCursor, window: edgeStart, bounds: edgeBox)
    let backedAway = retainedWallIntent(previous: heldIntent, raw: CGPoint(x: 65,y: 120),
                                         constrained: CGPoint(x: 65,y: 120),
                                         start: edgeCursor, window: edgeStart, bounds: edgeBox)
    let gapTarget = releaseCorrection(initial: edgeStart,
                                      actual: WindowGeometry(x: 42,y: 100,width: 400,height: 300),
                                      bounds: edgeBox, intent: heldIntent, residualTolerance: 96)
    let noGapWhenBacked = releaseCorrection(initial: edgeStart,
                                            actual: WindowGeometry(x: 42,y: 100,width: 400,height: 300),
                                            bounds: edgeBox, intent: backedAway, residualTolerance: 96)
    let edgeChecks = [("retain left wall intent on equal clamped cursor", heldIntent.left),
                      ("release wall intent when moving inward", !backedAway.left),
                      ("confirmed custom-window residual gap closes", gapTarget == CGPoint(x: 0,y: 100)),
                      ("no snap after deliberately moving inward", noGapWhenBacked == nil)]
    for (name, ok) in edgeChecks {
        print("[\(ok ? "PASS" : "FAIL")] \(name)")
        passed = passed && ok
    }

    let roleCases: [(String, [String], Bool)] = [
        ("empty window hit", ["AXWindow"], true),
        ("native title bar", ["AXTitleBar", "AXWindow"], true),
        ("native title text", ["AXStaticText", "AXTitleBar", "AXWindow"], true),
        ("direct native title text", ["AXStaticText", "AXWindow"], true),
        ("Chrome tab radio button", ["AXRadioButton", "AXTabGroup", "AXWindow"], false),
        ("Safari tab", ["AXTab", "AXTabGroup", "AXWindow"], false),
        ("Edge tab button", ["AXButton", "AXGroup", "AXWindow"], false),
        ("tab strip", ["AXTabGroup", "AXWindow"], false),
        ("blank toolbar candidate", ["AXToolbar", "AXWindow"], true),
        ("address field", ["AXTextField", "AXToolbar", "AXWindow"], false),
        ("web text", ["AXStaticText", "AXWebArea", "AXWindow"], false),
        ("title bar control", ["AXButton", "AXTitleBar", "AXWindow"], false),
        ("plain group candidate", ["AXGroup", "AXWindow"], true),
        ("observed custom title container", ["AXGroup", "AXSplitGroup", "AXGroup", "AXWindow"], true),
        ("group in tab strip", ["AXGroup", "AXTabGroup", "AXWindow"], false),
        ("group in web content", ["AXGroup", "AXWebArea", "AXWindow"], false),
        ("group in tab", ["AXGroup", "AXTab", "AXGroup", "AXWindow"], false),
        ("missing parent", ["AXTitleBar"], false),
        ("unknown role", ["AXUnknown", "AXWindow"], false)
    ]
    for (name, roles, expected) in roleCases {
        let ok = isWindowDragRolePath(roles) == expected
        print("[\(ok ? "PASS" : "FAIL")] \(name)")
        passed = passed && ok
    }
    // Regression: the system accessibility hit can resolve to an app
    // behind the visible window, even when the mouse is within both.
    let mirrorFrame = CGRect(x: 984, y: 33, width: 432, height: 947)
    let front = VisibleWindowIdentity(pid: 1849, frame: mirrorFrame)
    let hitCases: [(String, VisibleWindowIdentity, Bool)] = [
        ("visible window matches AX frame", front, true),
        ("AX hit behind mirror", VisibleWindowIdentity(pid: 1787, frame: CGRect(x: 0, y: 33, width: 1728, height: 1008)), false),
        ("same-size window from different process", VisibleWindowIdentity(pid: 1787, frame: mirrorFrame), false),
        ("same process different window", VisibleWindowIdentity(pid: 1849, frame: mirrorFrame.offsetBy(dx: 50, dy: 0)), false),
        ("small AX geometry rounding", VisibleWindowIdentity(pid: 1849, frame: mirrorFrame.offsetBy(dx: 2, dy: -1)), true)
    ]
    for (name, hit, expected) in hitCases {
        let ok = sameVisibleWindow(hit, front) == expected
        print("[\(ok ? "PASS" : "FAIL")] \(name)")
        passed = passed && ok
    }
    var gate = RefreshGate<HealthSnapshot>()
    let allowed = HealthSnapshot(accessibilityGranted: true, eventTapActive: true)
    let unavailable = HealthSnapshot(accessibilityGranted: true, eventTapActive: false)
    let denied = HealthSnapshot(accessibilityGranted: false, eventTapActive: false)
    let initial = gate.needsRefresh(allowed)
    let retry = gate.needsRefresh(allowed) // failed write was not acknowledged
    gate.didRefresh(allowed)
    let unchanged = !gate.needsRefresh(allowed)
    let tapChanged = gate.needsRefresh(unavailable)
    let permissionChanged = gate.needsRefresh(denied)
    let diagnostics = gate.needsRefresh(allowed, force: true)
    var menuGate = RefreshGate<MenuSnapshot>()
    let menu = MenuSnapshot(enabled: true, health: allowed, startup: .enabled)
    menuGate.didRefresh(menu)
    let menuUnchanged = !menuGate.needsRefresh(menu)
    let pauseChanged = menuGate.needsRefresh(MenuSnapshot(enabled: false, health: allowed, startup: .enabled))
    let startupChanged = menuGate.needsRefresh(MenuSnapshot(enabled: true, health: allowed, startup: .notRegistered))
    let refreshCases = [
        ("initial status refresh", initial), ("failed write can retry", retry),
        ("unchanged status skips refresh", unchanged), ("event tap change refreshes", tapChanged),
        ("permission change refreshes", permissionChanged), ("diagnostics force refresh", diagnostics),
        ("unchanged menu skips rebuild", menuUnchanged), ("pause state refreshes menu", pauseChanged),
        ("login setting refreshes menu", startupChanged)
    ]
    for (name, ok) in refreshCases {
        print("[\(ok ? "PASS" : "FAIL")] \(name)")
        passed = passed && ok
    }
    return passed
}

private func eventCallback(proxy: CGEventTapProxy,
                           type: CGEventType,
                           event: CGEvent,
                           refcon: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    guard let refcon else { return Unmanaged.passUnretained(event) }
    let controller = Unmanaged<EdgeGuardController>.fromOpaque(refcon).takeUnretainedValue()
    return controller.handle(type: type, event: event)
}

final class EdgeGuardController: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var permissionTimer: Timer?
    private var accessibilityGranted = false
    private var eventTapActive = false
    private var enabled = true
    private var menuRefresh = RefreshGate<MenuSnapshot>()
    private var healthRefresh = RefreshGate<HealthSnapshot>()

    private var healthSnapshot: HealthSnapshot {
        HealthSnapshot(accessibilityGranted: accessibilityGranted, eventTapActive: eventTapActive)
    }
    private let diagnosticMode = CommandLine.arguments.contains("--diagnose-drags")
    private var dragDiagnostics: [String: Int] = [:]

    private func recordDiagnostic(_ key: String) {
        guard diagnosticMode else { return }
        // Bounded aggregate counters, no input event log.
        let safeKey = dragDiagnostics.count < 40 || dragDiagnostics[key] != nil ? key : "other"
        dragDiagnostics[safeKey, default: 0] += 1
    }

    private var draggedWindow: AXUIElement?
    private var startGeometry: WindowGeometry?
    private var startCursor = CGPoint.zero
    private var previousRawCursor = CGPoint.zero
    private var previousDeliveredCursor = CGPoint.zero
    private var visibleBounds = CGRect.zero
    private var bypassThisDrag = false
    private var waitingForRealMove = false
    private var releaseCandidate: ReleaseCandidate?
    private var dragGeneration: UInt64 = 0
    private var geometrySampleCount = 0
    private var lastGeometrySampleTime: TimeInterval = 0
    private var lastMeasuredOffset: CGPoint?
    private var lastSampledGeometry: WindowGeometry?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        configureDefaultLaunchAtLogin()
        makeStatusItem()
        refreshAccessibilityState(showExplanationOnce: true)
        permissionTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            self?.refreshAccessibilityState(showExplanationOnce: false)
        }
    }

    private func refreshAccessibilityState(showExplanationOnce: Bool) {
        let trusted = AXIsProcessTrusted()
        accessibilityGranted = trusted

        if trusted {
            if eventTap == nil { installEventTap() }
        } else {
            removeEventTap()
            let key = "didExplainAccessibilityPermission"
            if showExplanationOnce && !UserDefaults.standard.bool(forKey: key) {
                UserDefaults.standard.set(true, forKey: key)
                showPermissionAlert()
            }
        }
        rebuildMenu()
        writeHealthStatus()
    }

    private func removeEventTap() {
        if let eventTap { CGEvent.tapEnable(tap: eventTap, enable: false) }
        if let runLoopSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes) }
        runLoopSource = nil
        eventTap = nil
        eventTapActive = false
    }

    private func writeHealthStatus() {
        let snapshot = healthSnapshot
        guard healthRefresh.needsRefresh(snapshot, force: diagnosticMode) else { return }
        let directory = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/EdgeGuard", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var status: [String: Any] = [
            "version": "1.1.6",
            "accessibilityGranted": snapshot.accessibilityGranted,
            "eventTapActive": snapshot.eventTapActive,
            "timestamp": ISO8601DateFormatter().string(from: Date())
        ]
        if diagnosticMode {
            status["dragDiagnostics"] = dragDiagnostics
            status["tapCurrentlyEnabled"] = eventTap.map { CGEvent.tapIsEnabled(tap: $0) } ?? false
        }
        do {
            let data = try JSONSerialization.data(withJSONObject: status, options: [.prettyPrinted, .sortedKeys])
            try data.write(to: directory.appendingPathComponent("health.json"), options: .atomic)
            healthRefresh.didRefresh(snapshot)
        } catch {
            // Leave the snapshot unacknowledged so the next permission check retries.
        }
    }

    private func configureDefaultLaunchAtLogin() {
        let defaults = UserDefaults.standard
        let configuredKey = "didConfigureLaunchAtLogin"
        guard !defaults.bool(forKey: configuredKey) else { return }

        do {
            try SMAppService.mainApp.register()
        } catch {
            NSLog("EdgeGuard could not enable launch at login by default: %@", error.localizedDescription)
        }
        defaults.set(true, forKey: configuredKey)
    }

    private var launchAtLoginStatus: SMAppService.Status {
        SMAppService.mainApp.status
    }

    private func requestAccessibility() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    private func makeMenuBarIcon() -> NSImage {
        let size = NSSize(width: 19, height: 17)
        let image = NSImage(size: size, flipped: false) { rect in
            NSColor.labelColor.setStroke()
            let wall = NSBezierPath()
            wall.lineWidth = 1.7
            wall.move(to: NSPoint(x: 16.2, y: 2.0))
            wall.line(to: NSPoint(x: 16.2, y: 15.0))
            wall.stroke()

            let window = NSBezierPath(roundedRect: NSRect(x: 1.2, y: 3.1, width: 12.0, height: 10.8),
                                      xRadius: 2.1, yRadius: 2.1)
            window.lineWidth = 1.5
            window.stroke()

            let title = NSBezierPath()
            title.lineWidth = 1.2
            title.move(to: NSPoint(x: 2.2, y: 10.6))
            title.line(to: NSPoint(x: 12.2, y: 10.6))
            title.stroke()
            return true
        }
        image.isTemplate = true
        return image
    }

    private func makeStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = makeMenuBarIcon()
        statusItem.button?.toolTip = "EdgeGuard 窗口边界保护"
        rebuildMenu()
    }

    private func rebuildMenu() {
        let snapshot = MenuSnapshot(enabled: enabled, health: healthSnapshot, startup: launchAtLoginStatus)
        guard menuRefresh.needsRefresh(snapshot) else { return }
        let menu = NSMenu()
        let state = NSMenuItem(title: enabled ? "边界保护：已启用" : "边界保护：已暂停",
                               action: #selector(toggleEnabled), keyEquivalent: "")
        state.target = self
        state.state = enabled ? .on : .off
        menu.addItem(state)
        menu.addItem(.separator())

        let hint = NSMenuItem(title: "按住 ⌥ 拖动可临时跨屏", action: nil, keyEquivalent: "")
        hint.isEnabled = false
        menu.addItem(hint)

        let permissionTitle = accessibilityGranted && eventTapActive
            ? "窗口控制权限：已生效"
            : "窗口控制权限：未生效（点击打开系统设置）"
        let permission = NSMenuItem(title: permissionTitle,
                                    action: #selector(openAccessibilitySettings), keyEquivalent: "")
        permission.target = self
        permission.state = accessibilityGranted && eventTapActive ? .on : .off
        menu.addItem(permission)

        let startupTitle: String
        switch snapshot.startup {
        case .enabled:
            startupTitle = "开机自动启动"
        case .requiresApproval:
            startupTitle = "开机自动启动（需要在系统设置批准）"
        default:
            startupTitle = "开机自动启动"
        }
        let startup = NSMenuItem(title: startupTitle,
                                 action: #selector(toggleLaunchAtLogin), keyEquivalent: "")
        startup.target = self
        startup.state = snapshot.startup == .enabled ? .on : .off
        menu.addItem(startup)

        menu.addItem(.separator())
        let quit = NSMenuItem(title: "退出 EdgeGuard", action: #selector(quitApp), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)
        statusItem.menu = menu
        menuRefresh.didRefresh(snapshot)
    }

    @objc private func toggleEnabled() {
        enabled.toggle()
        resetDrag()
        rebuildMenu()
    }

    @objc private func openAccessibilitySettings() {
        // The relevant permission pane changes between macOS releases.
        // Open System Settings itself instead of relying on a stale deep link.
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.systempreferences") {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        }
    }

    @objc private func toggleLaunchAtLogin() {
        do {
            switch launchAtLoginStatus {
            case .enabled:
                try SMAppService.mainApp.unregister()
            case .requiresApproval:
                SMAppService.openSystemSettingsLoginItems()
            default:
                try SMAppService.mainApp.register()
            }
        } catch {
            let alert = NSAlert()
            alert.messageText = "无法更改开机自动启动"
            alert.informativeText = error.localizedDescription
            alert.addButton(withTitle: "确定")
            alert.runModal()
        }
        rebuildMenu()
    }

    @objc private func quitApp() { NSApp.terminate(nil) }

    private func installEventTap() {
        let mask = (1 << CGEventType.leftMouseDown.rawValue)
                 | (1 << CGEventType.leftMouseDragged.rawValue)
                 | (1 << CGEventType.leftMouseUp.rawValue)
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        eventTap = CGEvent.tapCreate(tap: .cgSessionEventTap,
                                     place: .headInsertEventTap,
                                     options: .defaultTap,
                                     eventsOfInterest: CGEventMask(mask),
                                     callback: eventCallback,
                                     userInfo: refcon)
        guard let eventTap else {
            eventTapActive = false
            writeHealthStatus()
            return
        }
        runLoopSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, eventTap, 0)
        if let runLoopSource {
            CFRunLoopAddSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        }
        CGEvent.tapEnable(tap: eventTap, enable: true)
        eventTapActive = true
        writeHealthStatus()
    }

    private func showPermissionAlert() {
        let alert = NSAlert()
        alert.messageText = "EdgeGuard 需要窗口控制权限"
        if ProcessInfo.processInfo.isOperatingSystemAtLeast(OperatingSystemVersion(majorVersion: 27, minorVersion: 3, patchVersion: 0)) {
            alert.informativeText = "请在系统设置 → 隐私与安全性 → 系统与 App 保护覆盖中允许 EdgeGuard，优先仅选择需要管理窗口的 App。无需授予完全磁盘访问权限。"
        } else {
            alert.informativeText = "请在系统设置 → 隐私与安全性 → 辅助功能中允许 EdgeGuard。无需授予完全磁盘访问权限。"
        }
        alert.addButton(withTitle: "打开系统设置")
        alert.addButton(withTitle: "稍后")
        if alert.runModal() == .alertFirstButtonReturn {
            openAccessibilitySettings()
        }
    }

    private func resetDrag(preserveRelease: Bool = false) {
        if !preserveRelease { releaseCandidate = nil }
        draggedWindow = nil
        startGeometry = nil
        bypassThisDrag = false
        waitingForRealMove = false
        geometrySampleCount = 0
        lastGeometrySampleTime = 0
        lastMeasuredOffset = nil
        lastSampledGeometry = nil
    }

    private func beginDrag(at point: CGPoint) {
        let diagnostic: ((String) -> Void)? = diagnosticMode ? { [weak self] in self?.recordDiagnostic($0) } : nil
        guard let hit = verifiedWindowDragHit(at: point, diagnostic: diagnostic) else {
            recordDiagnostic("hitNotCaptured")
            return
        }
        guard !isFullscreenWindow(hit.window),
              let geometry = geometry(of: hit.window) else {
            recordDiagnostic("geometryUnavailable")
            return
        }
        let isBrowser = isBrowserWindow(hit.window)
        let titleAreaHeight = min(CGFloat(hit.roles.contains("AXTitleBar") || hit.roles.first == "AXToolbar" || hit.needsObservedMovement ? 82 : 44), geometry.height)
        guard CGRect(x: geometry.x, y: geometry.y, width: geometry.width,
                     height: geometry.height).contains(point) else { return }
        var observe = hit.needsObservedMovement
        if point.y > geometry.y + titleAreaHeight {
            if isBrowser { recordDiagnostic("outsideTitleArea"); return }
            observe = true
        }
        if let hitRole = hit.roles.first,
           hitRole == "AXGroup" || hitRole == "AXSplitGroup" || hitRole == "AXToolbar" {
            var budget = 64
            if hasObstructingChild(at: point, in: hit.originalHit, budget: &budget) {
                if isBrowser { recordDiagnostic("containerChildAtPoint"); return }
                observe = true
            }
        }
        if isBrowser {
            var budget = 100
            switch browserTabHit(at: point, in: hit.window, budget: &budget) {
            case .blocked:
                recordDiagnostic("browserTabGeometryBlocked")
                return
            case .uncertain:
                recordDiagnostic("browserTabGeometryUncertain")
                return
            case .clear:
                recordDiagnostic("browserTabGeometryClear")
            }
        }
        // Preserve browser safeguards. For other custom/unified title bars,
        // observe actual window movement rather than trusting AX role labels.
        if !isBrowser && !hit.roles.contains("AXTitleBar") && hit.roles != ["AXWindow"] {
            observe = true
        }
        recordDiagnostic(observe ? "waitingForRealWindowMove" : "dragCaptured")
        waitingForRealMove = observe

        draggedWindow = hit.window
        startGeometry = geometry
        startCursor = point
        previousRawCursor = point
        previousDeliveredCursor = point
        let targetScreen = screen(containing: point) ?? NSScreen.main
        visibleBounds = targetScreen.map { cgFrame(for: $0, visible: true) } ?? .zero
        releaseCandidate = ReleaseCandidate(window: hit.window, initial: geometry,
                                            startCursor: point, bounds: visibleBounds,
                                            intent: WallIntent(raw: point, delivered: point),
                                            requiresPointerCorrelation: observe && !isBrowser,
                                            lastRawCursor: point)
    }

    // At most a few throttled AX reads during the start of a drag. For an
    // ambiguous hit, wait for actual position change of the same window
    // without a resize, rather than clamping the cursor of a tab/control.
    // For a known title drag, accept a measured offset only after two
    // distinct frame observations agree. Do not force a crossed window back.
    private func refineDragGeometry() {
        guard let window = draggedWindow, let original = startGeometry else { return }
        guard geometrySampleCount < (waitingForRealMove ? 20 : 6) else {
            if waitingForRealMove { resetDrag(preserveRelease: true) }
            return
        }
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastGeometrySampleTime >= 0.025 else { return }
        lastGeometrySampleTime = now
        geometrySampleCount += 1
        // The event tap must not block on a slow application. This timeout
        // affects only this process's AX messaging for the sampled element.
        guard AXUIElementSetMessagingTimeout(window, 0.04) == .success else {
            geometrySampleCount = 6
            if waitingForRealMove { resetDrag(preserveRelease: true) }
            return
        }
        guard let observed = geometry(of: window) else {
            if waitingForRealMove { resetDrag(preserveRelease: true) }
            return
        }
        guard sameWindowSize(original, observed) else {
            recordDiagnostic("geometryResizeBypassed")
            resetDrag()
            return
        }
        guard movedWindow(original, observed) else { return }
        // For non-browser custom chrome, one confirmed correlated move of
        // the same unchanged-size window is enough. If that first event
        // crossed a wall, retain the original anchor rather than abandoning
        // the drag; subsequent events use the original edge constraints.
        if waitingForRealMove, releaseCandidate?.requiresPointerCorrelation == true {
            guard observedMotionTracksPointer(initial: original, current: observed,
                                              start: startCursor, cursor: previousDeliveredCursor) else { return }
            if !fitsProtectedEdges(observed, visibleBounds) {
                recordDiagnostic("customMoveCapturedAfterCrossing")
            }
            // The first AX snapshot can lag the cursor by several events.
            // Keep the original mouse-down anchor to prevent a false gap.
            waitingForRealMove = false
            if var candidate = releaseCandidate {
                candidate.confirmedCustomMove = true
                releaseCandidate = candidate
            }
            geometrySampleCount = 20
            recordDiagnostic("observedWindowMoveCaptured")
            recordDiagnostic("dragCaptured")
            return
        }
        guard fitsProtectedEdges(observed, visibleBounds) else {
            if waitingForRealMove {
                recordDiagnostic("observedMoveAlreadyOutside")
                resetDrag(preserveRelease: true)
            }
            return
        }
        if waitingForRealMove {
            guard observedMotionTracksPointer(initial: original, current: observed,
                                              start: startCursor, cursor: previousDeliveredCursor) else { return }
            if let prior = lastSampledGeometry, movedWindow(prior, observed) {
                startGeometry = observed
                startCursor = previousDeliveredCursor
                waitingForRealMove = false
                geometrySampleCount = 6
                recordDiagnostic("observedWindowMoveCaptured")
                recordDiagnostic("dragCaptured")
            } else {
                lastSampledGeometry = observed
            }
            return
        }
        let offset = measuredDragOffset(window: observed, cursor: previousDeliveredCursor)
        if let measured = lastMeasuredOffset, let prior = lastSampledGeometry,
           movedWindow(prior, observed), abs(measured.x - offset.x) <= 1,
           abs(measured.y - offset.y) <= 1 {
            startGeometry = observed
            startCursor = previousDeliveredCursor
            geometrySampleCount = 6
            recordDiagnostic("dragGeometryRebased")
        } else if lastSampledGeometry == nil || movedWindow(lastSampledGeometry!, observed) {
            lastMeasuredOffset = offset
            lastSampledGeometry = observed
        }
    }

    private func updateReleaseIntent(raw: CGPoint, delivered: CGPoint? = nil) {
        guard var candidate = releaseCandidate else { return }
        let constrained = delivered ?? clampedDragLocation(startCursor: candidate.startCursor,
                                                           window: candidate.initial,
                                                           bounds: candidate.bounds,
                                                           proposed: raw)
        if candidate.confirmedCustomMove {
            candidate.intent = retainedWallIntent(previous: candidate.intent, raw: raw,
                                                  constrained: constrained, start: candidate.startCursor,
                                                  window: candidate.initial, bounds: candidate.bounds)
        } else {
            candidate.intent = WallIntent(raw: raw, delivered: constrained)
        }
        candidate.lastRawCursor = raw
        releaseCandidate = candidate
    }

    private func finishReleaseCorrection() {
        guard let candidate = releaseCandidate else { return }
        let generation = dragGeneration
        // Let the receiving app process mouse-up first. Never correct an
        // ongoing drag, never retry a write, and cancel if a new drag starts.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.085) { [weak self] in
            guard let self, self.enabled, self.dragGeneration == generation,
                  self.accessibilityGranted,
                  AXUIElementSetMessagingTimeout(candidate.window, 0.15) == .success,
                  !isFullscreenWindow(candidate.window),
                  let actual = geometry(of: candidate.window) else { return }
            guard sameWindowSize(candidate.initial, actual), movedWindow(candidate.initial, actual) else {
                self.recordDiagnostic("releaseNoConfirmedMove")
                return
            }
            if candidate.requiresPointerCorrelation && !candidate.confirmedCustomMove &&
                !observedMotionTracksPointer(initial: candidate.initial, current: actual,
                                             start: candidate.startCursor, cursor: candidate.lastRawCursor) {
                self.recordDiagnostic("releaseUnrelatedMove")
                return
            }
            guard var target = releaseCorrection(initial: candidate.initial, actual: actual,
                                                  bounds: candidate.bounds, intent: candidate.intent,
                                                  residualTolerance: candidate.confirmedCustomMove ? 96 : 12) else {
                self.recordDiagnostic("releaseAlreadyAligned")
                return
            }
            var settable: DarwinBoolean = false
            guard AXUIElementIsAttributeSettable(candidate.window, kAXPositionAttribute as CFString, &settable) == .success,
                  settable.boolValue,
                  let value = AXValueCreate(.cgPoint, &target) else {
                self.recordDiagnostic("releasePositionUnavailable")
                return
            }
            // Exactly one position write per drag; no feedback/retry loop.
            let result = AXUIElementSetAttributeValue(candidate.window, kAXPositionAttribute as CFString, value)
            self.recordDiagnostic(result == .success ? "releaseCorrectionApplied" : "releaseCorrectionFailed")
        }
    }

    func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            recordDiagnostic("tapDisabled")
            resetDrag()
            if let eventTap { CGEvent.tapEnable(tap: eventTap, enable: true) }
            return Unmanaged.passUnretained(event)
        }
        guard enabled else { return Unmanaged.passUnretained(event) }

        switch type {
        case .leftMouseDown:
            dragGeneration &+= 1
            resetDrag()
            if event.flags.contains(.maskAlternate) {
                bypassThisDrag = true
            } else {
                beginDrag(at: event.location)
            }

        case .leftMouseUp:
            if !bypassThisDrag && !event.flags.contains(.maskAlternate) {
                finishReleaseCorrection()
            }
            resetDrag()

        case .leftMouseDragged:
            if event.flags.contains(.maskAlternate) {
                bypassThisDrag = true
                draggedWindow = nil
                releaseCandidate = nil
                return Unmanaged.passUnretained(event)
            }
            updateReleaseIntent(raw: event.location)
            guard !bypassThisDrag, draggedWindow != nil, !visibleBounds.isEmpty else {
                return Unmanaged.passUnretained(event)
            }
            if previousDeliveredCursor != startCursor || waitingForRealMove {
                refineDragGeometry()
            }
            guard draggedWindow != nil, let geometry = startGeometry else {
                return Unmanaged.passUnretained(event)
            }
            if waitingForRealMove {
                previousRawCursor = event.location
                previousDeliveredCursor = event.location
                return Unmanaged.passUnretained(event)
            }

            // Clamp the drag event itself before AppKit receives it. This is the
            // key difference from AX observers: the window never crosses the
            // boundary, so there is no snap-back animation or shaking.
            let raw = event.location
            let delivered = clampedDragLocation(startCursor: startCursor,
                                                window: geometry,
                                                bounds: visibleBounds,
                                                proposed: raw)
            updateReleaseIntent(raw: raw, delivered: delivered)
            let rawDelta = CGPoint(x: CGFloat(event.getIntegerValueField(.mouseEventDeltaX)),
                                   y: CGFloat(event.getIntegerValueField(.mouseEventDeltaY)))
            var delta = correctedDragDelta(rawDelta: rawDelta,
                                           previousRaw: previousRawCursor,
                                           previousDelivered: previousDeliveredCursor,
                                           raw: raw, delivered: delivered)
            if releaseCandidate?.confirmedCustomMove == true {
                delta.x = delivered.x - previousDeliveredCursor.x
                // The top edge is unmodified; only normalize vertical motion
                // when the bottom wall is actually clipping it.
                if delivered.y != raw.y || previousDeliveredCursor.y != previousRawCursor.y {
                    delta.y = delivered.y - previousDeliveredCursor.y
                }
            }
            recordDiagnostic("dragDelivered")
            if delivered != raw {
                recordDiagnostic("dragClamped")
                event.location = delivered
            }
            if delta != rawDelta {
                event.setIntegerValueField(.mouseEventDeltaX, value: Int64(delta.x.rounded()))
                event.setIntegerValueField(.mouseEventDeltaY, value: Int64(delta.y.rounded()))
            }
            previousRawCursor = raw
            previousDeliveredCursor = delivered

        default:
            break
        }
        return Unmanaged.passUnretained(event)
    }
}

if CommandLine.arguments.contains("--self-test") {
    exit(runSelfTests() ? 0 : 1)
}

let application = NSApplication.shared
let controller = EdgeGuardController()
application.delegate = controller
application.run()
