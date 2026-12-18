import Carbon.HIToolbox
import Foundation
@testable import LighthouseCore
import Testing

struct ConfigTests {
    @Test func defaultFileMatchesBuiltInDefaults() throws {
        let decoded = try ConfigLoader.decode(Data(ConfigLoader.defaultJSON.utf8))
        #expect(decoded == LighthouseConfig())
    }

    @Test func emptyObjectUsesDefaults() throws {
        #expect(try ConfigLoader.decode(Data("{}".utf8)) == LighthouseConfig())
    }

    @Test func partialSectionsKeepOtherDefaults() throws {
        let config = try ConfigLoader.decode(Data(#"{"clipboard": {"retentionDays": 30}}"#.utf8))
        #expect(config.clipboard.retentionDays == 30)
        #expect(config.clipboard.keyword == "clip")
        #expect(config.clipboard.ignoredApps == LighthouseConfig.Clipboard().ignoredApps)
    }

    @Test func acceptsCommentsAndTrailingCommas() throws {
        let json = """
        {
          // my snippets
          "snippets": { "items": [ { "trigger": ";hi", "expansion": "Hello" }, ] },
        }
        """
        let config = try ConfigLoader.decode(Data(json.utf8))
        #expect(config.snippets.items == [LighthouseConfig.Snippet(trigger: ";hi", expansion: "Hello")])
    }

    @Test func quicklinkAndScriptIDsDefaultToKeyword() throws {
        let json = #"""
        { "quicklinks": [ { "keyword": "yt", "url": "https://youtube.com/results?search_query={query}" } ],
          "scripts": [ { "keyword": "ip", "command": "ipconfig getifaddr en0", "mode": "run", "output": "copy" } ] }
        """#
        let config = try ConfigLoader.decode(Data(json.utf8))
        #expect(config.quicklinks.first?.id == "yt")
        #expect(config.quicklinks.first?.title == "yt")
        #expect(config.scripts.first?.id == "ip")
        #expect(config.scripts.first?.mode == .run)
        #expect(config.scripts.first?.output == .copy)
    }

    @Test func wrongTypeIsReportedWithItsPath() {
        #expect(throws: DecodingError.self) {
            try ConfigLoader.decode(Data(#"{"clipboard": {"retentionDays": "ninety"}}"#.utf8))
        }
        do {
            _ = try ConfigLoader.decode(Data(#"{"clipboard": {"retentionDays": "ninety"}}"#.utf8))
        } catch {
            #expect(ConfigLoader.describe(error).hasPrefix("clipboard.retentionDays"))
        }
    }

    @Test func invalidEnumValueFails() {
        #expect(throws: DecodingError.self) {
            try ConfigLoader.decode(Data(#"{"emoji": {"insertMethod": "teleport"}}"#.utf8))
        }
    }

    @Test func loadWritesDefaultFileWhenMissing() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString).appendingPathComponent("config.json")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let config = try ConfigLoader.load(from: url)
        #expect(config == LighthouseConfig())
        #expect(FileManager.default.fileExists(atPath: url.path))
    }
}

struct HotKeySpecTests {
    @Test func parsesModifiersAndKeys() throws {
        let spec = try #require(try HotKeySpec.parse("cmd+shift+v"))
        #expect(spec.keyCode == UInt32(kVK_ANSI_V))
        #expect(spec.modifiers == UInt32(cmdKey | shiftKey))
        #expect(spec.displayString == "⇧⌘V")
    }

    @Test func acceptsAliasesAndSpaces() throws {
        let spec = try #require(try HotKeySpec.parse(" Ctrl + Command + Space "))
        #expect(spec.keyCode == UInt32(kVK_Space))
        #expect(spec.modifiers == UInt32(cmdKey | controlKey))
        #expect(spec.displayString == "⌃⌘Space")
    }

    @Test func emptyDisables() throws {
        #expect(try HotKeySpec.parse("") == nil)
    }

    @Test func functionKeysNeedNoModifier() throws {
        #expect(try HotKeySpec.parse("f13")?.keyCode == UInt32(kVK_F13))
    }

    @Test func rejectsBadInput() {
        #expect(throws: HotKeySpec.ParseError.unknownModifier("hyper")) { try HotKeySpec.parse("hyper+a") }
        #expect(throws: HotKeySpec.ParseError.unknownKey("foo")) { try HotKeySpec.parse("cmd+foo") }
        #expect(throws: HotKeySpec.ParseError.missingModifier) { try HotKeySpec.parse("v") }
        #expect(throws: HotKeySpec.ParseError.missingKey) { try HotKeySpec.parse("cmd+shift") }
    }

    @Test func menuKeyEquivalents() throws {
        #expect(try HotKeySpec.parse("cmd+space")?.menuKeyEquivalent == " ")
        #expect(try HotKeySpec.parse("cmd+shift+v")?.menuKeyEquivalent == "v")
        #expect(try HotKeySpec.parse("f5")?.menuKeyEquivalent == "\u{F708}")
    }
}
