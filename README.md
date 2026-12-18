# Lighthouse

A small, keyboard-driven launcher for macOS that replaces Spotlight. It does a few things and is
built to be extended:

- **App search** on ⌘Space: apps only, no documents, contacts or web results. Learns which app
  you pick for a query and ranks it higher next time.
- **System Settings panes** in the same search: `privacy` opens Privacy & Security, `full disk`
  opens Full Disk Access, `dark mode` opens Appearance. Only panes this Mac has are listed.
- **Clipboard history** on ⌘⇧V: text only, kept for 90 days, searchable, pastes back into the app
  you were in. Copies from password managers are never recorded.
- **Text expander**: type `;date` anywhere and it becomes `2026-12-18`.
- **Emoji picker** on ⌃⌘Space.
- **Extensions** from the config file: quicklinks (web searches) and shell scripts whose output
  becomes results, using Alfred's Script Filter JSON format.

Everything you set up lives in one JSON file, `~/.config/lighthouse/config.json`. Copy it to
another Mac and Lighthouse works the same there.

## Install

Requires macOS 14 or later and the Swift toolchain (`xcode-select --install`; full Xcode is not
needed).

```sh
make cert      # once: self-signed signing identity, so permissions survive rebuilds
make install   # builds build/Lighthouse.app, copies it to /Applications and launches it
```

On first launch:

1. Lighthouse writes the default config to `~/.config/lighthouse/config.json`.
2. It turns off the system ⌘Space Spotlight shortcut so it can take it over (see
   `replaceSpotlightShortcut`).
3. macOS asks for **Accessibility** access. Allow it under System Settings › Privacy & Security ›
   Accessibility. It is needed to paste into other apps and to expand snippets. Without it, the
   clipboard history and emoji picker copy instead of pasting.
4. It registers itself to launch at login (`launchAtLogin`).

The menu bar icon shows the hotkeys, config errors and missing permissions, and has *Edit Config*,
*Reload Config* and *Clear Clipboard History*.

## Using it

| Keys | In the launcher |
| --- | --- |
| ↑ ↓, ⌃P ⌃N | Move the selection |
| ↩ | Run the selected result (open, paste, insert) |
| ⌘↩ | Alternate action (show in Finder, copy) |
| ⌘1 … ⌘9 | Run the result with that number |
| ⇥ | Autocomplete (e.g. `cl` → `clip `) |
| ⌘⌫ | Delete the selected clipboard item |
| ⎋ | Clear the search, then close |

In the root search, type a keyword and a space to search one extension: `clip invoice`,
`emoji fire`, `snip date`, `settings` (all panes), `g swift concurrency`. Pressing an extension's hotkey opens it directly.

## Config

`~/.config/lighthouse/config.json` (or `$LIGHTHOUSE_CONFIG`). Lighthouse reloads it as soon as you
save. Every key is optional and falls back to its default, so the smallest valid config is `{}`.
Comments and trailing commas are allowed. The file can be a symlink into a dotfiles repo.

```jsonc
{
  "hotkeys": {
    "launcher": "cmd+space",       // modifiers: cmd, shift, alt/opt, ctrl; "" disables
    "clipboard": "cmd+shift+v",
    "emoji": "ctrl+cmd+space",     // replaces the system Emoji & Symbols shortcut
    "snippets": ""
  },
  "replaceSpotlightShortcut": true, // false gives ⌘Space back to Spotlight (if Lighthouse took it)
  "launchAtLogin": true,
  "launcher": { "width": 720, "maxVisibleResults": 8, "fallbacks": ["google"] },
  "applications": {
    "searchPaths": ["/Applications", "/System/Applications", "~/Applications"],
    "exclude": ["com.apple.Chess", "Stocks"]        // names or bundle ids
  },
  "clipboard": {
    "enabled": true,
    "keyword": "clip",
    "retentionDays": 90,
    "maxItemLength": 200000,
    "ignoredApps": ["com.1password.*", "com.apple.Passwords"]   // trailing * = prefix
  },
  "snippets": {
    "enabled": true,
    "keyword": "snip",
    "insertMethod": "paste",      // or "type"
    "excludedApps": ["com.googlecode.iterm2"],
    "items": [
      { "trigger": ";sig", "expansion": "Best regards,\nMe", "name": "Signature" },
      { "trigger": ";todo", "expansion": "TODO({date}): {cursor}" }
    ]
  },
  "emoji": { "enabled": true, "keyword": "emoji", "insertMethod": "type" },
  "systemSettings": { "enabled": true, "keyword": "settings" },
  "quicklinks": [
    { "id": "google", "keyword": "g", "title": "Google", "url": "https://www.google.com/search?q={query}" }
  ],
  "scripts": [
    { "id": "uuid", "keyword": "uuid", "title": "New UUID", "command": "uuidgen | tr -d '\\n'", "mode": "run", "output": "paste" }
  ]
}
```

Snippet placeholders: `{date}`, `{time}`, `{datetime}`, `{date:<format>}` (any `DateFormatter`
pattern, e.g. `{date:d MMMM yyyy}`), `{clipboard}`, and `{cursor}` for where the caret ends up.

### What stays on this Mac

The clipboard history (`clipboard.sqlite`), usage counts for ranking and a note about the
Spotlight shortcut live in `~/Library/Application Support/Lighthouse`. They are data, not
settings, and are not meant to be copied between machines.

### Privacy

The clipboard history records only text, and skips a copy when:

- it carries a concealed, transient or auto-generated marker from
  [nspasteboard.org](http://nspasteboard.org) (1Password, Bitwarden, Keychain Access and most
  password managers set these);
- the frontmost app is in `clipboard.ignoredApps`;
- it is a copied file, empty, or longer than `maxItemLength`.

Snippet expansion never sees what you type in password fields: macOS hides those keystrokes from
every app (secure input).

## Extensions

See [docs/extensions.md](docs/extensions.md) for writing quicklinks and script extensions, and for
adding a built-in extension in Swift.

## Automation

`lighthouse://` URLs open Lighthouse from scripts or other tools:
`open "lighthouse://search?q=term"`, `lighthouse://clipboard`, `lighthouse://emoji?q=fire`,
`lighthouse://snippets`, `lighthouse://toggle`, `lighthouse://reload`.

## Development

```sh
make test      # unit tests for LighthouseCore
make run       # build and launch build/Lighthouse.app
make icon      # regenerate Resources/AppIcon.icns
```

`Sources/LighthouseCore` holds everything that doesn't need AppKit (config, fuzzy matching,
clipboard store, snippet rendering, emoji catalog, the extension API and built-in extensions) and
is covered by tests. `Sources/Lighthouse` is the app: hotkeys, the launcher panel, the clipboard
monitor, the keystroke watcher for snippets and synthetic paste.

### Limitations

- Hotkeys use key positions on a US layout: `cmd+shift+v` is the key where V is on a US keyboard.
- The emoji list is built from the Unicode data in Swift: single-code-point emoji and flags.
  Sequences such as 👨‍💻 or 🏳️‍🌈 and skin-tone variants are not included yet.

## License

MIT. See [LICENSE](LICENSE).
