# Package 1: Editor and pages in the style of Notion

**Goal:** Folio should offer the feature set of Notion for a single person. All data stays in the chosen folder, locally or in iCloud Drive. Order of the packages: 1 editor and pages, 2 databases, 3 relations, 4 import and extensions.

**Non-goals:** teamwork of any kind (sharing, comments, guests, live editing), own server, Notion's name, logo or graphics.

## Decisions
- **Flat block list with indentation** instead of nested children. Splitting, moving and comparing conflicts stay simple. Children are the following blocks with greater indentation.
- **Formatting as ranges** (`marks`) alongside plain text. Search and other tools can still read the text directly.
- **Format v2 with lazy conversion:** v1 pages are read and written as v2 only when first edited, after the usual backup.
- **Undo per page** in the model instead of per text view, so that ⌘Z also covers block operations.
- **Trash as a field** `trashedAt`. Permanent deletion happens only on explicit command and after a local backup.
- **Images** are stored under `Assets/` and are never deleted automatically.

## Design
Gray sidebar, white writing area (correspondingly dark), breadcrumbs, cover and emoji icon, 708 pt text width, grip and plus button to the left of the block, floating format bar, ten text and background colors.

## Known limitation
Text cannot be selected across several blocks.
