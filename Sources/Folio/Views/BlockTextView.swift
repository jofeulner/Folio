import AppKit
import FolioCore
import SwiftUI

enum BlockTextStyle {
    case title, heading1, heading2, heading3, body, completedTask, quote, code, caption, tableCell, tableHeader

    var font: NSFont {
        switch self {
        case .title: .systemFont(ofSize: 40, weight: .bold)
        case .heading1: .systemFont(ofSize: 30, weight: .semibold)
        case .heading2: .systemFont(ofSize: 24, weight: .semibold)
        case .heading3: .systemFont(ofSize: 20, weight: .semibold)
        case .body, .completedTask, .quote: .systemFont(ofSize: 16)
        case .code: .monospacedSystemFont(ofSize: 13.5, weight: .regular)
        case .caption, .tableCell: .systemFont(ofSize: 14)
        case .tableHeader: .systemFont(ofSize: 14, weight: .semibold)
        }
    }

    var color: NSColor { self == .completedTask || self == .caption ? Theme.secondaryText : Theme.text }
    var lineSpacing: CGFloat { self == .title ? 2 : (self == .tableCell || self == .tableHeader ? 3 : 5) }
}

extension NSAttributedString.Key {
    /// Formatting of a range as [TextStyle: value]. Font and colors are derived from it.
    static let folioStyles = NSAttributedString.Key("folio.styles")
}

/// Translates between RichText and its display in the text view.
@MainActor
struct TextRenderer: Equatable {
    var style: BlockTextStyle
    var color: BlockColor?
    var language: CodeLanguage?
    /// Linked pages that are missing or in the trash.
    var unavailablePages: Set<UUID> = []

    func render(_ content: RichText) -> NSAttributedString {
        let result = NSMutableAttributedString(string: content.text, attributes: attributes([:]))
        let bounds = Set([0, content.length] + content.marks.flatMap { [$0.start, $0.end] }).sorted()
        for (start, end) in zip(bounds, bounds.dropFirst()) {
            let active = content.marks.filter { $0.start <= start && $0.end >= end }
            guard !active.isEmpty else { continue }
            let styles = Dictionary(active.map { ($0.style.rawValue, $0.value ?? "") }) { first, _ in first }
            result.setAttributes(attributes(styles), range: NSRange(location: start, length: end - start))
        }
        return result
    }

    static func content(of storage: NSAttributedString) -> RichText {
        var marks: [TextMark] = []
        storage.enumerateAttribute(.folioStyles, in: NSRange(location: 0, length: storage.length)) { value, range, _ in
            for (name, value) in value as? [String: String] ?? [:] {
                guard let style = TextStyle(rawValue: name) else { continue }
                marks.append(TextMark(start: range.location, length: range.length, style: style, value: value.isEmpty && style != .link ? nil : value))
            }
        }
        return RichText(storage.string, marks: marks)
    }

