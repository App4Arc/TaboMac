# TaboMac

Windows-style Alt+Tab and taskbar previews for the Mac. Hold **⌥ Option**, press **Tab**, and pick any open window. Or point at an app in the Dock to see its windows live.

The Mac's own ⌘ Tab only switches between apps. TaboMac shows the windows themselves, so you go straight to the one you want.

## Features

- **One card per window, all the same size.** Windows of one app sit side by side, the last used first.
- **Dock previews.** Rest the pointer on a running app's Dock icon to see all its windows live. Click one to switch to it.
- **Music and calendar in the Dock.** Spotify and Apple Music show the track, with previous, play and next. Calendar shows the day's events, with arrows to go from day to day.
- **Every window counts:** windows on other desktops, full screen, minimized and hidden ones too.
- **A quick tap** of ⌥ Tab goes back to the window you used before.
- **Close, minimize and resize** any window right from its preview, in the switcher and in the Dock panel. Closing an app's last window quits the app.
- **Keyboard or mouse,** whichever you like.
- **Private.** No network code, and nothing is saved to disk except your settings.

## Install

You need a Mac with **Apple silicon** and **macOS 14 or later**. So far TaboMac has only been tested on macOS 27.3.1.

1. Download **TaboMac.dmg** from the [Releases](https://github.com/mahmudulmashrafe/TaboMac/releases) page and open it.
2. Double-click **Install TaboMac**.
3. TaboMac is not notarized by Apple, so macOS blocks it the first time. Close the message, go to **System Settings > Privacy & Security**, scroll down and click **Open Anyway**.
4. The setup assistant opens:
   - **Introduction**: what TaboMac does, and its version
   - **Location & Options**: for all users or just you, and whether TaboMac opens at login, shows windows from the Dock, and quits apps with their last window
   - **Installation**: copies TaboMac and starts it
   - **Summary**: click **Done**. The installer disk ejects itself

To update, do the same again and click **Update**. The old version goes to the Trash, and your settings stay.

TaboMac opens by itself when you log in. To change that, turn off **Open at login** in its Settings.

## Permissions

On first launch, a Settings window opens and asks for two permissions:

- **Control of other apps** (required). It lets TaboMac catch the shortcut and switch windows. Apple has renamed this one:
  - macOS 14 to 26: **Accessibility**
  - macOS 27: **Device Control and Data Access**
  - macOS 27.3 and later: **System & App Protection Override**. Click **+**, add TaboMac, then choose **Override System Protections**. macOS shows strong warnings here, because this grant is very broad.
- **Screen Recording** (optional). It shows live previews instead of app icons. If they don't appear, click **Restart TaboMac** in Settings.

Two more are only for the extras in the Dock. macOS asks for them when you click **Allow** in the Dock panel or in Settings, never before:

- **Automation** of Spotify or Music (optional), to show and control what is playing.
- **Calendars** (optional), to show your events.

## Keys

| Key | What it does |
| --- | --- |
| ⌥ Tab, quick tap | Go to the previous window |
| ⌥ held, Tab | Open the switcher and move to the next card. ⇧ Tab moves back |
| Arrow keys or mouse | Move around |
| Release ⌥, Return, Space or click | Switch to the highlighted window |
| W or Delete, or the red button | Close the highlighted window. The app quits with its last one |
| M, or the yellow button | Minimize it, or bring it back |
| F, or the green button | Fill the screen, or go back to the size before |
| Esc | Stay where you are |

Apps are in the order you last used them, and so are the windows of each app. A quick tap always goes to the window you used before, also when that is not the next card. With many windows all cards get smaller together, and then the switcher scrolls.

Running apps with no open window come last. Choosing one opens it, like clicking it in the Dock. W or the red button quits it. An app whose last window you just closed gets no such card, unless it stays open. You can turn these cards off in Settings, and the line of key hints too.

In Settings you can use ⌘ Tab instead of, or as well as, ⌥ Tab.

## Close, minimize and resize

The card you point at or have highlighted shows three buttons, the same in the switcher and in the Dock panel. The view stays open when you use them.

- **Green** fills the screen without the menu bar and the Dock, and a second click goes back. Rest the pointer on it for the left half, the right half or the whole screen. It is gray for windows that can't be resized. A window in full screen leaves full screen first.
- **Red** closes that window only. If it is the app's last window, counting other desktops, minimized and hidden ones, the app quits too.

An app that doesn't quit within about 4 seconds is forced to, unless it seems to be asking something, such as whether to save. Then it comes to the front and you decide. If TaboMac can't be sure that a window is the last one, it looks again for a few seconds and quits the app only once no window is left. Finder and other parts of macOS are never quit. Finder's card goes away with its last window.

In Settings, **When I close an app's last window** can be changed to **Force quit at once**, which loses unsaved changes without a question, or **Only close the window**.

## Dock previews

Rest the pointer on the icon of a running app for a moment. The panel stays open while the pointer is on the icon or the panel, and closes soon after it leaves. A click or right-click on the icon works as always and closes the panel. An app with no window shows no panel, unless it has music controls or events.

Settings has a switch each for Dock previews, music controls and calendar events. All are on at first.

## Privacy

TaboMac has no network code. Window previews are taken only while the switcher or a Dock panel is open. They are kept in memory only, and dropped 30 seconds after the last panel closed. Key presses are never stored.

- **Calendar:** events are read only while they are shown. They are never stored, changed or sent anywhere.
- **Music:** the track and artist are read only while the panel of that app is open. Artwork is shown only if the app hands over the picture itself, which Apple Music does. Spotify only gives a web address, so its icon is shown instead.
- **Dock:** the Dock tells TaboMac which icon the pointer is on. The pointer itself is followed only while it is on an app icon or a panel is open.

## Security

- macOS blocks other programs from loading code into TaboMac or reading its memory (hardened runtime).
- TaboMac takes no commands from other programs: no web address of its own, no scripting, no options when it is started.
- An update is installed only if it is intact and signed with the same certificate as the installer. This is checked before and after it is copied.
- macOS marks downloaded apps and blocks them until you click **Open Anyway**. You do that once, for the installer. The installer then clears that mark (`com.apple.quarantine`) from the copy it has just put into Applications, so macOS doesn't ask about it again. It does so only if that copy is intact, signed with the same certificate and exactly the same build as the installer you allowed. Nothing else is touched.
- TaboMac never asks for an administrator password.
- It is signed with a certificate made on the developer's Mac, not one from Apple. So macOS can't tell you who made it, and you have to click **Open Anyway**. Download it only from this page.

## Known limits

- The download is for Apple silicon only.
- Windows on other Spaces, including full screen ones, are searched for at startup. A few apps don't let theirs be found. They get one card that says "Open on another desktop" until you have visited that Space once.
- While a password field is active, macOS hides the keyboard from other apps, so the shortcut does nothing.
- macOS may show its screen recording dot in the menu bar while previews are taken.
- Minimized windows, windows of hidden apps and full screen windows on other desktops show their real picture too. If macOS returns a blank one, the last good preview is used, or the app icon.
- It uses a few undocumented macOS calls to match windows, find them on other Spaces and picture minimized ones (`_AXUIElementGetWindow`, `_AXUIElementCreateWithRemoteToken`, `CGSMainConnectionID`, `CGSCopySpacesForWindows`, `CGSHWCaptureWindowList`), and one to find where a download really is (`SecTranslocateCreateOriginalPathForURL`), so it can't be sold on the Mac App Store. Distributing it yourself is fine.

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
Sources/TaboCore/    keyboard rules, window order, layouts, Dock hover rules and
                     day navigation (unit tested)
Sources/TaboMac/
  KeyboardTap        catches the shortcut system-wide
  WindowScanner      lists windows, brings them forward, closes, minimizes
                     and resizes them
  WindowStore        keeps the list, most recently used first
  WindowActions      close, minimize, resize and quit, for both panels
  CardButtons        the buttons on a preview
  Spaces             tells open windows on other Spaces from closed ones
  Diagnose           window counts for finding problems. Debug builds only
  WindowPicture      one picture of one window, also when it is minimized
  Previews           window pictures (ScreenCaptureKit)
  Switcher*          the panel and the switching session
  DockWatcher        which Dock icon the pointer is on, told by the Dock
  DockPanel*         the panel beside the Dock
  LivePreviews       live window pictures for that panel
  MusicRemote        Spotify and Apple Music, through fixed AppleScripts
  CalendarReader     one day's events (EventKit, read only)
  Installer, Setup*  the setup assistant when opened from the disk image
  SettingsView, Permissions, AppDelegate
```

---

Developed by [App4Arc](https://app4arc.mahmudulmashrafe.com)
