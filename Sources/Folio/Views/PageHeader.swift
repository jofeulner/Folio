import AppKit
import FolioCore
import SwiftUI

/// Emoji der Seite oder ein neutrales Blatt.
struct PageIcon: View {
    let icon: String?
    var isDatabase = false
    var size: CGFloat = 16

    var body: some View {
        Group {
            if let icon {
                Text(verbatim: icon).font(.system(size: size * 0.9))
            } else {
                Image(systemName: isDatabase ? "tablecells" : "doc.text").font(.system(size: size * 0.85)).foregroundStyle(.theme(Theme.secondaryText))
            }
        }
        .frame(width: size + 4, height: size + 4)
        .accessibilityHidden(true)
    }
}

struct PageCoverView: View {
    @Environment(WorkspaceModel.self) private var model
    let pageID: UUID
    let cover: PageCover?
    var height: CGFloat = 210
    @State private var isHovering = false

    var body: some View {
        if let cover {
            Color.clear
                .frame(height: height)
                .frame(maxWidth: .infinity)
                .overlay {
                    if let asset = cover.asset {
                        AssetImage(name: asset).aspectRatio(contentMode: .fill)
                    } else {
                        Rectangle().fill(Theme.cover(cover.preset ?? ""))
                    }
                }
                .clipped()
                .accessibilityHidden(true)
                .overlay(alignment: .bottomTrailing) {
                    CoverButton(pageID: pageID, title: L("Titelbild ändern"), hasCover: true)
                        .background(.theme(Theme.popup), in: .rect(cornerRadius: 5))
                        .padding(12)
                        .opacity(isHovering ? 1 : 0.01)
                }
                .contentShape(.rect)
                .onHover { isHovering = $0 }
        }
    }
}

struct PageIconView: View {
    @Environment(WorkspaceModel.self) private var model
    let pageID: UUID
    let icon: String?
    let hasCover: Bool
    /// Für Datenbanken, deren Kopf beim Scrollen stehen bleibt.
    var isCompact = false
    @State private var isHovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let icon {
                EmojiButton(label: L("Seitensymbol ändern"), onPick: { model.setIcon($0, of: pageID) }, canRemove: true) {
                    Text(verbatim: icon).font(.system(size: isCompact ? 38 : 66)).frame(width: isCompact ? 46 : 78, height: isCompact ? 46 : 78)
                }
                .padding(.top, hasCover ? (isCompact ? -26 : -42) : (isCompact ? 8 : 56))
            } else {
                Color.clear.frame(height: isCompact ? 4 : (hasCover ? 24 : 56))
            }
            if icon == nil || !hasCover { buttons }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(.rect)
        .onHover { isHovering = $0 }
    }

    private var buttons: some View {
        HStack(spacing: 4) {
            if icon == nil {
                EmojiButton(label: L("Symbol hinzufügen"), onPick: { model.setIcon($0, of: pageID) }) {
                    Label(L("Symbol hinzufügen"), systemImage: "face.smiling").font(.system(size: 13))
                }
            }
            if !hasCover { CoverButton(pageID: pageID, title: L("Titelbild hinzufügen"), hasCover: false) }
        }
        .foregroundStyle(.theme(Theme.secondaryText))
        .frame(height: 28)
        .opacity(isHovering ? 1 : 0.01)
    }
}

private struct CoverButton: View {
    @Environment(WorkspaceModel.self) private var model
    let pageID: UUID
    let title: String
    let hasCover: Bool
    @State private var isPresented = false

    var body: some View {
        Button { isPresented = true } label: { Label(title, systemImage: "photo").font(.system(size: 13)) }
            .buttonStyle(HoverButtonStyle())
            .popover(isPresented: $isPresented, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 10) {
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(68), spacing: 8), count: 4), spacing: 8) {
                        ForEach(Array(Theme.covers.enumerated()), id: \.element) { index, name in
                            Button { choose(PageCover(preset: name)) } label: {
                                RoundedRectangle(cornerRadius: 5).fill(Theme.cover(name)).frame(width: 68, height: 44)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(L("Farbverlauf \(String(index + 1))"))
                        }
                    }
                    HStack {
                        Button(L("Bild auswählen …")) {
                            isPresented = false
                            Panels.chooseImage(for: model) { await model.setCoverImage($0, fileExtension: $1, of: pageID) }
                        }
                        Spacer()
                        if hasCover { Button(L("Entfernen")) { choose(nil) } }
                    }
                }
                .padding(14)
            }
    }

    private func choose(_ cover: PageCover?) {
        isPresented = false
        model.setCover(cover, of: pageID)
    }
}

struct EmojiButton<Label: View>: View {
    let label: String
    let onPick: (String?) -> Void
    var canRemove = false
    @ViewBuilder let content: () -> Label
    @State private var isPresented = false
    @State private var custom = ""

    private static var suggestions: [String] {
        """
        📝 📒 📚 📖 📌 📎 📅 ✅ 🎯 💡 🔖 🗂️ 📦 🧾 📊 📈 🧠 💭 💬 ❤️ ⭐️ 🔥 ⚡️ ✨ 🎉 🏆 🚀 🧭 🗺️ ✈️ 🚆 🚲 🏠 🏢 🛒 🍽️ ☕️ 🍎 🥕 🍰 \
        🌱 🌳 🌸 🌊 ☀️ 🌙 ⛰️ 🐶 🐱 🦊 🐝 🎵 🎧 🎬 🎨 📷 🎮 ⚽️ 🏃 🧘 💼 💻 📱 🔧 🧪 🔒 🔑 💰 🩺 🎓 ⚠️ ❓ ❗️ 🚧 👋 👀 🙌 👩‍💻 👨‍🍳 🧳
        """.split(whereSeparator: \.isWhitespace).map(String.init)
    }

    var body: some View {
        Button { isPresented = true } label: { content() }
            .buttonStyle(HoverButtonStyle())
            .help(label)
            .accessibilityLabel(label)
            .popover(isPresented: $isPresented, arrowEdge: .bottom) {
                VStack(spacing: 10) {
                    HStack {
                        TextField(L("Eigenes Emoji"), text: $custom)
                            .textFieldStyle(.roundedBorder)
                            .onChange(of: custom) { if let emoji = custom.last(where: \.isEmoji) { pick(String(emoji)) } }
                        if canRemove { Button(L("Entfernen")) { pick(nil) } }
                    }
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(30), spacing: 2), count: 10), spacing: 2) {
                        ForEach(Self.suggestions, id: \.self) { emoji in
                            Button { pick(emoji) } label: { Text(verbatim: emoji).font(.system(size: 20)).frame(width: 24, height: 24) }
                                .buttonStyle(HoverButtonStyle(padding: 3))
                        }
                    }
                }
                .padding(12)
                .frame(width: 342)
            }
    }

    private func pick(_ emoji: String?) {
        isPresented = false
        custom = ""
        onPick(emoji)
    }
}

extension Character {
    /// Ziffern und # gelten in Unicode ebenfalls als Emoji und werden hier ausgeschlossen.
    var isEmoji: Bool {
        guard let first = unicodeScalars.first, first.properties.isEmoji else { return false }
        return first.properties.isEmojiPresentation || unicodeScalars.contains { $0.value == 0xFE0F }
    }
}
