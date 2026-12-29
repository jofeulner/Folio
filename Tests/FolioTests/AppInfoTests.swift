import AppKit
import Foundation
import Testing
@testable import Folio

@MainActor
struct AppInfoTests {
    @Test func aboutPanelNamesVersionLicenseAndRepository() throws {
        let options = AppInfo.aboutOptions(info: ["CFBundleShortVersionString": "1.2.3", "CFBundleVersion": "45"])
        #expect(options[.applicationVersion] as? String == "1.2.3" && options[.version] as? String == "45")
        #expect(options[AppInfo.copyrightKey] as? String == AppInfo.copyright)
        let credits = try #require(options[.credits] as? NSAttributedString)
        #expect(credits.string.contains("PolyForm Noncommercial"))
        var links: [URL] = []
        credits.enumerateAttribute(.link, in: NSRange(location: 0, length: credits.length)) { value, _, _ in
            if let url = value as? URL { links.append(url) }
        }
        #expect(links == [AppInfo.licenseURL, AppInfo.repositoryURL])
    }

    @Test func versionIsNotInventedWithoutAnAppBundle() {
        let options = AppInfo.aboutOptions(info: [:])
        #expect(options[.applicationVersion] as? String == L("Entwicklungsversion") && options[.version] as? String == "")
    }

    /// The Finder reads the copyright from Info.plist, the NOTICE file accompanies copies.
    @Test func copyrightIsTheSameEverywhere() throws {
        let project = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../..").standardizedFileURL
        let data = try Data(contentsOf: project.appending(path: "Support/Info.plist"))
        let info = try #require(try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
        #expect(info["NSHumanReadableCopyright"] as? String == AppInfo.copyright)
        let notice = try String(contentsOf: project.appending(path: "NOTICE"), encoding: .utf8)
        #expect(notice.contains("jofeulner") && notice.contains(AppInfo.repositoryURL.absoluteString))
    }
}
