import Foundation

/// Runs script-extension commands with /bin/zsh.
public enum ScriptRunner {
    public struct Result: Equatable {
        public let status: Int32
        public let stdout: String
        public let stderr: String
        public let timedOut: Bool

        public var succeeded: Bool { status == 0 && !timedOut }
    }

    /// Runs `command` with `arguments` as `$1…`. GUI apps start with a minimal PATH, so Homebrew's
    /// folders are added in front. `isCancelled` is polled so a superseded search can stop early.
    public static func run(
        _ command: String,
        arguments: [String] = [],
        environment extra: [String: String] = [:],
        workingDirectory: URL? = nil,
        timeout: TimeInterval = 10,
        isCancelled: @escaping () -> Bool = { false }
    ) -> Result {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/zsh")
        process.arguments = ["-c", command, "lighthouse"] + arguments
        var environment = ProcessInfo.processInfo.environment
        let path = environment["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"
        environment["PATH"] = "/opt/homebrew/bin:/usr/local/bin:\(Paths.home.path)/.local/bin:" + path
        environment.merge(extra) { _, new in new }
        process.environment = environment
        if let workingDirectory { process.currentDirectoryURL = workingDirectory }

        let stdout = Pipe()
        let stderr = Pipe()
        process.standardOutput = stdout
        process.standardError = stderr
        process.standardInput = FileHandle.nullDevice

        do {
            try process.run()
        } catch {
            return Result(status: -1, stdout: "", stderr: error.localizedDescription, timedOut: false)
        }

        // Drain both pipes concurrently so a chatty command can't fill one and block.
        var outData = Data()
        var errData = Data()
        let group = DispatchGroup()
        group.enter()
        DispatchQueue.global().async {
            outData = stdout.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }
        group.enter()
        DispatchQueue.global().async {
            errData = stderr.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }

        let deadline = Date().addingTimeInterval(timeout)
        var timedOut = false
        while process.isRunning {
            if Date() > deadline { timedOut = true }
            if timedOut || isCancelled() {
                process.terminate()
                break
            }
            Thread.sleep(forTimeInterval: 0.01)
        }
        process.waitUntilExit()
        // A background child that inherited the pipes could keep them open; don't wait forever.
        _ = group.wait(timeout: .now() + 1)

        return Result(
            status: process.terminationStatus,
            stdout: String(decoding: outData, as: UTF8.self),
            stderr: String(decoding: errData, as: UTF8.self),
            timedOut: timedOut
        )
    }
}

/// One result printed by a list-mode script. The JSON shape follows Alfred's Script Filter
/// format, so many existing Alfred scripts work unchanged:
/// `{"items": [{"title": "…", "subtitle": "…", "arg": "…", "icon": {"path": "…"}}]}`.
public struct ScriptFilterItem: Equatable, Decodable {
    public struct Icon: Equatable, Decodable {
        public var path: String?
        /// "fileicon" shows the icon of the file at `path`, as in Alfred.
        public var type: String?
    }

    public struct Text: Equatable, Decodable {
        public var copy: String?
    }

    public var uid: String?
    public var title: String
    public var subtitle: String?
    public var arg: String?
    public var icon: Icon?
    /// false: choosing the item autocompletes instead of acting, as in Alfred.
    public var valid: Bool?
    public var autocomplete: String?
    public var text: Text?

    public init(title: String, subtitle: String? = nil, arg: String? = nil) {
        self.title = title
        self.subtitle = subtitle
        self.arg = arg
    }

    enum CodingKeys: String, CodingKey { case uid, title, subtitle, arg, icon, valid, autocomplete, text }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        uid = try c.decodeIfPresent(String.self, forKey: .uid)
        title = try c.decode(String.self, forKey: .title)
        subtitle = try c.decodeIfPresent(String.self, forKey: .subtitle)
        // Alfred allows arg to be a string, a number or an array of strings.
        if let string = try? c.decodeIfPresent(String.self, forKey: .arg) {
            arg = string
        } else if let number = try? c.decodeIfPresent(Double.self, forKey: .arg) {
            arg = number.rounded() == number ? String(Int(number)) : String(number)
        } else if let array = try? c.decodeIfPresent([String].self, forKey: .arg) {
            arg = array.joined(separator: "\n")
        }
        icon = try? c.decodeIfPresent(Icon.self, forKey: .icon)
        valid = try? c.decodeIfPresent(Bool.self, forKey: .valid)
        autocomplete = try c.decodeIfPresent(String.self, forKey: .autocomplete)
        text = try? c.decodeIfPresent(Text.self, forKey: .text)
    }
}

public enum ScriptFilterParser {
    private struct Envelope: Decodable {
        let items: [ScriptFilterItem]
    }

    /// Accepts `{"items": […]}`, a bare JSON array, or plain text with one result per line.
    public static func parse(_ output: String) -> [ScriptFilterItem] {
        let trimmed = output.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return [] }
        let data = Data(trimmed.utf8)
        if trimmed.hasPrefix("{"), let envelope = try? JSONDecoder().decode(Envelope.self, from: data) {
            return envelope.items
        }
        if trimmed.hasPrefix("["), let items = try? JSONDecoder().decode([ScriptFilterItem].self, from: data) {
            return items
        }
        return trimmed.split(whereSeparator: \.isNewline)
            .map { String($0).trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .map { ScriptFilterItem(title: $0, arg: $0) }
    }
}
