# Guide for AI assistants and developers

DeskGroups is a native macOS app (Swift 5 mode, AppKit and SwiftUI, no dependencies) that groups desktops (Spaces).
Target: macOS 14+. Tested on macOS 27.3, Apple silicon. Bundle id: `local.deskgroups`.

## Files

| File | Holds |
|---|---|
| `Core.swift` | Pure rules and self-tests: `Layout`, `Homes` (which group a desktop belongs to), `Arrange` (moving groups), `Row` (Mission Control geometry), `Lock` |
| `main.swift` | `SpaceReader` (private SkyLight calls), `AppDelegate`: switching, moving windows, shortcuts, menu, settings |
| `Window.swift` | Main window, drag and drop (`Catcher`, `Board.dragged`), scenery (`SkyScene`), settings (`Prefs`) |
| `Overlay.swift` | Group frames in Mission Control, drag tracking (`Grab`), menu bar colour (`GroupRibbon`) |
| `Welcome.swift` | First-run guide |

## Commands

- `./build.command`: build, run self-tests, replace and open `~/Applications/DeskGroups.app`
- `./share.command`: make a universal zip in `build/`; installs nothing
- `~/Applications/DeskGroups.app/Contents/MacOS/DeskGroups --selftest`: self-tests only
- `log show --last 5m --predicate 'subsystem == "local.deskgroups"'`: the app's log

## Rules

- Put logic in `Core.swift` as pure functions and add a self-test there.
- Add new source files to both `build.command` and the Xcode project. Bump the version in both.
- Keep only one copy of the app installed and running.
- A desktop's group must never change unless the user changes it. A group's colour comes from its id, not its position.
- To keep the Accessibility permission between builds, put the hash of your own signing certificate in `.signing` (ignored by Git).

## What is known about macOS 27.3

- Mission Control belongs to `com.apple.WindowManager`. Poll Accessibility for `mc.display` and read `mc.spaces.list`.
- Accessibility reports the centre of each desktop as its position, and the row is not always centred on the screen.
- Switch desktops by putting a tiny window of our own on the target desktop and focusing it.
- `SLSMoveManagedSpaceToDisplayIndex` reorders desktops at once.
- `SLSProcessAssignToSpace` moves an app at once when it has one window. One of several windows is carried with
  `CoreDockSendDragWindowMessage`; always let go afterwards, or trackpad swipes stop working.
- A window can't enter a full-screen app's space.
- After a swipe the new app activates within about 0.1 s of the desktop change. When an app pulls you away, it activates first and
  the desktop follows 0.3 to 0.9 s later. `Lock` depends on this.
- The App Sandbox blocks reading Mission Control through Accessibility, so the Mac App Store and TestFlight are not possible.
