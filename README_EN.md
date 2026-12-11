<div align="center">
  <img src="Assets/AppIcon-1024.png" width="128" alt="EdgeGuard icon">
  <h1>EdgeGuard</h1>
  <p><strong>Make macOS windows stop at screen edges like they hit a physical wall.</strong></p>
  <p>No tiling · No resizing · No bounce · Sidecar and multi-display support</p>

  [![macOS 14+](https://img.shields.io/badge/macOS-14%2B-black?logo=apple)](https://github.com/shenmingyan/EdgeGuard/releases)
  [![Swift](https://img.shields.io/badge/Swift-5-orange?logo=swift)](Sources/EdgeGuard/main.swift)
  [![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

  [简体中文](README.md) · **English**
</div>

## What is EdgeGuard?

EdgeGuard is a free, open-source, native macOS menu-bar utility that keeps dragged windows fully inside the usable bounds of the current display. It prevents windows from being hidden beyond screen edges, underneath the menu bar, or behind the Dock.

Instead of moving a window back after it has crossed an edge, EdgeGuard clamps the mouse-drag event before AppKit receives it. The window never crosses the boundary, avoiding visible snap-back animations and shaking.

## Features

- Stops dragged windows at all four screen edges
- Never tiles, maximizes, or resizes a window
- Intercepts drag events before AppKit processes them
- Supports built-in, external, and Sidecar displays
- Hold **Option (⌥)** while dragging to temporarily bypass the wall
- Launches automatically at login
- Native Swift and AppKit implementation
- No network access, accounts, analytics, keyboard logging, or clipboard access

## Requirements

- macOS 14 Sonoma or later
- Accessibility permission

## Installation

1. Download `EdgeGuard.zip` from [Releases](https://github.com/shenmingyan/EdgeGuard/releases/latest).
2. Move `EdgeGuard.app` to `/Applications`.
3. Launch it and grant Accessibility permission when requested.
4. Use the menu-bar icon to pause, resume, or quit EdgeGuard.

> The public binary currently uses an ad-hoc signature and is not notarized. If Gatekeeper blocks it, choose **Open Anyway** in System Settings → Privacy & Security.

## Recommended macOS settings

To keep windows at their original size, open:

```text
System Settings → Desktop & Dock → Windows
```

Consider turning off:

- **Drag windows to left or right edge of screen to tile**;
- **Drag windows to menu bar to fill screen**.

With these options disabled, EdgeGuard only constrains window position and macOS will not tile or fill the window at an edge. You may keep either option enabled if you still want that native tiling behavior; EdgeGuard never changes these preferences automatically.

## Multi-display and Sidecar

Each display uses its own visible frame, excluding its menu bar and Dock. Screen boundaries are walls by default. Hold **Option (⌥)** during a drag to move a window across displays.

## Known limitation

When a window is fully tiled or filled by macOS while EdgeGuard is enabled:

- resizing from the **bottom-left or bottom-right corner** works;
- resizing from the **top-left or top-right corner** may not work.

The top area overlaps the title-bar drag region, so EdgeGuard prioritizes window movement and protects the top boundary. Temporarily pause EdgeGuard from its menu-bar icon when you need to resize a filled window from a top corner.

## Build from source

```bash
git clone https://github.com/shenmingyan/EdgeGuard.git
cd EdgeGuard
./Scripts/build.sh
```

The resulting app is written to `dist/EdgeGuard.app`.

## Privacy

EdgeGuard reads only mouse drag events, the geometry of the dragged window, and display bounds. It does not read keyboard input, clipboard content, window content, files, or network traffic. See [SECURITY.md](SECURITY.md).

## Contributing

Issues and pull requests are welcome. See [CONTRIBUTING.md](CONTRIBUTING.md).

## License

[MIT License](LICENSE)
