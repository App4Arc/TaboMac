# How TaboMac works in detail

## The order of windows

Apps are in the order you last used them, and so are the windows of each app. A quick tap always goes to the window you used before, also when that is not the next card. With many windows all cards get smaller together, and then the switcher scrolls.

Running apps with no open window come last. Choosing one opens it, like clicking it in the Dock. W or the red button quits it. An app whose last window you just closed gets no such card, unless it stays open. You can turn these cards off in Settings, and the line of key hints too.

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

TaboMac makes one kind of request: every six hours it asks `api.github.com` for its newest release, without anything about you or your windows. GitHub sees your IP address, as with any request. Settings can turn it off. It never downloads or installs anything by itself, and the Download button only opens files under `github.com/App4Arc/TaboMac/releases`.

Window previews are taken only while the switcher or a Dock panel is open. They are kept in memory only, and dropped 30 seconds after the last panel closed. Key presses are never stored.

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
