# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Overview

This is a Hammerspoon configuration for macOS automation and window management. Hammerspoon uses Lua for scripting and provides APIs to interact with macOS applications, windows, keyboard events, and system features.

## Architecture

### Entry Point
- `init.lua` - Main config file that loads all modules. After changes, Hammerspoon shows an alert "Hammerspoon: config loaded"

### Module Loading Pattern
All modules are loaded via `require()` and typically return a table of functions or use global registration (hotkeys, watchers). Modules are standalone `.lua` files in the root directory.

### Key Modules

**HyperMode** (`HyperMode.lua`)
- Implements a modal keyboard system using RecursiveBinder Spoon
- Leader: Ctrl+Cmd+Space, or tap Right Cmd alone (Keyboard)
- Creates nested keybinding menus for window management, app switching, mission control, etc.
- Depends on: WindowManagement, MousePointer, Application, MissionControl modules

**Keyboard** (`Keyboard.lua`) — the only key-remapping event tap; one modifier state for everything
- Right Cmd is a combo key and is invisible to every app/tap after ours (its flagsChanged is dropped, its bits stripped):
  - hold + h/j/k/l → real arrows, rewritten in place (keeps repeat and keyUp pairing); Shift/Alt/Ctrl and Left Cmd combine (Ctrl+← switches Space, Cmd+← line start)
  - hold + any other key → Hyper (Ctrl+Opt+Shift+Cmd) + that key, posted as new events tagged with `eventSourceUserData` so the tap lets them through. Right Cmd+Space = Hyper+Space = Spotlight (onetimesetup_osx `lgreen_onetimesetup_macos_spotlight_hotkey`); Alfred keeps Cmd+Space
  - tap alone (< 0.3 s, nothing else pressed) → HyperMode's leader menu (`keyboard.setLeader`)
- Control tapped alone (< 0.5 s) → Escape. Modifier events are observed, never dropped (dropping them hid ⌘-release from BetterCmdTab). Starts enabled; toggled from the Toggles picker. Relies on the OS mapping Caps Lock → Control (`lgreen_onetimesetup_macos_capslock_control`)
- Remote desktop / VM app frontmost (`REMOTE` list, by app name) → every key passes through untouched
- Watchdog: re-enables the tap if macOS disables it; re-heads it (stop + start) on app launch and every 30 s when idle, because the newest tap runs first and later apps (KeyCastr, BetterCmdTab) would otherwise see raw keys. Logs Secure Input on/off
- Toggles: registered in the Toggles registry (leader → Space picker). Globals `keyboard`, `rightCmdLayer`, `controlToEscape` are set in `init.lua`
- Tests: `hs -c "return dofile(os.getenv('HOME') .. '/.hammerspoon/tests/Keyboard_test.lua')"` feeds synthetic events to `keyboard._onEvent` (posting and deferral swapped for recorders)
- Chain order check: `swift ~/dev/my/dotfiles/scripts/macos/list-event-taps.swift`

