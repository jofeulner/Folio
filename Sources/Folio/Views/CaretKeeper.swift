import AppKit
import FolioCore
import SwiftUI

/// Caret in a row that vanished from the interface while scrolling.
struct ParkedCaret: Equatable {
    let pageID: UUID
    let blockID: UUID
    let utf16Offset: Int
}

extension WorkspaceModel {
    /// Row containing the requested field. nil for the title, which always exists.
    func row(of request: FocusRequest) -> UUID? {
        guard case .block(let field) = request.field else { return nil }
        return page(request.pageID).flatMap { root(of: field, in: $0) }
    }

    /// Only after the update: often another field receives focus right away.
    func parkCaret(_ caret: ParkedCaret) {
        Task {
            guard selectedPageID == caret.pageID, focusRequest == nil, blockSelection == nil, let page = page(caret.pageID),
                  let row = root(of: caret.blockID, in: page), page.visibleBlocks.contains(where: { $0.id == row }) else { return }
            parkedCaret = caret
        }
    }

    /// Puts the caret back into its text.
    func restoreParkedCaret(scrolls: Bool) {
        guard let caret = parkedCaret else { return }
        focus(.block(caret.blockID), of: caret.pageID, at: caret.utf16Offset, scrolls: scrolls)
    }

    func rowAppeared(_ id: UUID) {
        guard let caret = parkedCaret, focusRequest == nil, let page = page(caret.pageID), root(of: caret.blockID, in: page) == id else { return }
        restoreParkedCaret(scrolls: false)
    }
}

/// Holds keyboard focus for a vanished row. The first key press scrolls back to it,
/// and all input up to then is replayed there.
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
                // Another text field, such as search, keeps focus.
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
                    // Return may already have moved focus to the next block.
                    guard let view = window?.firstResponder as? GrowingTextView else { return }
                    action(view)
                }
            }
            return super.resignFirstResponder()
        }
    }
}
