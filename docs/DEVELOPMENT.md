# Building TaboMac

You need Apple's command line tools (`xcode-select --install`).

```bash
./build.sh --install       # builds, copies to /Applications, opens it
./make-dmg.sh              # makes build/TaboMac.dmg
swift test                 # needs the full Xcode
```

The first build makes a signing certificate on your Mac, so that macOS remembers TaboMac's permissions between builds. It may ask for your login password once.

## Releases

Raise `CFBundleVersion` in `Resources/Info.plist` by one, even if the version stays the same: installed copies compare that number with the "Build" line in the release. Write what is new in `RELEASE.md`, build the disk image on App4Arc's own Mac with `./make-dmg.sh`, push it as `files/TaboMac.dmg` to the branch `release-files`, and run the **Publish** workflow on main.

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
  Release, Updates   asks GitHub for the newest version (Release is in TaboCore)
  Maker              the "Developed by App4Arc" card
  Pictures           pictures of the windows for checks. Debug builds only
  Installer, Setup*  the setup assistant when opened from the disk image
  SettingsView, Permissions, AppDelegate
```