**Toggles** (`Toggles.lua`): one registry of on/off switches, global `toggles`, registered in `init.lua` before HyperMode
- Entry: `{name, get, set}` (state readable) or `{name, toggle}` (blind, e.g. DND); optional `keywords` for the picker
- Helpers: `toggles:app(name, {closeWindows})` (on = running; launch / quit; `closeWindows` closes a settings window the app opens at launch, as KeyCastr does), `toggles:feature(label, f)` (Keyboard's `{isEnabled, enable, disable}`)
- Front ends: HyperMode → Space = `toggles:show()`, an `hs.chooser` with live ●/○/◌ state and an orderless filter (space-separated terms, any order); Return flips + closes, Tab (an hs.hotkey enabled only while the picker shows) flips + stays (`flipSelected`, refreshes again after 0.8 s since app launch/quit is async); `toggles:flipper(name)` makes a hotkey function (Mission Control → d uses it for DND). Every flip alerts the new state
- Tests: `hs -c "return dofile(os.getenv('HOME') .. '/.hammerspoon/tests/Toggles_test.lua')"`: fresh registry with fake switches and a stubbed app API, plus checks on the live registry

**WindowManagement** (`WindowManagement.lua`)
- Uses macOS native tiling: each action selects the frontmost app's `Window > Move & Resize` (or `Window > Fill`/`Center`) menu item via `app:selectMenuItem()`, keeping Apple's animation and margins
- Works in apps that swallow the fn+Ctrl+arrow defaults (Electron reads fn+Ctrl+Up/Down as Ctrl+PageUp/PageDown); the Apple defaults themselves are left untouched
- Falls back to `win:setFrame()` with a 10pt gap (matching Apple's margins) when the app has no such menu item (`selectMenuItem` returns nil, e.g. emacs-mac on macOS 27)
- `selectMenuItem` only tiles the frontmost app's window: on a background app it returns true and does nothing
- Also includes custom CMD+Alt+H: hide windows covered by frontmost window (screen and space aware)

**ConfigWatcher** (`ConfigWatcher.lua`)
- Auto-reloads Hammerspoon when `.lua` files change
- Watches both `~/.hammerspoon/` and `~/dev/my/dotfiles/hammerspoon/` (handles symlink setup)

**SafeQuit** (`SafeQuit.lua`)
- Overrides CMD+Q to require double-press within 1.5 seconds
- Prevents accidental application quits

### Spoons
Spoons are Hammerspoon plugins/libraries installed in `Spoons/` directory:
- **SpoonInstall** - Package manager for Spoons
- **RecursiveBinder** - Enables nested/modal keybindings used by HyperMode

## Development Workflow

### Testing Changes
1. Save `.lua` file - ConfigWatcher will auto-reload
2. Watch for "Hammerspoon: config loaded" alert
3. Check Hammerspoon Console (Hyper → c → o) for errors

### Accessing Hammerspoon Console
- Open: Ctrl+Cmd+Space → c → o
- Close: Ctrl+Cmd+Space → c → c
- Console shows logs from `hs.logger` instances (set levels with `hs.logger.defaultLogLevel`)

### Tests
No build or lint. Tests live in `tests/` and run inside Hammerspoon via IPC: `hs -c "return dofile(os.getenv('HOME') .. '/.hammerspoon/tests/<Module>_test.lua')"` (Keyboard, Toggles). Reload first with `hs -c "hs.reload()"` (its transport error is expected). Real-key behaviour still needs a hand test.

## Important Patterns

### Module Structure
```lua
local obj = {}
obj.someFunction = function() ... end
return obj
```

### Event Watchers
Many modules use `hs.eventtap`, `hs.window.filter`, or `hs.pathwatcher` to monitor system events. These must be started with `:start()` and can be stopped with `:stop()`.

### Application Exclusions
Keyboard keeps one `REMOTE` list of remote-desktop / VM app names (checked on app activation). Add new remote clients there.

## Disabled/Deprecated Modules

Several modules are kept but not loaded in `init.lua`:
- AppSwitcher - Conflicts with remote desktop Alt+Tab
- UrlRouter - Doesn't work well with multiple Chrome profiles
- ShiftToBrackets - User decided to learn proper touch typing
- Readline - macOS has built-in readline bindings
- RightCmdLayer, ControlTapToEscape (`deprecated/`) - merged into Keyboard (two taps with separate modifier state clashed)
- ShowKeys (`deprecated/`) - keypress alerts on Ctrl+Cmd+Shift+P; KeyCastr (Toggles picker) does it better, and its tap jumped ahead of Keyboard's

These remain in the repo for reference but are commented out in `init.lua`.

## File Locations

The actual Hammerspoon config lives in `~/.hammerspoon/` but this repo is located at `~/dev/my/dotfiles/configs/hammerspoon/dot-hammerspoon/` and is symlinked. ConfigWatcher monitors both locations.