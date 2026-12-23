import AppKit
import FolioCore
import SwiftUI

/// Findet zu einem Punkt im Fenster die Blockzeile.
@MainActor
final class BlockRowRegistry {
    private let rows = NSHashTable<BlockRowAnchor.AnchorView>.weakObjects()

    fileprivate func add(_ view: BlockRowAnchor.AnchorView) { rows.add(view) }

    /// Neben und zwischen den Zeilen gilt die nächste.
    func block(at point: NSPoint, in window: NSWindow) -> UUID? {
        func distance(_ view: NSView) -> CGFloat {
            let frame = view.convert(view.bounds, to: nil)
            return max(frame.minY - point.y, point.y - frame.maxY, 0)
        }
        return shown(in: window).min { distance($0) < distance($1) }?.blockID
    }

    /// Rollt zu einer Zeile, die es in der Oberfläche gerade nicht gibt.
    var scrollToMissing: (UUID) -> Void = { _ in }

    /// SwiftUI hält verschwundene Zeilen eine Weile versteckt vor. Sie zählen nicht.
    private func shown(in window: NSWindow?) -> [BlockRowAnchor.AnchorView] {
        rows.allObjects.filter { $0.window != nil && $0.window === window && !$0.isHiddenOrHasHiddenAncestor }
    }

    func contains(_ id: UUID) -> Bool { rows.allObjects.contains { $0.blockID == id && $0.window != nil && !$0.isHiddenOrHasHiddenAncestor } }

    func reveal(_ id: UUID, in window: NSWindow?) {
        guard let view = shown(in: window).first(where: { $0.blockID == id }) else { return scrollToMissing(id) }
        view.scrollToVisible(view.bounds)
    }
}

/// Meldet Bewegungen mit gedrückter Maustaste weiter und rollt am Rand der Seite.
@MainActor
final class SelectionDrag {
    private var timer: Timer?
    /// Hält die Ausgangszeile fest, auch wenn sie beim Rollen aus der Oberfläche verschwindet.
    private var origin: NSView?
    private var last: NSEvent?
    private var action: ((NSPoint, NSWindow) -> Void)?

