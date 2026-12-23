import Foundation

extension Bundle {
    /// Texts and icon. The Swift package puts them into a bundle of their own, the Xcode project into the app itself.
    static var resources: Bundle {
        #if SWIFT_PACKAGE
        .module
        #else
        .main
        #endif
    }
}
