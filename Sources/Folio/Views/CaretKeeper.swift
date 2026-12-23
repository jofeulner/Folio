import AppKit
import FolioCore
import SwiftUI

/// Schreibmarke in einer Zeile, die beim Rollen aus der Oberfläche verschwunden ist.
struct ParkedCaret: Equatable {
    let pageID: UUID
    let blockID: UUID
    let utf16Offset: Int
}

extension WorkspaceModel {
    /// Zeile, in der das angeforderte Feld liegt. nil beim Titel, den es immer gibt.
    func row(of request: FocusRequest) -> UUID? {
        guard case .block(let field) = request.field else { return nil }
        return page(request.pageID).flatMap { root(of: field, in: $0) }
    }

    /// Erst nach dem Update: Oft bekommt sofort ein anderes Feld den Fokus.
    func parkCaret(_ caret: ParkedCaret) {
        Task {
            guard selectedPageID == caret.pageID, focusRequest == nil, blockSelection == nil, let page = page(caret.pageID),
                  let row = root(of: caret.blockID, in: page), page.visibleBlocks.contains(where: { $0.id == row }) else { return }
            parkedCaret = caret
        }
    }

    /// Setzt die Schreibmarke zurück in ihren Text.
    func restoreParkedCaret(scrolls: Bool) {
        guard let caret = parkedCaret else { return }
        focus(.block(caret.blockID), of: caret.pageID, at: caret.utf16Offset, scrolls: scrolls)
    }

    func rowAppeared(_ id: UUID) {
        guard let caret = parkedCaret, focusRequest == nil, let page = page(caret.pageID), root(of: caret.blockID, in: page) == id else { return }
        restoreParkedCaret(scrolls: false)
    }
}

/// Hält den Tastaturfokus für eine verschwundene Zeile. Der erste Tastendruck rollt zu ihr zurück,
/// alle Eingaben bis dahin werden dort nachgeholt.
struct CaretKeeper: NSViewRepresentable {
    @Environment(WorkspaceModel.self) private var model
    let caret: ParkedCaret?

    func makeNSView(context: Context) -> KeeperView { KeeperView() }

    func updateNSView(_ view: KeeperView, context: Context) {
        view.model = model
        view.update(caret)
    }

    final class KeeperView: NSView {
        fileprivate weak var model: WorkspaceModel?
        private var caret: ParkedCaret?
        private var pending: [(GrowingTextView) -> Void] = []

        override var acceptsFirstResponder: Bool { true }

        fileprivate func update(_ new: ParkedCaret?) {
            guard new != caret else { return }
            caret = new
            guard new != nil else { return }
            DispatchQueue.main.async { [weak self] in
                // Ein anderes Textfeld, etwa die Suche, behält den Fokus.
                guard let self, caret != nil, let window, !(window.firstResponder is NSTextView) else { return }
                window.makeFirstResponder(self)
            }
        }

        private func perform(_ action: @escaping (GrowingTextView) -> Void) {
            pending.append(action)
            if pending.count == 1 { model?.restoreParkedCaret(scrolls: true) }
        }

        override func keyDown(with event: NSEvent) { perform { $0.keyDown(with: event) } }
        @objc func paste(_ sender: Any?) { perform { $0.paste(nil) } }

        override func resignFirstResponder() -> Bool {
            let (caret, actions) = (caret, pending)
            pending = []
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                if model?.parkedCaret == caret { model?.parkedCaret = nil }
                for action in actions {
                    // Return kann den Fokus schon in den nächsten Block bewegt haben.
                    guard let view = window?.firstResponder as? GrowingTextView else { return }
                    action(view)
                }
            }
            return super.resignFirstResponder()
        }
    }
}
