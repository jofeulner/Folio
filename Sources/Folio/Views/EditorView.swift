import FolioCore
import SwiftUI

struct EditorView: View {
    @Environment(WorkspaceModel.self) private var model
    let page: Page
    @State private var scroll = ScrollPosition(edge: .top)
    @Namespace private var headings

    var body: some View {
        let numbers = page.listNumbers
        let selected = model.selectedBlockIDs(in: page)
        ScrollViewReader { proxy in
            editor(numbers, selected)
                .onChange(of: page.id) { _, id in
                    // When switching to a conflict copy, writing continues and the position stays.
                    if model.conflict(for: id)?.copyID != id { scroll.scrollTo(edge: .top) }
                }
                .onChange(of: model.focusRequest) { _, request in
                    if let request, request.scrolls, let row = model.row(of: request), !model.blockRows.contains(row) { proxy.scrollTo(row) }
                }
                .onChange(of: model.pageFind?.reveal) { _, reveal in
                    if let reveal, let row = model.root(of: reveal.match.fieldID, in: page), !model.blockRows.contains(row) { proxy.scrollTo(row) }
                }
                .onChange(of: page.blocks) { if model.pageFind != nil { model.refreshFind() } }
                .onAppear { model.blockRows.scrollToMissing = { proxy.scrollTo($0) } }
        }
    }

    private func editor(_ numbers: [UUID: Int], _ selected: Set<UUID>) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                PageCoverView(pageID: page.id, cover: page.cover)
                VStack(alignment: .leading, spacing: 0) {
                    VStack(alignment: .leading, spacing: 0) {
                        PageIconView(pageID: page.id, icon: page.icon, hasCover: page.cover != nil)
                        PageNotices(pageID: page.id).padding(.bottom, 8)
                        PageTitleField(page: page).padding(.bottom, 14)
                        BacklinksView(pageID: page.id).id(page.id)
                        if let database = model.databasePage(of: page) {
                            EntryProperties(entry: page, databaseID: database.id)
                        }
                    }
                    .padding(.horizontal, Theme.gutter)
                    // Visible rows only: on long pages every character would otherwise cost the layout of all blocks.
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(page.visibleBlocks) { block in
                            BlockRow(pageID: page.id, block: block, number: numbers[block.id], isSelected: selected.contains(block.id), headings: headings)
                                .onAppear { model.rowAppeared(block.id) }
                        }
                    }
                    Button { model.focusEnd(of: page.id) } label: {
                        Color.clear.frame(height: 260).contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .focusable(false)
                    .accessibilityHidden(true)
                }
                .frame(maxWidth: Theme.columnWidth + 2 * Theme.gutter)
                .frame(maxWidth: .infinity)
            }
        }
        .scrollPosition($scroll)
        .accessibilityRotor(.headings) {
            ForEach(page.headings) { heading in
                AccessibilityRotorEntry(heading.text, heading.id, in: headings) {
                    if !model.blockRows.contains(heading.id) { model.blockRows.scrollToMissing(heading.id) }
                }
            }
        }
        .overlayPreferenceValue(EditorAnchorKey.self) { anchor in
            GeometryReader { proxy in
                if let anchor { EditorPopup(anchor: proxy[anchor], size: proxy.size) }
            }
        }
        .background { BlockSelectionKeys(selection: selected.isEmpty ? nil : model.blockSelection, count: selected.count).accessibilityHidden(true) }
        .background { CaretKeeper(caret: model.parkedCaret).accessibilityHidden(true) }
        .background(.theme(Theme.page))
    }
}

struct PageTitleField: View {
    @Environment(WorkspaceModel.self) private var model
    let page: Page

    var body: some View {
        BlockTextView(
            content: RichText(page.title), style: .title,
            label: L("Seitentitel"), placeholder: L("Ohne Titel"), showsPlaceholderAlways: true,
            focus: model.focusRequest.flatMap { $0.pageID == page.id && $0.field == .title ? $0 : nil },
            onContent: { content, _, _ in model.updateTitle(content.text, of: page.id) },
            onCommand: { model.handle($0, in: .title, of: page.id) },
            onFocusApplied: model.focusApplied
        )
    }
}

