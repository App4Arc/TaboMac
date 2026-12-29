<div align="center">

<img src=".github/readme/icon.png" width="104" alt="">

# TaboMac

**Windows-style Alt+Tab and Dock previews for your Mac.**

<a href="https://tabomac.app4arc.com/download"><img src=".github/readme/download.svg" height="40" alt="Download TaboMac"></a>
<a href="https://tabomac.app4arc.com"><img src=".github/readme/try.svg" height="40" alt="Try TaboMac in your browser"></a>

<a href="https://tabomac.app4arc.com"><img src=".github/readme/demo.webp" width="680" alt="TaboMac switches between open windows and shows previews above the Dock"></a>

</div>

<table>
  <tr>
    <td width="50%" valign="top"><img src=".github/readme/browser.webp" width="100%" alt="Two browser windows shown above the Dock"><br><b>Look inside an app</b><br>Point at it in the Dock to see all its windows, live.</td>
    <td width="50%" valign="top"><img src=".github/readme/buttons.webp" width="100%" alt="A window preview with three round buttons"><br><b>Close, minimize, resize</b><br>Every preview has the buttons. The last window closed quits the app.</td>
  </tr>
  <tr>
    <td width="50%" valign="top"><img src=".github/readme/music.webp" width="100%" alt="A music panel above the Dock with play and skip buttons"><br><b>Skip a track</b><br>Control Spotify and Apple Music from the Dock.</td>
    <td width="50%" valign="top"><img src=".github/readme/calendar.webp" width="100%" alt="A list of the day's events above the Dock"><br><b>See your day</b><br>Point at Calendar for today's events.</td>
  </tr>
</table>

## Install

<img src=".github/readme/install.webp" width="100%" alt="1. Double-click Install TaboMac. 2. In System Settings, Privacy and Security, click Open Anyway. 3. Follow the setup assistant.">

You need a Mac with Apple silicon and macOS 14 or later. macOS blocks TaboMac the first time because Apple hasn't checked it. Close that message, then open **System Settings > Privacy & Security**, scroll down and click **Open Anyway**.

Then allow the two permissions TaboMac shows you: control of other apps, and Screen Recording if you want live previews.

## Keys

Hold <kbd>⌘</kbd>, press <kbd>Tab</kbd>, let go on the window you want.

| While you hold <kbd>⌘</kbd> | It does |
| :---: | --- |
| <kbd>Tab</kbd> | Next window. A quick tap goes back to the one before |
| <kbd>⇧</kbd> <kbd>Tab</kbd> | Previous window |
| <kbd>←</kbd> <kbd>↑</kbd> <kbd>↓</kbd> <kbd>→</kbd> | Move around. The mouse works too |
| <kbd>W</kbd> | Close the window |
| <kbd>M</kbd> | Minimize it, or bring it back |
| <kbd>F</kbd> | Fill the screen, or go back |
| <kbd>Esc</kbd> | Stay where you are |

Prefer <kbd>⌥</kbd> <kbd>Tab</kbd>, or both? Choose it in Settings.

## Good to know

<details><summary><b>New versions</b></summary><br>

TaboMac asks GitHub every six hours whether there is a new version. If there is, macOS shows a message and TaboMac shows a **Download** button. Open the new file and click **Update**; your settings stay. You can turn this off in Settings.

</details>

<details><summary><b>Permissions, step by step</b></summary><br>

On first launch, a Settings window opens and asks for two permissions:

- **Control of other apps** (required). It lets TaboMac catch the shortcut and switch windows. Apple has renamed this one:
  - macOS 14 to 26: **Accessibility**
  - macOS 27: **Device Control and Data Access**
  - macOS 27.3 and later: **System & App Protection Override**. Click **+**, add TaboMac, then choose **Override System Protections**. macOS shows strong warnings here, because this grant is very broad.
- **Screen Recording** (optional). It shows live previews instead of app icons. If they don't appear, click **Restart TaboMac** in Settings.

Two more are only for the extras in the Dock. macOS asks for them when you click **Allow** in the Dock panel or in Settings, never before:

- **Automation** of Spotify or Music (optional), to show and control what is playing.
- **Calendars** (optional), to show your events.

</details>

<details><summary><b>Your privacy</b></summary><br>

Nothing TaboMac sees leaves your Mac. Window previews stay in memory and are dropped 30 seconds after the last panel closes. Key presses are never stored. The only thing it asks the internet is which version is the newest, and it says nothing about you.

More on this, and on how windows are ordered and closed, is in [docs/DETAILS.md](docs/DETAILS.md).

</details>

<details><summary><b>Known limits</b></summary><br>

- The download is for Apple silicon only.
- Windows on other Spaces, including full screen ones, are searched for at startup. A few apps don't let theirs be found. They get one card that says "Open on another desktop" until you have visited that Space once.
- While a password field is active, macOS hides the keyboard from other apps, so the shortcut does nothing.
- macOS may show its screen recording dot in the menu bar while previews are taken.
- Minimized windows, windows of hidden apps and full screen windows on other desktops show their real picture too. If macOS returns a blank one, the last good preview is used, or the app icon.
- It uses a few undocumented macOS calls to match windows, find them on other Spaces and picture minimized ones (`_AXUIElementGetWindow`, `_AXUIElementCreateWithRemoteToken`, `CGSMainConnectionID`, `CGSCopySpacesForWindows`, `CGSHWCaptureWindowList`), and one to find where a download really is (`SecTranslocateCreateOriginalPathForURL`), so it can't be sold on the Mac App Store. Distributing it yourself is fine.

</details>

<details><summary><b>For developers</b></summary><br>

How to build TaboMac, and what each file does, is in [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md).

</details>

<div align="center">
<br>

<a href="https://app4arc.com"><img src=".github/readme/app4arc.svg" width="44" alt=""></a>

**Developed by [App4Arc](https://app4arc.com)**

[app4arc.com](https://app4arc.com) · [mail@app4arc.com](mailto:mail@app4arc.com) · [Privacy](https://app4arc.com/privacy)

</div>
