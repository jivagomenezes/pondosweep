# Espaço

**See what is filling your Mac.** An open-source disk space map for macOS, built with SwiftUI and Liquid Glass.

[Português](README.pt-BR.md) · [Security](SECURITY.md) · [MIT license](LICENSE)

![Espaço showing a treemap of disk usage](docs/screenshot.png)

- **Treemap:** each block is as large as the space it takes. Double-click to go into a folder.
- **Tree list** with proportion bars, and a tab with the **largest files**.
- **The whole disk adds up:** macOS, swap and protected areas appear as their own blocks, using the figures macOS itself reports.
- **Copies counted once:** APFS clones and hard links share space, so they are not added twice.
- **English and Portuguese**, following your Mac's language.

Requires macOS 26 or later. Apple silicon and Intel.

## Transparency: what it accesses and why

To map the whole disk, Espaço asks for **Full Disk Access**, the broadest file permission in macOS. You should know exactly what an app does with it.

| | What Espaço does | Where in the code |
|---|---|---|
| **Reads** | Name, type, size and folder of each file | [`Scanner.swift`](Sources/Espaco/Scanner.swift) |
| **Reads** | Size of each disk volume, from Apple's `diskutil` (list and info commands only) | [`Access.swift`](Sources/Espaco/Access.swift), `DiskBreakdown` |
| **Checks** | Whether access is on, by trying to open folders such as `~/Library/Safari`. It closes them without reading | [`Access.swift`](Sources/Espaco/Access.swift), `DiskAccess.hasFull` |
| **Changes** | Moves an item to the Trash, one at a time, after you confirm | [`AppModel.swift`](Sources/Espaco/AppModel.swift), `performTrash` |
| **Never** | Reads the contents of your files | |
| **Never** | Sends anything: no network code, account, analytics or automatic updates | |
| **Never** | Deletes permanently, empties the Trash or asks for your password | |

The scan lives in memory and is gone when you quit. Espaço saves no list or history of your files; macOS itself may remember the window's size and position.

### What the permission really allows

macOS has no "sizes only" permission. Full Disk Access would technically let any app read protected files, so the limits above are a promise kept by the code, not by macOS. That is why the code is open, small and has no third-party dependencies.

The permission is **optional**. Without it, Espaço skips protected folders, tells you the analysis is partial and does not flood you with prompts. You can turn it off at any time in System Settings → Privacy & Security → Full Disk Access.

### Check it yourself

```bash
scripts/audit.sh                      # checks the source code
scripts/audit.sh "dist/Espaço.app"    # also checks a built app
```

The script fails if it finds network APIs, reading of file contents, permanent deletion, extra tools or third-party packages. It runs on every change through [GitHub Actions](.github/workflows/build.yml). It is a pattern search, not proof, and the project has not had an independent security audit. For stronger assurance, read the code, build it yourself, or watch the app with a network monitor such as Little Snitch or LuLu.

### What stays closed even with access

- **Administrator-only folders:** the search index, logs and service databases owned by the system.
- **Vaults locked by macOS:** protected by System Integrity Protection.

The app lists each one and why it was left out. Their combined size appears as a single block.

## Install

**Build it yourself** (recommended, needs Xcode 26 or later):

```bash
git clone https://github.com/jivagomenezes/espaco.git
cd espaco
bash scripts/build.sh --install
```

If you have an Apple Development certificate, the script uses it, so macOS keeps the permission between versions.

**Or download a DMG** from Releases, when available. These builds are not notarized by Apple yet, so macOS blocks the first launch: go to System Settings → Privacy & Security and click **Open Anyway**. Compare the file with the published checksum first:

```bash
shasum -a 256 -c Espaco-1.2.dmg.sha256
```

## Known limits

- The figure for protected areas is the difference between what macOS reports and what could be listed, so it is approximate.
- When copies share space, only the first one found shows its size.
- Google Drive, OneDrive and similar folders are skipped unless you turn them on.

## Development

```bash
bash scripts/build.sh                 # builds dist/Espaço.app
bash scripts/build.sh --dmg           # also creates a DMG and its checksum
bash scripts/build.sh --diagnostics   # adds command-line reports; do not distribute this build
```

## License

[MIT](LICENSE) © 2026 Jivago Menezes
