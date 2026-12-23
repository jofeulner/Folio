<div align="center">
  <img src="docs/images/icon.png" width="128" alt="Folio app icon">
  <h1>Folio</h1>
  <p><strong>Your notes. Your folder. Your Mac.</strong><br>
  A native notes app with pages, databases and links. No account, no server, no telemetry.</p>

  <p>
    <img src="https://img.shields.io/badge/macOS-15%2B-2b1a8f?logo=apple&logoColor=white" alt="macOS 15 or later">
    <img src="https://img.shields.io/badge/Swift-6-f05138?logo=swift&logoColor=white" alt="Swift 6">
    <img src="https://img.shields.io/badge/dependencies-none-2ea44f" alt="No dependencies">
    <a href="LICENSE.md"><img src="https://img.shields.io/badge/license-PolyForm%20Noncommercial-8a6fe8" alt="PolyForm Noncommercial license"></a>
  </p>

  <p><a href="https://github.com/DevCorvyn/Folio/releases">Download</a> · <a href="docs/USER_GUIDE.md">User guide</a> · <a href="CHANGELOG.md">Changelog</a> · <a href="docs/ROADMAP.md">Roadmap</a></p>

  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/page-dark.png">
    <img src="docs/images/page-light.png" alt="A Folio page with cover, callout, tasks and a linked database">
  </picture>
</div>

> [!WARNING]
> Folio is a preview. Use test notes only for now. Syncing through iCloud Drive has not been tested on real devices yet. The user interface is in German.

## Features

| | |
|---|---|
| ✍️ **Write** | Blocks, `/` menu, Markdown shortcuts, tables, code with syntax colors, images and files |
| 🗂️ **Organize** | Subpages, templates, favorites, links with `@`, backlinks, full-text search |
| 📊 **Databases** | Table, list, board, gallery and calendar with filters, relations and rollups |
| 🕰️ **Undo mistakes** | Version history, trash, and conflict copies instead of silent overwrites |
| 📦 **Stay free** | Readable JSON files in a folder you choose, import from Notion, Markdown and CSV, export as Markdown and CSV |

<div align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/board-dark.png">
    <img src="docs/images/board-light.png" alt="A Folio database shown as a board">
  </picture>
</div>

## Install

1. Download the ZIP file from the [releases page](https://github.com/DevCorvyn/Folio/releases), unpack it and move `Folio.app` to the Applications folder.
2. Open Folio once. macOS blocks it, because the app is not notarized by Apple.
3. Choose "Open Anyway" under System Settings > Privacy & Security. Only do this for a file from the releases page.

## Build

Open `Folio.xcodeproj` in Xcode 16 or later and press ⌘R. No Apple developer account is needed. Or use the command line:

```sh
swift run Folio
swift test
```

To try it with a separate folder, run `swift run Folio --workspace /path/to/test-folder --backups /path/to/backups`.

## Learn more

- [User guide](docs/USER_GUIDE.md): shortcuts, all features, how your data is handled, known limitations
- [Architecture](docs/ARCHITECTURE.md), [file format](docs/DATABASE.md), [syncing](docs/SYNC.md) and [tests](docs/TESTING.md)
- [Open tasks](TASKS.md)

## License

Source-available under the [PolyForm Noncommercial License 1.0.0](LICENSE.md): use, change and share Folio for any noncommercial purpose, and pass on the license and the [NOTICE](NOTICE) file. For commercial use, please [open an issue](https://github.com/DevCorvyn/Folio/issues) first.

<sub>Folio is not affiliated with Notion.</sub>
