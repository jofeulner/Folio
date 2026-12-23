import AppKit
import FolioCore
import SwiftUI
import UniformTypeIdentifiers

struct BlockRow: View {
    @Environment(WorkspaceModel.self) private var model
    let pageID: UUID
    let block: Block
    let number: Int?
    var isSelected = false
    /// Connects headings to VoiceOver navigation.
    let headings: Namespace.ID
    @State private var isHovering = false
    @State private var isMenuPresented = false
    @State private var dropEdge: Page.DropEdge?
    @State private var height: CGFloat = 0

    var body: some View {
        content
            .padding(.vertical, 3)
            .padding(.horizontal, block.background == nil ? 0 : 4)
            .background(block.background.map { .theme(Theme.background($0)) } ?? Color.clear, in: .rect(cornerRadius: 4))
            .padding(.top, topSpacing)
            .padding(.leading, CGFloat(block.indent) * Theme.indent)
            .overlay {
                if isSelected {
                    RoundedRectangle(cornerRadius: 3).fill(.theme(Theme.accent).opacity(0.18)).padding(.horizontal, -4).allowsHitTesting(false)
                }
            }
            .overlay(alignment: .topLeading) {
                controls
                    .padding(.top, topSpacing + controlOffset)
                    .offset(x: CGFloat(block.indent) * Theme.indent - Theme.gutter + 4)
            }
            .padding(.horizontal, Theme.gutter)
            .background { BlockRowAnchor(pageID: pageID, blockID: block.id) }
            .contentShape(.rect)
            .onHover { isHovering = $0 }
            .accessibilityAddTraits(isSelected ? .isSelected : [])
            .overlay(alignment: dropEdge == .before ? .top : .bottom) {
                if dropEdge != nil {
                    Rectangle().fill(.theme(Theme.accent)).frame(height: 3).padding(.horizontal, Theme.gutter)
                }
            }
            .onGeometryChange(for: CGFloat.self, of: \.size.height) { height = $0 }
            .onDrop(of: [.fileURL, .plainText], delegate: BlockDropDelegate(
                model: model, pageID: pageID, blockID: block.id, height: height, edge: $dropEdge
            ))
    }

    private var selectedCount: Int { model.page(pageID).map { model.selectedBlockIDs(in: $0).count } ?? 0 }

    private var topSpacing: CGFloat {
        switch block.kind {
        case .heading1: 26
        case .heading2: 20
        case .heading3: 14
        default: 0
        }
    }

    private var controlOffset: CGFloat {
        switch block.kind {
        case .heading1: 10
        case .heading2: 6
        case .heading3: 3
        case .callout, .code: 14
        case .table: 6
        case .divider: 0
        default: 1
        }
    }

    // MARK: Plus button and grip

    private var controls: some View {
        HStack(spacing: 0) {
            Button { model.addBlock(after: block.id, of: pageID) } label: {
                Image(systemName: "plus").font(.system(size: 14)).frame(width: 18, height: 18)
            }
            .buttonStyle(HoverButtonStyle(padding: 2))
            .help(L("Block darunter einfügen"))
            // Part of the grip's actions, otherwise every block would have one more stop.
            .accessibilityHidden(true)
            grip
        }
        .foregroundStyle(.theme(Theme.placeholder))
        // Not quite 0: otherwise the buttons would also be gone for VoiceOver and clicks.
        .opacity(isHovering || isMenuPresented ? 1 : 0.01)
    }

