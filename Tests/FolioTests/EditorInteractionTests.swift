import AppKit
import FolioCore
import SwiftUI
import Testing
@testable import Folio

/// Operates the real interface in a window of this process, without the system keyboard.
@MainActor @Suite(.serialized)
final class EditorInteractionTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "FolioTests-\(UUID().uuidString)")
    private let model = WorkspaceModel(saveDelay: .milliseconds(20))
    private let window: NSWindow

    init() async throws {
        _ = NSApplication.shared
        BlockClipboard.pasteboard = NSPasteboard(name: .init("FolioTests"))
        BlockClipboard.pasteboard.clearContents()
        let workspace = folder.appending(path: "Workspace")
        try FileManager.default.createDirectory(at: workspace, withIntermediateDirectories: true)
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1000, height: 700),
            styleMask: [.titled, .resizable], backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: ContentView().environment(model))
        await model.open(store: FileWorkspaceStore(root: workspace, backupRoot: folder.appending(path: "Backups")), name: "Test")
    }

    deinit { try? FileManager.default.removeItem(at: folder) }

    private func settle() async throws {
        for _ in 0..<15 {
            window.contentView?.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    /// Waits much longer than usually needed, so that a busy Mac does not make a test fail.
    private func settle(until condition: () -> Bool) async throws {
        for _ in 0..<300 where !condition() {
            window.contentView?.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    private func focusedView() throws -> GrowingTextView {
        try #require(window.firstResponder as? GrowingTextView)
    }

    private func type(_ text: String) throws {
        for character in text { try focusedView().insertText(String(character), replacementRange: NSRange(location: NSNotFound, length: 0)) }
    }

    private func press(_ selector: Selector) async throws {
        try focusedView().doCommand(by: selector)
        try await settle()
    }

    /// Writes an image if FOLIO_SNAPSHOT_DIR is set.
    private func snapshot(_ name: String) throws {
        guard let directory = ProcessInfo.processInfo.environment["FOLIO_SNAPSHOT_DIR"], let view = window.contentView,
              let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        try bitmap.representation(using: .png, properties: [:])?
            .write(to: URL(filePath: directory).appending(path: "\(name).png"))
    }

    @Test func writesStructuredNoteWithKeyboardOnly() async throws {
        await model.createPage()
        try await settle()
        let id = try #require(model.selectedPageID)
        #expect(try focusedView().accessibilityLabel() == "Seitentitel")
        try type("Größe")
        try await press(#selector(NSResponder.insertNewline(_:)))
        try type("Über")
        try await settle()
        try await press(#selector(NSResponder.insertNewline(_:)))
        try type("/")
        try await settle()
        try snapshot("slash")
        #expect(model.slashMenu != nil)
        for _ in 0..<4 { try await press(#selector(NSResponder.moveDown(_:))) }
        try await press(#selector(NSResponder.insertNewline(_:)))
        try type("Zug buchen")
        try await press(#selector(NSResponder.insertNewline(_:)))
        try type("Packen")
        try await settle { model.status(of: id) == .saved }

        #expect(model.page(id)?.title == "Größe")
        #expect(model.page(id)?.blocks.map(\.text) == ["Über", "Zug buchen", "Packen"])
        #expect(model.page(id)?.blocks.map(\.kind) == [.paragraph, .task, .task])
        #expect(model.status(of: id) == .saved)
        try snapshot("editor")
    }

    @Test func returnSplitsAndBackspaceMergesAtCaret() async throws {
        await model.createPage()
        try await settle()
        let id = try #require(model.selectedPageID)
        try await press(#selector(NSResponder.insertNewline(_:)))
        try type("EinsZwei")
        try await settle()
        try focusedView().setSelectedRange(NSRange(location: 4, length: 0))
        try await press(#selector(NSResponder.insertNewline(_:)))
        #expect(model.page(id)?.blocks.map(\.text) == ["Eins", "Zwei"])
        #expect(try focusedView().string == "Zwei")
        try await press(#selector(NSResponder.deleteBackward(_:)))
        #expect(model.page(id)?.blocks.map(\.text) == ["EinsZwei"])
        #expect(try focusedView().string == "EinsZwei")
        #expect(try focusedView().selectedRange().location == 4)
    }

    @Test func undoStaysInsideThePage() async throws {
        await model.createPage()
        try await settle()
        let first = try #require(model.selectedPageID)
        try type("Alt")
        await model.createPage()
        try await settle()
        let second = try #require(model.selectedPageID)
        model.undo()
        #expect(model.page(first)?.title == "Alt" && model.page(second)?.title == "")
        model.select(first)
        try await settle()
        model.undo()
        try await settle()
        #expect(model.page(first)?.title == "")
        #expect(try focusedView().string == "")
        model.redo()
        try await settle()
        #expect(try focusedView().string == "Alt")
    }

    @Test func formattingSurvivesTyping() async throws {
        await model.createPage()
        try await settle()
        let id = try #require(model.selectedPageID)
        try await press(#selector(NSResponder.insertNewline(_:)))
        try type("fett normal")
        try focusedView().setSelectedRange(NSRange(location: 0, length: 4))
        try await settle { model.textSelection != nil }
        let selection = try #require(model.textSelection)
        model.toggleStyle(.bold, in: selection.range, block: selection.blockID, of: id)
        try await settle()
        #expect(try focusedView().selectedRange() == NSRange(location: 0, length: 4))
        try snapshot("format")
        // At the end of the bold word, typing continues in bold.
        try focusedView().setSelectedRange(NSRange(location: 4, length: 0))
        try type("er")
        try await settle()
        #expect(model.page(id)?.blocks[0].content == RichText("fetter normal").setting(.bold, in: 0..<6))
        #expect(model.textSelection == nil)
    }

    @Test func codeIsRecoloredWhileTyping() async throws {
        await model.createPage()
        let id = try #require(model.selectedPageID)
        let block = try #require(model.page(id)?.blocks.first?.id)
        model.setKind(.code, block: block, of: id)
        model.focusEnd(of: id)
        try await settle()
        #expect(model.handle(.moveUp(atEdge: true), in: .block(try #require(model.page(id)?.blocks.last?.id)), of: id))
        try await settle()
        try type("let")
        func color() throws -> NSColor? {
            try focusedView().layoutManager?.temporaryAttribute(.foregroundColor, atCharacterIndex: 0, effectiveRange: nil) as? NSColor
        }
        #expect(try color() == nil)
        model.setLanguage(.swift, block: block, of: id)
        try await settle()
        #expect(try color() != nil)
        try type("ter")
        #expect(try color() == nil)
        try await settle()
        #expect(model.page(id)?.blocks[0].content == RichText("letter"))
    }

    @Test func markdownShortcutAndPasteCreateBlocks() async throws {
        await model.createPage()
        try await settle()
        let id = try #require(model.selectedPageID)
        try await press(#selector(NSResponder.insertNewline(_:)))
        try type("## ")
        try await settle()
        try type("Plan")
        #expect(model.page(id)?.blocks.map(\.kind) == [.heading2])
        #expect(model.page(id)?.blocks[0].text == "Plan")
        try await press(#selector(NSResponder.insertNewline(_:)))
        try focusedView().insertPasted("- eins\n- zwei")
        try await settle()
        #expect(model.page(id)?.blocks.map(\.kind) == [.heading2, .bulleted, .bulleted])
        #expect(try focusedView().string == "zwei")
        try await press(#selector(NSResponder.insertTab(_:)))
        #expect(model.page(id)?.blocks[2].indent == 1)
    }

    /// Mouse click at a point in the window. The window is open for this, but transparent.
    private func click(_ point: NSPoint) async throws {
        window.alphaValue = 0
        window.orderFrontRegardless()
        try await settle()
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            window.sendEvent(try #require(NSEvent.mouseEvent(
                with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1
            )))
            try await Task.sleep(for: .milliseconds(30))
        }
        try await settle()
        window.orderOut(nil)
    }

    @Test func clickChoosesFromSlashMenu() async throws {
        await model.createPage()
        let id = try #require(model.selectedPageID)
        let first = try #require(model.page(id)?.blocks.first?.id)
        model.paste(["a", "b", "c", "d"].map { Block(text: $0) }, into: first, atUTF16: 0, of: id)
        model.addBlock(after: try #require(model.page(id)?.blocks.first?.id), of: id)
        try await settle()
        let view = try focusedView()
        try await click(view.convert(NSPoint(x: 60, y: view.bounds.maxY + 81), to: nil))
        #expect(model.page(id)?.blocks.map(\.kind) == [.paragraph, .heading1, .paragraph, .paragraph, .paragraph])
        #expect(try focusedView().accessibilityLabel() == "Überschrift 1")
    }

    @Test func clickOnFormatBarKeepsSelection() async throws {
        await model.createPage()
        try await settle()
        let id = try #require(model.selectedPageID)
        try await press(#selector(NSResponder.insertNewline(_:)))
        try type("fett normal")
        try focusedView().setSelectedRange(NSRange(location: 0, length: 4))
        try await settle { model.textSelection != nil }
        let view = try focusedView()
        try await click(view.convert(NSPoint(x: 28, y: -24), to: nil))
        #expect(model.page(id)?.blocks[0].content == RichText("fett normal").setting(.bold, in: 0..<4))
        #expect(try focusedView().selectedRange() == NSRange(location: 0, length: 4))
    }

    @Test func clickBelowTextAddsParagraph() async throws {
        await model.createPage()
        let id = try #require(model.selectedPageID)
        let first = try #require(model.page(id)?.blocks.first?.id)
        model.paste([Block(text: "a")], into: first, atUTF16: 0, of: id)
        try await settle()
        let view = try focusedView()
        try await click(view.convert(NSPoint(x: 60, y: view.bounds.maxY + 80), to: nil))
        #expect(model.page(id)?.blocks.map(\.text) == ["a", ""])
    }

    @Test func clickOnGripOpensBlockMenu() async throws {
        await model.createPage()
        try await settle()
        try await press(#selector(NSResponder.insertNewline(_:)))
        let view = try focusedView()
        let point = view.convert(NSPoint(x: -19, y: 10), to: nil)
        window.alphaValue = 0
        let before = NSApp.windows.count
        try await click(point)
        #expect(NSApp.windows.count > before)
    }

    /// Page with five blocks; the second has a child and bold text.
    private func makeNote() async throws -> (id: UUID, blocks: [Block]) {
        await model.createPage()
        let id = try #require(model.selectedPageID)
        let blocks = [
            Block(text: "Eins"),
            Block(kind: .bulleted, text: "Zwei fett", marks: [TextMark(start: 5, length: 4, style: .bold)]),
            Block(kind: .bulleted, text: "Drei", indent: 1),
            Block(kind: .divider), Block(kind: .task, text: "Vier"),
        ]
        model.mutate(id, .untracked) { $0.title = "Notiz"; $0.blocks = blocks }
        try await settle()
        return (id, blocks)
    }

    private func textView(_ text: String) throws -> GrowingTextView {
        func find(_ view: NSView) -> GrowingTextView? {
            if let field = view as? GrowingTextView, field.string == text { return field }
            return view.subviews.lazy.compactMap(find).first
        }
        return try #require(window.contentView.flatMap(find))
    }

    private var pressed: NSView?

    /// Delivers mouse events itself. macOS discards the first click into an inactive window.
    private func mouse(_ type: NSEvent.EventType, _ point: NSPoint, _ flags: NSEvent.ModifierFlags = []) async throws {
        let event = try #require(NSEvent.mouseEvent(
            with: type, location: point, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1
        ))
        switch type {
        case .leftMouseDown:
            pressed = window.contentView?.superview?.hitTest(point)
            pressed?.mouseDown(with: event)
        case .leftMouseDragged: pressed?.mouseDragged(with: event)
        default: pressed?.mouseUp(with: event)
        }
        try await settle()
    }

    private func selectedTexts() -> [String] {
        guard let page = model.selectedPageID.flatMap(model.page), let range = model.selectedRange(in: page) else { return [] }
        return page.blocks[range].map(\.text)
    }

    @Test func draggingAcrossBlocksSelectsThem() async throws {
        window.appearance = NSAppearance(named: .aqua)
        _ = try await makeNote()
        window.alphaValue = 0
        window.orderFrontRegardless()
        try await settle()
        let first = try textView("Eins"), last = try textView("Vier")
        let start = first.convert(NSPoint(x: 2, y: 8), to: nil)
        try await mouse(.leftMouseDown, start)
        #expect(window.firstResponder === first && model.blockSelection == nil)
        // Within the same block, text is selected.
        try await mouse(.leftMouseDragged, NSPoint(x: start.x + 200, y: start.y))
        #expect(first.selectedRange().length == 4 && model.blockSelection == nil)
        try await mouse(.leftMouseDragged, last.convert(NSPoint(x: 20, y: 8), to: nil))
        #expect(selectedTexts() == ["Eins", "Zwei fett", "Drei", "", "Vier"])
        #expect(window.firstResponder is BlockSelectionKeys.KeyView && first.selectedRange().length == 0)
        // Back in the first block the mouse selects text again, then blocks once more.
        try await mouse(.leftMouseDragged, NSPoint(x: start.x + 200, y: start.y))
        #expect(model.blockSelection == nil && first.selectedRange().length == 4)
        let second = try textView("Zwei fett")
        try await mouse(.leftMouseDragged, second.convert(NSPoint(x: 20, y: 8), to: nil))
        try await mouse(.leftMouseUp, second.convert(NSPoint(x: 20, y: 8), to: nil))
        #expect(selectedTexts() == ["Eins", "Zwei fett", "Drei"] && window.firstResponder is BlockSelectionKeys.KeyView)
        try snapshot("selection")
        window.appearance = NSAppearance(named: .darkAqua)
        try await settle()
        try snapshot("selection-dark")

        // Shift-click extends, a plain click leads back into the text.
        let end = last.convert(NSPoint(x: 5, y: 8), to: nil)
        try await mouse(.leftMouseDown, end, .shift)
        try await mouse(.leftMouseUp, end, .shift)
        #expect(selectedTexts().count == 5)
        try await mouse(.leftMouseDown, end)
        try await mouse(.leftMouseUp, end)
        #expect(model.blockSelection == nil && window.firstResponder === last)

        // Beside the text, dragging starts with whole blocks right away.
        let margin = NSPoint(x: end.x + 0, y: second.convert(NSPoint(x: 0, y: 8), to: nil).y)
        let edge = NSPoint(x: first.convert(first.bounds, to: nil).maxX + 30, y: margin.y)
        try await mouse(.leftMouseDown, edge)
        try await mouse(.leftMouseDragged, NSPoint(x: edge.x, y: edge.y - 5))
        #expect(selectedTexts() == ["Zwei fett", "Drei"])
        try await mouse(.leftMouseUp, edge)
        window.orderOut(nil)
    }

    @Test func keyboardSelectsAndEditsBlocks() async throws {
        let (id, blocks) = try await makeNote()
        func texts() -> [String] { model.page(id)?.blocks.map(\.text) ?? [] }
        func keys(_ selector: Selector) async throws {
            try #require(window.firstResponder as? BlockSelectionKeys.KeyView).doCommand(by: selector)
            try await settle()
        }
        model.focusBlock(blocks[0].id, of: id, at: 4)
        try await settle()
        try await press(#selector(NSResponder.moveDownAndModifySelection(_:)))
        #expect(selectedTexts() == ["Eins", "Zwei fett", "Drei"])
        try await keys(#selector(NSResponder.moveDownAndModifySelection(_:)))
        #expect(selectedTexts().count == 4)
        try await keys(#selector(NSResponder.moveUpAndModifySelection(_:)))
        #expect(selectedTexts() == ["Eins", "Zwei fett", "Drei"])

        let view = try #require(window.firstResponder as? BlockSelectionKeys.KeyView)
        view.copy(nil)
        #expect(BlockClipboard.pasteboard.string(forType: .string) == "Eins\n\n- Zwei **fett**\n    - Drei")
        try await keys(#selector(NSResponder.deleteBackward(_:)))
        #expect(texts() == ["", "Vier"] && model.blockSelection == nil)
        #expect(try focusedView().string == "Vier")
        model.undo()
        try await settle()
        #expect(model.page(id)?.blocks == blocks)

        // Pasting into text keeps formatting and indentation.
        model.focusBlock(blocks[4].id, of: id, at: 4)
        try await settle()
        try focusedView().paste(nil)
        try await settle()
        let pasted = try #require(model.page(id)?.blocks)
        #expect(pasted.map(\.text) == ["Eins", "Zwei fett", "Drei", "", "Vier", "Eins", "Zwei fett", "Drei"])
        #expect(pasted[6].content == blocks[1].content && pasted[7].indent == 1 && Set(pasted.map(\.id)).count == 8)
        model.undo()
        try await settle()

        // Esc selects the block, Command-A in empty or fully selected text selects all.
        model.focusBlock(blocks[4].id, of: id, at: 1)
        try await settle()
        try await press(#selector(NSResponder.cancelOperation(_:)))
        #expect(selectedTexts() == ["Vier"])
        try await keys(#selector(NSResponder.moveUp(_:)))
        #expect(selectedTexts() == [""])
        try await keys(#selector(NSResponder.moveDown(_:)))
        try await keys(#selector(NSResponder.insertNewline(_:)))
        #expect(try focusedView().string == "Vier" && model.blockSelection == nil)
        try focusedView().selectAll(nil)
        #expect(try focusedView().selectedRange().length == 4 && model.blockSelection == nil)
        try focusedView().selectAll(nil)
        try await settle()
        #expect(selectedTexts().count == 5)
        model.selectBlocks(from: blocks[1].id, to: blocks[1].id, of: id)
        model.moveSelectedBlocks(by: -1)
        try await settle()
        #expect(texts() == ["Zwei fett", "Drei", "Eins", "", "Vier"] && selectedTexts() == ["Zwei fett", "Drei"])
        model.duplicateSelectedBlocks()
        #expect(texts() == ["Zwei fett", "Drei", "Zwei fett", "Drei", "Eins", "", "Vier"])
        #expect(model.dropBlock(model.page(id)!.blocks[2].id, .after, blocks[4].id, of: id))
        #expect(texts() == ["Zwei fett", "Drei", "Eins", "", "Vier", "Zwei fett", "Drei"])
    }

    @Test func multilineTextKeepsNativeSelection() async throws {
        let (id, blocks) = try await makeNote()
        model.mutate(id, .untracked) { $0.blocks[0].text = "a\nb\nc" }
        model.focusBlock(blocks[0].id, of: id, at: 5)
        try await settle()
        // Selecting upwards and back must not jump to whole blocks.
        for _ in 0..<2 { try await press(#selector(NSResponder.moveUpAndModifySelection(_:))) }
        #expect(try focusedView().selectedRange().length >= 4 && model.blockSelection == nil)
        try await press(#selector(NSResponder.moveDownAndModifySelection(_:)))
        #expect(model.blockSelection == nil)
    }

    @Test func copiedTextKeepsFormatting() async throws {
        let (id, blocks) = try await makeNote()
        model.focusBlock(blocks[1].id, of: id, at: 0)
        try await settle()
        try focusedView().setSelectedRange(NSRange(location: 3, length: 6))
        try focusedView().copy(nil)
        #expect(BlockClipboard.pasteboard.string(forType: .string) == "i fett")
        model.focusBlock(blocks[0].id, of: id, at: 4)
        try await settle()
        try focusedView().paste(nil)
        try await settle()
        #expect(model.page(id)?.blocks[0].content == RichText("Einsi fett", marks: [TextMark(start: 6, length: 4, style: .bold)]))
        // Only the text remains in the title.
        model.focusTitle(of: id)
        try await settle()
        try focusedView().paste(nil)
        try await settle()
        #expect(model.page(id)?.title == "Notizi fett")
    }

    @Test func blocksFromOtherWorkspaceComeWithoutFiles() throws {
        var image = Block(kind: .image); image.asset = "x.png"
        #expect(model.blocks(from: BlockClipboard(workspaceID: model.workspaceID, blocks: [image]))[0].asset == "x.png")
        #expect(model.errorMessage == nil)
        #expect(model.blocks(from: BlockClipboard(workspaceID: UUID(), blocks: [image]))[0].asset == nil)
        #expect(model.errorMessage != nil)
    }

    @Test func appIconComesInAllSizes() throws {
        let icon = try #require(AppDelegate.icon)
        #expect(Set(icon.representations.map(\.pixelsWide)).isSuperset(of: [16, 32, 128, 256, 512, 1024]))
    }

    @Test func clickInSidebarOpensPage() async throws {
        await model.createPage()
        let first = try #require(model.selectedPageID)
        await model.createPage()
        try await settle()
        try await click(NSPoint(x: 120, y: window.contentLayoutRect.height - 180))
        #expect(model.selectedPageID == first)
    }

    @Test func mentionActsAsOneCharacterAndOpensOnClick() async throws {
        window.appearance = NSAppearance(named: .aqua)
        await model.createPage()
        let target = try #require(model.selectedPageID)
        model.updateTitle("Umzug", of: target)
        await model.createPage()
        try await settle()
        let id = try #require(model.selectedPageID)
        try type("Wochenplan")
        try await press(#selector(NSResponder.insertNewline(_:)))
        try type("Siehe @Umz")
        try await settle()
        #expect(model.mentionMenu?.options == [.page(target), .create("Umz")])
        try snapshot("mention")
        try await press(#selector(NSResponder.insertNewline(_:)))
        try await settle { model.mentionMenu == nil && model.page(id)?.linkTargets.isEmpty == false }
        try await settle()
        let block = try #require(model.page(id)?.blocks.first)
        #expect(block.text == "Siehe Umzug ")
        #expect(try focusedView().selectedRange().location == 12)
        try type("bald")
        #expect(model.page(id)?.blocks[0].content.marks == block.content.marks)

        // The caret stays outside, the selection takes the whole link.
        let view = try focusedView()
        view.setSelectedRange(NSRange(location: 11, length: 0))
        view.doCommand(by: #selector(NSResponder.moveLeft(_:)))
        #expect(view.selectedRange() == NSRange(location: 6, length: 0))
        view.setSelectedRange(NSRange(location: 8, length: 5))
        #expect(view.selectedRange() == NSRange(location: 6, length: 7))

        window.alphaValue = 0
        try await click(view.convert(NSPoint(x: view.rect(of: NSRange(location: 6, length: 5)).midX, y: 10), to: nil))
        #expect(model.selectedPageID == target)
        try await settle()
        try snapshot("backlinks")

        model.select(id)
        model.focusBlock(block.id, of: id, at: 11)
        try await settle()
        try focusedView().doCommand(by: #selector(NSResponder.deleteBackward(_:)))
        try await settle()
        #expect(model.page(id)?.blocks[0].content == RichText("Siehe  bald"))
        #expect(try focusedView().selectedRange().location == 6)
    }

    /// Database with three entries and several properties.
    private func makeDatabase() async throws -> UUID {
        await model.createDatabase()
        let id = try #require(model.selectedPageID)
        model.updateTitle("Leseliste", of: id)
        model.setIcon("📚", of: id)
        for kind in [PropertyKind.multiSelect, .date, .number, .checkbox, .url] { model.addProperty(kind, to: id) }
        for (index, title) in ["Der Zauberberg", "Momo", "Die Vermessung der Welt"].enumerated() {
            await model.createEntry(in: id)
            let entry = try #require(model.cellEdit?.pageID)
            model.cellEdit?.text = title
            model.commitCell()
            let properties = try #require(model.page(id)?.database?.properties)
            model.toggleOption(properties[0].options![index].id, of: properties[0], in: entry)
            model.addOption(named: ["Klassiker", "Kinderbuch", "Roman"][index], to: properties[1].id, in: entry)
            model.setValue(.date(CalendarDay(year: 2026, month: 12, day: 21 + index)!), of: properties[2].id, in: entry)
            model.setValue(.number(Double(300 + index * 50)), of: properties[3].id, in: entry)
            model.setValue(.checkbox(index == 1), of: properties[4].id, in: entry)
            model.setValue(.url("https://example.org/\(index)"), of: properties[5].id, in: entry)
        }
        #expect(await model.flushAll().isEmpty)
        return id
    }

    @Test func tableIsWrittenWithKeyboardAndMouse() async throws {
        await model.createPage()
        try await settle()
        let id = try #require(model.selectedPageID)
        func texts() -> [[String]] { model.page(id)?.blocks.first { $0.table != nil }?.table?.rows.map { $0.map(\.content.text) } ?? [] }
        try await press(#selector(NSResponder.insertNewline(_:)))
        try type("/tabelle")
        try await settle()
        try await press(#selector(NSResponder.insertNewline(_:)))
        #expect(texts() == [["", ""], ["", ""], ["", ""]])
        #expect(try focusedView().accessibilityLabel() == "Zeile 1, Spalte 1")

        // Shortcuts and the block menu do not exist in cells.
        try type("# /")
        try await press(#selector(NSResponder.insertTab(_:)))
        try type("B")
        try await press(#selector(NSResponder.insertNewline(_:)))
        try type("fett")
        try await settle()
        #expect(texts() == [["# /", "B"], ["", "fett"], ["", ""]] && model.slashMenu == nil)
        try focusedView().setSelectedRange(NSRange(location: 0, length: 4))
        try await settle()
        let selection = try #require(model.textSelection)
        try snapshot("texttable")
        model.toggleStyle(.bold, in: selection.range, block: selection.blockID, of: id)
        #expect(model.page(id)?.textBlock(selection.blockID)?.content.marks.map(\.style) == [.bold])
        try await settle()

        // Tab in the last cell adds a row, Return below it leaves the table.
        for _ in 0..<3 { try await press(#selector(NSResponder.insertTab(_:))) }
        #expect(texts().count == 4)
        #expect(try focusedView().accessibilityLabel() == "Zeile 4, Spalte 1")
        try focusedView().insertPasted("1\t2\t3\n4\t5\t6\n")
        try await settle()
        #expect(texts().suffix(2) == [["1", "2", "3"], ["4", "5", "6"]])
        model.undo()
        try await settle()
        #expect(texts().count == 4 && texts()[0].count == 2)
        try await press(#selector(NSResponder.moveUp(_:)))
        #expect(try focusedView().accessibilityLabel() == "Zeile 3, Spalte 1")
        for _ in 0..<2 { try await press(#selector(NSResponder.insertNewline(_:))) }
        #expect(model.page(id)?.blocks.map(\.kind) == [.table, .paragraph])
        try await press(#selector(NSResponder.moveUp(_:)))
        #expect(try focusedView().accessibilityLabel() == "Zeile 4, Spalte 1")

        // Click into the empty area of a cell, then on "Zeile anfügen".
        window.alphaValue = 0
        let field = try focusedView()
        let frame = field.convert(field.bounds, to: nil)
        try await click(NSPoint(x: frame.maxX + 60, y: frame.minY - 4))
        #expect(try focusedView().accessibilityLabel() == "Zeile 4, Spalte 2")
        try await click(NSPoint(x: frame.midX, y: frame.minY - 8 - 2 - 7))
        #expect(texts().count == 5)
        #expect(await model.flushAll().isEmpty)
    }

    @Test func mentionAndLinkWorkInCells() async throws {
        await model.createPage()
        let target = try #require(model.selectedPageID)
        model.updateTitle("Ziel", of: target)
        await model.createPage()
        try await settle()
        let id = try #require(model.selectedPageID)
        try await press(#selector(NSResponder.insertNewline(_:)))
        try type("/tabelle")
        try await settle()
        try await press(#selector(NSResponder.insertNewline(_:)))
        try type("@Zi")
        try await settle()
        #expect(model.mentionMenu?.options.first == .page(target))
        try await press(#selector(NSResponder.insertNewline(_:)))
        try await settle { model.linkSources[target] == [id] }
        #expect(model.linkSources[target] == [id])
        #expect(model.page(id)?.blocks[0].table?.cells[0].content.text == "Ziel ")
    }

    @Test func measuresLargeTable() async throws {
        await model.createPage()
        let id = try #require(model.selectedPageID)
        var block = Block(kind: .table)
        block.table = TextTable((0..<200).map { row in (0..<5).map { RichText("Zelle \(row) \($0)") } })
        let start = ContinuousClock.now
        model.paste([block], into: try #require(model.page(id)?.blocks.first?.id), atUTF16: 0, of: id)
        window.contentView?.layoutSubtreeIfNeeded()
        print("MESSUNG Tabelle 1000 Zellen zeigen \(ContinuousClock.now - start)")
        try await settle()
        let cell = try #require(model.page(id)?.blocks[0].table?.cells[0].id)
        model.focus(.block(cell), of: id)
        try await settle()
        let typing = ContinuousClock.now
        for _ in 0..<10 {
            try type("x")
            window.contentView?.layoutSubtreeIfNeeded()
        }
        print("MESSUNG Tabelle 1000 Zellen je Zeichen \((ContinuousClock.now - typing) / 10)")
    }

    @Test func importPreviewStartsOnClick() async throws {
        window.appearance = NSAppearance(named: .aqua)
        let source = folder.appending(path: "Quelle")
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        try Data("Hallo".utf8).write(to: source.appending(path: "Notiz.md"))
        try Data("x".utf8).write(to: source.appending(path: "Akte.pdf"))
        model.prepareImport([source], temporaryRoot: folder)
        await model.importTask?.value
        window.contentView = NSHostingView(rootView: ImportView().environment(model))
        window.setContentSize(NSSize(width: 460, height: 260))
        try await settle()
        try snapshot("import")
        window.alphaValue = 0
        try await click(NSPoint(x: 460 - 24 - 40, y: 29))
        await model.importTask?.value
        #expect(model.importPhase == nil && model.drafts.contains { $0.title == "Notiz" })
    }

    private func openLongPage(_ count: Int = 400) async throws -> (id: UUID, blocks: [Block]) {
        await model.createPage()
        let id = try #require(model.selectedPageID)
        let blocks = (0..<count).map { Block(text: "Block \($0)") }
        model.mutate(id) { $0.blocks = blocks }
        try await settle()
        return (id, blocks)
    }

    private func scrollView() throws -> NSScrollView {
        func find(_ view: NSView) -> [NSScrollView] { (view as? NSScrollView).map { [$0] } ?? view.subviews.flatMap(find) }
        return try #require(window.contentView.map(find)?.max { $0.frame.width < $1.frame.width })
    }

    private func isVisible(_ view: NSView) throws -> Bool {
        let area = try scrollView()
        return area.convert(area.bounds, to: nil).intersects(view.convert(view.bounds, to: nil))
    }

    // MARK: VoiceOver

    private struct AccessibleItem {
        let role: String, name: String, value: String
        let actions: [String]
        let rotors: [NSAccessibilityCustomRotor]
    }

    /// The tree that VoiceOver gets as well. SwiftUI only builds it once an assistive app announces itself.
    private func accessibilityTree() async throws -> [AccessibleItem] {
        let attribute = "AXEnhancedUserInterface"
        window.alphaValue = 0
        window.orderFrontRegardless()
        // Without a selector the compiler warns: there is no newer way to do this.
        let setter = NSSelectorFromString("accessibilitySetValue:forAttribute:")
        _ = NSApp.perform(setter, with: true, with: attribute)
        defer {
            _ = NSApp.perform(setter, with: false, with: attribute)
            window.orderOut(nil)
        }
        try await settle()
        func value(_ object: NSObject, _ name: String) -> Any? {
            object.responds(to: Selector((name))) ? object.value(forKey: name) : nil
        }
        func text(_ object: NSObject, _ name: String) -> String {
            switch value(object, name) {
            case let text as NSAttributedString: text.string
            case let other?: "\(other)"
            case nil: ""
            }
        }
        func items(_ element: Any, _ depth: Int) -> [AccessibleItem] {
            guard depth < 60, let object = element as? NSObject, !(object is NSScroller) else { return [] }
            let names = ["accessibilityLabel", "accessibilityTitle"].map { text(object, $0) }
            let item = AccessibleItem(
                role: text(object, "accessibilityRole"), name: names.first { !$0.isEmpty } ?? "", value: text(object, "accessibilityValue"),
                actions: (value(object, "accessibilityCustomActions") as? [NSAccessibilityCustomAction] ?? []).map(\.name),
                rotors: value(object, "accessibilityCustomRotors") as? [NSAccessibilityCustomRotor] ?? []
            )
            return [item] + (value(object, "accessibilityChildren") as? [Any] ?? []).flatMap { items($0, depth + 1) }
        }
        return items(try #require(window.contentView), 0)
    }

    private func expectNamedControls(_ tree: [AccessibleItem], _ place: String) {
        let controls: Set = ["AXButton", "AXMenuButton", "AXTextArea", "AXTextField", "AXCheckBox", "AXPopUpButton"]
        #expect(tree.contains { $0.role == "AXButton" }, "\(place): Baum ist leer")
        #expect(tree.filter { controls.contains($0.role) && $0.name.isEmpty }.isEmpty, "\(place): Bedienelement ohne Namen")
        #expect(tree.filter { $0.role == "AXUnknown" }.map(\.name) == [], "\(place): Element ohne Rolle")
    }

    @Test func voiceOverReadsBlocksWithContext() async throws {
        await model.createPage()
        let id = try #require(model.selectedPageID)
        window.setContentSize(NSSize(width: 1000, height: 1300))
        model.mutate(id) { page in
            page.blocks = BlockKind.allCases.filter { $0 != .page && $0 != .table }.map {
                Block(kind: $0, text: $0 == .divider ? "" : "Inhalt \($0.rawValue)", checked: $0 == .task ? false : nil)
            }
        }
        let tree = try await accessibilityTree()
        expectNamedControls(tree, "Editor")
        let actions = try #require(tree.first { $0.name == "Blockaktionen: Inhalt heading1" })
        #expect(actions.actions.contains("Block darunter einfügen") && actions.actions.contains("Nach oben"))
        #expect(tree.contains { $0.name == "Blockaktionen: Trennlinie" })
        // One stop for the actions per block, not two.
        #expect(!tree.contains { $0.name == "Block darunter einfügen" })
        #expect(tree.contains { $0.role == "AXTextArea" && $0.name == "Nummerierte Liste, 1" })
        #expect(!tree.contains { $0.role == "AXStaticText" && $0.value == "1." })
    }

    @Test func voiceOverReachesPageActionsInSidebar() async throws {
        await model.createPage()
        model.updateTitle("Reise", of: try #require(model.selectedPageID))
        let tree = try await accessibilityTree()
        #expect(tree.contains { $0.name == "Reise" && $0.actions.contains("Neue Unterseite") && $0.actions.contains("In den Papierkorb") })
    }

    @Test func voiceOverNamesDatabaseAndDialogs() async throws {
        await model.createDatabase()
        let id = try #require(model.selectedPageID)
        await model.createEntry(in: id)
        model.cellEdit?.text = "Umzug"
        model.commitCell()
        let tree = try await accessibilityTree()
        expectNamedControls(tree, "Tabelle")
        #expect(tree.contains { $0.name == "Status" && $0.value == "Leer" })
        model.addProperty(.date, to: id)
        for layout in [SavedView.Layout.list, .gallery, .board, .calendar] {
            model.addView(layout, to: id)
            expectNamedControls(try await accessibilityTree(), "\(layout)")
        }
        window.contentView = NSHostingView(rootView: SearchView().environment(model))
        let search = try await accessibilityTree()
        #expect(search.contains { $0.role == "AXTextField" && $0.name == "Titel und Texte durchsuchen" })
        await model.measureStorage()
        window.contentView = NSHostingView(rootView: StorageView().environment(model))
        expectNamedControls(try await accessibilityTree(), "Speicher")
    }

    @Test func voiceOverHearsMenuChoicesAndFailures() async throws {
        var spoken: [String] = []
        let original = Announcement.post
        Announcement.post = { spoken.append($0) }
        defer { Announcement.post = original }
        await model.createPage()
        try await settle()
        try await press(#selector(NSResponder.insertNewline(_:)))
        try type("/")
        try await settle()
        #expect(spoken.last == "Text, 1 von \(SlashOption.all.count)")
        try await press(#selector(NSResponder.moveDown(_:)))
        #expect(spoken.last == "Überschrift 1, 2 von \(SlashOption.all.count)")
        try await press(#selector(NSResponder.cancelOperation(_:)))

        let id = try #require(model.selectedPageID)
        #expect(await model.flushAll().isEmpty)
        let pages = folder.appending(path: "Workspace/Pages")
        try FileManager.default.moveItem(at: pages, to: folder.appending(path: "Weg"))
        model.updateTitle("Neu", of: id)
        try await settle { model.status(of: id) != .saving }
        try await settle()
        #expect(spoken.last == "Speicherstatus: Speichern fehlgeschlagen")
        try FileManager.default.moveItem(at: folder.appending(path: "Weg"), to: pages)
    }

    @Test func databaseShowsThatAnEntryIsNotSaved() async throws {
        await model.createDatabase()
        let id = try #require(model.selectedPageID)
        await model.createEntry(in: id)
        model.cellEdit?.text = "Umzug"
        #expect(await model.flushAll().isEmpty)
        let entry = try #require(model.entries(of: id).first?.id)
        let pages = folder.appending(path: "Workspace/Pages")
        try FileManager.default.moveItem(at: pages, to: folder.appending(path: "Weg"))
        model.beginEdit(entry, property: nil)
        model.cellEdit?.text = "Umzug im Mai"
        #expect(await model.flushAll() == [entry])
        try await settle()
        try snapshot("otherfailure")
        let texts = try await accessibilityTree().flatMap { [$0.name, $0.value] }
        #expect(texts.contains { $0.contains("Speichern fehlgeschlagen") })
        #expect(texts.contains { $0.contains("Betroffen: Umzug im Mai") })
        try FileManager.default.moveItem(at: folder.appending(path: "Weg"), to: pages)
        #expect(await model.flushAll().isEmpty)
        try await settle()
        #expect(model.overallStatus(of: id) == .saved)
    }

    @Test func voiceOverListsHeadings() async throws {
        let (id, blocks) = try await openLongPage(300)
        model.mutate(id) { page in for index in [10, 250] { page.blocks[index].setKind(.heading2) } }
        #expect(model.page(id)?.headings.map(\.id) == [blocks[10].id, blocks[250].id])
        let rotor = try #require(try await accessibilityTree().flatMap(\.rotors).first { $0.type == .heading })
        let search = NSAccessibilityCustomRotor.SearchParameters()
        search.searchDirection = .next
        var found: [String] = []
        while found.count < 5, let result = rotor.itemSearchDelegate?.rotor(rotor, resultFor: search) {
            found.append(result.customLabel ?? "?")
            // VoiceOver loads distant rows through a token.
            let element = result.itemLoadingToken.flatMap { rotor.itemLoadingDelegate?.accessibilityElement(withToken: $0) } as? NSObject
            try await settle()
            #expect(element?.value(forKey: "accessibilityValue") as? String == result.customLabel)
            search.currentItem = result
        }
        // Also the heading far below the visible area.
        #expect(found == ["Block 10", "Block 250"])
        #expect(model.blockRows.contains(blocks[250].id))
    }

    @Test func distantBlockTakesFocusAndText() async throws {
        let (id, blocks) = try await openLongPage()
        for index in [300, 399, 0] {
            model.focus(.block(blocks[index].id), of: id)
            try await settle { (window.firstResponder as? GrowingTextView)?.blockID == blocks[index].id }
            try await settle()
            #expect(try focusedView().blockID == blocks[index].id)
            #expect(try isVisible(focusedView()))
            try type("!")
            #expect(model.page(id)?.blocks[index].text == "Block \(index)!")
        }
    }

    @Test func arrowKeysCrossTheVisibleEdge() async throws {
        let (id, blocks) = try await openLongPage()
        model.focus(.block(blocks[0].id), of: id, at: 0)
        try await settle()
        for index in 1...60 {
            try focusedView().doCommand(by: #selector(NSResponder.moveDown(_:)))
            try await settle { (window.firstResponder as? GrowingTextView)?.blockID == blocks[index].id }
            try #require(try focusedView().blockID == blocks[index].id)
        }
        try await settle()
        #expect(try isVisible(focusedView()))
    }

    @Test func typingAfterScrollingAwayIsKept() async throws {
        let (id, blocks) = try await openLongPage()
        model.focus(.block(blocks[2].id), of: id)
        try await settle()
        let area = try scrollView()
        for step in 1...10 {
            area.contentView.scroll(to: NSPoint(x: 0, y: CGFloat(step) * 800))
            area.reflectScrolledClipView(area.contentView)
            try await settle()
        }
        for character in ["!", "?"] {
            window.sendEvent(try #require(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, characters: character, charactersIgnoringModifiers: character,
                isARepeat: false, keyCode: 0
            )))
        }
        try await settle { model.page(id)?.blocks[2].text == "Block 2!?" }
        #expect(model.page(id)?.blocks[2].text == "Block 2!?")
        #expect(try focusedView().blockID == blocks[2].id && isVisible(focusedView()))
        #expect(model.parkedCaret == nil)
    }

    @Test func scrollingBackRestoresCaret() async throws {
        let (id, blocks) = try await openLongPage()
        model.focus(.block(blocks[2].id), of: id, at: 3)
        try await settle()
        let area = try scrollView()
        for y in [800, 1600, 2400, 4800, 8000, 4800, 2400, 1600, 800, 0] {
            area.contentView.scroll(to: NSPoint(x: 0, y: y))
            area.reflectScrolledClipView(area.contentView)
            try await settle()
            if y == 8000 { #expect(model.parkedCaret?.blockID == blocks[2].id) }
        }
        #expect(try focusedView().blockID == blocks[2].id)
        #expect(try focusedView().selectedRange().location == 3)
        #expect(area.contentView.bounds.minY == 0)
    }

    @Test func extendingSelectionScrollsAlong() async throws {
        let (id, blocks) = try await openLongPage()
        model.focus(.block(blocks[0].id), of: id)
        try await settle()
        try focusedView().doCommand(by: #selector(NSResponder.cancelOperation(_:)))
        try await settle()
        let keys = try #require(window.firstResponder as? BlockSelectionKeys.KeyView)
        for _ in 0..<60 {
            keys.doCommand(by: #selector(NSResponder.moveDownAndModifySelection(_:)))
            try await settle()
        }
        #expect(model.blockSelection?.head == blocks[60].id)
        #expect(try scrollView().contentView.bounds.minY > 500)
    }

    @Test(arguments: [200, 1000, 3000]) func measuresLongPages(count: Int) async throws {
        await model.createPage()
        let id = try #require(model.selectedPageID)
        let kinds: [BlockKind] = [.paragraph, .paragraph, .heading2, .bulleted, .task, .paragraph, .numbered, .quote]
        let blocks = (0..<count).map { index in
            Block(kind: kinds[index % kinds.count], text: "Block \(index) mit etwas Text, der über eine Zeile hinausgeht, damit der Umbruch mitgemessen wird.",
                  checked: kinds[index % kinds.count] == .task ? false : nil)
        }
        let clock = ContinuousClock()
        let opening = clock.measure {
            model.mutate(id) { $0.blocks = blocks }
            window.contentView?.layoutSubtreeIfNeeded()
        }
        try await settle()
        model.focus(.block(blocks[count / 2].id), of: id)
        try await settle()
        let typing = try clock.measure {
            for _ in 0..<10 {
                try type("x")
                window.contentView?.layoutSubtreeIfNeeded()
            }
        }
        let splitting = clock.measure {
            _ = model.handle(.insertNewline(utf16Offset: 5), in: .block(blocks[count / 2].id), of: id)
            window.contentView?.layoutSubtreeIfNeeded()
        }
        let modelOnly = clock.measure {
            for index in 0..<10 { model.updateContent(RichText("Text \(index)"), block: blocks[1].id, of: id) }
        }
        let saving = await clock.measure { _ = await model.flushAll() }
        print("MESSUNG Seite \(count): öffnen \(opening), Zeichen \(typing / 10), Return \(splitting), nur Modell \(modelOnly / 10), sichern \(saving)")
    }

    @Test func storageDialogRendersAndCloses() async throws {
        window.appearance = NSAppearance(named: .aqua)
        await model.measureStorage()
        window.contentView = NSHostingView(rootView: StorageView().environment(model))
        window.setContentSize(NSSize(width: 460, height: 340))
        try await settle()
        try snapshot("storage")
        guard case .ready = model.storagePhase else { Issue.record("Übersicht fehlt"); return }
        model.closeStorage()
        #expect(model.storagePhase == nil)
    }

    @Test func linkedDatabasesRenderAndReactToClicks() async throws {
        window.appearance = NSAppearance(named: .aqua)
        window.setContentSize(NSSize(width: 1400, height: 700))
        await model.createDatabase()
        let projects = try #require(model.selectedPageID)
        model.updateTitle("Projekte", of: projects)
        await model.createDatabase()
        let tasks = try #require(model.selectedPageID)
        model.updateTitle("Aufgaben", of: tasks)
        model.addRelation(to: projects, in: tasks)
        model.addReverse(try #require(model.reverseOffer))
        model.reverseOffer = nil
        model.addProperty(.number, to: tasks)
        let effort = try #require(model.page(tasks)?.database?.properties.last)
        for (title, number) in [("Kartons bestellen", 5.0), ("Streichen", 7.0)] {
            await model.createEntry(in: tasks)
            let entry = try #require(model.cellEdit?.pageID)
            model.cellEdit?.text = title
            model.commitCell()
            model.setValue(.number(number), of: effort.id, in: entry)
        }
        model.select(projects)
        await model.createEntry(in: projects)
        let project = try #require(model.cellEdit?.pageID)
        model.cellEdit?.text = "Umzug"
        model.commitCell()
        let reverse = try #require(model.page(projects)?.database?.properties.last)
        for entry in model.entries(of: tasks) { model.toggleLink(entry.id, of: reverse, in: project) }
        model.addRollup(over: reverse, to: projects)
        let rollup = try #require(model.page(projects)?.database?.properties.last)
        model.changeProperty(rollup.id, in: projects) {
            $0.function = .sum
            $0.columnID = effort.id
            $0.name = "Aufwand"
        }
        try await settle()
        try snapshot("relations")

        // A click into the cell of the reverse property opens the picker.
        window.alphaValue = 0
        let before = NSApp.windows.count
        try await click(NSPoint(x: 248 + 54 + 280 + 180 + 170, y: 700 - tableTop - 34 - 17))
        #expect(NSApp.windows.count > before)

        model.select(project)
        try await settle()
        try snapshot("relation-entry")
    }

    @Test func databaseRendersAndReactsToClicks() async throws {
        window.appearance = NSAppearance(named: .aqua)
        window.setContentSize(NSSize(width: 1400, height: 700))
        let id = try await makeDatabase()
        try await settle()
        try snapshot("table")

        // A click into the first title cell opens the text field, Return commits.
        let titleCell = NSPoint(x: 248 + 54 + 60, y: 700 - tableTop - 34 - 17)
        try await click(titleCell)
        let first = try #require(model.rows(of: id).first?.id)
        #expect(model.cellEdit?.pageID == first)
        let editor = try #require(window.firstResponder as? NSTextView)
        editor.selectAll(nil)
        editor.insertText("Neu getippt", replacementRange: editor.selectedRange())
        editor.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        try await settle()
        #expect(model.page(first)?.title == "Neu getippt" && model.cellEdit == nil)

        model.selectedViews[id] = model.page(id)?.database?.views[1].id
        try await settle()
        try snapshot("board")
        window.appearance = NSAppearance(named: .darkAqua)
        try await settle()
        try snapshot("board-dark")
        // Second column, first card.
        try await click(NSPoint(x: 248 + 54 + 282 + 100, y: 700 - tableTop - 14 - 8 - 24 - 8 - 20))
        #expect(model.selectedPageID == first)
        try snapshot("entry")
    }

    @Test func calendarRendersAndReactsToClicks() async throws {
        window.appearance = NSAppearance(named: .aqua)
        window.setContentSize(NSSize(width: 1400, height: 900))
        let id = try await makeDatabase()
        model.addView(.calendar, to: id)
        let view = try #require(model.currentView(of: id))
        let property = try #require(model.page(id)?.database?.dateProperty(of: view)?.id)
        // Without a date property the view explains what is missing.
        model.changeDatabase(id) { $0.removeProperty(property) }
        try await settle()
        try snapshot("calendar-empty")
        model.undo()
        let day = try #require(CalendarDay("2026-12-16"))
        for entry in model.entries(of: id) { model.setValue(nil, of: property, in: entry.id) }
        let month = CalendarMonth(day)
        model.calendarMonths[view.id] = month
        let entries = model.rows(of: id).map(\.id)
        // One stays without a date so that the list at the side appears.
        for entry in entries.dropFirst() { model.setValue(.date(CalendarDay("2026-12-09")!), of: property, in: entry) }
        try await settle()

        let weeks = month.weeks(firstWeekday: Calendar.current.firstWeekday)
        // When showing the window macOS limits it to the height of the screen, so measure only afterwards.
        window.alphaValue = 0
        window.orderFrontRegardless()
        try await settle()
        let size = try #require(window.contentView).bounds.size
        func point(_ day: CalendarDay, y: CGFloat) throws -> NSPoint {
            let row = try #require(weeks.firstIndex { $0.contains(day) }), column = try #require(weeks[row].firstIndex(of: day))
            let left: CGFloat = 248 + 54, width = size.width - 54 - 192 - left, top = tableTop + 44 + 24
            let height = max(100, ((size.height - top - 12) / CGFloat(weeks.count)).rounded(.down))
            return NSPoint(x: left + (CGFloat(column) + 0.5) * width / 7, y: size.height - top - CGFloat(row) * height - y)
        }
        // Free space in a day creates an entry, the text field accepts input immediately.
        try await click(try point(day, y: 70))
        let new = try #require(model.cellEdit?.pageID)
        #expect(!entries.contains(new) && model.page(new)?.values[property] == .date(day))
        let editor = try #require(window.firstResponder as? NSTextView)
        editor.insertText("Zahnarzt", replacementRange: editor.selectedRange())
        try snapshot("calendar-edit")
        editor.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        try await settle()
        #expect(model.page(new)?.title == "Zahnarzt" && model.cellEdit == nil)
        // A full day only shows as many entries as fit.
        for _ in 0..<7 { await model.createEntry(in: id, values: [property: .date(CalendarDay("2026-12-22")!)]) }
        model.cancelCell()
        try await settle()
        try snapshot("calendar")
        window.appearance = NSAppearance(named: .darkAqua)
        try await settle()
        try snapshot("calendar-dark")
        // A click on the entry opens it instead of creating a new one.
        let count = model.entries(of: id).count
        try await click(try point(day, y: 4 + 22 + 2 + 11))
        #expect(model.entries(of: id).count == count)
        #expect(model.selectedPageID == new)
        model.select(id)
        try await settle()
        // "weitere" and changing the month do not create anything either.
        try await click(try point(#require(CalendarDay("2026-12-22")), y: 4 + 22 + 2 + 2 * 24 + 10))
        #expect(model.entries(of: id).count == count && model.selectedPageID == id)
        for child in window.childWindows ?? [] { child.close() }
        try await settle()
        try await click(NSPoint(x: size.width - 54 - 12, y: size.height - tableTop - 22))
        #expect(model.calendarMonths[view.id] == month.adding(1) && model.entries(of: id).count == count)
    }

    /// Bottom edge of the toolbar: top bar, icon, title, toolbar, line.
    private var tableTop: CGFloat {
        func find(_ view: NSView) -> GrowingTextView? {
            if let field = view as? GrowingTextView, field.accessibilityLabel() == "Seitentitel" { return field }
            return view.subviews.lazy.compactMap(find).first
        }
        guard let content = window.contentView, let title = find(content) else { return 0 }
        return content.bounds.height - title.convert(NSPoint(x: 0, y: title.bounds.maxY), to: nil).y + 8 + 40 + 1
    }

    @Test func rendersEveryBlockKind() async throws {
        await model.createPage()
        let parent = try #require(model.selectedPageID)
        model.updateTitle("Reiseplanung", of: parent)
        model.setIcon("🗺️", of: parent)
        await model.createPage(parentID: parent)
        let id = try #require(model.selectedPageID)
        model.updateTitle("Wochenende in den Bergen", of: id)
        model.setIcon("⛰️", of: id)
        model.setCover(PageCover(preset: "sunset"), of: id)
        model.toggleFavorite(id)
        var callout = Block(kind: .callout, text: "Hüttenschlafsack nicht vergessen."); callout.icon = "💡"
        var code = Block(kind: .code, text: "// Gipfel\nstruct Berg { let höhe = 2962 }\nprint(\"Höhe:\", Berg().höhe)"); code.language = "swift"
        var link = Block(kind: .page); link.pageID = parent
        var attachment = Block(kind: .file, text: "Tourenplan.pdf"); attachment.asset = "x.pdf"; attachment.fileSize = 482_113
        var table = Block(kind: .table)
        table.table = TextTable([["Hütte", "Betten", "Preis"], ["Franz-Senn", "168", "38 €"], ["Amberger, mit längerem Namen in zwei Zeilen", "72", ""]].map { $0.map { RichText($0) } })
        var tinted = Block(text: "Farbig hinterlegter Absatz"); tinted.background = .blue
        let styled = RichText("Fett, kursiv, Code und ein Link im Fließtext.")
            .setting(.bold, in: 0..<4).setting(.italic, in: 6..<12).setting(.code, in: 14..<18)
            .setting(.link, value: "https://example.org", in: 27..<31)
        var rich = Block(); rich.content = styled
        let first = try #require(model.page(id)?.blocks.first?.id)
        model.paste([
            rich, Block(kind: .heading1, text: "Anreise"), Block(kind: .task, text: "Zug buchen", checked: true),
            Block(kind: .task, text: "Packliste schreiben"), Block(kind: .bulleted, text: "Kleidung"),
            Block(kind: .bulleted, text: "Regenjacke", indent: 1), Block(kind: .numbered, text: "Bahnhof"),
            Block(kind: .numbered, text: "Bus"), Block(kind: .toggle, text: "Details"), Block(text: "Innen", indent: 1),
            Block(kind: .heading2, text: "Notizen"), Block(kind: .quote, text: "Der Weg ist das Ziel."), callout,
            code, table, Block(kind: .divider), tinted, link, attachment, Block(kind: .image), Block(kind: .file),
        ], into: first, atUTF16: 0, of: id)
        #expect(await model.flushAll().isEmpty)
        window.appearance = NSAppearance(named: .aqua)
        try await settle()
        try snapshot("blocks-top")
        window.setContentSize(NSSize(width: 1100, height: 1500))
        try await settle()
        try snapshot("blocks")
        window.appearance = NSAppearance(named: .darkAqua)
        try await settle()
        try snapshot("blocks-dark")
        #expect(Set(model.page(id)?.blocks.map(\.kind) ?? []) == Set(BlockKind.allCases).subtracting([.heading3]))
    }

    @Test func arrowKeysCrossBlocksOnlyAtEdges() async throws {
        await model.createPage()
        try await settle()
        try type("Titel")
        try await press(#selector(NSResponder.insertNewline(_:)))
        try focusedView().insertText("eins\nzwei", replacementRange: NSRange(location: NSNotFound, length: 0))
        try await settle()
        #expect(try focusedView().frame.height > 35)
        try await press(#selector(NSResponder.moveUp(_:)))
        #expect(try focusedView().string == "eins\nzwei")
        try await press(#selector(NSResponder.moveUp(_:)))
        #expect(try focusedView().string == "Titel")
        try await press(#selector(NSResponder.moveDown(_:)))
        #expect(try focusedView().string == "eins\nzwei")
    }

    // MARK: Find on page

    private func textView(_ id: UUID) -> GrowingTextView? {
        func find(_ view: NSView) -> GrowingTextView? {
            if let view = view as? GrowingTextView, view.blockID == id, !view.isHiddenOrHasHiddenAncestor { return view }
            return view.subviews.lazy.compactMap(find).first
        }
        return window.contentView.flatMap(find)
    }

    private func isMarked(_ id: UUID, at index: Int) -> Bool {
        textView(id)?.layoutManager?.temporaryAttribute(.backgroundColor, atCharacterIndex: index, effectiveRange: nil) != nil
    }

    @Test func findScrollsToMatchesWhileTheSearchFieldKeepsFocus() async throws {
        let (_, blocks) = try await openLongPage()
        model.showFind()
        try await settle { self.window.firstResponder is NSTextView && !(self.window.firstResponder is GrowingTextView) }
        let field = try #require(window.firstResponder as? NSTextView)
        #expect(!(field is GrowingTextView))
        field.insertText("block 35", replacementRange: NSRange(location: NSNotFound, length: 0))
        try await settle { self.isMarked(blocks[35].id, at: 0) }
        #expect(model.pageFind?.matches.count == 11)
        #expect(isMarked(blocks[35].id, at: 0) && !isMarked(blocks[34].id, at: 0))
        try snapshot("find")
        model.moveFind(by: 1)
        try await settle { self.model.pageFind?.reveal == nil && self.isMarked(blocks[350].id, at: 0) }
        try await settle()
        #expect(try isVisible(#require(textView(blocks[350].id))))
        #expect(window.firstResponder is NSTextView && !(window.firstResponder is GrowingTextView))
        model.closeFind()
        try await settle { (self.window.firstResponder as? GrowingTextView)?.blockID == blocks[350].id }
        #expect(try focusedView().blockID == blocks[350].id && focusedView().selectedRange().location == 8)
        #expect(!isMarked(blocks[350].id, at: 0))
    }

    @Test func findReachesCellsLongTextsAndCollapsedToggles() async throws {
        let (id, long) = try await openLongPage(60)
        var toggle = Block(kind: .toggle, text: "Auf"), table = Block(kind: .table), code = Block(kind: .code)
        toggle.isCollapsed = true
        var text = TextTable()
        text[text.cells[3].id] = RichText("Gipfel")
        table.table = text
        code.content = RichText((0..<120).map { "Zeile \($0)" }.joined(separator: "\n") + "\nGipfel")
        let inner = Block(text: "Gipfel", indent: 1)
        model.mutate(id) { $0.blocks = [table] + long + [code] + long.map { Block(text: $0.text) } + [toggle, inner] }
        try await settle()
        model.showFind()
        model.find("gipfel")
        try await settle { self.isMarked(text.cells[3].id, at: 0) }
        #expect(isMarked(text.cells[3].id, at: 0) && model.pageFind?.matches.count == 3)
        model.moveFind(by: 1)
        try await settle { self.model.pageFind?.reveal == nil }
        try await settle()
        let codeView = try #require(textView(code.id)), area = try scrollView()
        let end = NSRange(location: (codeView.string as NSString).length - 6, length: 6)
        #expect(area.convert(area.bounds, to: nil).contains(codeView.convert(codeView.rect(of: end), to: nil)))
        model.moveFind(by: 1)
        try await settle { self.model.pageFind?.reveal == nil && self.isMarked(inner.id, at: 0) }
        try await settle()
        #expect(try isVisible(#require(textView(inner.id))))
        // Edits move the marks along.
        model.mutate(id) { $0.blocks[$0.blocks.count - 1].content = RichText("Am Gipfel") }
        try await settle { !self.isMarked(inner.id, at: 0) }
        #expect(isMarked(inner.id, at: 3) && !isMarked(inner.id, at: 0))
    }

    // MARK: Images for the README

    /// Creates the images in docs/images with made-up content: FOLIO_SNAPSHOT_DIR=/path swift test --filter rendersReadmeImages
    @Test(.enabled(if: ProcessInfo.processInfo.environment["FOLIO_SNAPSHOT_DIR"] != nil))
    func rendersReadmeImages() async throws {
        window.setContentSize(NSSize(width: 1280, height: 720))
        let workspace = folder.appending(path: "Notizen")
        try FileManager.default.createDirectory(at: workspace, withIntermediateDirectories: true)
        await model.open(store: FileWorkspaceStore(root: workspace, backupRoot: folder.appending(path: "Backups")), name: "Notizen")
        await model.createDatabase()
        let database = try #require(model.selectedPageID)
        model.updateTitle("Etappen", of: database)
        model.setIcon("🥾", of: database)
        model.addProperty(.date, to: database)
        let status = try #require(model.page(database)?.database?.properties[0])
        let day = try #require(model.page(database)?.database?.properties[1].id)
        for (index, title) in ["Oberstdorf – Kemptner Hütte", "Holzgau – Memminger Hütte", "Zams – Braunschweiger Hütte", "Vent – Martin-Busch-Hütte", "Similaunhütte – Meran"].enumerated() {
            await model.createEntry(in: database)
            let entry = try #require(model.cellEdit?.pageID)
            model.cellEdit?.text = title
            model.commitCell()
            model.toggleOption(status.options![[2, 2, 1, 0, 0][index]].id, of: status, in: entry)
            model.setValue(.date(CalendarDay(year: 2027, month: 7, day: 5 + index)!), of: day, in: entry)
            model.setIcon(["⛰️", "🌉", "🧗", "🏔️", "🌞"][index], of: entry)
        }
        model.selectedViews[database] = model.page(database)?.database?.views[1].id
        for (title, icon) in [("Packliste", "🎒"), ("Rezepte", "🍝"), ("Leseliste", "📚")] {
            await model.createPage()
            let id = try #require(model.selectedPageID)
            model.updateTitle(title, of: id)
            model.setIcon(icon, of: id)
        }
        await model.createPage()
        let page = try #require(model.selectedPageID)
        model.updateTitle("Alpenüberquerung", of: page)
        model.setIcon("🏔️", of: page)
        model.setCover(PageCover(preset: "lavender"), of: page)
        model.toggleFavorite(page)
        model.movePage(page, .before(database))
        model.movePage(database, .lastChild(of: page))
        var callout = Block(kind: .callout, text: "Hütten früh reservieren, im Juli sind sie schnell voll.")
        callout.icon = "💡"
        callout.background = .blue
        let marked = Block(text: "In sechs Tagen zu Fuß von Oberstdorf nach Meran.", marks: [
            TextMark(start: 3, length: 11, style: .bold), TextMark(start: 26, length: 10, style: .background, value: "yellow"),
        ])
        var link = Block(kind: .page)
        link.pageID = database
        model.mutate(page) {
            $0.blocks = [
                marked, callout, Block(kind: .heading2, text: "Vorbereitung"),
                Block(kind: .task, text: "Karten und Wetter-App laden", checked: true),
                Block(kind: .task, text: "Schuhe einlaufen", checked: true),
                Block(kind: .task, text: "Hütten reservieren", checked: false),
                Block(kind: .quote, text: "Der Weg ist das Ziel."), link,
            ]
        }
        #expect(await model.flushAll().isEmpty)
        for (name, id) in [("page", page), ("board", database)] {
            model.select(id)
            window.makeFirstResponder(nil)
            for (suffix, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
                window.appearance = NSAppearance(named: appearance)
                try await settle()
                try await settle()
                try snapshot("readme-\(name)-\(suffix)")
            }
        }
    }

    @Test func favoriteAlsoStaysInThePageTree() async throws {
        await model.createPage()
        let id = try #require(model.selectedPageID)
        model.updateTitle("Gipfel", of: id)
        await model.createPage(parentID: id)
        await model.createPage()
        model.toggleFavorite(id)
        try await settle()
        let rows = try await accessibilityTree().filter { $0.name == "Gipfel" && $0.actions.count > 1 }
        #expect(rows.count == 2)
    }

    @Test func templatesAppearInSidebarAndDatabase() async throws {
        window.setContentSize(NSSize(width: 1280, height: 720))
        window.appearance = NSAppearance(named: .aqua)
        await model.createPage()
        let page = try #require(model.selectedPageID)
        model.updateTitle("Protokoll", of: page)
        model.setIcon("📝", of: page)
        model.setTemplate(true, page)
        try await settle()
        try snapshot("template")
        let names = try await accessibilityTree().map(\.name)
        #expect(names.contains("Vorlagen") && names.contains("Protokoll"))
        let database = try await makeDatabase()
        await model.createTemplate(in: database)
        let template = try #require(model.selectedPageID)
        try await settle()
        #expect(try focusedView().content.text == "Neue Vorlage")
        try snapshot("template-entry")
        model.select(database)
        try await settle()
        try snapshot("template-database")
        #expect(model.rows(of: database).count == 3 && !model.rows(of: database).contains { $0.id == template })
        #expect(try await accessibilityTree().contains { $0.name == "Vorlagen" && $0.role.contains("Button") })
    }

    // MARK: List and gallery

    @Test func thumbnailsAreScaledDown() throws {
        let bitmap = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 2000, pixelsHigh: 1000, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
            isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ))
        let data = try #require(bitmap.representation(using: .png, properties: [:]))
        let image = try #require(Thumbnail.image(from: data, maxPixels: 640))
        #expect(image.width == 640 && image.height == 320)
        #expect(Thumbnail.image(from: Data("kein Bild".utf8), maxPixels: 640) == nil)
    }

    @Test(arguments: [SavedView.Layout.list, .gallery]) func listAndGalleryOpenEntries(layout: SavedView.Layout) async throws {
        window.appearance = NSAppearance(named: .aqua)
        window.setContentSize(NSSize(width: 1280, height: 720))
        let id = try await makeDatabase()
        for (title, preset) in [("Momo", "ocean"), ("Der Zauberberg", "forest")] {
            let entry = try #require(model.entries(of: id).first { $0.title == title })
            model.setCover(PageCover(preset: preset), of: entry.id)
            model.setIcon("📖", of: entry.id)
        }
        model.addView(layout, to: id)
        #expect(model.currentView(of: id)?.layout == layout)
        try await settle()
        try snapshot("\(layout)")
        let tree = try await accessibilityTree()
        expectNamedControls(tree, "\(layout)")
        for title in ["Momo", "Der Zauberberg", "Die Vermessung der Welt"] { #expect(tree.contains { $0.name.contains(title) }) }
        // First entry: directly below the toolbar.
        let top = 700 - tableTop + 20
        try await click(NSPoint(x: 248 + 54 + 60, y: top - (layout == .list ? 26 : 60)))
        #expect(model.rows(of: id).first?.id == model.selectedPageID)
        window.appearance = NSAppearance(named: .darkAqua)
        model.select(id)
        try await settle()
        try snapshot("\(layout)-dark")
        // There is no text field for the title here, so a new entry opens.
        await model.createEntry(in: id, opensEntry: true)
        #expect(model.selectedPageID != id && model.entries(of: id).count == 4)
    }

    @Test func galleryShowsPhotosAndListFitsNarrowWindow() async throws {
        window.appearance = NSAppearance(named: .aqua)
        window.setContentSize(NSSize(width: 860, height: 720))
        let id = try await makeDatabase()
        let rows = model.rows(of: id)
        let entry = try #require(rows.last)
        // Portrait format, which is much taller than the card.
        let bitmap = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 400, pixelsHigh: 1600, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
            isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        NSColor.systemOrange.setFill()
        NSRect(x: 0, y: 0, width: 400, height: 1600).fill()
        NSGraphicsContext.restoreGraphicsState()
        await model.setCoverImage(try #require(bitmap.representation(using: .png, properties: [:])), fileExtension: "png", of: entry.id)
        #expect(model.page(entry.id)?.previewImage?.asset != nil)
        model.addView(.gallery, to: id)
        try await settle()
        try await settle()
        try snapshot("gallery-photo")
        // The photo belongs to the card below and must not catch clicks on the first one.
        try await click(NSPoint(x: 248 + 54 + 60, y: 700 - tableTop + 20 - 60))
        #expect(model.selectedPageID == rows.first?.id)
        model.select(id)
        model.addView(.list, to: id)
        try await settle()
        try snapshot("list-narrow")
    }

    // MARK: Several criteria

    @Test func activeViewTabStaysVisible() async throws {
        window.setContentSize(NSSize(width: 860, height: 720))
        let id = try await makeDatabase()
        model.addView(.gallery, to: id)
        model.addView(.list, to: id)
        func tabs() throws -> NSScrollView {
            func all(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(all) }
            let content = try #require(window.contentView)
            return try #require(all(content).compactMap { $0 as? NSScrollView }.first {
                $0.frame.height <= 40 && ($0.documentView?.frame.width ?? 0) > $0.frame.width
            })
        }
        try await settle()
        try snapshot("tabs-last")
        #expect(try tabs().documentVisibleRect.minX > 100)
        model.selectedViews[id] = try #require(model.page(id)?.database?.views.first?.id)
        try await settle()
        #expect(try tabs().documentVisibleRect.minX < 1)
    }

    @Test func totalsAndCriteriaAreShown() async throws {
        window.appearance = NSAppearance(named: .aqua)
        window.setContentSize(NSSize(width: 1500, height: 720))
        let id = try await makeDatabase()
        let properties = try #require(model.page(id)?.database?.properties)
        let number = try #require(properties.first { $0.kind == .number }), check = try #require(properties.first { $0.kind == .checkbox })
        model.changeView(id) {
            $0.totals = [number.id.uuidString: .average, check.id.uuidString: .checked]
            $0.sorts = [ViewSort(propertyID: check.id, ascending: false), ViewSort(propertyID: nil)]
            $0.filters = [
                ViewFilter(propertyID: number.id, condition: .greater, value: .number(320)),
                ViewFilter(propertyID: nil, condition: .contains, value: .text("Zauber")),
            ]
            $0.matchAny = true
        }
        #expect(model.rows(of: id).map(\.title) == ["Momo", "Der Zauberberg", "Die Vermessung der Welt"])
        try await settle()
        try snapshot("totals")
        let tree = try await accessibilityTree()
        expectNamedControls(tree, "Summen")
        #expect(tree.contains { $0.name == "Berechnung für \(number.name)" && $0.value == "Durchschnitt 350" })
        #expect(tree.contains { $0.name == "Berechnung für \(check.name)" && $0.value == "Angehakt 1" })
        #expect(tree.contains { $0.name == "Berechnung für Status" && $0.value == "Keine" })
        // Totals only count what the filter shows.
        model.changeView(id) { $0.filters?.removeLast() }
        #expect(model.rows(of: id).count == 2)
        #expect(try await accessibilityTree().contains { $0.value == "Durchschnitt 375" })
        model.changeView(id) { $0.filters?.append(ViewFilter(propertyID: nil, condition: .contains, value: .text("Welt"))) }
        let database = try #require(model.page(id)?.database)
        window.setContentSize(NSSize(width: 560, height: 260))
        window.contentView = NSHostingView(rootView: SortEditor(pageID: id, database: database, view: database.views[0]).environment(model))
        let sorts = try await accessibilityTree()
        expectNamedControls(sorts, "Sortieren")
        #expect(sorts.contains { $0.name == "Sortierung hinzufügen" } && sorts.count { $0.name == "Sortierung entfernen" } == 2)
        try snapshot("sort-editor")
        window.contentView = NSHostingView(rootView: FilterEditor(pageID: id, database: database, view: database.views[0]).environment(model))
        let filters = try await accessibilityTree()
        expectNamedControls(filters, "Filter")
        #expect(filters.contains { $0.name.contains("Treffer") || $0.value.contains("Eine Bedingung") })
        try snapshot("filter-editor")
    }
}
