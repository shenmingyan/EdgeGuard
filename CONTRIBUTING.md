# Contributing to EdgeGuard

Contributions are welcome.

## Before opening an issue

Please include:

- macOS version;
- Mac model and processor architecture;
- display arrangement and whether Sidecar is active;
- the affected application;
- exact steps to reproduce the behavior.

## Development

1. Fork and clone the repository.
2. Create a focused feature branch.
3. Build with `./Scripts/build.sh`.
4. Test the following before submitting:
   - all four edges on the built-in display;
   - Dock visible and auto-hidden;
   - an external or Sidecar display if available;
   - Option-drag bypass;
   - menu-bar pause and resume.
5. Submit a pull request explaining the behavior change and test results.

Keep the app native, offline, lightweight, and dependency-free whenever possible.