    private var grip: some View {
        Grid(horizontalSpacing: 2.5, verticalSpacing: 2.5) {
            ForEach(0..<3, id: \.self) { _ in
                GridRow {
                    Circle().frame(width: 2.6, height: 2.6)
                    Circle().frame(width: 2.6, height: 2.6)
                }
            }
        }
        .frame(width: 18, height: 22)
        .background(isMenuPresented ? .theme(Theme.hover) : Color.clear, in: .rect(cornerRadius: 4))
        .overlay {
            GripHandle(onClick: { isMenuPresented = true }, onDrag: {
                model.dragged = .block(block.id)
                let count = isSelected ? selectedCount : 1
                return count > 1 ? L("Blöcke: \(String(count))") : block.text
            })
        }
        .popover(isPresented: $isMenuPresented, arrowEdge: .leading) {
            BlockMenu(pageID: pageID, block: block, isMultiple: isSelected && selectedCount > 1) { isMenuPresented = false }
        }
        .help(L("Ziehen zum Verschieben, klicken für Aktionen"))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L("Blockaktionen: \(spokenName)"))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { isMenuPresented = true }
        .accessibilityAction(named: L("Block darunter einfügen")) { model.addBlock(after: block.id, of: pageID) }
        .accessibilityAction(named: L("Nach oben")) { model.moveBlock(block.id, by: -1, of: pageID) }
        .accessibilityAction(named: L("Nach unten")) { model.moveBlock(block.id, by: 1, of: pageID) }
    }

    /// Beginning of the text, otherwise the kind of block.
    private var spokenName: String {
        if block.kind == .page, let page = block.pageID.flatMap(model.page) { return displayTitle(page.title) }
        return block.text.isEmpty ? block.kind.label : String(block.text.prefix(40))
    }

    // MARK: Content

    @ViewBuilder
    private var content: some View {
        switch block.kind {
        case .paragraph: text(.body, L("Schreibe etwas oder tippe / für Blöcke"), always: false)
        case .heading1: text(.heading1, block.kind.label)
        case .heading2: text(.heading2, block.kind.label)
        case .heading3: text(.heading3, block.kind.label)
        case .task:
            marked { checkbox } text: { text(block.checked == true ? .completedTask : .body, block.kind.label) }
        case .bulleted:
            marked {
                Text(verbatim: ["•", "◦", "▪"][block.indent % 3]).font(.system(size: 19)).accessibilityHidden(true)
            } text: { text(.body, L("Liste")) }
        case .numbered:
            marked {
                Text(verbatim: "\(number ?? 1).").font(.system(size: 16)).monospacedDigit().fixedSize().accessibilityHidden(true)
            } text: { text(.body, L("Liste")) }
        case .toggle:
            marked {
                Button { model.toggleCollapsed(block.id, of: pageID) } label: {
                    Image(systemName: "arrowtriangle.right.fill")
                        .font(.system(size: 10))
                        .rotationEffect(.degrees(block.isCollapsed ? 0 : 90))
                        .frame(width: 18, height: 18)
                }
                .buttonStyle(HoverButtonStyle(padding: 1))
                .accessibilityLabel(block.isCollapsed ? L("Aufklappen") : L("Zuklappen"))
            } text: { text(.body, block.kind.label) }
        case .quote:
            text(.quote, block.kind.label)
                .padding(.leading, 16)
                .overlay(alignment: .leading) { Rectangle().fill(.theme(Theme.text)).frame(width: 3) }
        case .callout: callout
        case .code: code
        case .table:
            if let table = block.table { TableBlockView(pageID: pageID, blockID: block.id, table: table) }
        case .divider:
            Rectangle().fill(.theme(Theme.line)).frame(height: 1).padding(.vertical, 8)
                .accessibilityElement()
                .accessibilityAddTraits(.isStaticText)
                .accessibilityLabel(L("Trennlinie"))
        case .image: image
        case .file: attachment
        case .page: pageLink
        }
    }

    private func marked(@ViewBuilder marker: () -> some View, @ViewBuilder text: () -> some View) -> some View {
        HStack(alignment: .top, spacing: 4) {
            marker().frame(minWidth: 24, minHeight: 20, maxHeight: 20)
            text()
        }
        .foregroundStyle(.theme(block.color.map(Theme.text) ?? Theme.text))
    }

    private var checkbox: some View {
        let isDone = block.checked == true
        return Button { model.toggleTask(block.id, of: pageID) } label: {
            RoundedRectangle(cornerRadius: 3)
                .fill(isDone ? .theme(Theme.accent) : Color.clear)
                .strokeBorder(isDone ? .theme(Theme.accent) : .theme(Theme.secondaryText), lineWidth: 1.5)
                .overlay {
                    if isDone { Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(.white) }
                }
                .frame(width: 16, height: 16)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(block.text.isEmpty ? L("Leere Aufgabe") : block.text)
        .accessibilityValue(isDone ? L("Erledigt") : L("Offen"))
        .accessibilityAddTraits(.isToggle)
    }

    private var callout: some View {
        HStack(alignment: .top, spacing: 8) {
            EmojiButton(label: L("Symbol des Hinweises"), onPick: { model.setBlockIcon($0, block: block.id, of: pageID) }) {
                Text(verbatim: block.icon ?? "💡").font(.system(size: 18)).frame(width: 24, height: 22)
            }
            .padding(.top, -4)
            text(.body, block.kind.label).padding(.top, 1)
        }
        .padding(14)
        .background(.theme(Theme.background(block.background ?? .gray)), in: .rect(cornerRadius: 5))
    }

    private var code: some View {
        text(.code, block.kind.label)
            .padding(.horizontal, 20)
            .padding(.top, 36)
            .padding(.bottom, 18)
            .background(.theme(Theme.sidebar), in: .rect(cornerRadius: 5))
            .overlay(alignment: .topLeading) { languageMenu.padding(.leading, 14).padding(.top, 6) }
            .overlay(alignment: .topTrailing) {
                Button {
                    BlockClipboard.pasteboard.clearContents()
                    BlockClipboard.pasteboard.setString(block.text, forType: .string)
                } label: {
                    Image(systemName: "doc.on.doc").font(.system(size: 12)).frame(width: 18, height: 18)
                }
                .buttonStyle(HoverButtonStyle())
                .foregroundStyle(.theme(Theme.secondaryText))
                .padding(6)
                .opacity(isHovering ? 1 : 0.01)
                .help(L("Code kopieren"))
                .accessibilityLabel(L("Code kopieren"))
            }
    }

    private var languageMenu: some View {
        let current = block.language.flatMap(CodeLanguage.init(tag:))
        // An unknown language from the file is shown by its name.
        let title = current?.name ?? block.language ?? L("Reiner Text")
        return Menu {
            Picker(L("Programmiersprache"), selection: Binding {
                current
            } set: { model.setLanguage($0, block: block.id, of: pageID) }) {
                Text(verbatim: L("Reiner Text")).tag(CodeLanguage?.none)
                ForEach(CodeLanguage.allCases, id: \.self) { Text(verbatim: $0.name).tag(Optional($0)) }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            HStack(spacing: 4) {
                Text(verbatim: title)
                Image(systemName: "chevron.down").font(.system(size: 8, weight: .semibold)).accessibilityHidden(true)
            }
            .font(.system(size: 12))
        }
        .menuStyle(.button)
        .buttonStyle(HoverButtonStyle())
        .menuIndicator(.hidden)
        .fixedSize()
        .foregroundStyle(.theme(Theme.secondaryText))
        .help(L("Programmiersprache"))
        .accessibilityLabel(L("Programmiersprache"))
        .accessibilityValue(title)
    }

    @ViewBuilder
    private var image: some View {
        if let name = block.asset {
            VStack(alignment: .leading, spacing: 6) {
                AssetImage(name: name)
                    .aspectRatio(contentMode: .fit)
                    .frame(maxHeight: 560)
                    .clipShape(.rect(cornerRadius: 3))
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel(block.text.isEmpty ? L("Bild") : block.text)
                text(.caption, L("Bildunterschrift"), always: isHovering)
            }
        } else {
            Button {
                Panels.chooseImage(for: model) { await model.setImage($0, fileExtension: $1, block: block.id, of: pageID) }
            } label: {
                Label(L("Bild auswählen …"), systemImage: "photo")
                    .foregroundStyle(.theme(Theme.secondaryText))
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.theme(Theme.background(.gray)), in: .rect(cornerRadius: 4))
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder
    private var attachment: some View {
        if block.asset != nil {
            Button { Task { await model.previewFile(block) } } label: {
                HStack(spacing: 8) {
                    Image(nsImage: NSWorkspace.shared.icon(for: UTType(filenameExtension: (block.text as NSString).pathExtension) ?? .data))
                        .resizable().frame(width: 22, height: 22).accessibilityHidden(true)
                    Text(verbatim: block.text.isEmpty ? L("Datei") : block.text)
                        .font(.system(size: 15)).lineLimit(1).truncationMode(.middle)
                    if let size = block.fileSize {
                        Text(verbatim: size.formatted(.byteCount(style: .file)))
                            .font(.system(size: 12)).foregroundStyle(.theme(Theme.secondaryText)).fixedSize()
                    }
                    Spacer(minLength: 0)
                }
                .foregroundStyle(.theme(Theme.text))
            }
            .buttonStyle(HoverButtonStyle(padding: 4))
            .help(L("Vorschau öffnen"))
        } else {
            Button { Panels.chooseFiles(for: model, block: block.id, of: pageID) } label: {
                Label(L("Datei auswählen …"), systemImage: "paperclip")
                    .foregroundStyle(.theme(Theme.secondaryText))
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.theme(Theme.background(.gray)), in: .rect(cornerRadius: 4))
            }
            .buttonStyle(.plain)
        }
    }

    private var pageLink: some View {
        let target = block.pageID.flatMap(model.page)
        let isAvailable = target.map { !model.isInTrash($0.id) } ?? false
        return Button { if let id = target?.id { model.select(id) } } label: {
            HStack(spacing: 6) {
                PageIcon(icon: target?.icon, isDatabase: target?.database != nil, size: 18)
                Text(verbatim: target.map { displayTitle($0.title) } ?? L("Seite nicht vorhanden"))
                    .font(.system(size: 16, weight: .medium))
                    .underline(isAvailable, color: .theme(Theme.placeholder))
                if target != nil, !isAvailable {
                    Text(verbatim: L("Im Papierkorb")).font(.system(size: 12))
                }
                Spacer(minLength: 0)
            }
            .foregroundStyle(.theme(isAvailable ? Theme.text : Theme.secondaryText))
        }
        .buttonStyle(HoverButtonStyle(padding: 2))
        .disabled(target == nil)
    }

    private func text(_ style: BlockTextStyle, _ placeholder: String, always: Bool = true) -> some View {
        let isAnchor = model.slashMenu?.blockID == block.id || model.mentionMenu?.blockID == block.id || model.textSelection?.blockID == block.id
        return BlockTextView(
            content: block.content, style: style, color: block.color,
            language: style == .code ? block.language.flatMap(CodeLanguage.init(tag:)) : nil,
            unavailablePages: Set(block.content.marks.compactMap(\.linkedPageID).filter { model.page($0) == nil || model.isInTrash($0) }),
            label: block.kind == .numbered ? "\(block.kind.label), \(number ?? 1)" : block.kind.label, placeholder: placeholder, showsPlaceholderAlways: always,
            focus: model.focusRequest.flatMap { $0.pageID == pageID && $0.field == .block(block.id) ? $0 : nil },
            onContent: { model.updateContent($0, block: block.id, of: pageID, isComposing: $1, caret: $2) },
            onCommand: { model.handle($0, in: .block(block.id), of: pageID) },
            onFocusApplied: model.focusApplied,
            onFocusLost: { model.closeMenus(for: block.id) },
            onSelection: { selected in
                model.selectionChanged(
                    style == .code ? nil : selected.map { TextSelection(pageID: pageID, blockID: block.id, range: $0.0, rect: $0.1) },
                    in: block.id
                )
            },
            onPaste: style == .code || style == .caption ? nil : { model.paste($0, into: block.id, atUTF16: $1, of: pageID) },
            onPasteFiles: style == .code ? nil : { urls in Task { await model.addFiles(urls, .after(block.id), of: pageID) } },
            onPasteImage: { data in
                Task { await model.insertImage(data, fileExtension: "png", after: block.id, of: pageID) }
            },
            onPasteBlocks: style == .code || style == .caption ? nil : { model.paste(model.blocks(from: $0), into: block.id, atUTF16: $1, of: pageID) },
            blockID: block.id,
            onDragSelect: { model.dragSelection(from: block.id, to: $0, in: $1, of: pageID) },
            onShiftClick: { model.extendSelection(from: $0, to: block.id, of: pageID) },
            onCopy: model.addToClipboard,
            onOpenPage: model.openLinkedPage,
            onFocusedRemoval: { model.parkCaret(ParkedCaret(pageID: pageID, blockID: block.id, utf16Offset: $0)) },
            findHighlight: model.pageFind?.highlight(in: block.id),
            onRevealed: model.findRevealed
        )
        .accessibilityRotorEntry(id: block.id, in: headings)
        .anchorPreference(key: EditorAnchorKey.self, value: .bounds) { isAnchor ? $0 : nil }
    }
}

/// Tells clicks and drags apart itself. SwiftUI gestures did not arrive reliably here.
private struct GripHandle: NSViewRepresentable {
    let onClick: () -> Void
    /// Returns the text for the dragging pasteboard.
    let onDrag: () -> String

    func makeNSView(context: Context) -> HandleView { HandleView() }
    func updateNSView(_ view: HandleView, context: Context) {
        view.onClick = onClick
        view.onDrag = onDrag
    }

    final class HandleView: NSView, NSDraggingSource {
        var onClick: () -> Void = {}
        var onDrag: () -> String = { "" }
        private var start: NSPoint?

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
        override func mouseDown(with event: NSEvent) { start = event.locationInWindow }

        override func mouseUp(with event: NSEvent) {
            if start != nil { onClick() }
            start = nil
        }

        override func mouseDragged(with event: NSEvent) {
            guard let start, hypot(event.locationInWindow.x - start.x, event.locationInWindow.y - start.y) > 3 else { return }
            self.start = nil
            let text = onDrag()
            let item = NSDraggingItem(pasteboardWriter: text as NSString)
            let title = NSAttributedString(
                string: text.isEmpty ? "⋮⋮" : String(text.prefix(60)),
                attributes: [.font: NSFont.systemFont(ofSize: 14), .foregroundColor: Theme.secondaryText]
            )
            let size = title.size()
            let image = NSImage(size: size, flipped: false) { rect in
                title.draw(in: rect)
                return true
            }
            item.setDraggingFrame(NSRect(origin: NSPoint(x: bounds.maxX, y: 0), size: size), contents: image)
            beginDraggingSession(with: [item], event: event, source: self)
        }

        /// Only within Folio, otherwise a missed drop would put the text into other apps.
        func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
            context == .withinApplication ? .move : []
        }
    }
}

private struct BlockMenu: View {
    @Environment(WorkspaceModel.self) private var model
    let pageID: UUID
    let block: Block
    /// The block is one of several selected ones, so the actions apply to all of them.
    let isMultiple: Bool
    let close: () -> Void

    private var canConvert: Bool { block.kind.hasText && block.kind != .image }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if isMultiple { actionsForSelection } else { actions }
        }
        .padding(6)
        .frame(width: 230)
    }

    @ViewBuilder
    private var actionsForSelection: some View {
        action(L("Kopieren"), "doc.on.doc", "⌘C") { model.copySelectedBlocks() }
        action(L("Duplizieren"), "plus.square.on.square", "⌘D") { model.duplicateSelectedBlocks() }
        action(L("Nach oben"), "arrow.up", "⇧⌘↑") { model.moveSelectedBlocks(by: -1) }
        action(L("Nach unten"), "arrow.down", "⇧⌘↓") { model.moveSelectedBlocks(by: 1) }
        action(L("Löschen"), "trash", "⌫") { model.deleteSelectedBlocks() }
    }

    @ViewBuilder
    private var actions: some View {
        if canConvert {
            Menu {
                ForEach(BlockKind.allCases.filter { $0.hasText && $0 != .image }, id: \.self) { kind in
                    Button(kind.label, systemImage: kind.symbol) { perform { model.setKind(kind, block: block.id, of: pageID) } }
                }
            } label: { row(L("Umwandeln in"), "arrow.triangle.2.circlepath", hasSubmenu: true) }
            .menuStyle(.button).buttonStyle(HoverButtonStyle(padding: 0)).menuIndicator(.hidden)
            ColorMenu(
                onText: { color in perform { model.setColor(color, block: block.id, of: pageID) } },
                onBackground: { color in perform { model.setBackground(color, block: block.id, of: pageID) } }
            ) { row(L("Farbe"), "paintbrush", hasSubmenu: true) }
            Divider().padding(.vertical, 4)
        }
        if block.kind == .file, block.asset != nil {
            action(L("Vorschau"), "eye", "") { Task { await model.previewFile(block) } }
            action(L("Sichern unter …"), "square.and.arrow.down", "") { Panels.saveFile(block, from: model) }
            Divider().padding(.vertical, 4)
        }
        if let table = block.table {
            action(table.hasHeaderRow ? L("Kopfzeile ausschalten") : L("Kopfzeile einschalten"), "rectangle.topthird.inset.filled", "") {
                model.editTable(block.id, of: pageID) { $0.hasHeaderRow.toggle(); return nil }
            }
            action(table.hasHeaderColumn ? L("Kopfspalte ausschalten") : L("Kopfspalte einschalten"), "rectangle.leadingthird.inset.filled", "") {
                model.editTable(block.id, of: pageID) { $0.hasHeaderColumn.toggle(); return nil }
            }
            Divider().padding(.vertical, 4)
        }
        if block.kind != .page {
            action(L("Duplizieren"), "plus.square.on.square", "⌘D") { model.duplicateBlock(block.id, of: pageID) }
        }
        action(L("Nach oben"), "arrow.up", "⇧⌘↑") { model.moveBlock(block.id, by: -1, of: pageID) }
        action(L("Nach unten"), "arrow.down", "⇧⌘↓") { model.moveBlock(block.id, by: 1, of: pageID) }
        action(block.kind == .page ? L("Verweis entfernen") : L("Löschen"), "trash", "") {
            model.removeBlock(block.id, of: pageID)
        }
    }

    private func perform(_ action: () -> Void) {
        close()
        action()
    }

    private func action(_ title: String, _ symbol: String, _ shortcut: String, _ action: @escaping () -> Void) -> some View {
        Button { perform(action) } label: { row(title, symbol, shortcut: shortcut) }
            .buttonStyle(HoverButtonStyle(padding: 0))
    }

    private func row(_ title: String, _ symbol: String, shortcut: String = "", hasSubmenu: Bool = false) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).frame(width: 18).accessibilityHidden(true)
            Text(verbatim: title)
            Spacer()
            if hasSubmenu {
                Image(systemName: "chevron.right").font(.caption).accessibilityHidden(true)
            } else {
                Text(verbatim: shortcut).font(.caption).foregroundStyle(.secondary).accessibilityHidden(true)
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 28)
        .contentShape(.rect)
    }
}

