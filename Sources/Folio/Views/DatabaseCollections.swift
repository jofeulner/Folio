import FolioCore
import ImageIO
import SwiftUI

/// Entries as compact rows. A click opens the entry.
struct DatabaseList: View {
    let pageID: UUID
    let database: Database
    let view: SavedView
    let rows: [Page]
    let total: Int

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 1) {
                ForEach(rows) { ListRow(database: database, view: view, entry: $0) }
                CollectionFooter(pageID: pageID, shown: rows.count, total: total).padding(.top, 4)
            }
            .padding(.horizontal, Theme.gutter - 8)
            .padding(.vertical, 8)
        }
    }
}

private struct ListRow: View {
    @Environment(WorkspaceModel.self) private var model
    let database: Database
    let view: SavedView
    let entry: Page
    @State private var isHovering = false

    var body: some View {
        let details = database.shownProperties(of: entry, in: view, index: model.pageIndex)
        HStack(spacing: 6) {
            PageIcon(icon: entry.icon, isDatabase: entry.database != nil, size: 15)
            Text(verbatim: displayTitle(entry.title)).font(.system(size: 14, weight: .medium)).lineLimit(1)
            Spacer(minLength: 16)
            // As many values as fit next to the title.
            ViewThatFits(in: .horizontal) {
                ForEach([details.count] + [3, 2, 1].filter { $0 < details.count }, id: \.self) { values(details.prefix($0)) }
                Color.clear.frame(width: 0, height: 0)
            }
            .layoutPriority(-1)
        }
        .foregroundStyle(.theme(Theme.text))
        .padding(.horizontal, 8)
        .frame(height: 34)
        .background(isHovering ? .theme(Theme.hover) : Color.clear, in: .rect(cornerRadius: 5))
        .entryActions(entry, isHovering: $isHovering)
    }

    private func values(_ properties: ArraySlice<DatabaseProperty>) -> some View {
        HStack(spacing: 14) {
            ForEach(properties) { PropertyValueLabel(database: database, property: $0, entry: entry).lineLimit(1) }
        }
        .fixedSize()
    }
}

/// Entries as cards with a picture.
struct DatabaseGallery: View {
    let pageID: UUID
    let database: Database
    let view: SavedView
    let rows: [Page]
    let total: Int

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 220, maximum: 340), spacing: 14, alignment: .top)], alignment: .leading, spacing: 14) {
                ForEach(rows) { GalleryCard(database: database, view: view, entry: $0) }
            }
            .padding(.horizontal, Theme.gutter)
            .padding(.top, 14)
            CollectionFooter(pageID: pageID, shown: rows.count, total: total)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Theme.gutter)
                .padding(.vertical, 8)
        }
    }
}

private struct GalleryCard: View {
    @Environment(WorkspaceModel.self) private var model
    let database: Database
    let view: SavedView
    let entry: Page
    @State private var isHovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Color.clear.frame(height: 130).overlay { picture }.clipped().allowsHitTesting(false).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .top, spacing: 4) {
                    if entry.icon != nil { PageIcon(icon: entry.icon, size: 14) }
                    Text(verbatim: displayTitle(entry.title)).font(.system(size: 14, weight: .medium)).lineLimit(2)
                }
                ForEach(database.shownProperties(of: entry, in: view, index: model.pageIndex)) {
                    PropertyValueLabel(database: database, property: $0, entry: entry)
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .foregroundStyle(.theme(Theme.text))
        .background(.theme(isHovering ? Theme.hover : Theme.popup))
        .clipShape(.rect(cornerRadius: 8))
        .overlay { RoundedRectangle(cornerRadius: 8).stroke(.theme(Theme.line)) }
        .entryActions(entry, isHovering: $isHovering)
    }

    @ViewBuilder
    private var picture: some View {
        let preview = entry.previewImage
        if let asset = preview?.asset {
            ThumbnailImage(name: asset)
        } else if let preset = preview?.preset {
            Rectangle().fill(Theme.cover(preset))
        } else {
            Rectangle().fill(.theme(Theme.sidebar)).overlay { PageIcon(icon: entry.icon, isDatabase: entry.database != nil, size: 34) }
        }
    }
}

/// Small version of an image, so that a gallery does not keep every photo in full size.
private struct ThumbnailImage: View {
    @Environment(WorkspaceModel.self) private var model
    let name: String
    @State private var image: CGImage?
    @State private var isMissing = false

    var body: some View {
        Group {
            if let image {
                Image(decorative: image, scale: 1).resizable().aspectRatio(contentMode: .fill)
            } else {
                Rectangle().fill(.theme(Theme.sidebar)).overlay {
                    if isMissing { Image(systemName: "photo").font(.system(size: 24)).foregroundStyle(.theme(Theme.secondaryText)) }
                }
            }
        }
        .task(id: name) {
            image = nil
            isMissing = false
            var data: Data?
            while data == nil, !Task.isCancelled {
                do { data = try await model.imageData(name) } catch {
                    isMissing = true
                    // The request started the download from iCloud. Everything else will not change by waiting.
                    guard error as? WorkspaceError == .pageNotDownloaded else { return }
                    try? await Task.sleep(for: .seconds(3))
                }
            }
            let small = await Task.detached { [data] in data.flatMap { Thumbnail.image(from: $0, maxPixels: 700) } }.value
            guard !Task.isCancelled else { return }
            image = small
            isMissing = small == nil
        }
    }
}

enum Thumbnail {
    nonisolated static func image(from data: Data, maxPixels: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            // Photos from a phone are often stored rotated.
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
        ] as CFDictionary)
    }
}

/// New entry and number of entries below a list or gallery.
private struct CollectionFooter: View {
    @Environment(WorkspaceModel.self) private var model
    let pageID: UUID
    let shown: Int
    let total: Int

    var body: some View {
        HStack(spacing: 12) {
            Button { Task { await model.createEntry(in: pageID, opensEntry: true) } } label: {
                Label(L("Neuer Eintrag"), systemImage: "plus").font(.system(size: 13)).padding(.horizontal, 4)
            }
            .buttonStyle(HoverButtonStyle())
            Text(verbatim: shown == total ? L("Anzahl: \(String(total))") : L("Angezeigt: \(String(shown)) von \(String(total))"))
                .font(.system(size: 12))
        }
        .foregroundStyle(.theme(Theme.secondaryText))
        .frame(height: 34)
    }
}

private extension Database {
    /// Visible properties that have a value.
    func shownProperties(of entry: Page, in view: SavedView, index: PageIndex) -> [DatabaseProperty] {
        properties.filter { !(view.hidden ?? []).contains($0.id) && value(of: $0, in: entry, index: index) != nil }
    }
}

private extension View {
    /// Opening and context menu are the same for rows and cards.
    func entryActions(_ entry: Page, isHovering: Binding<Bool>) -> some View { modifier(EntryActions(entry: entry, isHovering: isHovering)) }
}

private struct EntryActions: ViewModifier {
    @Environment(WorkspaceModel.self) private var model
    let entry: Page
    @Binding var isHovering: Bool

    func body(content: Content) -> some View {
        // A tap gesture alone does not receive clicks in these scroll views.
        Button { model.select(entry.id) } label: { content.contentShape(.rect) }
            .buttonStyle(.plain)
            .onHover { isHovering = $0 }
            .contextMenu { PageActions(pageID: entry.id) }
    }
}
