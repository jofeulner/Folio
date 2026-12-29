import AppKit

/// What "Über Folio" shows.
enum AppInfo {
    static let copyright = "Copyright © 2026 jofeulner"
    static let licenseURL = URL(string: "https://polyformproject.org/licenses/noncommercial/1.0.0")!
    static let repositoryURL = URL(string: "https://github.com/jofeulner/Folio")!
    /// AppKit reads this key but has no constant for it.
    static let copyrightKey = NSApplication.AboutPanelOptionKey(rawValue: "Copyright")

    @MainActor
    static func showAboutPanel() { NSApp.orderFrontStandardAboutPanel(options: aboutOptions(info: Bundle.main.infoDictionary ?? [:])) }

    static func aboutOptions(info: [String: Any]) -> [NSApplication.AboutPanelOptionKey: Any] {
        // "swift run" has no app bundle and therefore no version.
        [
            .applicationName: "Folio",
            .applicationVersion: info["CFBundleShortVersionString"] as? String ?? L("Entwicklungsversion"),
            .version: info["CFBundleVersion"] as? String ?? "",
            copyrightKey: copyright,
            .credits: credits,
        ]
    }

    private static var credits: NSAttributedString {
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        style.paragraphSpacing = 4
        let plain: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize), .foregroundColor: NSColor.labelColor, .paragraphStyle: style,
        ]
        let text = NSMutableAttributedString(string: L("Lizenz:") + " ", attributes: plain)
        text.append(NSAttributedString(string: "PolyForm Noncommercial 1.0.0", attributes: plain.merging([.link: licenseURL]) { $1 }))
        text.append(NSAttributedString(string: "\n" + L("Private Nutzung und Weiterentwicklung sind erlaubt, gewerbliche Nutzung nur nach Absprache.") + "\n", attributes: plain))
        text.append(NSAttributedString(string: L("Folio auf GitHub"), attributes: plain.merging([.link: repositoryURL]) { $1 }))
        return text
    }
}
