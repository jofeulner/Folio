import Foundation

/// Meldet Änderungen anderer Programme und von iCloud am Workspace-Ordner.
final class WorkspacePresenter: NSObject, NSFilePresenter, Sendable {
    let presentedItemURL: URL?
    let presentedItemOperationQueue = OperationQueue()
    private let onChange: @Sendable () -> Void

    init(url: URL, onChange: @escaping @Sendable () -> Void) {
        presentedItemURL = url
        self.onChange = onChange
        super.init()
        presentedItemOperationQueue.maxConcurrentOperationCount = 1
    }

    func presentedItemDidChange() { onChange() }
    func presentedSubitemDidChange(at url: URL) { onChange() }
    func presentedSubitemDidAppear(at url: URL) { onChange() }
    func presentedSubitem(at oldURL: URL, didMoveTo newURL: URL) { onChange() }
    func presentedSubitem(at url: URL, didGain version: NSFileVersion) { onChange() }
    func presentedSubitem(at url: URL, didLose version: NSFileVersion) { onChange() }
    func presentedSubitem(at url: URL, didResolve version: NSFileVersion) { onChange() }
}
