import Foundation
@testable import LighthouseCore
import Testing

struct FuzzyMatcherTests {
    @Test func ranksMatchKinds() throws {
        let exact = try #require(FuzzyMatcher.score("safari", "Safari"))
        let prefix = try #require(FuzzyMatcher.score("saf", "Safari"))
        let initials = try #require(FuzzyMatcher.score("vsc", "Visual Studio Code"))
        let wordPrefix = try #require(FuzzyMatcher.score("studio", "Visual Studio Code"))
        let substring = try #require(FuzzyMatcher.score("tudi", "Visual Studio Code"))
        let scattered = try #require(FuzzyMatcher.score("vsde", "Visual Studio Code"))
        #expect(exact > prefix)
        #expect(prefix > initials)
        #expect(initials > wordPrefix)
        #expect(wordPrefix > substring)
        #expect(substring > scattered)
    }

    @Test func ignoresCaseAndDiacritics() {
        #expect(FuzzyMatcher.score("SISTEM AYAR", "Sistem Ayarları") != nil)
        #expect(FuzzyMatcher.score("muzik", "Müzik") == 1000)
    }

    @Test func splitsCamelCase() {
        #expect(FuzzyMatcher.splitWords("iTerm2 Nightly") == ["i", "term2", "nightly"])
        #expect(FuzzyMatcher.score("term", "iTerm") != nil)
    }

    @Test func multiWordQueryMatchesWordPrefixes() {
        #expect(FuzzyMatcher.score("sys set", "System Settings") == 700)
    }

    @Test func noMatch() {
        #expect(FuzzyMatcher.score("xyz", "Safari") == nil)
        #expect(FuzzyMatcher.score("ifarAs", "Safari") == nil)
    }
}

struct ApplicationsExtensionTests {
    /// Builds fake .app bundles in a temporary folder.
    private func makeApps(_ names: [String: String]) throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        for (name, bundleID) in names {
            let contents = root.appendingPathComponent("\(name).app/Contents")
            try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
            let plist: NSDictionary = ["CFBundleIdentifier": bundleID, "CFBundleName": name]
            plist.write(to: contents.appendingPathComponent("Info.plist"), atomically: true)
        }
        return root
    }

    @Test func findsRanksAndLearns() throws {
        let root = try makeApps([
            "Slack": "com.tinyspeck.slackmacgap", "Safari": "com.apple.Safari", "Sublime Text": "com.sublimetext.4",
            "Hidden": "com.example.hidden",
        ])
        let nested = root.appendingPathComponent("Utilities")
        try FileManager.default.createDirectory(at: nested.appendingPathComponent("Terminal.app/Contents"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        var config = LighthouseConfig.Applications()
        config.searchPaths = [root.path]
        config.exclude = ["com.example.hidden"]
        let usage = UsageStore(url: nil)
        let apps = ApplicationsExtension(config: config, usage: usage, scanNow: false)
        apps.rescanNow()

        #expect(Set(apps.allApps.map(\.displayName)) == ["Slack", "Safari", "Sublime Text", "Terminal"])

        let context = SearchContext(scoped: false)
        #expect(apps.results(for: "saf", context: context).first?.title == "Safari")
        #expect(apps.results(for: "st", context: context).first?.title == "Sublime Text")

        // "s" prefers the shortest name; choosing Sublime Text a few times lifts it to the top.
        #expect(apps.results(for: "s", context: context).first?.title == "Slack")
        let sublime = try #require(apps.results(for: "s", context: context).first { $0.title == "Sublime Text" })
        for _ in 0..<4 { sublime.onPerform?() }
        #expect(apps.results(for: "s", context: context).first?.title == "Sublime Text")
    }
}

struct RegistryTests {
    private func registry() -> ExtensionRegistry {
        var config = LighthouseConfig()
        config.applications.searchPaths = []
        let store = try! ClipboardStore(path: ":memory:")
        store.add("hello world", sourceBundleID: nil, sourceName: nil)
        return ExtensionRegistry.make(config: config, usage: UsageStore(url: nil), clipboardStore: store, configDirectory: nil)
    }

    @Test func keywordScopesToExtension() {
        let results = registry().search("clip hello")
        #expect(results.map(\.title) == ["hello world"])
        #expect(results.first?.extensionID == "clipboard")
    }

    @Test func scopeIgnoresKeywords() {
        let results = registry().search("", scope: "clipboard")
        #expect(results.count == 1)
    }

    @Test func rootSearchOffersExtensionEntries() {
        let results = registry().search("emoji")
        #expect(results.first?.id == "entry:emoji")
        if case let .autocomplete(text) = results.first?.action {
            #expect(text == "emoji ")
        } else {
            Issue.record("expected autocomplete")
        }
    }

    @Test func fallbackWhenNothingMatches() {
        let results = registry().search("qwxzv")
        #expect(results.count == 1)
        if case let .open(url) = results.first?.action {
            #expect(url.absoluteString == "https://www.google.com/search?q=qwxzv")
        } else {
            Issue.record("expected open")
        }
    }

    @Test func quicklinkEncodesQuery() {
        let results = registry().search("g swift & ui")
        if case let .open(url) = results.first?.action {
            #expect(url.absoluteString == "https://www.google.com/search?q=swift%20%26%20ui")
        } else {
            Issue.record("expected open")
        }
    }

    @Test func emptyRootQueryShowsNothing() {
        #expect(registry().search("   ").isEmpty)
    }
}

struct RealApplicationsTests {
    /// Safari lives in a cryptex; /Applications/Safari.app is a hidden symlink to it.
    @Test func findsSafariAndSystemSettings() {
        let apps = ApplicationsExtension.scan(paths: LighthouseConfig.Applications().searchPaths, exclude: [])
        #expect(apps.contains { $0.bundleID == "com.apple.Safari" })
        #expect(apps.contains { $0.bundleID == "com.apple.systempreferences" })
        #expect(apps.contains { $0.bundleID == "com.apple.finder" })
    }
}
