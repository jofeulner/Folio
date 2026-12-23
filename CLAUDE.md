# Folio · Working rules
Develop a source-available, native notes app in Swift 6 and SwiftUI for macOS 15+. Answer in German. Use English Swift identifiers and localizable German UI texts. Read docs/ROADMAP.md and TASKS.md, and the documents in docs/ that concern the task.

- Keep the app launchable after every stage. Use Swift Package Manager, Apple frameworks and Swift Testing. Avoid external dependencies in the first release.
- Work only with synthetic test data in temporary folders. Do not read private notes. Do not check in credentials, signing identities or personal paths.
- No push, deployment or paid service. No telemetry. Change a workspace only after an explicit folder choice in the app.
- Do not alter changes made by others. Run swift build and swift test. Mark features that have not been verified and document the next steps in TASKS.md.
- Under time pressure, preserving data and a working editor take priority. Do not invent a successful synchronization.

Always write commit messages in clean technical English: heading `Area: Short description`, such as `Core: Add file support (pdf/pictures) per drag & drop`, a blank line, then 1 to 3 sentences of description. After that `Signed-off-by` with the global Git name and the global Git email (`git commit -s`) and Claude as `Co-Authored-By`.