/// Collects dropped files until all have arrived, so that their order is preserved.
@MainActor
private final class FileDrop {
    private var urls: [URL?]
    private var missing: Int
    private let finish: ([URL]) -> Void

    init(count: Int, finish: @escaping ([URL]) -> Void) {
        urls = Array(repeating: nil, count: count)
        missing = count
        self.finish = finish
    }

    func receive(_ url: URL?, at index: Int) {
        urls[index] = url
        missing -= 1
        if missing == 0 { finish(urls.compactMap { $0 }) }
    }
}

/// Accepts moved blocks and files.
private struct BlockDropDelegate: DropDelegate {
    let model: WorkspaceModel
    let pageID: UUID
    let blockID: UUID
    let height: CGFloat
    @Binding var edge: Page.DropEdge?

    private func isFile(_ info: DropInfo) -> Bool { info.hasItemsConforming(to: [.fileURL]) }

    func validateDrop(info: DropInfo) -> Bool {
        if isFile(info) { return true }
        if case .block = model.dragged { return true }
        return false
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        edge = isFile(info) || info.location.y > height / 2 ? .after : .before
        return DropProposal(operation: isFile(info) ? .copy : .move)
    }

    func dropExited(info: DropInfo) { edge = nil }

    func performDrop(info: DropInfo) -> Bool {
        let target = edge ?? .after
        edge = nil
        if isFile(info) {
            let providers = info.itemProviders(for: [.fileURL])
            let drop = FileDrop(count: providers.count) { [model, pageID, blockID] urls in
                Task { await model.addFiles(urls, .after(blockID), of: pageID) }
            }
            for (index, provider) in providers.enumerated() {
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    Task { @MainActor in drop.receive(url, at: index) }
                }
            }
            return true
        }
        guard case .block(let source) = model.dragged else { return false }
        model.dragged = nil
        return model.dropBlock(source, target, blockID, of: pageID)
    }
}

