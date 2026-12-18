import AppKit
import LighthouseCore

/// Resolves and caches result icons.
final class IconProvider {
    static let shared = IconProvider()
    private let cache = NSCache<NSString, NSImage>()

    func image(for icon: ResultIcon) -> NSImage? {
        let key: String
        switch icon {
        case .none, .text: return nil
        case let .file(path): key = "file:\(path)"
        case let .app(bundleID): key = "app:\(bundleID)"
        case let .image(path): key = "image:\(path)"
        case let .symbol(name): key = "symbol:\(name)"
        case let .badge(symbol, color): key = "badge:\(symbol):\(color)"
        }
        if let cached = cache.object(forKey: key as NSString) { return cached }
        let image: NSImage?
        switch icon {
        case let .file(path):
            image = NSWorkspace.shared.icon(forFile: path)
        case let .app(bundleID):
            image = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
                .map { NSWorkspace.shared.icon(forFile: $0.path) }
                ?? NSImage(systemSymbolName: "doc.plaintext", accessibilityDescription: nil)
        case let .image(path):
            image = NSImage(contentsOfFile: path)
        case let .symbol(name):
            let configuration = NSImage.SymbolConfiguration(pointSize: 20, weight: .regular)
            image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(configuration)
        case let .badge(symbol, color):
            image = Self.badge(symbol: symbol, color: NSColor(hex: color) ?? .systemGray)
        case .none, .text:
            image = nil
        }
        if let image { cache.setObject(image, forKey: key as NSString) }
        return image
    }

    /// A System Settings style icon: white symbol on a rounded, slightly graded colored square.
    private static func badge(symbol: String, color: NSColor) -> NSImage {
        NSImage(size: NSSize(width: 32, height: 32), flipped: false) { rect in
            let square = rect.insetBy(dx: 2, dy: 2)
            let path = NSBezierPath(roundedRect: square, xRadius: 7, yRadius: 7)
            let top = color.blended(withFraction: 0.18, of: .white) ?? color
            NSGradient(starting: top, ending: color)?.draw(in: path, angle: -90)
            let configuration = NSImage.SymbolConfiguration(pointSize: 15, weight: .semibold)
                .applying(.init(paletteColors: [.white]))
            if let glyph = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
                .withSymbolConfiguration(configuration) {
                let size = glyph.size
                let scale = min(1, 20 / max(size.width, size.height))
                let target = NSSize(width: size.width * scale, height: size.height * scale)
                glyph.draw(in: NSRect(
                    x: square.midX - target.width / 2, y: square.midY - target.height / 2,
                    width: target.width, height: target.height
                ))
            }
            return true
        }
    }
}

extension NSColor {
    /// "#RRGGBB" or "RRGGBB".
    convenience init?(hex: String) {
        let digits = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        guard digits.count == 6, let value = UInt32(digits, radix: 16) else { return nil }
        self.init(
            srgbRed: CGFloat((value >> 16) & 0xFF) / 255, green: CGFloat((value >> 8) & 0xFF) / 255,
            blue: CGFloat(value & 0xFF) / 255, alpha: 1
        )
    }
}

/// Rounded accent-colored selection, like Alfred and Spotlight.
final class ResultRowView: NSTableRowView {
    override func drawSelection(in dirtyRect: NSRect) {
        guard isSelected else { return }
        NSColor.controlAccentColor.withAlphaComponent(0.9).setFill()
        NSBezierPath(roundedRect: bounds.insetBy(dx: 0, dy: 1), xRadius: 8, yRadius: 8).fill()
    }

    override var isEmphasized: Bool {
        get { true }
        set {}
    }
}

final class ResultCellView: NSTableCellView {
    static let identifier = NSUserInterfaceItemIdentifier("ResultCell")

    private let iconView = NSImageView()
    private let emojiLabel = NSTextField(labelWithString: "")
    private let titleLabel = NSTextField(labelWithString: "")
    private let subtitleLabel = NSTextField(labelWithString: "")
    private let shortcutLabel = NSTextField(labelWithString: "")
    private var subtitleConstraints: [NSLayoutConstraint] = []
    private var noSubtitleConstraints: [NSLayoutConstraint] = []

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        identifier = Self.identifier

        iconView.imageScaling = .scaleProportionallyUpOrDown
        emojiLabel.font = .systemFont(ofSize: 26)
        emojiLabel.alignment = .center
        titleLabel.font = .systemFont(ofSize: 15, weight: .regular)
        titleLabel.lineBreakMode = .byTruncatingTail
        subtitleLabel.font = .systemFont(ofSize: 11.5)
        subtitleLabel.lineBreakMode = .byTruncatingTail
        shortcutLabel.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        shortcutLabel.alignment = .right
        for label in [titleLabel, subtitleLabel] {
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        }
        shortcutLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        shortcutLabel.setContentHuggingPriority(.required, for: .horizontal)

        for view in [iconView, emojiLabel, titleLabel, subtitleLabel, shortcutLabel] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            iconView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 32),
            iconView.heightAnchor.constraint(equalToConstant: 32),
            emojiLabel.centerXAnchor.constraint(equalTo: iconView.centerXAnchor),
            emojiLabel.centerYAnchor.constraint(equalTo: iconView.centerYAnchor),
            titleLabel.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 12),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: shortcutLabel.leadingAnchor, constant: -10),
            subtitleLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            subtitleLabel.trailingAnchor.constraint(lessThanOrEqualTo: shortcutLabel.leadingAnchor, constant: -10),
            shortcutLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            shortcutLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        subtitleConstraints = [
            titleLabel.bottomAnchor.constraint(equalTo: centerYAnchor, constant: 1),
            subtitleLabel.topAnchor.constraint(equalTo: centerYAnchor, constant: 2),
        ]
        noSubtitleConstraints = [titleLabel.centerYAnchor.constraint(equalTo: centerYAnchor)]
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func configure(_ item: ResultItem, index: Int) {
        titleLabel.stringValue = item.title
        let subtitle = item.subtitle ?? ""
        subtitleLabel.stringValue = subtitle
        subtitleLabel.isHidden = subtitle.isEmpty
        NSLayoutConstraint.deactivate(subtitle.isEmpty ? subtitleConstraints : noSubtitleConstraints)
        NSLayoutConstraint.activate(subtitle.isEmpty ? noSubtitleConstraints : subtitleConstraints)
        shortcutLabel.stringValue = index < 9 ? "⌘\(index + 1)" : ""

        if case let .text(text) = item.icon {
            emojiLabel.stringValue = text
            emojiLabel.isHidden = false
            iconView.image = nil
        } else {
            emojiLabel.isHidden = true
            iconView.image = IconProvider.shared.image(for: item.icon)
        }
        updateColors()
    }

    override var backgroundStyle: NSView.BackgroundStyle {
        didSet { updateColors() }
    }

    private func updateColors() {
        let selected = backgroundStyle == .emphasized
        titleLabel.textColor = selected ? .white : .labelColor
        subtitleLabel.textColor = selected ? NSColor.white.withAlphaComponent(0.8) : .secondaryLabelColor
        shortcutLabel.textColor = selected ? NSColor.white.withAlphaComponent(0.8) : .tertiaryLabelColor
        iconView.contentTintColor = selected ? .white : .secondaryLabelColor
    }
}
