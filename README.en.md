<p align="center"><img src="Resources/Guichuang.png" width="88" alt="Guichuang"></p>
<h1 align="center">Guichuang · 归窗</h1>
<p align="center">Press ⌘D for the desktop. Press it again to pick up where you left off.</p>
<p align="center">macOS 14+ · Swift / AppKit / SwiftUI · MIT &nbsp; · &nbsp; <a href="README.md">简体中文</a></p>

Guichuang is a small Mac menu bar utility for people who miss Win+D. It minimizes ordinary windows into the Dock, leaving the edges of your desktop clear.

<p align="center"><img src="Resources/Overview.en.png" width="684" alt="Example of Guichuang’s settings in dark mode"></p>

## Open Guichuang

Double-click Guichuang in Applications, or choose **Open Guichuang…** in the menu bar. Closing the window keeps the shortcut and Dock clicks running. When opened at login the app stays in the menu bar.

- **Overview** shows Accessibility and service status. Click the keycaps to change the shortcut.
- **Dock** lets you minimize all visible windows of the active app or only its front window.
- **Show Desktop** lets you record a shortcut using ⌘, ⌥ or ⌃ with an ANSI letter or digit and optional ⇧. Esc cancels. Turn off **Return to the original window** to let macOS choose the foreground window.
- **Exceptions** keeps selected apps out of desktop actions and leaves their Dock clicks to macOS. Changes apply immediately.
- **General** controls launch at login, Chinese or English interface language, and manual checks for new source versions on GitHub.
- **About** links to the repository, license and upstream project.

## Default controls

| Action | Result |
| --- | --- |
| Press ⌘D | Minimize eligible windows on the current desktop. |
| Press ⌘D again | On a clear desktop, restore the group with the original window in front. Previously minimized windows stay minimized. |
| Click the active app’s Dock icon | Minimize its visible windows. Click again to restore the group. |
| Click a background app with visible windows | Switch to the app. |
| Right-click, drag, or use modifier keys | Keep the usual Dock behavior. |

If you minimize two documents and open a browser, ⌘D minimizes the browser. The next press restores the browser alone. Both documents remain in the Dock.

Guichuang requests restoration in one batch and aims to keep the original window in front. Windows from the same app can animate one at a time and briefly expose another window. If the app is in front but temporarily reports no focused window, Guichuang checks again before raising it. Clicking, typing or scrolling cancels further focus correction.

If the app reopens a window during the Dock click, Guichuang checks the original window and retries once. A new click or keystroke cancels the retry.

**Shortcut conflicts** — A global ⌘D overrides app shortcuts such as bookmarking a page or duplicating a file in Finder. Open **Desktop Shortcut** in the menu bar and choose ⌥⇧⌘D, ⌃⌥⌘D, or Off. Dock clicks and launch at login are separate options.

## Build and install

Use macOS 14 or later with Xcode Command Line Tools. There are no third-party Swift dependencies. If you have already downloaded the source, start at the third command from the project root.

```sh
git clone https://github.com/tsuyo-tan/guichuang.git
cd guichuang
./build.sh
open build
```

1. Move the built app, **归窗.app**, to Applications before opening it.
2. In **Overview**, choose **Open Accessibility Settings…**, then allow Guichuang in **System Settings → Privacy & Security → Accessibility**. Screen Recording permission is unnecessary.
3. Enable **Open at Login** in **General** if desired.

If DockMinimize is running, Guichuang lets it handle Dock clicks. You can quit DockMinimize from Guichuang’s menu to take over. Disable the original app’s login item separately if you no longer use it.

## Privacy and limitations

- Window management is local. Guichuang observes mouse events for Dock clicks and registers system hotkeys. Recording a new combination only listens within the recorder sheet. Guichuang does not log typed text, window titles or screenshots.
- Only **Check for Updates** queries public GitHub tags. No account or personal settings are sent. There is no automatic download or installation. External links open in your browser.
- Window groups live in memory and reset when switching Spaces or quitting. Full-screen windows, modal dialogs and windows that reject minimization can remain visible.
- Guichuang imports DockMinimize’s exclusion list once, then saves its own changes independently. It omits the original app’s thumbnail previews and shake-to-focus feature.
- Local builds are ad hoc signed for the current Mac’s architecture. If an update stops responding even with permission enabled, quit Guichuang and remove and re-add its Accessibility entry.
- Matching windows relies on the private macOS function `_AXUIElementGetWindow`. OS updates can affect compatibility.

## Tests

```sh
./build.sh --test       # Preferences, launch events, shortcuts, clicks, focus and updates
./build.sh --settings   # Localized settings, both appearances and window reopening with test data
./build.sh --windows    # Three real windows in a local test process
./Tests/trial.sh --single # Delayed focus and redundant writes on one window
./Tests/trial.sh --pair   # Animation order with one window per app
./Tests/trial.sh          # Multiple windows across two fixture apps
```

The last check opens two temporary applications. It verifies that the intended windows minimize and restore, the original window stays on top during the transition and regains focus, and a previously minimized window stays minimized. It also forces one fixture window to reopen and checks that the retry and the next restore touch only that window. You can specify the installation path with `./Tests/trial.sh "/Applications/归窗.app"`. It does not synthesize keyboard or mouse input.

## Credits and license

Guichuang is independently maintained and derives its Dock interaction and window management code from [oidd/DockMinimize 1.0.8](https://github.com/oidd/DockMinimize/tree/af045d228a9be4c2a55f68eb2580c9b1493cfcbc). It retains the upstream copyright notice and [MIT license](LICENSE).
