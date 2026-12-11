# Security and Privacy

## Data handling

EdgeGuard does not connect to the network and does not collect, transmit, or store analytics or personal data.

The application uses macOS Accessibility APIs and a CGEvent Tap solely to:

- identify the window underneath a mouse-down event;
- read that window's position and size;
- read the usable bounds of the active display;
- clamp mouse-drag coordinates before macOS moves the window.

EdgeGuard does **not** read keyboard input, clipboard data, window contents, screenshots, documents, browser data, account information, or network traffic.

## Permissions

Accessibility permission is required because macOS protects APIs that inspect window geometry and intercept input events. EdgeGuard does not request Full Disk Access, Screen Recording, Microphone, Camera, Contacts, or Location permissions.

## Reporting a vulnerability

Please open a private security advisory through the repository's **Security** tab. Do not publish sensitive vulnerability details in a public issue before a fix is available.
