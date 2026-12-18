import Foundation
@testable import LighthouseCore
import Testing

struct ClipboardStoreTests {
    @Test func addsDeduplicatesAndOrdersNewestFirst() throws {
        let store = try ClipboardStore(path: ":memory:")
        let t0 = Date(timeIntervalSince1970: 1_000)
        store.add("first", sourceBundleID: "com.a", sourceName: "A", date: t0)
        store.add("second", sourceBundleID: nil, sourceName: nil, date: t0.addingTimeInterval(10))
        store.add("first", sourceBundleID: "com.b", sourceName: "B", date: t0.addingTimeInterval(20))
        let items = store.items()
        #expect(items.map(\.text) == ["first", "second"])
        #expect(items.first?.sourceName == "B")
        #expect(store.count == 2)
    }

    @Test func searchMatchesAllWordsAndEscapesWildcards() throws {
        let store = try ClipboardStore(path: ":memory:")
        store.add("git push origin main", sourceBundleID: nil, sourceName: nil)
        store.add("100% done", sourceBundleID: nil, sourceName: nil)
        store.add("1000 done", sourceBundleID: nil, sourceName: nil)
        store.add("Türkçe metin", sourceBundleID: nil, sourceName: nil)
        #expect(store.items(matching: "PUSH main").map(\.text) == ["git push origin main"])
        #expect(store.items(matching: "100%").map(\.text) == ["100% done"])
        #expect(store.items(matching: "türkçe").map(\.text) == ["Türkçe metin"])
    }

    @Test func purgesOldItemsAndDeletes() throws {
        let store = try ClipboardStore(path: ":memory:")
        let now = Date()
        store.add("old", sourceBundleID: nil, sourceName: nil, date: now.addingTimeInterval(-91 * 86_400))
        store.add("new", sourceBundleID: nil, sourceName: nil, date: now)
        #expect(store.purge(olderThan: now.addingTimeInterval(-90 * 86_400)) == 1)
        let remaining = store.items()
        #expect(remaining.map(\.text) == ["new"])
        store.delete(id: remaining[0].id)
        #expect(store.count == 0)
    }

    @Test func deletesRecentItems() throws {
        let store = try ClipboardStore(path: ":memory:")
        let now = Date()
        store.add("an hour ago", sourceBundleID: nil, sourceName: nil, date: now.addingTimeInterval(-3_600))
        store.add("4 minutes ago", sourceBundleID: nil, sourceName: nil, date: now.addingTimeInterval(-240))
        store.add("just now", sourceBundleID: nil, sourceName: nil, date: now)
        #expect(store.delete(since: now.addingTimeInterval(-60)) == 1)
        #expect(store.delete(since: now.addingTimeInterval(-300)) == 1)
        #expect(store.items().map(\.text) == ["an hour ago"])
    }

    @Test func persistsToDisk() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString)/clip.sqlite")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        try ClipboardStore(path: url.path).add("kept", sourceBundleID: nil, sourceName: nil)
        #expect(try ClipboardStore(path: url.path).items().map(\.text) == ["kept"])
    }
}

struct ClipboardFilterTests {
    let config = LighthouseConfig.Clipboard()

    @Test func recordsPlainText() {
        #expect(ClipboardFilter.shouldRecord(
            text: "hello", types: ["public.utf8-plain-text"], sourceBundleID: "com.apple.Safari", config: config
        ))
    }

    @Test func skipsConcealedAndTransient() {
        for marker in ["org.nspasteboard.ConcealedType", "org.nspasteboard.TransientType", "com.agilebits.onepassword"] {
            #expect(!ClipboardFilter.shouldRecord(
                text: "secret", types: ["public.utf8-plain-text", marker], sourceBundleID: nil, config: config
            ))
        }
    }

    @Test func skipsIgnoredAppsWithWildcards() {
        #expect(!ClipboardFilter.shouldRecord(text: "pw", types: [], sourceBundleID: "com.1password.1password", config: config))
        #expect(!ClipboardFilter.shouldRecord(text: "pw", types: [], sourceBundleID: "com.agilebits.onepassword7", config: config))
        #expect(!ClipboardFilter.shouldRecord(text: "pw", types: [], sourceBundleID: "com.apple.keychainaccess", config: config))
    }

    @Test func skipsFilesEmptyAndOversizedText() {
        #expect(!ClipboardFilter.shouldRecord(text: "a.txt", types: ["public.file-url"], sourceBundleID: nil, config: config))
        #expect(!ClipboardFilter.shouldRecord(text: " \n ", types: [], sourceBundleID: nil, config: config))
        #expect(!ClipboardFilter.shouldRecord(text: nil, types: ["public.png"], sourceBundleID: nil, config: config))
        var small = config
        small.maxItemLength = 3
        #expect(!ClipboardFilter.shouldRecord(text: "four", types: [], sourceBundleID: nil, config: small))
        var disabled = config
        disabled.enabled = false
        #expect(!ClipboardFilter.shouldRecord(text: "hi", types: [], sourceBundleID: nil, config: disabled))
    }
}

struct SnippetTests {
    let date = Date(timeIntervalSince1970: 1_797_602_700) // 2026-12-18 14:05 UTC
    let utc = TimeZone(identifier: "UTC")!