/// Position of the block that a menu or the format bar currently belongs to.
struct EditorAnchorKey: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) { value = value ?? nextValue() }
}

/// Lies above the editor so that neighboring blocks neither cover the menu nor intercept clicks.
private struct EditorPopup: View {
    @Environment(WorkspaceModel.self) private var model
    let anchor: CGRect
    let size: CGSize

    var body: some View {
        if let menu = model.slashMenu, let id = model.selectedPageID {
            let height = SlashMenuView.height(for: menu)
            let fitsBelow = anchor.maxY + height + 12 <= size.height || anchor.minY < height + 12
            SlashMenuView(menu: menu) { model.chooseSlashOption($0, of: id) }
                .offset(x: clamp(anchor.minX, width: SlashMenuView.width), y: fitsBelow ? anchor.maxY + 6 : anchor.minY - height - 6)
        } else if let menu = model.mentionMenu, !menu.options.isEmpty, let id = model.selectedPageID {
            let height = MentionMenuView.height(for: menu)
            let bottom = anchor.minY + menu.rect.maxY
            let fitsBelow = bottom + height + 12 <= size.height || anchor.minY < height + 12
            MentionMenuView(menu: menu) { option in Task { await model.chooseMention(option, of: id) } }
                .offset(
                    x: clamp(anchor.minX + menu.rect.minX, width: MentionMenuView.width),
                    y: fitsBelow ? bottom + 6 : anchor.minY + menu.rect.minY - height - 6
                )
        } else if let selection = model.textSelection {
            let top = anchor.minY + selection.rect.minY - FormatBar.height - 6
            FormatBar(selection: selection)
                .offset(
                    x: clamp(anchor.minX + selection.rect.minX, width: FormatBar.width),
                    y: top >= 4 ? top : anchor.minY + selection.rect.maxY + 6
                )
        }
    }

    private func clamp(_ x: CGFloat, width: CGFloat) -> CGFloat { max(8, min(x, size.width - width - 8)) }
}

private struct SlashMenuView: View {
    static let width: CGFloat = 300
    private static let rowHeight: CGFloat = 46
    static func height(for menu: SlashMenu) -> CGFloat { min(CGFloat(menu.options.count) * rowHeight + 12, 334) }

    let menu: SlashMenu
    let onChoose: (SlashOption) -> Void

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(menu.options.enumerated()), id: \.element) { index, kind in
                        row(kind, isSelected: index == menu.selection)
                    }
                }
                .padding(6)
            }
            .onChange(of: menu.selection) { _, index in
                if menu.options.indices.contains(index) { proxy.scrollTo(menu.options[index]) }
            }
        }
        .frame(width: Self.width, height: Self.height(for: menu))
        .popupSurface()
        .announcesChoice(menu.options.indices.contains(menu.selection) ? menu.options[menu.selection].label : nil, menu.selection, of: menu.options.count)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("Blockauswahl"))
    }

    private func row(_ kind: SlashOption, isSelected: Bool) -> some View {
        Button { onChoose(kind) } label: { label(kind) }
            .buttonStyle(HoverButtonStyle(isSelected: isSelected, padding: 0))
            .focusable(false)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
            .id(kind)
    }

    private func label(_ kind: SlashOption) -> some View {
        HStack(spacing: 10) {
            Image(systemName: kind.symbol)
                .frame(width: 34, height: 34)
                .background(.theme(Theme.page), in: .rect(cornerRadius: 5))
                .overlay { RoundedRectangle(cornerRadius: 5).stroke(.theme(Theme.line)) }
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: kind.label).font(.system(size: 14))
                Text(verbatim: kind.hint).font(.system(size: 12)).foregroundStyle(.theme(Theme.secondaryText)).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(.theme(Theme.text))
        .padding(.horizontal, 6)
        .frame(height: Self.rowHeight)
    }
}

