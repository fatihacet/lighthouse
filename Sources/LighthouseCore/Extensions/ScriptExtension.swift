import Foundation

/// A shell command declared in the config (see `LighthouseConfig.ScriptCommand`).
/// list mode works like an Alfred Script Filter; run mode like a Raycast script command.
public final class ScriptExtension: LighthouseExtension {
    public let command: LighthouseConfig.ScriptCommand
    private let workingDirectory: URL?

    public var id: String { "script:\(command.id)" }
    public var name: String { command.title }
    public var keyword: String? { command.keyword.isEmpty ? nil : command.keyword }
    public var icon: ResultIcon { ResultIcon.fromConfig(command.icon, fallback: .symbol("terminal")) }
    public var placeholder: String { command.subtitle ?? command.title }
    public var entrySubtitle: String {
        command.subtitle ?? (command.mode == .run ? "Run \(command.command)" : "Type \"\(command.keyword) \" to search")
    }

    /// run mode: ↩ on the root search entry runs the command right away.
    public var entryAction: ResultAction? {
        command.mode == .run ? runAction(query: "") : nil
    }

    public init(command: LighthouseConfig.ScriptCommand, workingDirectory: URL?) {
        self.command = command
        self.workingDirectory = workingDirectory
    }

    public func results(for query: String, context: SearchContext) -> [ResultItem] {
        switch command.mode {
        case .run:
            let trimmed = query.trimmingCharacters(in: .whitespaces)
            return [ResultItem(
                id: id,
                title: trimmed.isEmpty ? command.title : "\(command.title) \"\(trimmed)\"",
                subtitle: command.subtitle ?? command.command,
                icon: icon,
                action: runAction(query: trimmed)
            )]
        case .list:
            return listResults(query: query, context: context)
        }
    }

    private func listResults(query: String, context: SearchContext) -> [ResultItem] {
        // Wait out fast typing before spawning a process.
        Thread.sleep(forTimeInterval: 0.12)
        if context.isCancelled() { return [] }
        let result = ScriptRunner.run(
            command.command, arguments: [query], environment: ["LH_QUERY": query],
            workingDirectory: workingDirectory, timeout: command.timeout, isCancelled: context.isCancelled
        )
        if context.isCancelled() { return [] }
        guard result.succeeded else {
            let reason = result.timedOut ? "timed out after \(Int(command.timeout))s" : "exited with \(result.status)"
            return [ResultItem(
                id: "\(id):error",
                title: "\(command.title) failed: \(reason)",
                subtitle: TextFormatting.singleLine(result.stderr, limit: 200),
                icon: .symbol("exclamationmark.triangle"),
                action: .copy(result.stderr)
            )]
        }
        return ScriptFilterParser.parse(result.stdout).enumerated().map { index, item in
            let arg = item.arg ?? item.title
            let completion = item.autocomplete.map { "\(command.keyword) \($0)" }
            let action: ResultAction = item.valid == false
                ? .autocomplete(completion ?? "\(command.keyword) \(item.title)")
                : itemAction(arg)
            return ResultItem(
                id: "\(id):\(item.uid ?? String(index))",
                title: item.title,
                subtitle: item.subtitle,
                icon: itemIcon(item.icon),
                action: action,
                alternateAction: .copy(item.text?.copy ?? arg),
                autocompletion: completion
            )
        }
    }

    private func itemAction(_ arg: String) -> ResultAction {
        switch command.action {
        case .open:
            if let url = URL(string: arg), url.scheme != nil { return .open(url) }
            return .open(URL(fileURLWithPath: Paths.expandTilde(arg)))
        case .copy: return .copy(arg)
        case .paste: return .paste(arg)
        case .type: return .insert(InsertRequest(text: arg, method: .type))
        case .run:
            return task(command.runCommand ?? command.command, argument: arg)
        }
    }

    private func runAction(query: String) -> ResultAction {
        task(command.command, argument: query)
    }

    /// Runs a command in the background and turns its output into the configured action.
    private func task(_ commandLine: String, argument: String) -> ResultAction {
        let output = command.output
        let title = command.title
        let directory = workingDirectory
        let timeout = command.timeout
        return .task(label: "Run") {
            let result = ScriptRunner.run(
                commandLine, arguments: [argument], environment: ["LH_QUERY": argument],
                workingDirectory: directory, timeout: timeout
            )
            guard result.succeeded else {
                let detail = result.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
                return .show("\(title) failed" + (detail.isEmpty ? "" : ": \(detail)"))
            }
            let text = result.stdout
            switch output {
            case .none: return nil
            case .copy: return .copy(text)
            case .paste: return .paste(text)
            case .type: return .insert(InsertRequest(text: text, method: .type))
            case .show: return .show(text.trimmingCharacters(in: .whitespacesAndNewlines))
            }
        }
    }

    private func itemIcon(_ icon: ScriptFilterItem.Icon?) -> ResultIcon {
        guard let path = icon?.path, !path.isEmpty else { return self.icon }
        let resolved: String
        if path.hasPrefix("/") || path.hasPrefix("~") {
            resolved = Paths.expandTilde(path)
        } else {
            resolved = (workingDirectory ?? Paths.home).appendingPathComponent(path).path
        }
        return icon?.type == "fileicon" ? .file(resolved) : .image(resolved)
    }
}
