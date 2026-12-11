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

private func containingWindow(at point: CGPoint) -> AXUIElement? {
    let system = AXUIElementCreateSystemWide()
    var hit: AXUIElement?
    guard AXUIElementCopyElementAtPosition(system, Float(point.x), Float(point.y), &hit) == .success,
          var current = hit else { return nil }

    for _ in 0..<16 {
        if role(of: current) == (kAXWindowRole as String) { return current }

        var windowRaw: CFTypeRef?
        if AXUIElementCopyAttributeValue(current, kAXWindowAttribute as CFString, &windowRaw) == .success,
           let windowRaw {
            return unsafeBitCast(windowRaw, to: AXUIElement.self)
        }

        var parentRaw: CFTypeRef?
        guard AXUIElementCopyAttributeValue(current, kAXParentAttribute as CFString, &parentRaw) == .success,
              let parentRaw else { return nil }
        current = unsafeBitCast(parentRaw, to: AXUIElement.self)
    }
    return nil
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
    private var enabled = true

    private var draggedWindow: AXUIElement?
    private var startGeometry: WindowGeometry?
    private var startCursor = CGPoint.zero
    private var visibleBounds = CGRect.zero
    private var bypassThisDrag = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        configureDefaultLaunchAtLogin()
        makeStatusItem()
        requestAccessibility()
        installEventTap()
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

        let startupTitle: String
        switch launchAtLoginStatus {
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
        startup.state = launchAtLoginStatus == .enabled ? .on : .off
        menu.addItem(startup)

        menu.addItem(.separator())
        let quit = NSMenuItem(title: "退出 EdgeGuard", action: #selector(quitApp), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)
        statusItem.menu = menu
    }

    @objc private func toggleEnabled() {
        enabled.toggle()
        resetDrag()
        rebuildMenu()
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
            showPermissionAlert()
            return
        }
        runLoopSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, eventTap, 0)
        if let runLoopSource {
            CFRunLoopAddSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        }
        CGEvent.tapEnable(tap: eventTap, enable: true)
    }

    private func showPermissionAlert() {
        let alert = NSAlert()
        alert.messageText = "EdgeGuard 需要辅助功能权限"
        alert.informativeText = "允许后才能在拖动时阻止窗口越过屏幕边缘。"
        alert.addButton(withTitle: "打开系统设置")
        alert.addButton(withTitle: "稍后")
        if alert.runModal() == .alertFirstButtonReturn,
           let url = URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    private func resetDrag() {
        draggedWindow = nil
        startGeometry = nil
        bypassThisDrag = false
    }

    private func beginDrag(at point: CGPoint) {
        guard let window = containingWindow(at: point),
              let geometry = geometry(of: window) else { return }

        // Only title/toolbar drags move a window. The generous height supports
        // unified toolbars while excluding the content area of most apps.
        let titleAreaHeight = min(CGFloat(82), geometry.height)
        guard point.x >= geometry.x,
              point.x <= geometry.x + geometry.width,
              point.y >= geometry.y,
              point.y <= geometry.y + titleAreaHeight else { return }

        draggedWindow = window
        startGeometry = geometry
        startCursor = point
        let targetScreen = screen(containing: point) ?? NSScreen.main
        visibleBounds = targetScreen.map { cgFrame(for: $0, visible: true) } ?? .zero
    }

    func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let eventTap { CGEvent.tapEnable(tap: eventTap, enable: true) }
            return Unmanaged.passUnretained(event)
        }
        guard enabled else { return Unmanaged.passUnretained(event) }

        switch type {
        case .leftMouseDown:
            resetDrag()
            beginDrag(at: event.location)

        case .leftMouseUp:
            resetDrag()

        case .leftMouseDragged:
            if event.flags.contains(.maskAlternate) {
                bypassThisDrag = true
                draggedWindow = nil
                return Unmanaged.passUnretained(event)
            }
            guard !bypassThisDrag,
                  draggedWindow != nil,
                  let geometry = startGeometry,
                  !visibleBounds.isEmpty else {
                return Unmanaged.passUnretained(event)
            }

            // Clamp the drag event itself before AppKit receives it. This is the
            // key difference from AX observers: the window never crosses the
            // boundary, so there is no snap-back animation or shaking.
            var location = event.location
            if geometry.width <= visibleBounds.width {
                let minimum = startCursor.x + visibleBounds.minX - geometry.x
                let maximum = startCursor.x + visibleBounds.maxX - geometry.x - geometry.width
                location.x = max(minimum, min(location.x, maximum))
            }
            if geometry.height <= visibleBounds.height {
                let minimum = startCursor.y + visibleBounds.minY - geometry.y
                let maximum = startCursor.y + visibleBounds.maxY - geometry.y - geometry.height
                location.y = max(minimum, min(location.y, maximum))
            }
            event.location = location

        default:
            break
        }
        return Unmanaged.passUnretained(event)
    }
}

let application = NSApplication.shared
let controller = EdgeGuardController()
application.delegate = controller
application.run()
