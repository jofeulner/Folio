# Architecture
`Folio.xcodeproj` is the project for working in Xcode. It contains the app Folio, the framework FolioCore and the test targets FolioTests and FolioCoreTests. `Package.swift` describes the same targets for `swift build` and `swift test`. Both use the same folders, so new files need no entry in either. Changes to targets, build settings or resources must be made in both. For later signed distribution, add a sandbox with user-selected read and write access.

- FolioCore contains Codable value types, validation, Markdown export and a WorkspaceStore protocol. It does not import SwiftUI.
- FileWorkspaceStore, an actor, serializes local reads and writes. Inject dependencies for file access and the clock so that errors can be simulated.
- @MainActor @Observable WorkspaceModel holds the selection, drafts and save status per page ID. A completed older save must not mark a newer draft as saved.
- SwiftUI connects NavigationSplitView, page tree, editor and search. Every block row uses its stable ID as its identity. No file operations in body.
- Save changes after 500 ms of inactivity. Save pending changes when switching pages. When quitting, wait for completion through NSApplicationDelegate if necessary. On errors, allow cancelling or trying again.
- `Bundle.resources` finds texts and the icon: in the app itself for the Xcode project, in the resource bundle for the package.
- For the prototype, choose the folder again when needed. In a sandbox, manage access locally through security-scoped bookmarks. Do not store bookmarks in the workspace.
