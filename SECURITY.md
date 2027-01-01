# Security and Privacy

## Data handling

EdgeGuard does not connect to the network and does not collect, transmit, or store analytics or personal data.

The application uses macOS Accessibility APIs and a CGEvent Tap solely to:

- identify the window underneath a mouse-down event; cross-check AX hits against visible WindowServer stacking order, geometry and owning process identifiers, and resolve ambiguous ordinary windows only when the match is unique (without reading names, titles or contents);
- read that window's position and size, native accessibility roles, and control rectangles to distinguish browser tabs and other controls from a window drag;
- read the usable bounds of the active display;
- constrain absolute mouse-drag location and relative motion at the left, right and bottom display edges before macOS moves the window;
- after release, if the same window has actually moved without resizing, optionally set its position at most once to resolve a remaining protected-edge overflow or confirmed wall-contact gap. The top remains managed by macOS.

EdgeGuard does **not** read keyboard input, clipboard data, window contents, screenshots, documents, browser data, account information, or network traffic. It observes mouse-down, drag and release events only for window movement. It keeps a local health status with version, timestamp and permission state. Since 1.1.6, normal mode writes it only on startup or a state change; the timestamp is the most recent status update, not a periodic heartbeat. The optional `--diagnose-drags` mode adds bounded aggregate counts of native role paths, capture/rejection reasons and clamp events; it does not record titles, text, pointer coordinates or keystrokes. Normal startup disables diagnostics and replaces the health status.

## Permissions

Window-control permission is required because macOS protects APIs that inspect window geometry and intercept input events. On macOS 27.3 and later, use System & App Protection Override, preferably scoped to the apps whose windows you want to manage. Earlier macOS versions use Accessibility. EdgeGuard does not request Full Disk Access, Screen Recording, Microphone, Camera, Contacts, or Location permissions.

## Reporting a vulnerability

Please open a private security advisory through the repository's **Security** tab. Do not publish sensitive vulnerability details in a public issue before a fix is available.
