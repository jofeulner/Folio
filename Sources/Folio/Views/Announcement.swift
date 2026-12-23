import AppKit
import FolioCore
import SwiftUI

/// Announcements for VoiceOver when something changes that does not have focus.
@MainActor
enum Announcement {
    /// Replaceable so that tests can listen in.
    static var post: (String) -> Void = { text in
        NSAccessibility.post(element: NSApp.mainWindow ?? NSApp as Any, notification: .announcementRequested, userInfo: [
            .announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue,
        ])
    }
}

extension View {
    /// Announces the choice in a list while focus stays in the text.
    func announcesChoice(_ name: String?, _ index: Int, of count: Int) -> some View {
        let text = name.map { L("\($0), \(String(index + 1)) von \(String(count))") }
        return onChange(of: text, initial: true) { _, text in if let text { Announcement.post(text) } }
    }
}

extension Page {
    /// Visible headings, for jumping from one to the next.
    var headings: [Block] { visibleBlocks.filter { [.heading1, .heading2, .heading3].contains($0.kind) } }
}