/// Image from the Assets folder. Loads later if it is still in iCloud.
struct AssetImage: View {
    @Environment(WorkspaceModel.self) private var model
    let name: String
    @State private var image: NSImage?
    @State private var failure: String?
    @State private var attempt = 0

    private struct Request: Equatable { let name: String; let attempt: Int }

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).resizable()
            } else if let failure {
                VStack(spacing: 8) {
                    Text(verbatim: failure).multilineTextAlignment(.center)
                    Button(L("Erneut versuchen")) { attempt += 1 }
                }
                .foregroundStyle(.theme(Theme.secondaryText))
                .padding(20)
                .frame(maxWidth: .infinity)
                .background(.theme(Theme.background(.gray)))
            } else {
                Color(nsColor: Theme.background(.gray)).frame(height: 120)
            }
        }
        .task(id: Request(name: name, attempt: attempt)) {
            do {
                let data = try await model.imageData(name)
                guard !Task.isCancelled else { return }
                image = NSImage(data: data)
                failure = image == nil ? L("Diese Datei ist kein lesbares Bild.") : nil
            } catch {
                guard !Task.isCancelled else { return }
                image = nil
                failure = error as? WorkspaceError == .pageNotDownloaded
                    ? L("Das Bild ist noch nicht aus iCloud geladen.") : L("Das Bild fehlt oder ist nicht lesbar.")
            }
        }
    }
}
