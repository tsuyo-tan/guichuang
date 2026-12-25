<p align="center"><img src="Resources/Guichuang.png" width="88" alt="Guichuang"></p>
<h1 align="center">Guichuang · 归窗</h1>
<p align="center">Press ⌘D for the desktop. Press it again to pick up where you left off.</p>
<p align="center">
  <a href="https://github.com/tsuyo-tan/guichuang/releases/download/v1.3.4/Guichuang-1.3.4-universal.dmg"><strong>Download Guichuang 1.3.4 (DMG)</strong></a>
  &nbsp; · &nbsp; <a href="https://github.com/tsuyo-tan/guichuang/releases/tag/v1.3.4">Release notes and checksum</a>
  &nbsp; · &nbsp; <a href="#credits-and-license">MITNC-1.0</a>
  &nbsp; · &nbsp; <a href="README.md">简体中文</a>
</p>
<p align="center">macOS 14 or later · Apple silicon and Intel · No Xcode required<br>
  Apple has not notarized this build. macOS may block the first launch. <a href="#install-and-get-started">Installation guide</a>
</p>

Guichuang is a small Mac menu bar utility for people who miss Win+D. It minimizes ordinary windows into the Dock, leaving the edges of your desktop clear.

## Install and get started

1. **Install the app.** Open the downloaded DMG. Drag Guichuang (归窗) on the left to Applications on the right. Eject the disk image once the copy finishes.
2. **Open Guichuang** from Applications in Finder. If macOS cannot verify the developer, read the security note below.
3. **Allow window control.** In **Overview**, click **Open Accessibility Settings…** and enable Guichuang under **Privacy & Security → Accessibility**. Screen Recording access is unnecessary.
4. **Try ⌘D.** Once the status reads **Active**, open a regular window. Press **⌘D** to show the desktop, then press it again to restore the window.

> **First launch** — This build has an ad hoc signature and has not been notarized by Apple. If macOS cannot verify the developer, first confirm that the download came from this project and has not been altered. Only then follow [Apple’s guidance](https://support.apple.com/en-us/102445) to find **Open Anyway** for Guichuang in **System Settings → Privacy & Security**. Stop if macOS says the app is damaged or will harm your Mac.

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

## Build from source (optional)

Use macOS 14 or later with Xcode Command Line Tools. There are no third-party Swift dependencies. If you have already downloaded the source, start at the third command from the project root.

```sh
git clone https://github.com/tsuyo-tan/guichuang.git
cd guichuang
./build.sh
open build
```

Move **归窗.app** to Applications, then follow the [first launch instructions](#install-and-get-started) above. Enable **Open at Login** in **General** if desired.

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

tsuyo-tan independently maintains Guichuang. Original Guichuang contributions on this branch use the [MIT + NO CLAUDE License (MITNC-1.0)](LICENSE). The source is available under terms that exclude specific parties and therefore fall outside the [OSI Open Source Definition](https://opensource.org/osd).

- **Scope.** Section 2 excludes Anthropic, its affiliates and other parties defined there. Independent users may choose their own tools for their own non-Anthropic purposes. Redistributions and derivatives must retain the required notices and Section 2 restrictions.
- **Upstream code.** Dock interaction and window management derive from [oidd/DockMinimize 1.0.8](https://github.com/oidd/DockMinimize/tree/af045d228a9be4c2a55f68eb2580c9b1493cfcbc). The original upstream code retains its attribution and [MIT license](LICENSES/DockMinimize-MIT.txt).
- **Earlier releases.** Copies already distributed under MIT retain those terms, including the 1.3.4 DMG linked above and its source. See the [v1.3.4 license](https://github.com/tsuyo-tan/guichuang/blob/v1.3.4/LICENSE).
