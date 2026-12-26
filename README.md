# TaboMac

Windows-style Alt+Tab for the Mac. Hold **⌥ Option**, press **Tab**, and pick any open window from live previews.

The Mac's own ⌘ Tab only switches between apps. TaboMac shows the windows themselves, so you go straight to the one you want.

## Features

- **One card per app.** Its last used window is large, and its other windows are small previews beside it.
- **Every window counts:** windows on other desktops, full screen, minimized and hidden ones too.
- **A quick tap** of ⌥ Tab goes back to the window you used before.
- **Keyboard or mouse.** Close or minimize windows right from the switcher.
- **Private.** No network code, and nothing is saved to disk except your settings.

## Install

You need a Mac with **Apple silicon** and **macOS 14 or later**. So far TaboMac has only been tested on macOS 27.3.1.

1. Download **TaboMac.dmg** from the [Releases](https://github.com/mahmudulmashrafe/TaboMac/releases) page and open it.
2. Drag **TaboMac** onto **Applications**.
3. Open TaboMac from Applications, not from inside the .dmg.
4. TaboMac is not notarized by Apple, so macOS blocks it the first time. Close the message, go to **System Settings > Privacy & Security**, scroll down and click **Open Anyway**.

To update, quit TaboMac from its menu bar icon and do the same again, choosing **Replace**.

## Permissions

On first launch, a Settings window opens and asks for two permissions:

- **Control of other apps** (required). It lets TaboMac catch the shortcut and switch windows. Apple has renamed this one:
  - macOS 14 to 26: **Accessibility**
  - macOS 27: **Device Control and Data Access**
  - macOS 27.3 and later: **System & App Protection Override**. Click **+**, add TaboMac, then choose **Override System Protections**. macOS shows strong warnings here, because this grant is very broad.
- **Screen Recording** (optional). It shows live previews instead of app icons. If they don't appear, click **Reopen TaboMac** in Settings.

## Keys

| Key | What it does |
| --- | --- |
| ⌥ Tab, quick tap | Go to the previous window |
| ⌥ held, Tab | Open the switcher and move to the next app. ⇧ Tab moves back |
| ↓ or ` (the key above Tab) | Next window of the highlighted app. ↑ or ⇧ ` goes back |
| 1 to 9 | Highlight that window of the app. The numbers are on its previews |
| Arrow keys or mouse | Move around. After the last window of an app, ↓ goes to the row below |
| Release ⌥, Return, Space or click | Switch to the highlighted window |
| W or Delete, or the × | Close the highlighted window |
| M | Minimize it, or bring it back |
| Esc | Stay where you are |

A quick tap always goes to the window you used before, also when it belongs to the same app. If an app has more windows than fit, the last small cell shows how many are left out, such as **+3**. Click it, or press ↓, to see them. The line of key hints at the bottom can be turned off in Settings.

If you prefer one card per window, turn off **Group windows by app** in Settings.

Running apps with no open window come last. Choosing one opens it, like clicking it in the Dock. W and M do nothing there. You can turn these cards off in Settings.

In Settings you can use ⌘ Tab instead of, or as well as, ⌥ Tab.

## Privacy

TaboMac has no network code. Previews are taken only while the switcher is open and kept in memory only, and key presses are never stored.

## Known limits

- The download is for Apple silicon only.
- Windows on other Spaces, including full screen ones, are searched for at startup. A few apps don't let theirs be found. They get one card that says "Open on another desktop" until you have visited that Space once.
- While a password field is active, macOS hides the keyboard from other apps, so the shortcut does nothing.
- Minimized windows and windows of hidden apps show their real picture too. If macOS returns a blank one, the last good preview is used, or the app icon.
- It uses a few undocumented macOS calls to match windows, find them on other Spaces and picture minimized ones (`_AXUIElementGetWindow`, `_AXUIElementCreateWithRemoteToken`, `CGSMainConnectionID`, `CGSCopySpacesForWindows`, `CGSHWCaptureWindowList`), so it can't be sold on the Mac App Store. Distributing it yourself is fine.

## Build from source

You need Apple's command line tools (`xcode-select --install`).

```bash
./build.sh --install       # builds, copies to /Applications, opens it
./make-dmg.sh              # makes build/TaboMac.dmg
swift test                 # needs the full Xcode
```

The first build makes a signing certificate on your Mac, so that macOS remembers TaboMac's permissions between builds. It may ask for your login password once.

## Code

```
Sources/TaboCore/    keyboard rules, window order and card layout (unit tested)
Sources/TaboMac/
  KeyboardTap        catches the shortcut system-wide
  WindowScanner      lists windows, brings them forward, closes them
  WindowStore        keeps the list, most recently used first
  Spaces             tells open windows on other Spaces from closed ones
  Diagnose           `TaboMac --diagnose <file>`: window counts as JSON, no titles
  WindowPicture      one picture of one window, also when it is minimized
  Previews           window pictures (ScreenCaptureKit)
  Switcher*          the panel and the switching session
  SettingsView, Permissions, AppDelegate
```
