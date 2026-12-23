import AppKit
import SwiftUI

@main
struct FolioApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        Window(Text(verbatim: "Folio"), id: "main") {
            ContentView()
                .environment(delegate.model)
                .frame(minWidth: 560, minHeight: 400)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1180, height: 780)
        .commands { FolioCommands(model: delegate.model) }
    }
}

struct FolioCommands: Commands {
    let model: WorkspaceModel

    /// The search field and dialogs keep their own undo history, the editor uses the page's.
    private func perform(_ action: (UndoManager) -> () -> Void, else fallback: () -> Void) {
        if let field = NSApp.keyWindow?.firstResponder as? NSTextView, !(field is GrowingTextView) {
            if let manager = field.undoManager { action(manager)() }
        } else {
            fallback()
        }
    }

    var body: some Commands {
        CommandGroup(replacing: .appInfo) {
            Button(L("Über Folio")) { AppInfo.showAboutPanel() }
        }
        CommandGroup(replacing: .newItem) {
            Button(L("Neue Seite")) { Task { await model.createPage() } }
                .keyboardShortcut("n")
                .disabled(model.phase != .ready)
            Button(L("Neue Unterseite")) { Task { await model.createPage(parentID: model.selectedPageID) } }
                .keyboardShortcut("n", modifiers: [.command, .shift])
                .disabled(model.selectedPageID == nil)
            Divider()
            Button(L("Ordner auswählen …")) { Panels.chooseWorkspace(for: model) }
                .keyboardShortcut("o")
                .disabled(model.phase == .opening || model.isBusy)
        }
        CommandGroup(replacing: .saveItem) {
            Button(L("Jetzt sichern")) { Task { _ = await model.flushAll() } }
                .keyboardShortcut("s")
                .disabled(!model.hasUnsavedChanges)
            Button(L("Importieren …")) { Panels.chooseImport(for: model) }
                .keyboardShortcut("i", modifiers: [.command, .shift])
                .disabled(model.phase != .ready || model.importPhase != nil)
            Button(L("Als Markdown exportieren …")) {
                if let id = model.selectedPageID { Panels.exportMarkdown(id, from: model) }
            }
            .keyboardShortcut("e", modifiers: [.command, .shift])
            .disabled(model.selectedPageID == nil)
            Button(L("Als CSV exportieren …")) {
                if let id = model.selectedPageID { Panels.exportCSV(id, from: model) }
            }
            .disabled(model.selectedPageID.flatMap(model.page)?.database == nil)
            Divider()
            Button(L("Speicher aufräumen …")) { Task { await model.measureStorage() } }
                .disabled(model.phase != .ready || model.storagePhase != nil || model.importPhase != nil || model.filesBeingAdded > 0)
        }
        CommandGroup(after: .textEditing) {
            // A link when text is selected, otherwise search.
            Button(L("Seiten durchsuchen")) {
                if model.textSelection != nil { model.requestLink() } else { model.isSearchPresented = true }
            }
                .keyboardShortcut("k")
                .disabled(model.phase != .ready)
            Divider()
            Button(L("Auf der Seite suchen")) { model.showFind() }
                .keyboardShortcut("f")
                .disabled(!model.canFindOnPage)
            Button(L("Nächster Treffer")) { model.moveFind(by: 1) }
                .keyboardShortcut("g")
                .disabled(model.pageFind?.matches.isEmpty != false)
            Button(L("Vorheriger Treffer")) { model.moveFind(by: -1) }
                .keyboardShortcut("g", modifiers: [.command, .shift])
                .disabled(model.pageFind?.matches.isEmpty != false)
        }
        CommandGroup(replacing: .undoRedo) {
            Button(L("Widerrufen")) { perform(UndoManager.undo, else: model.undo) }.keyboardShortcut("z")
            Button(L("Wiederholen")) { perform(UndoManager.redo, else: model.redo) }.keyboardShortcut("z", modifiers: [.command, .shift])
        }
        CommandGroup(replacing: .sidebar) {
            Button(L("Seitenleiste ein- oder ausblenden")) { model.isSidebarVisible.toggle() }
                .keyboardShortcut("\\")
        }
    }
}
