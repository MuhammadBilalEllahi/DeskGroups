# DeskGroups

**Put your Mac's desktops (Spaces) into named, coloured groups, and stay in the group you are working in.**

macOS shows all your desktops in one long row. DeskGroups splits that row into groups such as Work, Study and Personal.
It is a free, native Mac app written in Swift.

[![DeskGroups in use: dragging an app, moving a group](docs/images/demo.gif)](docs/deskgroups.mp4)

[Try it in your browser](https://deskgroups.vercel.app) · [Watch the 35-second video](docs/deskgroups.mp4) · [Download the app](../../releases/latest)

## Features

| Feature | What it does |
|---|---|
| **Coloured groups** | Every group has a name and a colour, in the app and in Mission Control |
| **Coloured menu bar** | The menu bar takes the colour of the group you are in |
| **Drag apps** | Drag an app's icon to move its window to another desktop |
| **Drag desktops** | Drag a whole desktop into another group |
| **Move groups** | Move a group and all its desktops left or right with one click |
| **Group lock** | An app that opens in another group can't pull you there; your own swipes and clicks always work |
| **Full-screen protection** | Full-screen apps refuse drops, unless you allow it |
| **Keyboard shortcuts** | Jump to a group, and land on the desktop you last used there |
| **Icon size** | Make the app icons smaller or bigger |
| **Light and dark** | A sky with moving clouds that follows your Mac's appearance |

## Pictures

**Your groups in one window**

![The DeskGroups window with three groups](docs/images/window.png)

**Your groups in Mission Control**

![Coloured frames around the groups in Mission Control](docs/images/mission-control.png)

![The same groups while macOS shows only names](docs/images/mission-control-names.png)

**Dragging an app to another desktop**

![Dragging Terminal to another desktop](docs/images/drag.png)

**Settings, and light mode**

![The settings](docs/images/settings.png)

![The window in light mode](docs/images/light.png)

## Website

The website is in [`docs`](docs): a small Mac in the browser that plays every feature and lets you try them.
It is online at [deskgroups.vercel.app](https://deskgroups.vercel.app). To run it yourself, download the repo and open `docs/index.html`. It needs no server and no build step.

## Install

You need macOS 14 or later. It has been tested on macOS 27.3 with Apple silicon.

1. Download the zip from [Releases](../../releases/latest), unzip it and move DeskGroups to Applications.
2. Open it. macOS says it can't verify the app, because it isn't notarized by Apple: choose **Done**.
3. Open **System Settings > Privacy & Security**, scroll down and choose **Open Anyway**.
4. In **Privacy & Security > Accessibility**, turn on DeskGroups. The frames in Mission Control need it.
5. In **Desktop & Dock > Mission Control**, turn off "Automatically rearrange Spaces based on most recent use".

Prefer to build it yourself? Install Xcode or Apple's command line tools and double-click `build.command`.
It builds the app, runs the self-tests and installs it in `~/Applications`.

## Shortcuts

| Keys | Action |
|---|---|
| Ctrl+Option+1 to 9 | Go to a group |
| Ctrl+Option+Left / Right | Move inside the group |
| Ctrl+Option+B | Go back to the last group |

## Privacy

DeskGroups has no account, no tracking and no network code. Your groups are saved only on your Mac.

## Limits

- Apple has no public way to read or move desktops, so this uses private macOS functions that an update could break.
- Mission Control still shows one row, and trackpad swipes can cross groups.
- Only the main display is grouped.
- Intel Macs, older macOS versions and a second display have not been tested.

## For developers and AI assistants

Read [AGENTS.md](AGENTS.md): what each file holds, how to build and test, and what is known about macOS.

## Licence

[MIT](LICENSE)