private struct FormatBar: View {
    static let width: CGFloat = 262
    static let height: CGFloat = 36

    @Environment(WorkspaceModel.self) private var model
    let selection: TextSelection

    var body: some View {
        HStack(spacing: 2) {
            button(.bold, "bold", L("Fett"), "⌘B")
            button(.italic, "italic", L("Kursiv"), "⌘I")
            button(.underline, "underline", L("Unterstrichen"), "⌘U")
            button(.strikethrough, "strikethrough", L("Durchgestrichen"), "⇧⌘X")
            button(.code, "chevron.left.forwardslash.chevron.right", L("Code"), "⌘E")
            symbolButton("link", L("Link"), "⌘K", isActive: covers(.link)) { model.requestLink() }
            ColorMenu(
                onText: { setColor(.color, $0) }, onBackground: { setColor(.background, $0) }
            ) {
                Text(verbatim: "A").font(.system(size: 14, weight: .medium)).underline().frame(width: 24, height: 20)
            }
            .frame(width: 34)
        }
        .foregroundStyle(.theme(Theme.text))
        .frame(width: Self.width, height: Self.height)
        .popupSurface()
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("Formatierung"))
    }

    private var range: Range<Int> { selection.range.lowerBound..<selection.range.upperBound }

    private func covers(_ style: TextStyle) -> Bool {
        model.page(selection.pageID)?.textBlock(selection.blockID)?.content.covers(range, with: style) ?? false
    }

    private func setColor(_ style: TextStyle, _ color: BlockColor?) {
        model.setStyle(style, value: color?.rawValue, in: selection.range, block: selection.blockID, of: selection.pageID)
    }

    private func button(_ style: TextStyle, _ symbol: String, _ label: String, _ shortcut: String) -> some View {
        symbolButton(symbol, label, shortcut, isActive: covers(style)) {
            model.toggleStyle(style, in: selection.range, block: selection.blockID, of: selection.pageID)
        }
    }

    private func symbolButton(
        _ symbol: String, _ label: String, _ shortcut: String, isActive: Bool, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 13)).frame(width: 24, height: 20)
        }
        .buttonStyle(HoverButtonStyle())
        .foregroundStyle(.theme(isActive ? Theme.accent : Theme.text))
        .focusable(false)
        .help("\(label) \(shortcut)")
        .accessibilityLabel(label)
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }
}

/// Ten text colors and ten backgrounds, each including the default.
struct ColorMenu<Label: View>: View {
    let onText: (BlockColor?) -> Void
    let onBackground: (BlockColor?) -> Void
    @ViewBuilder let label: () -> Label

    var body: some View {
        Menu {
            Section(L("Textfarbe")) { items(Theme.text, standard: Theme.text, onText) }
            Section(L("Hintergrund")) { items(Theme.background, standard: Theme.page, onBackground) }
        } label: {
            label()
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .help(L("Farbe"))
        .accessibilityLabel(L("Farbe"))
    }

    @ViewBuilder
    private func items(
        _ color: @escaping (BlockColor) -> NSColor, standard: NSColor, _ action: @escaping (BlockColor?) -> Void
    ) -> some View {
        item(L("Standard"), standard) { action(nil) }
        ForEach(BlockColor.allCases, id: \.self) { value in item(value.label, color(value)) { action(value) } }
    }

    private func item(_ title: String, _ color: NSColor, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(nsImage: Self.swatch(color))
            Text(verbatim: title)
        }
    }

    private static func swatch(_ color: NSColor) -> NSImage {
        NSImage(size: NSSize(width: 14, height: 14), flipped: false) { rect in
            let path = NSBezierPath(roundedRect: rect.insetBy(dx: 0.5, dy: 0.5), xRadius: 3, yRadius: 3)
            color.setFill()
            path.fill()
            NSColor.separatorColor.setStroke()
            path.stroke()
            return true
        }
    }
}