    func update(_ view: NSView, _ event: NSEvent, action: @escaping (NSPoint, NSWindow) -> Void) {
        guard let window = view.window else { return }
        last = event
        self.action = action
        action(event.locationInWindow, window)
        guard timer == nil else { return }
        origin = view
        let content = view.enclosingScrollView?.documentView
        let timer = Timer(timeInterval: 0.05, repeats: true) { [weak self, weak content, weak window] _ in
            MainActor.assumeIsolated {
                guard let self, let origin = self.origin, let content, let window, NSEvent.pressedMouseButtons & 1 == 1 else { self?.stop(); return }
                // Eine verschwundene Zeile bekommt keine Mausereignisse mehr, also selbst nachsehen.
                let isGone = origin.window == nil || origin.isHiddenOrHasHiddenAncestor
                if isGone { self.last = Self.drag(in: window) }
                guard let last = self.last else { return }
                if content.autoscroll(with: last) || isGone { self.action?(last.locationInWindow, window) }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private static func drag(in window: NSWindow) -> NSEvent? {
        NSEvent.mouseEvent(
            with: .leftMouseDragged, location: window.mouseLocationOutsideOfEventStream, modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
            eventNumber: 0, clickCount: 1, pressure: 1
        )
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        origin = nil
        last = nil
        action = nil
    }
}

/// Liegt in jeder Blockzeile. Kennt ihre Lage und markiert, wenn man rechts neben dem Text zu ziehen beginnt.
struct BlockRowAnchor: NSViewRepresentable {
    @Environment(WorkspaceModel.self) private var model
    let pageID: UUID
    let blockID: UUID

    func makeNSView(context: Context) -> AnchorView {
        let view = AnchorView()
        model.blockRows.add(view)
        return view
    }

    func updateNSView(_ view: AnchorView, context: Context) {
        (view.model, view.pageID, view.blockID) = (model, pageID, blockID)
    }

    final class AnchorView: NSView {
        fileprivate weak var model: WorkspaceModel?
        fileprivate var pageID: UUID?
        fileprivate(set) var blockID: UUID?
        private let drag = SelectionDrag()
        private var start: NSPoint?

        /// Nur der leere Rand rechts. Für AppKit liegt diese Ansicht über Griff und Knöpfen der Zeile.
        override func hitTest(_ point: NSPoint) -> NSView? {
            let local = convert(point, from: superview)
            return bounds.contains(local) && local.x > bounds.maxX - Theme.gutter + 20 ? self : nil
        }

        override func mouseDown(with event: NSEvent) {
            start = event.locationInWindow
            if !event.modifierFlags.contains(.shift) { model?.clearBlockSelection() }
        }

        override func mouseDragged(with event: NSEvent) {
            guard let start, hypot(event.locationInWindow.x - start.x, event.locationInWindow.y - start.y) > 3 else { return }
            drag.update(self, event) { [weak self] point, window in
                guard let self, let pageID, let blockID else { return }
                _ = model?.dragSelection(from: blockID, to: point, in: window, includesStart: true, of: pageID)
            }
        }

        override func mouseUp(with event: NSEvent) {
            start = nil
            drag.stop()
            guard event.modifierFlags.contains(.shift), let pageID, let blockID else { return }
            _ = model?.extendSelection(from: (window?.firstResponder as? GrowingTextView)?.blockID, to: blockID, of: pageID)
        }
    }
}

/// Nimmt Tasten und Menübefehle entgegen, solange Blöcke markiert sind.
struct BlockSelectionKeys: NSViewRepresentable {
    @Environment(WorkspaceModel.self) private var model
    let selection: BlockSelection?
    let count: Int

    func makeNSView(context: Context) -> KeyView { KeyView() }

    func updateNSView(_ view: KeyView, context: Context) {
        view.model = model
        view.update(selection, count: count)
    }

    final class KeyView: NSView, NSMenuItemValidation {
        fileprivate weak var model: WorkspaceModel?
        private var serial: Int?
        private var count = 0

        override var acceptsFirstResponder: Bool { true }

        fileprivate func update(_ selection: BlockSelection?, count: Int) {
            let isNew = selection != nil && selection?.serial != serial
            serial = selection?.serial
            if count != self.count, count > 0 {
                NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [
                    .announcement: L("Markierte Blöcke: \(String(count))"), .priority: NSAccessibilityPriorityLevel.high.rawValue,
                ])
            }
            self.count = count
            guard isNew else { return }
            // Erst nach dem Update: Ein Fokuswechsel verändert selbst Modellzustand.
            DispatchQueue.main.async { [weak self] in
                guard let self, serial != nil, model?.blockSelection?.serial == serial else { return }
                window?.makeFirstResponder(self)
            }
        }

        override func resignFirstResponder() -> Bool {
            let old = serial
            DispatchQueue.main.async { [weak self] in
                guard let self, let old, window?.firstResponder !== self else { return }
                model?.clearBlockSelection(serial: old)
            }
            return super.resignFirstResponder()
        }

        // MARK: Tasten

        override func keyDown(with event: NSEvent) { interpretKeyEvents([event]) }
        /// Buchstaben ersetzen die Markierung nicht, sonst löschte ein Tippfehler ganze Absätze.
        override func insertText(_ insertString: Any) { NSSound.beep() }

        override func doCommand(by selector: Selector) {
            guard let model else { return }
            switch selector {
            case #selector(moveUp(_:)): move(-1, extending: false)
            case #selector(moveDown(_:)): move(1, extending: false)
            case #selector(moveUpAndModifySelection(_:)): move(-1, extending: true)
            case #selector(moveDownAndModifySelection(_:)): move(1, extending: true)
            case #selector(deleteBackward(_:)), #selector(deleteForward(_:)): model.deleteSelectedBlocks()
            case #selector(insertTab(_:)): model.indentSelectedBlocks()
            case #selector(insertBacktab(_:)): model.outdentSelectedBlocks()
            case #selector(insertNewline(_:)), #selector(cancelOperation(_:)): model.editSelectedBlock()
            default: break
            }
        }

        private func move(_ step: Int, extending: Bool) {
            model?.moveBlockSelection(by: step, extending: extending)
            if let head = model?.blockSelection?.head { model?.blockRows.reveal(head, in: window) }
        }

        override func performKeyEquivalent(with event: NSEvent) -> Bool {
            guard let model, window?.firstResponder === self else { return super.performKeyEquivalent(with: event) }
            let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
            switch (event.charactersIgnoringModifiers?.lowercased(), flags) {
            case ("d", .command): model.duplicateSelectedBlocks()
            case ("\u{F700}", [.command, .shift]): model.moveSelectedBlocks(by: -1)
            case ("\u{F701}", [.command, .shift]): model.moveSelectedBlocks(by: 1)
            default: return super.performKeyEquivalent(with: event)
            }
            return true
        }

        // MARK: Menü „Bearbeiten“

        @objc func copy(_ sender: Any?) { model?.copySelectedBlocks() }
        @objc func cut(_ sender: Any?) { model?.cutSelectedBlocks() }
        @objc func paste(_ sender: Any?) { model?.pasteBelowSelection() }
        @objc func delete(_ sender: Any?) { model?.deleteSelectedBlocks() }
        override func selectAll(_ sender: Any?) {
            if let id = model?.blockSelection?.pageID { model?.selectAllBlocks(of: id) }
        }

        func validateMenuItem(_ item: NSMenuItem) -> Bool { model?.blockSelection != nil }
    }
}
