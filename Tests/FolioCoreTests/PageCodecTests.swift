import Foundation
import Testing
@testable import FolioCore

private let sample = """
{
  "schemaVersion": 1,
  "id": "032DCA57-A293-4660-830C-E4769E18AD97",
  "parentID": null,
  "title": "Reise",
  "revision": "E8497CA3-519B-497E-98AB-A22EFAFD2256",
  "blocks": [
    {"id":"D65FF334-E018-476B-8BB3-8639F632E488","kind":"heading","text":"Abfahrt"},
    {"id":"A75805E2-B8CE-482B-B32B-33F9C03C0681","kind":"task","text":"Zug buchen","checked":false}
  ]
}
"""

private let sampleV2 = """
{
  "schemaVersion": 2,
  "id": "032DCA57-A293-4660-830C-E4769E18AD97",
  "parentID": null,
  "title": "Reise",
  "revision": "E8497CA3-519B-497E-98AB-A22EFAFD2256",
  "icon": "🚆",
  "cover": {"preset": "sunset"},
  "favorite": true,
  "position": 2.5,
  "trashedAt": "2026-12-21T10:00:00Z",
  "blocks": [
    {"id":"D65FF334-E018-476B-8BB3-8639F632E488","kind":"heading1","text":"Abfahrt","color":"blue"},
    {"id":"A75805E2-B8CE-482B-B32B-33F9C03C0681","kind":"task","text":"Zug buchen","checked":false,
     "marks":[{"start":0,"length":3,"style":"bold"},{"start":4,"length":6,"style":"link","value":"https://example.org"}]},
    {"id":"5B0C1F0E-6B5B-4C52-9F0E-0D6E3C0B7A11","kind":"toggle","text":"Mehr","indent":1,"collapsed":true}
  ]
}
"""

struct PageCodecTests {
    @Test func versionTwoRoundTripsWithoutLoss() throws {
        let page = try PageCodec.decode(Data(sampleV2.utf8))
        #expect(page.blocks[1].content.covers(0..<3, with: .bold))
        #expect(page.blocks[2].isCollapsed && page.blocks[2].indent == 1)
        let encoded = try PageCodec.encode(page)
        #expect(try PageCodec.decode(encoded) == page)
        let original = try #require(JSONSerialization.jsonObject(with: Data(sampleV2.utf8)) as? NSDictionary)
        let again = try #require(JSONSerialization.jsonObject(with: encoded) as? NSDictionary)
        #expect(original == again)
    }

    @Test(arguments: [
        ("\"length\":3", "\"length\":300"), ("\"color\":\"blue\"", "\"color\":\"mauve\""),
        ("\"collapsed\":true", "\"asset\":\"../../geheim\""), ("\"start\":0", "\"start\":0,\"neu\":1"),
        ("\"preset\": \"sunset\"", "\"asset\": \"../x\""), ("\"start\":4,\"length\":6", "\"start\":4,\"length\":9223372036854775807"),
    ])
    func rejectsInvalidVersionTwo(old: String, new: String) {
        let text = sampleV2.replacingOccurrences(of: old, with: new)
        #expect(text != sampleV2)
        #expect(throws: PageFormatError.self) { try PageCodec.decode(Data(text.utf8)) }
    }

    @Test func adoptsVersionOne() throws {
        let page = try PageCodec.decode(Data(sample.utf8))
        #expect(page.title == "Reise")
        #expect(page.parentID == nil)
        #expect(page.blocks.map(\.kind) == [.heading2, .task])
        #expect(page.blocks[1].checked == false)

        #expect(page.schemaVersion == 2)
        #expect(try PageCodec.decode(PageCodec.encode(page)) == page)
    }

    @Test func unicodeAndEmptyBlocksRoundTrip() throws {
        let page = Page(title: "Größe 👩‍👩‍👧 “Zitat”", blocks: [
            Block(kind: .paragraph, text: ""),
            Block(kind: .paragraph, text: "Äpfel\nÜber/Straße\\ \u{2028}日本語"),
            Block(kind: .task, text: "", checked: true),
        ])
        #expect(try PageCodec.decode(PageCodec.encode(page)) == page)
    }

    @Test func rejectsUnknownVersion() {
        let text = sample.replacingOccurrences(of: "\"schemaVersion\": 1", with: "\"schemaVersion\": 99")
        #expect(throws: PageFormatError.unsupportedSchemaVersion(99)) { try PageCodec.decode(Data(text.utf8)) }
    }

    @Test func rejectsUnknownKind() {
        let text = sample.replacingOccurrences(of: "\"heading\"", with: "\"table\"")
        #expect(throws: PageFormatError.unknownBlockKind("table")) { try PageCodec.decode(Data(text.utf8)) }
    }

    @Test func rejectsUnknownFields() {
        let text = sample.replacingOccurrences(of: "\"title\"", with: "\"icon\": \"x\", \"title\"")
        #expect(throws: PageFormatError.unknownFields(["icon"])) { try PageCodec.decode(Data(text.utf8)) }
    }

    @Test(arguments: [
        "", "{", "[]",
        sample.replacingOccurrences(of: "032DCA57-A293-4660-830C-E4769E18AD97", with: "keine-id"),
        sample.replacingOccurrences(of: ",\"checked\":false", with: ""),
        sample.replacingOccurrences(of: "A75805E2-B8CE-482B-B32B-33F9C03C0681", with: "D65FF334-E018-476B-8BB3-8639F632E488"),
    ])
    func rejectsInvalidContent(text: String) {
        #expect(throws: PageFormatError.self) { try PageCodec.decode(Data(text.utf8)) }
    }

    @Test func rejectsExtremeIndent() throws {
        var page = Page(blocks: [Block(text: "a"), Block(text: "b")])
        page.blocks[1].indent = Int.max
        let data = try PageCodec.encode(page)
        #expect(throws: PageFormatError.invalidValue("indent")) { try PageCodec.decode(data) }
    }
}
