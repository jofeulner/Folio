import AppKit
import FolioCore

/// Blöcke oder formatierter Text in der Zwischenablage. Andere Programme bekommen daneben Text.
struct BlockClipboard: Codable {
    private static let type = NSPasteboard.PasteboardType("org.folio.blocks")
    /// Tests verwenden eine eigene, um die des Macs nicht zu überschreiben.
    @MainActor static var pasteboard = NSPasteboard.general

    let workspaceID: UUID?
    var blocks: [Block]
    /// Ein Textausschnitt, der sich in einen Block einfügt.
    var isInline = false

    /// Ersetzt den Inhalt der Zwischenablage.
    @MainActor
    func write(text: String) {
        Self.pasteboard.clearContents()
        Self.pasteboard.setString(text, forType: .string)
        add()
    }

    /// Ergänzt, was schon in der Zwischenablage steht.
    @MainActor
    func add() {
        guard let data = try? JSONEncoder().encode(self) else { return }
        Self.pasteboard.addTypes([Self.type], owner: nil)
        Self.pasteboard.setData(data, forType: Self.type)
    }

    @MainActor
    static func read() -> BlockClipboard? {
        guard let data = pasteboard.data(forType: type), let clipboard = try? JSONDecoder().decode(BlockClipboard.self, from: data),
              !clipboard.blocks.isEmpty else { return nil }
        return clipboard
    }
}
