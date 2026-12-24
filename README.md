<div align="center">

<img src="docs/icon.png" width="112" alt="PondoSweep icon">

# PondoSweep

**See what weighs on your Mac, then sweep it away.**

A native, open-source disk space analyzer for macOS. It reads names and sizes, never the contents of your files, and has no network code.

[![Build and audit](https://github.com/jivagomenezes/pondosweep/actions/workflows/build.yml/badge.svg)](https://github.com/jivagomenezes/pondosweep/actions/workflows/build.yml)
![macOS 26+](https://img.shields.io/badge/macOS-26%2B-black?logo=apple)
![Swift](https://img.shields.io/badge/Swift-SwiftUI%20%2B%20AppKit-F05138?logo=swift&logoColor=white)
![Dependencies: 0](https://img.shields.io/badge/dependencies-0-brightgreen)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue)](LICENSE)

[Download](https://github.com/jivagomenezes/pondosweep/releases/latest) · [How it handles your data](#transparency) · [Build from source](#build-from-source) · [Report a bug](https://github.com/jivagomenezes/pondosweep/issues)

</div>

![Map view: folders drawn as blocks sized by the space they take](docs/map.png)

## Why

macOS tells you the disk is full, but not what filled it. "System Data" can take up tens of gigabytes with no explanation. PondoSweep shows every folder in proportion, names the parts that no app is allowed to open, and makes the numbers add up to what the disk really uses.

*Pondo* is Latin for "by weight".

## Two ways to look at it

| **Map** (⌘1) | **Classic** (⌘2) |
|---|---|
| Blocks sized by the space they take, colored by type of file. Good for spotting something huge at a glance. | A plain folder tree with percentage bars, sizes and file counts. Good for going through a disk methodically. |

The classic view keeps decoration out of the way. If you have used TreeSize on Windows, you will feel at home.

![Classic view: a folder tree with percentage bars](docs/classic.png)

## Features

- **The whole disk, accounted for.** macOS, swap and protected areas appear as their own blocks, using the figures macOS itself reports.
- **Copies counted once.** APFS clones and hard links share the same space on disk, so adding them twice would inflate the total.
- **Largest files** in one list, wherever they are.
- **Breakdown by type:** apps, videos, photos, installers, code, caches and more.
- **Clean up in place.** Move an item to the Trash, show it in Finder or copy its path from either view.
- **Honest about gaps.** Every folder that could not be read is listed, with the reason.
- **Cloud-aware.** Google Drive, OneDrive and similar folders are skipped by default, because listing them is slow and online-only files take no space.
- **English and Portuguese**, following your Mac's language.

In one test on an M4 MacBook, the whole disk (about 2 million files) took 20 seconds. Files had been read recently, so expect a first scan to take longer.

## Install

**Requires macOS 26 or later**, on Apple silicon or Intel. It has been tested on Apple silicon only.

1. Download the DMG from [Releases](https://github.com/jivagomenezes/pondosweep/releases/latest) and drag the app to Applications.
2. Open it. macOS blocks the first launch, because the app is **not notarized by Apple** yet.
3. Go to System Settings → Privacy & Security, scroll down and click **Open Anyway**.

Each release includes a `.sha256` file. To check the download, keep both files in the same folder and run `shasum -a 256 -c *.sha256`.

If you would rather not trust a download, [build it yourself](#build-from-source). It takes one command.

> [!NOTE]
> The app was called **Espaço** up to version 1.2. PondoSweep is a separate app to macOS: delete the old one, and turn on Full Disk Access again for the new one.

## Using it

| Do this | To |
|---|---|
| Pick a place in the sidebar, or press ⌘O | Analyze the entire Mac, your home folder, or any folder |
| Double-click a folder | Go inside it (map) or expand it (classic) |
| ⌘↑ | Go to the enclosing folder (map) |
| → and ← | Expand and collapse (classic) |
| Click a column title | Sort by name, size or files (classic) |
| Delete | Move the selected item to the Trash, after you confirm (classic) |
| Right-click | See every action |
| ⌘R | Analyze again |

## Transparency

To map the whole disk, PondoSweep asks for **Full Disk Access**, the broadest file permission in macOS. You should know exactly what an app does with it.

| | What it does | Where in the code |
|---|---|---|
| **Reads** | Name, type, size and folder of each file | [`Scanner.swift`](Sources/PondoSweep/Scanner.swift) |
| **Reads** | Size of each disk volume, from Apple's `diskutil` (list and info commands only) | [`Access.swift`](Sources/PondoSweep/Access.swift), `DiskBreakdown` |
| **Checks** | Whether access is on, by trying to open folders such as `~/Library/Safari`. It closes them without reading | [`Access.swift`](Sources/PondoSweep/Access.swift), `DiskAccess.hasFull` |
| **Changes** | Moves an item to the Trash, one at a time, after you confirm | [`AppModel.swift`](Sources/PondoSweep/AppModel.swift), `performTrash` |
| **Saves** | Your preferred view, map or classic. Nothing about your files | [`AppModel.swift`](Sources/PondoSweep/AppModel.swift), `viewMode` |
| **Never** | Reads the contents of your files | |
| **Never** | Sends anything: no network code, account, analytics or automatic updates | |
| **Never** | Deletes permanently, empties the Trash or asks for your password | |

The scan lives in memory and is gone when you quit. The same information is inside the app, under **What It Accesses**.

### What the permission really allows

macOS has no "sizes only" permission. Full Disk Access would technically let any app read protected files, so the limits above are kept by the code, not enforced by macOS. That is why the code is open, small and free of third-party packages.

The permission is **optional**. Without it, PondoSweep skips protected folders, tells you the analysis is partial and does not flood you with prompts. You can turn it off at any time in System Settings → Privacy & Security → Full Disk Access.

### Check it yourself

```bash
scripts/audit.sh                         # checks the source code
scripts/audit.sh dist/PondoSweep.app     # also checks a built app
```

The script fails if it finds network APIs, reading of file contents, permanent deletion, extra tools or third-party packages. It runs on every change through [GitHub Actions](.github/workflows/build.yml).

It is a pattern search, not proof, and the project has not had an independent security audit. For stronger assurance, read the code, build it yourself, or watch the app with a network monitor such as Little Snitch or LuLu. To report a vulnerability, see [SECURITY.md](SECURITY.md).

## How it works

```mermaid
flowchart LR
    A[Pick a place] --> B{Needs Full<br>Disk Access?}
    B -- "yes, and it is off" --> C[Explain and wait,<br>or run a partial scan]
    B -- "no, or it is on" --> D[Scanner<br>walks folders in parallel]
    C --> D
    D --> E[Tree of names and sizes<br>in memory]
    F[diskutil<br>volume totals] --> E
    E --> G[Map]
    E --> H[Classic tree]
```

| File | Role |
|---|---|
| [`Scanner.swift`](Sources/PondoSweep/Scanner.swift) | Walks folders in parallel, counts clones and hard links once, records what it could not open |
| [`Model.swift`](Sources/PondoSweep/Model.swift) | The tree itself, file types and number formatting |
| [`Access.swift`](Sources/PondoSweep/Access.swift) | Full Disk Access, protected areas, volume totals and the transparency screen |
| [`Treemap.swift`](Sources/PondoSweep/Treemap.swift) | Squarified treemap layout, drawn on a SwiftUI `Canvas` |
| [`ClassicView.swift`](Sources/PondoSweep/ClassicView.swift) | The folder tree, on AppKit's `NSOutlineView`, which only creates the rows you can see |
| [`AppModel.swift`](Sources/PondoSweep/AppModel.swift) | App state, navigation and moving to the Trash |

## Build from source

You need Xcode 26 or later.

```bash
git clone https://github.com/jivagomenezes/pondosweep.git
cd pondosweep
bash scripts/build.sh --install
```

| Command | Result |
|---|---|
| `bash scripts/build.sh` | Builds `dist/PondoSweep.app` |
| `bash scripts/build.sh --install` | Builds and copies it to Applications |
| `bash scripts/build.sh --dmg` | Also creates a DMG and its checksum |
| `bash scripts/build.sh --diagnostics` | Adds command-line reports. Do not distribute this build |

If you have an Apple Development certificate, the script uses it, so macOS keeps the permission between builds. The DMG is always signed ad hoc.

## FAQ

**Why are some areas still locked with Full Disk Access on?**
Some folders belong to the system's administrator user, and others are locked by System Integrity Protection. No regular app can list them. PondoSweep shows their combined size as one block.

**Why does that block's size keep changing?**
It is the difference between what macOS reports as used and what could be listed, so it is approximate. It includes local Time Machine snapshots, which macOS removes when space runs low.

**I moved something to the Trash. Why didn't I gain space?**
Files take up space until you empty the Trash. If the file was a clone, its other copies still use that space.

**Why does a copy of a file show as zero?**
When copies share the same space, only the first one found shows the size.

**Why isn't it on the Mac App Store?**
Store apps run in a sandbox, which gets in the way of mapping the whole disk.

## Contributing

Bug reports and ideas are welcome in [Issues](https://github.com/jivagomenezes/pondosweep/issues). For a pull request, run `scripts/audit.sh` first. Changes that add network code, read file contents or bring in packages will not be accepted, because they would break the promises above.

Code comments are in Portuguese.

## License

[MIT](LICENSE) © 2026 Jivago Menezes

PondoSweep is an independent project, not affiliated with Apple or with the makers of TreeSize.
