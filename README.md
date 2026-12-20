# Pockets

A small SwiftUI app for macOS 14+ that finds "pockets" of reclaimable disk space and helps you clean them up.

## Build & run

```bash
./build-app.sh          # builds build/Pockets.app (release, ad-hoc signed)
open build/Pockets.app
build/Pockets.app/Contents/MacOS/Pockets --report   # read-only scan in the terminal
```

Drag `build/Pockets.app` to /Applications to keep it.

## Pockets

| Category | Pocket | Safety | Clean-up |
|---|---|---|---|
| Developer | Xcode DerivedData, Archives, Device Support | Safe / Review | Move to Trash |
| | Simulator Devices | Review | `xcrun simctl delete unavailable` |
| | Project Build Folders (node_modules, .next, .turbo, Rust target, venvs, Pods) | Review | Move to Trash |
| | Package Manager Caches (Homebrew, npm, pnpm, Yarn, Bun, pip, Gradle, Cargo…) | Safe | Trash, `brew cleanup`, `npm cache clean` |
| | Docker Disk Image | Review | `docker system prune -f` |
| System & Apps | App Caches, Logs | Safe | Move to Trash |
| | iPhone/iPad Backups, Mail Attachments | Caution / Review | Move to Trash |
| | Trash | Caution | Delete permanently |
| Personal | Installers in Downloads, Old Downloads (>90 days), Large Files (>500 MB) | Safe → Caution | Move to Trash |

Every removal asks first. Most go to the Trash, so you can undo them; the space comes back when you empty the Trash.
Pockets marked with a lock need **Full Disk Access** (System Settings › Privacy & Security).

## Adding a pocket

Add a `Pocket(...)` entry to `PocketCatalog.all` in `Sources/Pockets/Pockets.swift`. Pick a `ScanRule`
(`children`, `paths`, `files`, `projectArtifacts`, `largeFiles`), an `ItemAction`, and optional `CommandAction`s.
