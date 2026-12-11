# Juggle

<img src="Resources/AppIcon.png" width="100" align="right" alt="Juggle app icon">

**The all-in-one window manager for macOS.**

Managing windows on a Mac can be a mess. You hit ⌘Tab, land in the right app, and still have to hunt for the window you wanted.

Juggle gives ⌘Tab a big upgrade. Switch directly to individual windows across Spaces, see a preview of the selected window, or type a few letters to find it. Juggle can automatically hide apps you haven't used in a while. When you want to rearrange your workspace, drag a window to a screen edge or corner to snap it into place, or use a keyboard shortcut.

It's free, open source, and runs entirely on your Mac from the menu bar.

<p align="center">
  <img src="docs/screenshots/switcher-panel.png" width="460" alt="The Juggle switcher listing ten windows from several apps, with one selected">
</p>

## Get started

**You'll need macOS 13 or later and Swift 6.0 or later.** Apple's Command Line Tools are enough. If you don't have them, run `xcode-select --install` in Terminal and finish the installer.

Run these commands in Terminal.

```sh
git clone https://github.com/jrafailov/juggle.git
cd juggle
./scripts/install.sh
```

The script builds Juggle, installs it in `~/Applications`, and opens the welcome window.

1. Under **Allow Accessibility**, click **Open Settings** and enable Juggle. This lets Juggle list, switch to, and move your windows.
2. Hold **⌘** and tap **Tab**. Keep holding **⌘** to see your windows and type part of an app name or window title. Release **⌘** to switch.
3. Try **⌥S** to search all windows, or **⌃⌥←** and **⌃⌥→** to snap the current window to either side of the screen.

If you want window previews on macOS 14 or later, grant **Screen Recording** and relaunch Juggle. You can also turn on **Launch at Login** from the menu bar. To return to settings, choose **Open Juggle…** from the menu bar, or open Juggle from Spotlight.

## Switch, snap, and tidy

- **Switch across Spaces.** Juggle shows your most recently used windows first, including minimized windows and windows from hidden apps. Picking one brings it back. Apps with no open windows appear at the end. To use the built-in macOS switcher again, turn off **Replace ⌘Tab and ⌘\`** in the menu bar.
- **Arrange windows with the keyboard or mouse.** Drag a window to a side for a half, a corner for a quarter, or the top to maximize it. A preview box shows where it will land. Change the keyboard shortcuts in **Window Snapping**. If you use Rectangle, you can turn off Juggle's keyboard snapping from the menu bar.
- **Clear some space.** Press **⌃⌥M** to keep your three most recently used visible apps on screen and hide the rest. In **Tidy**, you can change that number or turn on automatic hiding, which is off by default. Set an inactivity limit or a cap on visible apps. The timer counts time while you're using your Mac, and Juggle leaves the active app and full-screen apps alone.

<p align="center">
  <img src="docs/screenshots/drag-to-snap.png" width="720" alt="A preview box covering the left half of the screen while a window is dragged to the left edge">
  <br>
  <em>Dragging a window to the left edge. The box shows where it will land.</em>
</p>

<p align="center">
  <img src="docs/screenshots/snapping.png" width="49%" alt="The Window Snapping settings page, with a shortcut for each position">
  <img src="docs/screenshots/tidy.png" width="49%" alt="The Tidy settings page, with the hide-after and keep-at-most options">
  <br>
  <em>Snapping shortcuts and tidy rules are set in Juggle's window.</em>
</p>

## Shortcut reference

⌘ Command · ⌥ Option · ⌃ Control · ⇧ Shift

You can change the search shortcut in **Switcher**, the snapping shortcuts in **Window Snapping**, and the cleanup shortcut in **Tidy**.

### Window switcher

| Shortcut | What it does |
| --- | --- |
| `⌘Tab` | Open the switcher or select the next window. A quick tap goes straight to your previous window. |
| `⌘⇧Tab` or `` ⌘` `` with the switcher open | Select the previous window |
| `` ⌘` `` on its own | Cycle through windows in the current app. `` ⌘⇧` `` goes backward. |
| Type while holding `⌘` | Filter by app name or window title. Delete removes the last character. |
| Arrow keys | Move the selection |
| Release `⌘` or press Return | Switch to the selected window |
| Esc | Cancel |

### Window search

| Shortcut | What it does |
| --- | --- |
| `⌥S` | Open or close search. Type a few letters to find a window. |
| `↑` / `↓`, `Tab` / `⇧Tab`, or `⌃P` / `⌃N` | Move the selection |
| Return or click a result | Switch to the selected window |
| `⌘1`–`⌘9` | Jump to the window in that row |
| `⌘W` | Close the selected window |
| Esc | Close search |

### Window snapping

| Shortcut | What it does |
| --- | --- |
| `⌃⌥←` / `⌃⌥→` / `⌃⌥↑` / `⌃⌥↓` | Snap to the left, right, top, or bottom half. Repeat the left or right shortcut to move to a display in that direction. |
| `⌃⌥U` / `⌃⌥I` / `⌃⌥J` / `⌃⌥K` | Snap to the top-left, top-right, bottom-left, or bottom-right quarter |
| `⌃⌥D` / `⌃⌥F` / `⌃⌥G` | Snap to the first, center, or last third |
| `⌃⌥E` / `⌃⌥T` | Snap to the first or last two-thirds |
| `⌃⌥Return` | Maximize |
| `⌃⌥C` | Center |
| `⌃⌥=` / `⌃⌥-` | Make the window larger or smaller |
| `⌃⌥⌘←` / `⌃⌥⌘→` | Move to the previous or next display |
| `⌃⌥Delete` | Restore the window's size and position from before snapping |

## Privacy and macOS compatibility

Juggle has no networking code, accounts, analytics, or update checks. Settings are stored locally. Window titles, recent window activity, and preview images stay in memory.

Juggle uses undocumented macOS APIs to take over the switcher shortcuts and find and focus windows on other Spaces. A macOS update could affect those features. Secure Input, which macOS uses in some password fields, can temporarily prevent Juggle from receiving ⌘Tab. If the macOS switcher stays unavailable after a crash, relaunch Juggle or log out and back in.

## Contributing

Juggle was built by prompting an AI, and there are still rough edges. Bug reports and pull requests are welcome. If something goes wrong, include your macOS version and the steps that reproduce it. [Open an issue](https://github.com/jrafailov/juggle/issues/new).

```sh
./scripts/dev.sh                 # Build and relaunch the debug app
./scripts/test.sh                # Run the unit tests
./scripts/bench.sh               # Measure resource use and switcher speed with Juggle running
swift scripts/make-icon.swift    # Regenerate the app icon
./scripts/screenshots.sh         # Regenerate the README screenshots
```

Local builds use a fixed signing requirement so the Accessibility grant can survive rebuilds. Set `JUGGLE_SIGN_IDENTITY` to use a signing certificate for release builds.

A sample benchmark on an M-series MacBook with 18 windows open measured about 0.1% idle CPU, one idle wakeup per second, and 65 MB of memory. Building the switcher list took about 3 ms at the median, with a 120 ms delay before the panel appears. Filtering took about 0.03 ms.

On the roadmap are live window tracking via AXObserver, better search ranking, and universal release builds for Apple silicon and Intel Macs.

The window switcher was inspired by [Contexts](https://contexts.co), and the snapping shortcuts by [Rectangle](https://rectangleapp.com).

## License

[MIT](LICENSE)