    func attributes(_ styles: [String: String]) -> [NSAttributedString.Key: Any] {
        func has(_ style: TextStyle) -> Bool { styles[style.rawValue] != nil }
        func value(_ style: TextStyle) -> String? { styles[style.rawValue] }

        var font = style.font
        if has(.code) { font = .monospacedSystemFont(ofSize: font.pointSize * 0.86, weight: .regular) }
        var traits = font.fontDescriptor.symbolicTraits
        if has(.bold) { traits.insert(.bold) }
        if has(.italic) { traits.insert(.italic) }
        if has(.bold) || has(.italic) {
            font = NSFont(descriptor: font.fontDescriptor.withSymbolicTraits(traits), size: font.pointSize) ?? font
        }
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = style.lineSpacing
        var result: [NSAttributedString.Key: Any] = [
            .font: font, .foregroundColor: color.map(Theme.text) ?? style.color, .paragraphStyle: paragraph,
        ]
        if !styles.isEmpty { result[.folioStyles] = styles }
        if has(.code) {
            result[.foregroundColor] = Theme.codeText
            result[.backgroundColor] = Theme.codeBackground
        }
        if let address = value(.link), let id = PageLink.pageID(address) {
            let isAvailable = !unavailablePages.contains(id)
            if !isAvailable { result[.foregroundColor] = Theme.secondaryText }
            result[.underlineStyle] = NSUnderlineStyle.single.rawValue
            result[.underlineColor] = Theme.placeholder
            result[.link] = URL(string: address)
        } else if has(.link) {
            result[.foregroundColor] = Theme.secondaryText
            result[.underlineStyle] = NSUnderlineStyle.single.rawValue
            if let url = value(.link).flatMap(LinkAddress.url) { result[.link] = url }
        }
        if let color = value(.color).flatMap(BlockColor.init) { result[.foregroundColor] = Theme.text(color) }
        if let color = value(.background).flatMap(BlockColor.init) { result[.backgroundColor] = Theme.background(color) }
        if has(.underline) { result[.underlineStyle] = NSUnderlineStyle.single.rawValue }
        if has(.strikethrough) || style == .completedTask { result[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
        return result
    }
}

/// Growing text view based on NSTextView. SwiftUI text fields do not pass on Return, Backspace
/// and arrow keys together with the caret position.
struct BlockTextView: NSViewRepresentable {
    let content: RichText
    let style: BlockTextStyle
    var color: BlockColor?
    var language: CodeLanguage?
    var unavailablePages: Set<UUID> = []
    let label: String
    let placeholder: String
    let showsPlaceholderAlways: Bool
    let focus: FocusRequest?
    /// Second value: an input method is still composing a character.
    let onContent: (RichText, Bool, TextCaret) -> Void
    let onCommand: (EditorCommand) -> Bool
    let onFocusApplied: (Int) -> Void
    var onFocusLost: () -> Void = {}
    /// Selected range and its position in the text view.
    var onSelection: ((NSRange, CGRect)?) -> Void = { _ in }
    /// Multi-line text at the caret. Without a handler it is inserted as plain text.
    var onPaste: (([Block], Int) -> Void)?
    /// Tab-separated cells. Returns false if the text should be inserted normally.
    var onPasteCells: (String) -> Bool = { _ in false }
    /// Files copied in the Finder.
    var onPasteFiles: (([URL]) -> Void)?
    var onPasteImage: ((Data) -> Void)?
    /// Blocks copied in Folio, at the caret.
    var onPasteBlocks: ((BlockClipboard, Int) -> Void)?
    /// Block or cell the view belongs to. Whole blocks can only be selected with it.
    var blockID: UUID?
    /// Dragging up to this point in the window. Returns true as soon as whole blocks are selected.
    var onDragSelect: ((NSPoint, NSWindow) -> Bool)?
    /// Shift-click, starting from the view with this ID.
    var onShiftClick: (UUID?) -> Bool = { _ in false }
    /// Adds the formatting of the copied text to the pasteboard.
    var onCopy: (RichText) -> Void = { _ in }
    var onOpenPage: (UUID) -> Void = { _ in }
    /// The row vanishes while scrolling although it has focus. Value: caret position.
    var onFocusedRemoval: (Int) -> Void = { _ in }
    var findHighlight: FindHighlight?
    var onRevealed: (Int) -> Void = { _ in }

    private var renderer: TextRenderer {
        TextRenderer(style: style, color: color, language: language, unavailablePages: unavailablePages)
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> GrowingTextView {
        let view = GrowingTextView.make()
        view.delegate = context.coordinator
        view.show(content, with: renderer)
        return view
    }

    func updateNSView(_ view: GrowingTextView, context: Context) {
        context.coordinator.parent = self
        if !view.hasMarkedText(), view.renderer != renderer || view.content != content {
            view.show(content, with: renderer)
        }
        view.placeholder = placeholder
        view.showsPlaceholderAlways = showsPlaceholderAlways
        view.setAccessibilityLabel(label)
        view.setAccessibilityPlaceholderValue(placeholder)
        view.onFocusLost = onFocusLost
        view.onFocusApplied = onFocusApplied
        view.onCommand = onCommand
        view.onPaste = onPaste
        view.onPasteCells = onPasteCells
        view.onPasteFiles = onPasteFiles
        view.onPasteImage = onPasteImage
        view.onPasteBlocks = onPasteBlocks
        view.blockID = blockID
        view.onDragSelect = onDragSelect
        view.onShiftClick = onShiftClick
        view.onCopy = onCopy
        view.onFocusedRemoval = onFocusedRemoval
        view.onRevealed = onRevealed
        view.findHighlight = findHighlight
        if let focus { view.requestFocus(focus) }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: GrowingTextView, context: Context) -> CGSize? {
        let width = min(proposal.width ?? Theme.columnWidth, 2000)
        guard width > 0 else { return nil }
        return CGSize(width: width, height: nsView.height(forWidth: width))
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: BlockTextView
        private var hasSelection = false

        init(_ parent: BlockTextView) { self.parent = parent }

        func textDidChange(_ notification: Notification) {
            guard let view = notification.object as? GrowingTextView else { return }
            view.invalidateIntrinsicContentSize()
            view.needsDisplay = true
            view.highlight()
            parent.onContent(view.content, view.hasMarkedText(), view.caret)
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            guard let view = notification.object as? GrowingTextView else { return }
            view.leaveLinkAtItsEnd()
            let selects = view.selectedRange().length > 0
            guard selects || hasSelection else { return }
            hasSelection = selects
            // Only after the update: the selection also changes while redrawing.
            DispatchQueue.main.async { [weak self, weak view] in
                guard let self, let view else { return }
                let range = view.selectedRange()
                parent.onSelection(range.length > 0 && !view.hasMarkedText() ? (range, view.rect(of: range)) : nil)
            }
        }

        func textView(
            _ view: NSTextView, willChangeSelectionFromCharacterRange old: NSRange, toCharacterRange new: NSRange
        ) -> NSRange {
            (view as? GrowingTextView)?.snapped(new, from: old) ?? new
        }

        /// A page link is only ever replaced or deleted as a whole.
        func textView(_ view: NSTextView, shouldChangeTextIn range: NSRange, replacementString: String?) -> Bool {
            guard let view = view as? GrowingTextView, let replacementString, !view.hasMarkedText() else { return true }
            let whole = view.wholeLinks(in: range)
            guard whole != range else { return true }
            view.insertText(replacementString, replacementRange: whole)
            return false
        }

        func textView(_ view: NSTextView, clickedOnLink link: Any, at index: Int) -> Bool {
            if let id = (link as? URL).flatMap({ PageLink.pageID($0.absoluteString) }) {
                parent.onOpenPage(id)
                return true
            }
            if let url = (link as? URL).flatMap({ LinkAddress.url($0.absoluteString) }) { NSWorkspace.shared.open(url) }
            return true
        }

        func textView(_ view: NSTextView, doCommandBy selector: Selector) -> Bool {
            guard let view = view as? GrowingTextView, !view.hasMarkedText() else { return false }
            let isShift = NSApp.currentEvent?.modifierFlags.contains(.shift) == true
            if view.selectedRange().length == 0 { view.selectionAnchor = view.selectedRange().location }
            switch selector {
            case #selector(NSResponder.moveUpAndModifySelection(_:)):
                return view.isSelectionAtEdge(-1) && parent.onCommand(.extendSelection(by: -1))
            case #selector(NSResponder.moveDownAndModifySelection(_:)):
                return view.isSelectionAtEdge(1) && parent.onCommand(.extendSelection(by: 1))
            case #selector(NSResponder.insertNewline(_:)):
                // The other way round in a code block: Return breaks the line, Shift-Return leaves the block.
                if parent.style != .title, isShift != (parent.style == .code) {
                    view.insertNewlineIgnoringFieldEditor(nil)
                    return true
                }
                if view.selectedRange().length > 0 { view.insertText("", replacementRange: view.selectedRange()) }
                return parent.onCommand(.insertNewline(utf16Offset: view.selectedRange().location))
            case #selector(NSResponder.deleteBackward(_:)):
                guard view.selectedRange() == NSRange(location: 0, length: 0) else { return false }
                return parent.onCommand(.deleteBackwardAtStart)
            case #selector(NSResponder.moveUp(_:)):
                return parent.onCommand(.moveUp(atEdge: view.isCaretInFirstLine))
            case #selector(NSResponder.moveDown(_:)):
                return parent.onCommand(.moveDown(atEdge: view.isCaretInLastLine))
            case #selector(NSResponder.insertTab(_:)):
                if parent.style == .code { return false }
                // Do not insert a tab character even when indenting is not possible.
                _ = parent.onCommand(.indent)
                return true
            case #selector(NSResponder.insertBacktab(_:)):
                _ = parent.onCommand(.outdent)
                return true
            case #selector(NSResponder.cancelOperation(_:)), #selector(NSStandardKeyBindingResponding.complete(_:)):
                return parent.onCommand(.cancel)
            default:
                return false
            }
        }
    }
}

final class GrowingTextView: NSTextView, @preconcurrency NSTextStorageDelegate {
    var placeholder = "" { didSet { if placeholder != oldValue { needsDisplay = true } } }
    var showsPlaceholderAlways = false { didSet { if showsPlaceholderAlways != oldValue { needsDisplay = true } } }
    var onFocusLost: () -> Void = {}
    var onFocusApplied: (Int) -> Void = { _ in }
    var onCommand: (EditorCommand) -> Bool = { _ in false }
    var onPaste: (([Block], Int) -> Void)?
    var onPasteCells: (String) -> Bool = { _ in false }
    var onPasteFiles: (([URL]) -> Void)?
    var onPasteImage: ((Data) -> Void)?
    var onPasteBlocks: ((BlockClipboard, Int) -> Void)?
    var blockID: UUID?
    var onDragSelect: ((NSPoint, NSWindow) -> Bool)?
    var onShiftClick: (UUID?) -> Bool = { _ in false }
    var onCopy: (RichText) -> Void = { _ in }
    /// Fixed end of the selection.
    var selectionAnchor = 0
    private var isDragSelecting = false
    /// Link under the pressed mouse button. Releasing opens it, dragging selects.
    private var pressedLink: (link: Any, index: Int, start: NSPoint)?
    private let drag = SelectionDrag()
    private(set) var renderer = TextRenderer(style: .body)
    var onFocusedRemoval: (Int) -> Void = { _ in }
    private var pendingFocus: FocusRequest?
    var onRevealed: (Int) -> Void = { _ in }
    private var pendingReveal: PageFind.Reveal?
    /// Matches of the search on the page.
    var findHighlight: FindHighlight? {
        didSet {
            if findHighlight?.ranges != oldValue?.ranges || findHighlight?.current != oldValue?.current { highlight() }
            guard let reveal = findHighlight?.reveal, reveal != oldValue?.reveal else { return }
            pendingReveal = reveal
            DispatchQueue.main.async { [weak self] in self?.applyPendingReveal() }
        }
    }
    /// Height per width, valid until the text changes.
    private var heights: [CGFloat: CGFloat] = [:]

    static func make() -> GrowingTextView {
        // TextKit 1, because height and line positions are needed synchronously.
        let storage = NSTextStorage()
        let layout = NSLayoutManager()
        let container = NSTextContainer(size: NSSize(width: Theme.columnWidth, height: CGFloat.greatestFiniteMagnitude))
        storage.addLayoutManager(layout)
        layout.addTextContainer(container)
        let view = GrowingTextView(frame: .zero, textContainer: container)
        storage.delegate = view
        container.lineFragmentPadding = 0
        container.widthTracksTextView = false
        view.textContainerInset = .zero
        view.importsGraphics = false
        view.usesFontPanel = false
        // The model handles undo for each page.
        view.allowsUndo = false
        view.drawsBackground = false
        view.isVerticallyResizable = false
        view.isHorizontallyResizable = false
        // Otherwise --- would become a dash instead of a divider.
        view.isAutomaticDashSubstitutionEnabled = false
        view.insertionPointColor = Theme.text
        view.linkTextAttributes = [.cursor: NSCursor.pointingHand]
        return view
    }

    // MARK: Content

    var content: RichText { textStorage.map(TextRenderer.content) ?? RichText(string) }

    func show(_ content: RichText, with renderer: TextRenderer) {
        self.renderer = renderer
        heights = [:]
        let selection = selectedRange()
        textStorage?.setAttributedString(renderer.render(content))
        isAutomaticQuoteSubstitutionEnabled = renderer.style != .code && NSSpellChecker.isAutomaticQuoteSubstitutionEnabled
        let start = min(selection.location, content.length)
        setSelectedRange(NSRange(location: start, length: min(selection.length, content.length - start)))
        if content.length == 0 { typingAttributes = renderer.attributes([:]) }
        highlight()
        invalidateIntrinsicContentSize()
        needsDisplay = true
    }

    /// Colors only the display. Text and stored formatting stay untouched.
    func highlight() {
        guard let layoutManager else { return }
        let length = (string as NSString).length
        layoutManager.removeTemporaryAttribute(.foregroundColor, forCharacterRange: NSRange(location: 0, length: length))
        layoutManager.removeTemporaryAttribute(.backgroundColor, forCharacterRange: NSRange(location: 0, length: length))
        defer { highlightMatches(layoutManager, length) }
        // Very long texts stay plain so that typing remains fluid.
        guard renderer.style == .code, let language = renderer.language, length <= 100_000 else { return }
        for token in SyntaxHighlighter.tokens(in: string, language: language) {
            layoutManager.addTemporaryAttribute(
                .foregroundColor, value: Theme.syntax(token.kind), forCharacterRange: NSRange(token.range)
            )
        }
    }

    private func highlightMatches(_ layoutManager: NSLayoutManager, _ length: Int) {
        // Right after an edit the ranges can still belong to the previous text.
        for range in findHighlight?.ranges ?? [] where range.upperBound <= length {
            let isCurrent = range == findHighlight?.current
            layoutManager.addTemporaryAttribute(
                .backgroundColor, value: isCurrent ? NSColor.findHighlightColor : .findHighlightColor.withAlphaComponent(0.35),
                forCharacterRange: NSRange(range)
            )
            // The highlight color is bright in dark mode as well.
            if isCurrent { layoutManager.addTemporaryAttribute(.foregroundColor, value: NSColor.black, forCharacterRange: NSRange(range)) }
        }
    }

    // MARK: Page links

    private var pageLinkRanges: [NSRange] {
        guard let textStorage else { return [] }
        var ranges: [NSRange] = []
        textStorage.enumerateAttribute(.link, in: NSRange(location: 0, length: textStorage.length)) { value, range, _ in
            if (value as? URL).flatMap({ PageLink.pageID($0.absoluteString) }) != nil { ranges.append(range) }
        }
        return ranges
    }

    /// Extends the range to partially covered links. An insertion point stays as it is.
    func wholeLinks(in range: NSRange) -> NSRange {
        guard range.length > 0 else { return range }
        return pageLinkRanges.reduce(range) { NSIntersectionRange($0, $1).length > 0 ? NSUnionRange($0, $1) : $0 }
    }

    /// Keeps the caret out of links. Edges jump in the direction of movement.
    func snapped(_ new: NSRange, from old: NSRange) -> NSRange {
        func edge(_ position: Int, forward: Bool) -> Int {
            guard let link = pageLinkRanges.first(where: { $0.location < position && position < $0.upperBound }) else { return position }
            return forward ? link.upperBound : link.location
        }
        if new.length == 0 { return NSRange(location: edge(new.location, forward: new.location > old.location), length: 0) }
        let lower = edge(new.location, forward: new.location > old.location && new.upperBound <= old.upperBound)
        let upper = edge(new.upperBound, forward: !(new.upperBound < old.upperBound && new.location >= old.location))
        return NSRange(location: lower, length: max(upper - lower, 0))
    }

    var caret: TextCaret {
        let location = selectedRange().location
        let rect = location > 0 ? rect(of: NSRange(location: location - 1, length: 1)) : .zero
        return TextCaret(utf16Offset: location, rect: rect)
    }

    private var typingStyles: [String: String] { typingAttributes[.folioStyles] as? [String: String] ?? [:] }

    /// Normal text should continue after a link.
    func leaveLinkAtItsEnd() {
        let range = selectedRange()
        if range.length == 0, typingStyles[TextStyle.link.rawValue].flatMap(PageLink.pageID) != nil {
            // Normal text always starts next to a page link, in front of it as well.
            var styles = typingStyles
            styles[TextStyle.link.rawValue] = nil
            typingAttributes = renderer.attributes(styles)
            return
        }
        guard range.length == 0, range.location > 0, let textStorage, range.location <= textStorage.length,
              typingStyles[TextStyle.link.rawValue] != nil else { return }
        let next = range.location < textStorage.length
            ? textStorage.attribute(.folioStyles, at: range.location, effectiveRange: nil) as? [String: String] : nil
        guard next?[TextStyle.link.rawValue] == nil else { return }
        var styles = typingStyles
        styles[TextStyle.link.rawValue] = nil
        typingAttributes = renderer.attributes(styles)
    }

    private func toggle(_ style: TextStyle) {
        guard renderer.style != .title, renderer.style != .code else { return }
        if selectedRange().length > 0 {
            _ = onCommand(.toggleStyle(style, selectedRange()))
        } else {
            var styles = typingStyles
            styles[style.rawValue] = styles[style.rawValue] == nil ? "" : nil
            typingAttributes = renderer.attributes(styles)
        }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard window?.firstResponder === self, !hasMarkedText() else { return super.performKeyEquivalent(with: event) }
        let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
        switch (event.charactersIgnoringModifiers?.lowercased(), flags) {
        case ("b", .command): toggle(.bold)
        case ("i", .command): toggle(.italic)
        case ("u", .command): toggle(.underline)
        case ("e", .command): toggle(.code)
        case ("x", [.command, .shift]): toggle(.strikethrough)
        case ("d", .command): return onCommand(.duplicate)
        case ("\r", .command): return onCommand(.toggleChecked)
        case ("\u{F700}", [.command, .shift]): return onCommand(.moveBlock(by: -1))
        case ("\u{F701}", [.command, .shift]): return onCommand(.moveBlock(by: 1))
        default: return super.performKeyEquivalent(with: event)
        }
        return true
    }

    /// The block row accepts files and blocks, not the text view.
    override func updateDragTypeRegistration() { unregisterDraggedTypes() }

    // MARK: Size and line positions

    /// SwiftUI asks all blocks whenever the page changes, often with several widths. Without the cached
    /// heights, the text of all blocks would be laid out again every time.
    func height(forWidth width: CGFloat) -> CGFloat {
        if let height = heights[width] { return height }
        guard let layoutManager, let textContainer else { return 0 }
        if textContainer.size.width != width {
            textContainer.size = NSSize(width: width, height: .greatestFiniteMagnitude)
        }
        layoutManager.ensureLayout(for: textContainer)
        let line = layoutManager.defaultLineHeight(for: renderer.style.font)
        let height = ceil(max(layoutManager.usedRect(for: textContainer).height, line))
        // A probe with a different width must not change the visible line breaks.
        if bounds.width > 0, bounds.width != width {
            textContainer.size = NSSize(width: bounds.width, height: .greatestFiniteMagnitude)
        }
        if heights.count >= 8 { heights = [:] }
        heights[width] = height
        return height
    }

    func textStorage(
        _ textStorage: NSTextStorage, didProcessEditing editedMask: NSTextStorageEditActions, range: NSRange, changeInLength delta: Int
    ) {
        heights = [:]
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        if newSize.width > 0, textContainer?.size.width != newSize.width {
            textContainer?.size = NSSize(width: newSize.width, height: .greatestFiniteMagnitude)
        }
    }

    func rect(of range: NSRange) -> CGRect {
        guard let layoutManager, let textContainer else { return .zero }
        let glyphs = layoutManager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
        return layoutManager.boundingRect(forGlyphRange: glyphs, in: textContainer)
    }

    var isCaretInFirstLine: Bool { caretLine.map { $0.minY <= 0.5 } ?? true }

    var isCaretInLastLine: Bool {
        guard let layoutManager, let textContainer, let caretLine else { return true }
        return caretLine.maxY >= layoutManager.usedRect(for: textContainer).maxY - 0.5
    }

    private var caretLine: NSRect? {
        guard let layoutManager, let textContainer, !string.isEmpty else { return nil }
        layoutManager.ensureLayout(for: textContainer)
        let location = selectedRange().location
        let length = (string as NSString).length
        if location >= length, layoutManager.extraLineFragmentTextContainer != nil {
            return layoutManager.extraLineFragmentRect
        }
        let glyph = layoutManager.glyphIndexForCharacter(at: min(location, length - 1))
        return layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
    }

    // MARK: Focus

    func requestFocus(_ request: FocusRequest) {
        pendingFocus = request
        // Only after the update: a focus change modifies model state itself.
        DispatchQueue.main.async { [weak self] in self?.applyPendingFocus() }
    }

    /// SwiftUI hides rows outside the visible area before removing them.
    override func viewDidUnhide() {
        super.viewDidUnhide()
        if pendingFocus != nil { DispatchQueue.main.async { [weak self] in self?.applyPendingFocus() } }
        if pendingReveal != nil { DispatchQueue.main.async { [weak self] in self?.applyPendingReveal() } }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if pendingFocus != nil { DispatchQueue.main.async { [weak self] in self?.applyPendingFocus() } }
        if pendingReveal != nil { DispatchQueue.main.async { [weak self] in self?.applyPendingReveal() } }
    }

    /// Scrolls to the current match without taking focus from the search field.
    private func applyPendingReveal() {
        guard let reveal = pendingReveal, window != nil, !isHiddenOrHasHiddenAncestor else { return }
        pendingReveal = nil
        let range = NSRange(reveal.match.range)
        if range.upperBound <= (string as NSString).length { scrollToVisible(rect(of: range).insetBy(dx: 0, dy: -60)) }
        onRevealed(reveal.serial)
    }

    private func applyPendingFocus() {
        guard let request = pendingFocus, let window, !isHiddenOrHasHiddenAncestor else { return }
        pendingFocus = nil
        window.makeFirstResponder(self)
        let length = (string as NSString).length
        setSelectedRange(NSRange(location: min(request.utf16Offset ?? length, length), length: 0))
        if request.scrolls { scrollRangeToVisible(selectedRange()) }
        onFocusApplied(request.serial)
    }

    override func becomeFirstResponder() -> Bool {
        needsDisplay = true
        return super.becomeFirstResponder()
    }

    override func resignFirstResponder() -> Bool {
        let resigned = super.resignFirstResponder()
        if resigned {
            if isHiddenOrHasHiddenAncestor || window == nil { onFocusedRemoval(selectedRange().location) }
            needsDisplay = true
            setSelectedRange(NSRange(location: selectedRange().location, length: 0))
            let onFocusLost = onFocusLost
            DispatchQueue.main.async { onFocusLost() }
        }
        return resigned
    }

    // MARK: Selecting

    /// Whether Shift-Up or Shift-Down cannot add anything more within the text.
    func isSelectionAtEdge(_ step: Int) -> Bool {
        let range = selectedRange()
        if step < 0 { return range.location == 0 && (range.length == 0 || selectionAnchor != 0) }
        let length = (string as NSString).length
        return range.upperBound == length && (range.length == 0 || selectionAnchor != length)
    }

    /// Once the text is fully selected, all blocks follow.
    override func selectAll(_ sender: Any?) {
        if selectedRange().length == (string as NSString).length, onCommand(.selectAllBlocks) { return }
        super.selectAll(sender)
    }

    /// Folio handles the single click itself because NSTextView stops dragging at its own edge.
    override func mouseDown(with event: NSEvent) {
        let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
        if flags == .shift, window?.firstResponder !== self,
           onShiftClick((window?.firstResponder as? GrowingTextView)?.blockID) { return }
        let point = convert(event.locationInWindow, from: nil)
        let index = characterIndexForInsertion(at: point)
        let link = link(at: point)
        // AppKit drags selected text; a link inside it still opens.
        guard onDragSelect != nil, event.clickCount == 1, flags.isEmpty, !hasMarkedText(),
              link != nil || !NSLocationInRange(index, selectedRange()) else { return super.mouseDown(with: event) }
        selectionAnchor = index
        isDragSelecting = true
        pressedLink = link.map { ($0.link, $0.index, event.locationInWindow) }
        guard pressedLink == nil else { return }
        window?.makeFirstResponder(self)
        setSelectedRange(NSRange(location: index, length: 0))
    }

    override func mouseDragged(with event: NSEvent) {
        guard isDragSelecting else { return super.mouseDragged(with: event) }
        if let start = pressedLink?.start {
            guard hypot(event.locationInWindow.x - start.x, event.locationInWindow.y - start.y) > 3 else { return }
            pressedLink = nil
            window?.makeFirstResponder(self)
        }
        drag.update(self, event) { [weak self] in self?.dragSelection(to: $0, in: $1) }
    }

    private func dragSelection(to point: NSPoint, in window: NSWindow) {
        guard let onDragSelect else { return }
        if onDragSelect(point, window) { return setSelectedRange(NSRange(location: selectionAnchor, length: 0)) }
        guard self.window === window, !isHiddenOrHasHiddenAncestor else { return }
        // Back in the starting block, text is selected again.
        if window.firstResponder !== self { window.makeFirstResponder(self) }
        let index = characterIndexForInsertion(at: convert(point, from: nil))
        let start = min(selectionAnchor, (string as NSString).length)
        setSelectedRange(NSRange(location: min(start, index), length: abs(index - start)), affinity: .downstream, stillSelecting: true)
    }

    override func mouseUp(with event: NSEvent) {
        guard isDragSelecting else { return super.mouseUp(with: event) }
        isDragSelecting = false
        drag.stop()
        if let pressedLink {
            self.pressedLink = nil
            _ = delegate?.textView?(self, clickedOnLink: pressedLink.link, at: pressedLink.index)
            return
        }
        setSelectedRange(selectedRange())
    }

    private func link(at point: NSPoint) -> (link: Any, index: Int)? {
        guard let layoutManager, let textContainer, let textStorage, textStorage.length > 0 else { return nil }
        let glyph = layoutManager.glyphIndex(for: point, in: textContainer)
        guard layoutManager.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: textContainer).contains(point) else { return nil }
        let index = layoutManager.characterIndexForGlyph(at: glyph)
        return textStorage.attribute(.link, at: index, effectiveRange: nil).map { ($0, index) }
    }

    // MARK: Copying, pasting and drawing

    override func copy(_ sender: Any?) {
        guard selectedRange().length > 0 else { return }
        writeSelection(to: BlockClipboard.pasteboard, types: writablePasteboardTypes)
        onCopy(content.slice(selectedRange().lowerBound..<selectedRange().upperBound))
    }

    override func cut(_ sender: Any?) {
        guard selectedRange().length > 0 else { return }
        copy(sender)
        insertText("", replacementRange: selectedRange())
    }

    /// Returns false if the content is not from Folio or only fits here as plain text.
    private func pasteFromFolio() -> Bool {
        guard renderer.style != .title, renderer.style != .code, let clipboard = BlockClipboard.read() else { return false }
        if clipboard.isInline {
            let content = clipboard.blocks[0].content
            // An address pasted over selected text becomes a link.
            if selectedRange().length > 0, LinkAddress.url(content.text) != nil { return false }
            insertText(renderer.render(content), replacementRange: selectedRange())
            return true
        }
        guard let onPasteBlocks else { return false }
        if selectedRange().length > 0 { insertText("", replacementRange: selectedRange()) }
        onPasteBlocks(clipboard, selectedRange().location)
        return true
    }

    override func paste(_ sender: Any?) {
        if pasteFromFolio() { return }
        let pasteboard = BlockClipboard.pasteboard
        if let onPasteFiles, let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty {
            return onPasteFiles(urls)
        }
        guard let text = pasteboard.string(forType: .string) else {
            if let onPasteImage, let image = NSImage(pasteboard: pasteboard), let tiff = image.tiffRepresentation,
               let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) { onPasteImage(png) }
            return
        }
        insertPasted(text)
    }

    override func pasteAsRichText(_ sender: Any?) { paste(sender) }

    func insertPasted(_ text: String) {
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        if selectedRange().length > 0, renderer.style != .title, renderer.style != .code,
           LinkAddress.url(normalized) != nil, !normalized.contains(where: \.isWhitespace) {
            _ = onCommand(.setLink(normalized, selectedRange()))
            return
        }
        if onPasteCells(normalized) { return }
        if let onPaste, normalized.contains("\n") {
            let blocks = MarkdownParser.blocks(from: normalized)
            if !blocks.isEmpty {
                if selectedRange().length > 0 { insertText("", replacementRange: selectedRange()) }
                onPaste(blocks, selectedRange().location)
                return
            }
        }
        insertText(normalized, replacementRange: selectedRange())
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard string.isEmpty, showsPlaceholderAlways || window?.firstResponder === self else { return }
        (placeholder as NSString).draw(
            at: .zero, withAttributes: [.font: renderer.style.font, .foregroundColor: Theme.placeholder]
        )
    }
}