    @Test func rendersPlaceholders() {
        let output = SnippetRenderer.render(
            "{date} {time} {datetime} {date:dd.MM.yyyy} [{clipboard}] {unknown}",
            now: date, clipboard: "clip", locale: Locale(identifier: "en_US_POSIX"), timeZone: utc
        )
        #expect(output.text == "2026-12-18 14:05 2026-12-18 14:05 18.12.2026 [clip] {unknown}")
        #expect(output.cursorOffset == 0)
    }

    @Test func cursorOffsetCountsCharactersAfterIt() {
        let output = SnippetRenderer.render("<b>{cursor}</b>")
        #expect(output.text == "<b></b>")
        #expect(output.cursorOffset == 4)
    }

    @Test func bufferMatchesLongestTrigger() {
        var buffer = TypedBuffer(capacity: 8)
        buffer.append("hi ;da")
        #expect(buffer.match([";date", ";d"]) == nil)
        buffer.append("te")
        #expect(buffer.match([";date", "te", ""]) == ";date")
        buffer.deleteBackward()
        #expect(buffer.text == "hi ;dat".suffix(8).description)
        buffer.append("éééééééééé")
        #expect(buffer.text.count == 8)
        buffer.reset()
        #expect(buffer.text.isEmpty)
    }
}

struct EmojiTests {
    @Test func catalogHasCommonEmojiAndFlags() {
        let all = Set(EmojiCatalog.all.map(\.emoji))
        #expect(all.contains("😀"))
        #expect(all.contains("❤️"))
        #expect(all.contains("🇹🇷"))
        #expect(!all.contains("🏻")) // skin tone modifier
        #expect(EmojiCatalog.all.count > 1_200)
    }

    @Test func searchUsesNamesAndAliases() {
        #expect(EmojiCatalog.search("joy").first?.entry.emoji == "😂")
        #expect(EmojiCatalog.search("thumbs up").first?.entry.emoji == "👍")
        #expect(EmojiCatalog.search("+1").first?.entry.emoji == "👍")
        #expect(EmojiCatalog.search("turkiye").contains { $0.entry.emoji == "🇹🇷" })
    }

    @Test func extensionPutsRecentFirst() {
        let usage = UsageStore(url: nil)
        let emoji = EmojiExtension(config: LighthouseConfig.Emoji(), usage: usage)
        usage.record("emoji:🚀")
        #expect(emoji.results(for: "", context: SearchContext(scoped: true)).first?.title.lowercased() == "rocket")
    }
}

struct ScriptTests {
    @Test func parsesAlfredJSON() {
        let output = #"""
        {"items": [
          {"uid": "1", "title": "One", "subtitle": "first", "arg": "a1", "icon": {"type": "fileicon", "path": "/Applications"}},
          {"title": "Two", "arg": ["x", "y"], "valid": false, "autocomplete": "two"},
          {"title": "Three", "arg": 3}
        ]}
        """#
        let items = ScriptFilterParser.parse(output)
        #expect(items.map(\.title) == ["One", "Two", "Three"])
        #expect(items[0].icon?.type == "fileicon")
        #expect(items[1].arg == "x\ny")
        #expect(items[1].valid == false)
        #expect(items[2].arg == "3")
    }

    @Test func parsesPlainLines() {
        let items = ScriptFilterParser.parse("alpha\n\n beta \n")
        #expect(items.map(\.title) == ["alpha", "beta"])
        #expect(items.map(\.arg) == ["alpha", "beta"])
    }

    @Test func runnerPassesQueryAndReportsFailures() {
        let ok = ScriptRunner.run(#"echo "[$1] [$LH_QUERY]""#, arguments: ["hi there"], environment: ["LH_QUERY": "hi there"])
        #expect(ok.succeeded)
        #expect(ok.stdout == "[hi there] [hi there]\n")
        let failed = ScriptRunner.run("echo oops >&2; exit 3")
        #expect(failed.status == 3)
        #expect(failed.stderr == "oops\n")
        let slow = ScriptRunner.run("sleep 5", timeout: 0.2)
        #expect(slow.timedOut)
    }

    @Test func listScriptProducesItems() {
        let command = LighthouseConfig.ScriptCommand(
            id: "t", keyword: "t", title: "Test", command: #"printf '%s\n' "$1-a" "$1-b""#, action: .copy
        )
        let results = ScriptExtension(command: command, workingDirectory: nil)
            .results(for: "q", context: SearchContext(scoped: true))
        #expect(results.map(\.title) == ["q-a", "q-b"])
        if case let .copy(text) = results.first?.action {
            #expect(text == "q-a")
        } else {
            Issue.record("expected copy")
        }
    }

    @Test func runScriptTaskReturnsOutputAction() {
        let command = LighthouseConfig.ScriptCommand(
            id: "u", keyword: "u", title: "Upper", command: #"printf '%s' "$1" | tr a-z A-Z"#, mode: .run, output: .copy
        )
        let results = ScriptExtension(command: command, workingDirectory: nil)
            .results(for: "abc", context: SearchContext(scoped: true))
        guard case let .task(_, work) = results.first?.action, case let .copy(text)? = work() else {
            Issue.record("expected a task that copies")
            return
        }
        #expect(text == "ABC")
    }
}
