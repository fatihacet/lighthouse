import Foundation
@testable import LighthouseCore
import Testing

struct SystemSettingsTests {
    private func settings(installed: Set<String>? = nil) -> SystemSettingsExtension {
        let all = Set(SystemSettingsExtension.allPanes.map(\.extensionID))
        return SystemSettingsExtension(usage: UsageStore(url: nil), installed: installed ?? all)
    }

    @Test func findsPrivacyAndSecurity() throws {
        let results = settings().results(for: "privacy", context: SearchContext(scoped: false))
        let first = try #require(results.first)
        #expect(first.title == "Privacy & Security")
        #expect(first.subtitle == "System Settings")
        guard case let .open(url) = first.action else { Issue.record("expected open"); return }
        #expect(url.absoluteString == "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension")
    }

    @Test func matchesKeywordsAndSections() throws {
        let dark = settings().results(for: "dark mode", context: SearchContext(scoped: false))
        #expect(dark.first?.title == "Appearance")
        let disk = try #require(settings().results(for: "full disk", context: SearchContext(scoped: false)).first)
        #expect(disk.subtitle == "System Settings › Privacy & Security")
        guard case let .open(url) = disk.action else { Issue.record("expected open"); return }
        #expect(url.query == "Privacy_AllFiles")
    }

    @Test func hidesPanesThatAreNotInstalled() {
        let ext = settings(installed: ["com.apple.wifi-settings-extension"])
        #expect(ext.panes.map(\.title) == ["Wi-Fi"])
        #expect(ext.results(for: "battery", context: SearchContext(scoped: false)).isEmpty)
    }

    @Test func listsEverythingOnlyWhenScoped() {
        #expect(settings().results(for: "", context: SearchContext(scoped: false)).isEmpty)
        #expect(settings().results(for: "", context: SearchContext(scoped: true)).count == SystemSettingsExtension.allPanes.count)
    }

    @Test func appsWinTiesAgainstPanes() throws {
        let config = LighthouseConfig()
        let registry = ExtensionRegistry(extensions: [
            ApplicationsExtension(config: config.applications, usage: UsageStore(url: nil)),
            settings(),
        ])
        let results = registry.search("passwords")
        let apps = results.filter { $0.extensionID == "applications" }
        if apps.contains(where: { $0.title == "Passwords" }) {
            #expect(results.first?.extensionID == "applications")
        }
        #expect(results.contains { $0.extensionID == "settings" && $0.title == "Passwords" })
    }

    @Test func realSystemHasTheMainPanes() {
        let installed = SystemSettingsExtension.installedExtensionIDs()
        #expect(installed.contains("com.apple.settings.PrivacySecurity.extension"))
        #expect(installed.contains("com.apple.Keyboard-Settings.extension"))
    }
}
