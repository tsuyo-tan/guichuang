<p align="center"><img src="Resources/Guichuang.png" width="88" alt="Guichuang"></p>
<h1 align="center">Guichuang · 归窗</h1>
<p align="center">Press ⌘D for the desktop. Press it again to pick up where you left off.</p>
<p align="center">macOS 14+ · Swift / AppKit · MIT &nbsp; · &nbsp; <a href="README.md">简体中文</a></p>

Guichuang is a small Mac menu bar utility for people who miss Win+D. It minimizes ordinary windows into the Dock, leaving the edges of your desktop clear.

| Action | Result |
| --- | --- |
| Press ⌘D | Minimize eligible windows on the current desktop. |
| Press ⌘D again | Restore that group and return focus to the window you were using. Previously minimized windows stay minimized. |
| Click the active app’s Dock icon | Minimize its visible windows. Click again to restore the group. |
| Click a background app with visible windows | Switch to the app. |
| Right-click, drag, or use modifier keys | Keep the usual Dock behavior. |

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
2. Choose **Open Accessibility**, then allow Guichuang in **System Settings → Privacy & Security → Accessibility**. Screen Recording permission is unnecessary.
3. Enable **Open at Login** in the menu bar if desired.

If DockMinimize is running, Guichuang lets it handle Dock clicks. You can quit DockMinimize from Guichuang’s menu to take over. Disable the original app’s login item separately if you no longer use it.

## Privacy and limitations

- Guichuang runs locally with no network calls. It observes mouse events to identify Dock clicks and uses system hotkeys. It does not record typed text, window titles or screenshots.
- Window groups live in memory and reset when switching Spaces or quitting. Full-screen windows, modal dialogs and windows that reject minimization can remain visible.
- Guichuang reads DockMinimize’s app exclusion list if present. It omits the original app’s thumbnail previews and shake-to-focus feature.
- Local builds are ad hoc signed for the current Mac’s architecture. If an update stops responding even with permission enabled, quit Guichuang and remove and re-add its Accessibility entry.
- Matching windows relies on the private macOS function `_AXUIElementGetWindow`. OS updates can affect compatibility.

## Tests

```sh
./build.sh --test       # Hotkeys, click handling, window groups and focus
./build.sh --windows    # Three real windows in a local test process
./Tests/trial.sh        # Two fixture apps and an authorized installation
```

The last check opens two temporary applications. It verifies that the intended windows minimize and restore, the original window regains focus, and a previously minimized window stays minimized. You can specify the installation path with `./Tests/trial.sh "/Applications/归窗.app"`. It does not synthesize keyboard or mouse input.

## Credits and license

Guichuang is independently maintained and derives its Dock interaction and window management code from [oidd/DockMinimize 1.0.8](https://github.com/oidd/DockMinimize/tree/af045d228a9be4c2a55f68eb2580c9b1493cfcbc). It retains the upstream copyright notice and [MIT license](LICENSE).
