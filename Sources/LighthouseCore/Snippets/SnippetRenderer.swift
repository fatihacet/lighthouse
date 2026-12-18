import Foundation

/// Expands snippet placeholders:
/// - `{date}` 2026-12-18, `{time}` 14:05, `{datetime}` 2026-12-18 14:05
/// - `{date:<format>}` any `DateFormatter` format, e.g. `{date:d MMMM yyyy}`
/// - `{clipboard}` the current clipboard text
/// - `{cursor}` where the caret ends up after insertion
/// Unknown placeholders are left as they are.
public enum SnippetRenderer {
    public struct Output: Equatable {
        public let text: String
        /// How many characters to move the caret left after inserting `text`.
        public let cursorOffset: Int
    }

    private static let pattern = try! NSRegularExpression(pattern: #"\{(date|time|datetime|clipboard|cursor)(?::([^}]*))?\}"#)

    public static func render(
        _ template: String, now: Date = Date(), clipboard: String? = nil,
        locale: Locale = .current, timeZone: TimeZone = .current
    ) -> Output {
        let source = template as NSString
        var result = ""
        var cursorPosition: Int?
        var last = 0
        for match in pattern.matches(in: template, range: NSRange(location: 0, length: source.length)) {
            result += source.substring(with: NSRange(location: last, length: match.range.location - last))
            last = match.range.location + match.range.length
            let name = source.substring(with: match.range(at: 1))
            let argument = match.range(at: 2).location == NSNotFound ? nil : source.substring(with: match.range(at: 2))
            switch name {
            case "date": result += format(now, argument ?? "yyyy-MM-dd", locale, timeZone)
            case "time": result += format(now, argument ?? "HH:mm", locale, timeZone)
            case "datetime": result += format(now, argument ?? "yyyy-MM-dd HH:mm", locale, timeZone)
            case "clipboard": result += clipboard ?? ""
            case "cursor": if cursorPosition == nil { cursorPosition = result.count }
            default: result += source.substring(with: match.range)
            }
        }
        result += source.substring(from: last)
        return Output(text: result, cursorOffset: cursorPosition.map { result.count - $0 } ?? 0)
    }

    private static func format(_ date: Date, _ format: String, _ locale: Locale, _ timeZone: TimeZone) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.timeZone = timeZone
        formatter.dateFormat = format
        return formatter.string(from: date)
    }
}

/// The last characters typed, used to spot snippet triggers.
public struct TypedBuffer {
    public private(set) var text = ""
    public let capacity: Int

    public init(capacity: Int = 64) {
        self.capacity = capacity
    }

    public mutating func append(_ characters: String) {
        text += characters
        if text.count > capacity { text = String(text.suffix(capacity)) }
    }

    public mutating func deleteBackward() {
        if !text.isEmpty { text.removeLast() }
    }

    public mutating func reset() {
        text = ""
    }

    /// The longest trigger the typed text ends with.
    public func match(_ triggers: [String]) -> String? {
        triggers.filter { !$0.isEmpty && text.hasSuffix($0) }.max { $0.count < $1.count }
    }
}
