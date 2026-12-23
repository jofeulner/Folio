import Foundation
import Testing
@testable import FolioCore

struct PageVersionTests {
    @Test func listsEarlierStatesNewestFirst() async throws {
        let folder = try TemporaryFolder(), store = folder.store()
        let workspaceID = try await store.open().workspaceID
        var loaded = try await store.create(Page(title: "Eins"))
        let id = loaded.page.id
        #expect(try await store.versions(of: id).isEmpty)
        for title in ["Zwei", "Drei"] {
            loaded.page.title = title
            guard case .saved(let saved) = try await store.save(loaded.page, basedOn: loaded.fingerprint) else { Issue.record("Konflikt"); return }
            loaded = saved
            try await Task.sleep(for: .milliseconds(5))
        }
        let directory = folder.backups.appending(path: "\(workspaceID.uuidString)/\(id.uuidString)")
        try Data("fremd".utf8).write(to: directory.appending(path: "notiz.json"))

        let versions = try await store.versions(of: id)
        #expect(versions.count == 2 && versions[0].date > versions[1].date)
        #expect(abs(versions[0].date.timeIntervalSinceNow) < 60)
        #expect(try await store.page(at: versions[0], of: id).title == "Zwei")
        #expect(try await store.page(at: versions[1], of: id).title == "Eins")
        #expect(try await store.versions(of: UUID()).isEmpty)
        // A version only belongs to its own page.
        await #expect(throws: (any Error).self) { try await store.page(at: versions[0], of: UUID()) }
    }

    @Test func dateComesFromTheFileName() throws {
        let version = try #require(PageVersion(fileName: "20251221-120000500-1a2b3c4d.json"))
        #expect(version.date == Date(timeIntervalSince1970: 1_766_318_400.5))
        for name in ["../20251221-120000500-1a2b3c4d.json", "20251399-120000500-1a2b3c4d.json", "notiz.json", ""] {
            #expect(PageVersion(fileName: name) == nil)
        }
    }

    @Test func condensingKeepsTheNewestOfEveryPeriod() throws {
        let versions = try ["121500000", "120900000", "120100000", "115900000"].map { try #require(PageVersion(fileName: "20251221-\($0)-1a2b3c4d.json")) }
        #expect(PageVersion.condensed(versions) == [versions[0], versions[1], versions[3]])
    }

    @Test func damagedVersionIsReported() async throws {
        let folder = try TemporaryFolder(), store = folder.store()
        let workspaceID = try await store.open().workspaceID, id = UUID()
        let directory = folder.backups.appending(path: "\(workspaceID.uuidString)/\(id.uuidString)"), name = "20251221-120000500-1a2b3c4d.json"
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data("kaputt".utf8).write(to: directory.appending(path: name))
        let version = try #require(try await store.versions(of: id).first)
        await #expect(throws: PageFormatError.invalidJSON) { try await store.page(at: version, of: id) }
    }
}
