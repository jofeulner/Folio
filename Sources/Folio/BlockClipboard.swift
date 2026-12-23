import AppKit
import FolioCore

/// Blocks or formatted text on the pasteboard. Other apps get plain text alongside.
struct BlockClipboard: Codable {
    private static let type = NSPasteboard.PasteboardType("org.folio.blocks")
    /// Tests use their own so they do not overwrite the Mac's pasteboard.
    @MainActor static var pasteboard = NSPasteboard.general

    let workspaceID: UUID?
    var blocks: [Block]
    /// A piece of text that is inserted into a block.
    var isInline = false

    /// Replaces the contents of the pasteboard.
    @MainActor
    func write(text: String) {
        Self.pasteboard.clearContents()
        Self.pasteboard.setString(text, forType: .string)
        add()
    }

    /// Adds to what is already on the pasteboard.
    @MainActor
    func add() {
        guard let data = try? JSONEncoder().encode(self) else { return }
        Self.pasteboard.addTypes([Self.type], owner: nil)
        Self.pasteboard.setData(data, forType: Self.type)
    }

    @MainActor
    static func read() -> BlockClipboard? {
        guard let data = pasteboard.data(forType: type), var clipboard = try? JSONDecoder().decode(BlockClipboard.self, from: data),
              !clipboard.blocks.isEmpty else { return nil }
        // Other apps can write this type too. A page with an incomplete task could not be read again.
        for index in clipboard.blocks.indices where clipboard.blocks[index].kind == .task && clipboard.blocks[index].checked == nil {
            clipboard.blocks[index].checked = false
        }
        return clipboard
    }
}
