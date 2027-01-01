<div align="center">
  <img src="Assets/AppIcon-1024.png" width="128" alt="EdgeGuard icon">
  <h1>EdgeGuard</h1>
  <p><strong>Make macOS windows stop at the left, right, and bottom screen edges like they hit a physical wall.</strong></p>
  <p>Free & open source · Keep your window size · No forced tiling · No account</p>

  **[Download EdgeGuard (Apple silicon)](https://github.com/shenmingyan/EdgeGuard/releases/latest/download/EdgeGuard.zip)** · [Release notes](https://github.com/shenmingyan/EdgeGuard/releases/latest)

  [![macOS 14+](https://img.shields.io/badge/macOS-14%2B-black?logo=apple)](https://github.com/shenmingyan/EdgeGuard/releases)
  [![Swift](https://img.shields.io/badge/Swift-5-orange?logo=swift)](Sources/EdgeGuard/main.swift)
  [![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
  [![Release](https://img.shields.io/github/v/release/shenmingyan/EdgeGuard)](https://github.com/shenmingyan/EdgeGuard/releases/latest)

  [简体中文](README.md) · **English**
</div>

## Keep windows on screen without tiling them

EdgeGuard is a free, open-source, native macOS menu-bar utility. Sometimes you just want to move a window against the screen edge, without losing part of it off-screen or changing its size. EdgeGuard adds invisible walls to the left, right and bottom of your usable display area. Drag a normal window against an edge and it stops while keeping its size; macOS still handles the top edge. To avoid native tiling, see the recommended macOS settings below.

<div align="center">
  <img src="Assets/EdgeGuard-demo-en.gif" width="920" alt="Illustrated comparison of window dragging with EdgeGuard disabled and enabled">
  <p><sub>Illustration of the intended boundary behaviour, not a live screen recording.</sub></p>
</div>

| What you want to do | EdgeGuard |
|---|---|
| Drag to the left or right edge | Stops the window without resizing |
| Drag towards the Dock | Keeps the window above the usable bottom edge |
| Drag browser tabs | Preserves native tab operations |
| Move to another display | Hold `⌥ Option` to temporarily bypass the wall |

## Features

- Protects dragged windows at the left, right, and bottom screen edges; macOS controls the top
- Does not itself tile, maximize, or resize windows
- Constrains drag events before AppKit processes them; optionally makes a single precise position correction after release
- Supports built-in, external, and Sidecar displays
- Hold **Option (⌥)** while dragging to temporarily bypass the wall
- Launches automatically at login
- Native Swift and AppKit implementation; distinguishes browser tabs and controls from actual window drags
- No network access, accounts, analytics, keyboard logging, or clipboard access

## Requirements

- macOS 14 Sonoma or later
- The prebuilt release is Apple silicon (arm64). Intel Mac users can try building from source; Intel hardware has not been verified.
- Window-control permission: System & App Protection Override on macOS 27.3 and later (prefer selected apps), or Accessibility on older macOS versions

## Installation

1. Download `EdgeGuard.zip` from [Releases](https://github.com/shenmingyan/EdgeGuard/releases/latest).
2. Move `EdgeGuard.app` to `/Applications`.
3. Launch it. In System Settings → Privacy & Security, grant EdgeGuard window-control access through System & App Protection Override on macOS 27.3 and later; prefer selecting the apps you want to manage. On older versions, use Accessibility. Full Disk Access is not required.
4. Use the menu-bar icon to pause, resume, or quit EdgeGuard.

> Public builds may be ad-hoc signed and not notarized. Verify their origin and signature, or build from source. A newly signed version may require renewed window-control authorization.

## Recommended macOS settings

To keep windows at their original size, open:

```text
System Settings → Desktop & Dock → Windows
```

Consider turning off:

- **Drag windows to left or right edge of screen to tile**;
- **Drag windows to menu bar to fill screen**.

With these options disabled, EdgeGuard only constrains window position and macOS will not tile or fill the window at an edge. You may keep either option enabled if you still want that native tiling behavior; EdgeGuard never changes these preferences automatically.

## How it works

EdgeGuard constrains window drag coordinates and relative motion before AppKit processes the events. When the same confirmed window still overflows or leaves a small gap, it may make at most one position correction on release. It never continuously pulls the window back, resizes it, or enforces the top boundary.

## Multi-display and Sidecar

Each display uses its own visible frame. EdgeGuard protects the left, right, and bottom boundaries; macOS handles the top. Hold **Option (⌥)** during a drag to move a window across displays.

## Known limitations

- Custom title bars expose different accessibility trees. EdgeGuard cross-checks accessibility hits against the actual WindowServer stacking order and geometry, avoiding hits on obscured windows. For ambiguous hits in ordinary apps, it waits for confirmed movement of that same window; browsers retain tab-specific safeguards. Unconfirmed gestures pass through.
- Native macOS tiling and filling may still occur if enabled; EdgeGuard itself does not tile, resize or change those preferences.
- Version 1.1.6 reduces redundant menu refreshes and status writes and passes 80 automated self-tests. Previous builds were checked with iPhone Mirroring, WeChat, Music, ordinary windows and Chrome/Edge tab dragging. Other macOS and app versions merit testing in their actual environments.
- Windows larger than the usable display area cannot be guaranteed to fit every boundary simultaneously. macOS permissions, custom window behavior and accessibility response times can limit protection; a very fast drag may show one brief position adjustment.

## Build from source

```bash
git clone https://github.com/shenmingyan/EdgeGuard.git
cd EdgeGuard
./Scripts/build.sh
```

The resulting app is written to `dist/EdgeGuard.app`. Run self-tests with `dist/EdgeGuard.app/Contents/MacOS/EdgeGuard --self-test`. The build script reuses an existing dedicated `EdgeGuard Local Code Signing` identity when available; override with `EDGEGUARD_SIGN_IDENTITY`. Other build machines fall back to ad-hoc signing.

## Privacy

EdgeGuard uses mouse-down, drag and release events, window geometry, display bounds, foreground-window process identifiers, and native accessibility roles and control rectangles to identify real window drags. It does not read keyboard input, clipboard content, window content, user files, or network traffic. Local health status stores version, time and permission state. Since 1.1.6, normal mode writes only on startup or a state change (the timestamp is the last status update); permissions are still checked every two seconds. Optional anonymous aggregate diagnostic counters are disabled by default. See [SECURITY.md](SECURITY.md).

## Contributing

If EdgeGuard makes your desktop easier to use, consider starring the project. For compatibility issues, [open an issue](https://github.com/shenmingyan/EdgeGuard/issues/new) with your macOS version, app name and reproduction steps; no private window content is needed. Contributions are welcome. See [CONTRIBUTING.md](CONTRIBUTING.md).

## License

[MIT License](LICENSE)
