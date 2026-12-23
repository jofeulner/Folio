import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = WorkspaceModel()

    func applicationWillFinishLaunching(_ notification: Notification) {
        // Without an app bundle, as with "swift run", Folio would otherwise be a background process.
        NSApp.setActivationPolicy(.regular)
        if let icon = Self.icon { NSApp.applicationIconImage = icon }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.activate()
        if let path = Self.argument("--workspace") {
            let backups = Self.argument("--backups").map { URL(filePath: $0) } ?? WorkspaceModel.defaultBackupRoot
            Task { await model.open(folder: URL(filePath: path), backupRoot: backups) }
        }
    }

    /// Without an app bundle macOS does not know the icon. The source artwork is Folio.png in the project folder.
    static var icon: NSImage? { Bundle.resources.url(forResource: "AppIcon", withExtension: "icns").flatMap(NSImage.init(contentsOf:)) }

    /// Folder choice on the command line, for development and tests.
    private static func argument(_ name: String) -> String? {
        let arguments = CommandLine.arguments
        guard let index = arguments.firstIndex(of: name), arguments.indices.contains(index + 1) else { return nil }
        return arguments[index + 1]
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        model.scheduleReload()
    }

    func applicationWillTerminate(_ notification: Notification) { model.removePreviews() }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard model.hasUnsavedChanges || model.isWriting else { return .terminateNow }
        Task { sender.reply(toApplicationShouldTerminate: await saveBeforeQuitting()) }
        return .terminateLater
    }

    private func saveBeforeQuitting() async -> Bool {
        if model.isWriting {
            let alert = NSAlert()
            alert.messageText = L("Folio kopiert oder importiert gerade noch.")
            alert.informativeText = L("Wenn du jetzt beendest, fehlen die übrigen Dateien und Seiten im Workspace. Die Originale bleiben unverändert.")
            alert.addButton(withTitle: L("Weiterarbeiten"))
            alert.addButton(withTitle: L("Trotzdem beenden"))
            if alert.runModal() == .alertFirstButtonReturn { return false }
        }
        while true {
            let failed = await model.flushAll()
            guard !failed.isEmpty else { return true }
            let alert = NSAlert()
            alert.alertStyle = .critical
            alert.messageText = L("Nicht alle Änderungen konnten gespeichert werden.")
            let titles = failed.compactMap { model.page($0).map { displayTitle($0.title) } }
            alert.informativeText = L("Betroffen: \(titles.joined(separator: ", ")). Eine Rettungskopie liegt außerhalb des Workspace auf diesem Mac.")
            alert.addButton(withTitle: L("Erneut versuchen"))
            alert.addButton(withTitle: L("Rettungskopie sichern und beenden"))
            alert.addButton(withTitle: L("Abbrechen"))
            switch alert.runModal() {
            case .alertFirstButtonReturn:
                continue
            case .alertSecondButtonReturn:
                var urls: [URL] = []
                for id in failed {
                    // Do not quit without a rescue copy; the window shows the error message.
                    guard let url = await model.writeRescueCopy(of: id) else { return false }
                    urls.append(url)
                }
                NSWorkspace.shared.activateFileViewerSelecting(urls)
                return true
            default:
                return false
            }
        }
    }
}
