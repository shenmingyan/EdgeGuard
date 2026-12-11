# EdgeGuard

EdgeGuard is a tiny, native macOS menu-bar utility that keeps dragged windows fully inside the usable bounds of the current display.

Unlike window managers that move a window back after it crosses an edge, EdgeGuard clamps the mouse-drag event before AppKit receives it. The window therefore meets the screen edge like a physical wall, without tiling, resizing, bouncing, or an after-the-fact snap animation.

## Features

- Native Swift/AppKit implementation
- No network access, account, analytics, or background service
- Stops windows at the menu bar, Dock, and left/right screen edges
- Preserves the window's original size
- Supports built-in, external, and Sidecar displays
- Hold **Option (⌥)** while dragging to temporarily cross to another display
- Chinese menu-bar interface
- Launch-at-login support through a per-user LaunchAgent
- Free and open source under the MIT License

## Requirements

- macOS 14 or later
- Accessibility permission

## Build

```bash
./Scripts/build.sh
```

The built app is placed at `dist/EdgeGuard.app`.

## Install

Copy `EdgeGuard.app` to `/Applications`, allow it in **System Settings → Privacy & Security → Accessibility**, and launch it. A sample LaunchAgent is included at `Resources/com.shenmingyan.edgeguard.plist.example`.

## Privacy

EdgeGuard only observes mouse drag events and the geometry of the window being dragged. It does not read keyboard input, clipboard content, window content, files, or network traffic.
