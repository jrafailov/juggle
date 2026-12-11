# Juggle

<img src="Resources/AppIcon.png" width="128" align="right" alt="Juggle icon">

**An all-in-one window manager for macOS.** Free, open source, and fast.

If you write code, you know the deal. A few hours in you've got three editors, five terminals, a dozen browser windows and a couple of docs open across every Space, and macOS does a pretty bad job of helping you keep track of any of it. ⌘Tab only knows about apps, windows pile up on top of each other, and you lose your train of thought hunting for the one you wanted.

Juggle fixes that. Jump straight from window to window, find anything by typing a few letters, snap windows into place from the keyboard, and let the apps you've stopped using quietly tuck themselves away. It runs in the background, stays light on memory, and responds instantly, so it streamlines your flow instead of getting in the way.

It brings together the best parts of two apps I love, [Contexts](https://contexts.co) for switching and [Rectangle](https://rectangleapp.com) for snapping, plus a smart auto-hider, in one small app. Both are great; go check them out.

**Why open source?** Writing code is cheap now. A tool this useful should just be free for anyone who wants it.

> **Disclaimer: this app is completely vibe coded.** It was built by prompting an AI, not written line by line by hand. It works well for me and has a test suite, but expect rough edges. It uses undocumented macOS APIs and needs Accessibility permission, so read the code if that matters to you, and use it at your own risk. Bug reports and PRs are welcome.

**100% local.** Everything runs on your own machine, and nothing is ever sent to any server, anywhere. Juggle has no networking code at all: no accounts, no analytics, no telemetry, no update checks. Your settings live in a single preferences file on your Mac, and window titles and recency are only kept in memory.

## Features

- **⌘Tab switches windows, not apps**: every window on every Space, most recently used first.
  Apps with no open windows are listed too.
- **⌘` switches between the current app's windows**
- **Type to filter**: while holding ⌘, type to filter the list (a text bar shows what you typed)
- **⌥S search**: fuzzy search across all windows
- Minimized and hidden windows are included and restored when you pick them
- **Window snapping** with Rectangle-style ⌃⌥ shortcuts, all remappable
- **Drag to snap**: drag a window to a screen edge or corner and a preview box shows where it
  will land. Sides give halves, the top maximizes, corners give quarters.
- **Auto-hide**: apps you haven't touched in a while (or the least recently used ones, once too
  many are visible) get hidden, just like ⌘H, so nothing piles up in the Dock. Only counts time
  you're actually at the Mac, and never touches the app you're in. Off by default.
- **⌃⌥M tidy up**: one key hides everything except the apps you used most recently
- **Window previews** of the selected window (optional, needs Screen Recording)
- Fast: apps are queried in parallel with a per-app timeout, so a frozen app never stalls the panel
- Lives in the menu bar. Open Juggle from Spotlight or Applications to get its window: a welcome
  guide, settings, every shortcut, and exactly what each permission is for
- Starts at login if you want it to

## Keys

**Hold ⌘**

| Key | Action |
| --- | --- |
| ⌘Tab | Open switcher / next window |
| ⌘⇧Tab or ⌘` | Previous window |
| ⌘` (on its own) | Switch between the current app's windows (⌘⇧` goes back) |
| Type | Filter the list (fuzzy match on app name and window title) |
| Delete | Delete last typed character |
| Arrows | Move selection |
| Release ⌘ or Enter | Switch to selected window |
| Esc | Cancel |

A quick ⌘Tab flips to your previous window without showing the panel.
Untick “Replace ⌘Tab and ⌘`” in the menu bar menu to get the macOS shortcuts back.

**⌥S search**

| Key | Action |
| --- | --- |
| ⌥S | Open / close search |
| ↑ ↓ / Tab / ⌃N ⌃P | Move selection |
| Enter or click | Switch to window |
| ⌘1–⌘9 | Switch to that row |
| ⌘W | Close selected window |
| Esc | Dismiss |

### Window snapping (Rectangle-style, ⌃⌥)

| Key | Action |
| --- | --- |
| ⌃⌥ ← → ↑ ↓ | Left / right / top / bottom half (repeat ← or → to move to the next display) |
| ⌃⌥ U I J K | Top-left / top-right / bottom-left / bottom-right quarter |
| ⌃⌥ D F G | First / center / last third |
| ⌃⌥ E T | First / last two-thirds |
| ⌃⌥ Return | Maximize |
| ⌃⌥ C | Center |
| ⌃⌥ = / - | Larger / smaller |
| ⌃⌥⌘ ← → | Move to previous / next display |
| ⌃⌥ Delete | Restore the original size |

Turn snapping off from the menu bar icon if you keep using Rectangle.

### Tidy up

| Key | Action |
| --- | --- |
| ⌃⌥M | Hide everything except your 3 most recently used apps (number and shortcut are configurable) |

## Build

Requires macOS 13+ and Swift 6.0+ (Command Line Tools are enough, Xcode not required).

```sh
./scripts/install.sh     # release build, installs ~/Applications/Juggle.app and launches it
./scripts/dev.sh         # fast debug loop: build, sign, relaunch build/Juggle.app
./scripts/test.sh        # unit tests (Swift Testing)
./scripts/bench.sh       # idle CPU / wakeups / memory, and switcher timings
swift scripts/make-icon.swift   # regenerate Resources/AppIcon.icns
```

On first launch Juggle opens a welcome window that walks through the permissions: **Accessibility**
(required) and **Screen Recording** (optional, for previews). Turn on **Start Juggle when you log in**
there or in the menu.

### Performance

`./scripts/bench.sh` on an M-series MacBook with 18 windows open:

| | |
| --- | --- |
| Idle CPU | ~0.1% |
| Idle wakeups | ~1 per second |
| Memory | ~65 MB |
| Building the ⌘Tab list | ~3 ms median (the panel appears after 120 ms) |
| Filtering as you type | ~0.03 ms |

> **Rebuilding:** builds are ad-hoc signed with a fixed designated requirement (the bundle ID), so the
> Accessibility grant survives rebuilds. Set `JUGGLE_SIGN_IDENTITY` to sign with a real certificate instead.

## Known limitations

- Juggle uses undocumented macOS functions (like AltTab and yabai do) to replace ⌘Tab/⌘`, list windows
  on other Spaces, and focus them. A future macOS update could break these.
- The system ⌘Tab/⌘` are disabled while Juggle runs.
  Juggle re-enables it on quit, Ctrl-C, or kill; after a hard crash, relaunch Juggle or log out to restore it.
- While a password field has focus (Secure Input), macOS blocks Juggle's key tap, so ⌘Tab won't respond.

## Roadmap

- Live window tracking via AXObserver (instant open, no snapshot)
- Better fuzzy ranking (optimal alignment, acronym matching)
- Universal (arm64 + x86_64) release builds

## License

MIT
