import Foundation

extension Page {
    /// Picture for a card: the cover, otherwise the first image in the text.
    public var previewImage: PageCover? {
        cover ?? blocks.lazy.filter { $0.kind == .image }.compactMap(\.asset).first.map(PageCover.init(asset:))
    }
}
