import AppKit
import SwiftUI

/// Search within the open page. Lies above the text so that it never covers a match.
struct FindBar: View {
    @Environment(WorkspaceModel.self) private var model
    let find: PageFind
    @FocusState private var isFocused: Bool

    private var status: String {
        if find.query.isEmpty { return "" }
        if find.matches.isEmpty { return L("Keine Treffer") }
        return L("\(String(find.selection + 1)) von \(String(find.matches.count))")
    }

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(.theme(Theme.secondaryText)).accessibilityHidden(true)
            TextField(L("Auf der Seite suchen"), text: Binding { find.query } set: { model.find($0) })
                .textFieldStyle(.plain)
                .focused($isFocused)
                .accessibilityLabel(L("Auf der Seite suchen"))
                .onSubmit {
                    model.moveFind(by: NSApp.currentEvent?.modifierFlags.contains(.shift) == true ? -1 : 1)
                    isFocused = true
                }
            Text(verbatim: status).font(.system(size: 12)).monospacedDigit().foregroundStyle(.theme(Theme.secondaryText)).fixedSize()
            button(L("Vorheriger Treffer"), "chevron.up", "⇧⌘G") { model.moveFind(by: -1) }.disabled(find.matches.isEmpty)
            button(L("Nächster Treffer"), "chevron.down", "⌘G") { model.moveFind(by: 1) }.disabled(find.matches.isEmpty)
            button(L("Suche schließen"), "xmark", "esc") { model.closeFind() }
        }
        .font(.system(size: 14))
        .foregroundStyle(.theme(Theme.text))
        .padding(.horizontal, 12)
        .frame(height: 38)
        .background(.theme(Theme.sidebar))
        .overlay(alignment: .bottom) { Rectangle().fill(.theme(Theme.line)).frame(height: 1) }
        .onAppear { isFocused = true }
        .onChange(of: find.focusSerial) { isFocused = true }
        .onChange(of: status) { _, status in if !status.isEmpty { Announcement.post(status) } }
        .onExitCommand { model.closeFind() }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("Suche auf der Seite"))
    }

    private func button(_ label: String, _ symbol: String, _ shortcut: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).font(.system(size: 12)).frame(width: 18, height: 18) }
            .buttonStyle(HoverButtonStyle())
            .focusable(false)
            .help("\(label) \(shortcut)")
            .accessibilityLabel(label)
    }
}
