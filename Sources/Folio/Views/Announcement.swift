import AppKit
import FolioCore
import SwiftUI

/// Ansagen für VoiceOver, wenn sich etwas ändert, das nicht im Fokus liegt.
@MainActor
enum Announcement {
    /// Austauschbar, damit Tests mithören können.
    static var post: (String) -> Void = { text in
        NSAccessibility.post(element: NSApp.mainWindow ?? NSApp as Any, notification: .announcementRequested, userInfo: [
            .announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue,
        ])
    }
}

extension View {
    /// Sagt die Auswahl einer Liste an, während der Fokus im Text bleibt.
    func announcesChoice(_ name: String?, _ index: Int, of count: Int) -> some View {
        let text = name.map { L("\($0), \(String(index + 1)) von \(String(count))") }
        return onChange(of: text, initial: true) { _, text in if let text { Announcement.post(text) } }
    }
}

extension Page {
    /// Sichtbare Überschriften, für den Sprung von einer zur nächsten.
    var headings: [Block] { visibleBlocks.filter { [.heading1, .heading2, .heading3].contains($0.kind) } }
}
