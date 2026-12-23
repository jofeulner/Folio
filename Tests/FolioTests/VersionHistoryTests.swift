import AppKit
import FolioCore
import Foundation
import SwiftUI
import Testing
@testable import Folio

@MainActor
final class VersionHistoryTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "FolioTests-\(UUID().uuidString)")
    private var workspace: URL { folder.appending(path: "Workspace") }

    init() throws { try FileManager.default.createDirectory(at: workspace, withIntermediateDirectories: true) }
    deinit { try? FileManager.default.removeItem(at: folder) }

    private func store() -> FileWorkspaceStore { FileWorkspaceStore(root: workspace, backupRoot: folder.appending(path: "Backups")) }

    /// Page with the saved states "Alt" and "Neu".
    private func pageWithHistory() async throws -> (model: WorkspaceModel, id: UUID) {
        let model = WorkspaceModel(saveDelay: .seconds(600))
        await model.open(store: store(), name: "Test")
        await model.createPage()
        let id = try #require(model.selectedPageID)
        for (title, text) in [("Alt", "erste Fassung"), ("Neu", "zweite Fassung")] {
            model.updateTitle(title, of: id)
            model.mutate(id) { $0.blocks = [Block(kind: .heading2, text: "Überschrift"), Block(kind: .task, text: text), Block(text: "**kein** Markdown")] }
            #expect(await model.flushAll().isEmpty)
            try await Task.sleep(for: .milliseconds(5))
        }
        return (model, id)
    }

    @Test func restoringBringsBackContentAndCanBeUndone() async throws {
        let (model, id) = try await pageWithHistory()
        model.toggleFavorite(id)
        await model.showVersions(of: id)
        let history = try #require(model.versionHistory)
        // Opening saves first, so the newest version is the state before the favorite.
        #expect(history.versions.count == 3 && history.selected == history.versions[0])
        #expect(history.preview?.title == "Neu")
        await model.selectVersion(history.versions[1])
        #expect(model.versionHistory?.preview?.title == "Alt")
        #expect(model.page(id)?.title == "Neu")

        await model.restoreSelectedVersion()
        #expect(model.versionHistory == nil)
        #expect(model.page(id)?.title == "Alt" && model.page(id)?.blocks[1].text == "erste Fassung")
        // Place in the tree and favorite belong to today's page.
        #expect(model.page(id)?.isFavorite == true && model.status(of: id) == .saved)
        #expect(try await store().open().pages.map(\.page.title) == ["Alt"])
        // The replaced state is itself a version now.
        await model.showVersions(of: id)
        #expect(model.versionHistory?.preview?.title == "Neu")
        model.versionHistory = nil
        model.undo()
        #expect(model.page(id)?.title == "Neu" && model.page(id)?.blocks[1].text == "zweite Fassung")
    }

    @Test func restoringAfterAnExternalChangeKeepsBoth() async throws {
        let (model, id) = try await pageWithHistory()
        await model.showVersions(of: id)
        await model.selectVersion(model.versionHistory?.versions.last)
        let other = store()
        let loaded = try #require(try await other.open().pages.first)
        var page = loaded.page
        page.title = "Von außen"
        _ = try await other.save(page, basedOn: loaded.fingerprint)
        await model.restoreSelectedVersion()
        #expect(try await store().open().pages.count == 2)
        #expect(try await store().open().pages.contains { $0.page.title == "Von außen" })
    }

    @Test func pageWithoutVersionsShowsAnEmptyHistory() async throws {
        let model = WorkspaceModel(saveDelay: .seconds(600))
        await model.open(store: store(), name: "Test")
        await model.createPage()
        await model.showVersions(of: try #require(model.selectedPageID))
        #expect(model.versionHistory?.versions == [] && model.versionHistory?.preview == nil)
        await model.restoreSelectedVersion()
        #expect(model.versionHistory != nil)
    }

    @Test func unreadableVersionIsExplainedAndNotRestored() async throws {
        let (model, id) = try await pageWithHistory()
        let backups = folder.appending(path: "Backups/\(try #require(model.workspaceID).uuidString)/\(id.uuidString)")
        try Data("kaputt".utf8).write(to: backups.appending(path: "20251221-120000500-1a2b3c4d.json"))
        await model.showVersions(of: id)
        await model.selectVersion(model.versionHistory?.versions.last)
        #expect(model.versionHistory?.failure != nil && model.versionHistory?.preview == nil)
        await model.restoreSelectedVersion()
        #expect(model.page(id)?.title == "Neu")
    }

    /// Renders the dialog in a window. Writes an image if FOLIO_SNAPSHOT_DIR is set.
    @Test func dialogShowsVersionsAndPreview() async throws {
        let (model, id) = try await pageWithHistory()
        model.mutate(id) { page in
            var done = Block(kind: .task, text: "Erledigt"), code = Block(kind: .code, text: "let höhe = 2962"), table = Block(kind: .table)
            done.checked = true
            code.language = "swift"
            table.table = TextTable()
            page.blocks += [done, code, table, Block(kind: .quote, text: "Zitat"), Block(kind: .numbered, text: "Erstens")]
        }
        #expect(await model.flushAll().isEmpty)
        model.toggleFavorite(id)
        await model.showVersions(of: id)
        let history = try #require(model.versionHistory)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 860, height: 600), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.alphaValue = 0
        let view = NSHostingView(rootView: VersionHistoryView(history: history).environment(model))
        window.contentView = view
        window.orderFront(nil)
        defer { window.close() }
        try await Task.sleep(for: .milliseconds(500))
        #expect(view.fittingSize == NSSize(width: 860, height: 600))
        guard let directory = ProcessInfo.processInfo.environment["FOLIO_SNAPSHOT_DIR"],
              let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        try bitmap.representation(using: .png, properties: [:])?.write(to: URL(filePath: directory).appending(path: "versions.png"))
    }

    @Test func restoringADatabaseConvertsTheEntriesBack() async throws {
        let model = WorkspaceModel(saveDelay: .seconds(600))
        await model.open(store: store(), name: "Test")
        await model.createDatabase()
        let id = try #require(model.selectedPageID)
        model.addProperty(.text, to: id)
        let property = try #require(model.page(id)?.database?.properties.last)
        await model.createEntry(in: id)
        let entry = try #require(model.entries(of: id).first?.id)
        model.setValue(.text("12"), of: property.id, in: entry)
        #expect(await model.flushAll().isEmpty)
        try await Task.sleep(for: .milliseconds(5))
        model.convertProperty(property.id, to: .number, in: id)
        #expect(model.page(entry)?.values[property.id] == .number(12))
        await model.showVersions(of: id)
        #expect(model.versionHistory?.preview?.database?.property(property.id)?.kind == .text)
        await model.restoreSelectedVersion()
        #expect(model.page(id)?.database?.property(property.id)?.kind == .text && model.page(entry)?.values[property.id] == .text("12"))
        #expect(await model.flushAll().isEmpty)
        // Both pages belong to the same step.
        model.undo()
        #expect(model.page(id)?.database?.property(property.id)?.kind == .number && model.page(entry)?.values[property.id] == .number(12))
    }
}
