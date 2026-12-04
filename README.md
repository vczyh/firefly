<img src="docs/images/app-icon.png" width="96" height="96" alt="Firefly app icon">

# Firefly

A lightweight, native macOS 13+ menu bar utility that keeps your Mac awake. Built with Swift 6 and SwiftUI, with zero third-party dependencies.

## Keep your Mac awake

Click the Firefly icon in the menu bar and choose how long your Mac should stay awake. In Card style, the toggle switch or Firefly icon starts your default session or ends the current one.

| Session | When it ends |
| --- | --- |
| Indefinitely | When you end the session. |
| Preset or custom duration | After the duration you choose. Pick a preset, type a validated custom duration, or fine-tune it with the steppers. Extend a timed session without restarting it. |
| Until a specific time | At the time you choose. A time that has already passed rolls over to tomorrow. |
| While an app is running | When the selected app quits. |

**Display sleep.** Keep the screen on for a presentation, or let it sleep while a long-running task continues. You can change this during a session.

**Power and battery.** Firefly can start a session when you connect AC power and end that session when you unplug. Manually started sessions continue on battery. Enable low-battery protection to end any active session at or below your chosen threshold (5%–50%) while on battery.

**In the menu bar.** The monochrome, two-piece Firefly icon changes from an outline at rest to a solid fill while awake. Timed sessions can show a countdown with monospaced digits. Turn on Launch at Login and session notifications in Settings → General. Firefly listens for power changes and only runs its one-second countdown timer during timed sessions, keeping idle CPU usage near zero.

## Two menu bar styles

| Card style | List style |
| :---: | :---: |
| <img src="docs/images/style-card.png" width="328" alt="Card style with an active 30-minute session, progress bar, extension buttons, and quick duration presets"> | <img src="docs/images/style-list.png" width="220" alt="Native dark menu with a session ending at 20:30, duration choices, quick settings, and keyboard shortcuts"> |
| See the countdown, track progress, extend a session, or switch presets in one click. | Choose a session or adjust quick settings from a native macOS menu. |

Switch styles during a session using the list icon in the Card footer or **Quick Settings → Switch to Card Style** in the List menu. You can also choose either style in **Settings → General → Menu Bar Style**.

## Installation

1. Download the latest `Firefly-<version>.dmg` or `.zip` from [GitHub Releases](https://github.com/vczyh/firefly/releases/latest).
2. Open the DMG and drag `Firefly.app` into `/Applications`. If you downloaded the ZIP, unzip it and move the app to the same folder.
3. Launch Firefly from `/Applications`. Look for its icon in the menu bar.

**First launch.** If Gatekeeper blocks an ad-hoc signed build you downloaded from the official release, try opening Firefly once, then choose **Open Anyway** in **System Settings → Privacy & Security**. You can also remove the quarantine attribute from the installed copy and open it again.

```bash
xattr -dr com.apple.quarantine /Applications/Firefly.app
```

## Updating

Firefly checks the official `vczyh/firefly` GitHub Releases automatically. To check now, choose **Check for Updates…** in List style or **Updates** in the Card footer. **Download & Install** verifies the ZIP’s SHA-256 checksum and validates the extracted app’s bundle identifier and executable. **Install & Relaunch** updates Firefly in place when its location in `/Applications` is writable. If replacement or relaunch fails, the installer restores the previous app.

## Development

For building from source, running tests, packaging, and publishing releases, see the [developer guide](DEVELOPMENT.md).
