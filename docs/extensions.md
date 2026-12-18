# Extensions

Lighthouse borrows its extension model from Alfred and Raycast:

- **From Alfred:** an extension turns a query into a list of results, and each result carries the
  action to run when you choose it. Script extensions print Alfred's
  [Script Filter JSON](https://www.alfredapp.com/help/workflows/inputs/script-filter/json/), so
  many existing Alfred scripts work unchanged.
- **From Raycast:** every extension is a command with a name and keyword that you can find from
  the root search, and it can have its own hotkey that opens the launcher scoped to it. Run-mode
  scripts work like Raycast script commands.

There are three kinds of extension. The first two need nothing but the config file.

## Quicklinks

A URL with a `{query}` placeholder behind a keyword. `g swift` opens a Google search for "swift".

```json
"quicklinks": [
  { "id": "yt", "keyword": "yt", "title": "YouTube", "url": "https://www.youtube.com/results?search_query={query}" },
  { "id": "jira", "keyword": "j", "title": "Jira issue", "url": "https://acme.atlassian.net/browse/{query}", "icon": "ticket" }
]
```

`icon` is an SF Symbol name or an image path. List quicklink ids in `launcher.fallbacks` to offer
them when the root search finds nothing.

## Script extensions

A shell command behind a keyword, run with `/bin/zsh`. The query is `$1` and `$LH_QUERY`. The
working directory is the config folder, so you can keep scripts next to the config
(`~/.config/lighthouse/scripts/…`) and refer to them by relative path. Homebrew's `bin` folders
are added to `PATH`.

| Key | Meaning |
| --- | --- |
| `keyword`, `title`, `subtitle`, `icon` | How the command appears in the root search |
| `command` | The shell command |
| `mode` | `list` (default): runs as you type and shows its output as results. `run`: runs once when chosen |
| `action` | list mode: what ↩ does with a result's `arg`: `open` (URL or path, default), `copy`, `paste`, `type`, `run` |
| `runCommand` | list mode with `action: "run"`: command that receives the chosen `arg` as `$1` |
| `output` | run mode, or `action: "run"`: what to do with the command's output: `none` (default), `copy`, `paste`, `type`, `show` |
| `timeout` | Seconds before the command is stopped (default 10) |

### Run mode

```json
{ "id": "ip", "keyword": "ip", "title": "Local IP", "command": "ipconfig getifaddr en0", "mode": "run", "output": "show" },
{ "id": "upper", "keyword": "up", "title": "Uppercase", "command": "printf %s \"$1\" | tr a-z A-Z", "mode": "run", "output": "paste" }
```

`up hello` followed by ↩ pastes `HELLO` into the app you were in.

### List mode

The command prints one result per line, or Alfred Script Filter JSON:

```json
{"items": [
  {"uid": "1", "title": "Title", "subtitle": "Shown under the title", "arg": "what the action receives",
   "icon": {"path": "icon.png"}, "autocomplete": "text for ⇥", "valid": true, "text": {"copy": "for ⌘↩"}}
]}
```

- `arg` defaults to the title. `valid: false` makes ↩ autocomplete instead of acting.
- `icon.type: "fileicon"` shows the Finder icon of the file at `icon.path`.
- Results are shown in the order printed. Lighthouse waits for typing to pause briefly before
  running the command, and stops an older run when you type on.

Example: open a GitHub repository (uses the `gh` CLI).

```sh
# ~/.config/lighthouse/scripts/repos.sh
gh repo list --limit 200 --json nameWithOwner,url,description |
  jq --arg q "$1" '{items: [.[] | select(.nameWithOwner | ascii_downcase | contains($q | ascii_downcase))
    | {title: .nameWithOwner, subtitle: (.description // ""), arg: .url}]}'
```

```json
{ "id": "repos", "keyword": "repo", "title": "GitHub Repositories", "command": "scripts/repos.sh", "icon": "shippingbox" }
```

A script's output is shown in a list, so a slow command slows the list down. Cache expensive data
in a file and filter that.

## Built-in extensions (Swift)

Applications, clipboard history, snippets and emoji are Swift classes that implement
`LighthouseExtension` in `Sources/LighthouseCore/Extensions`:

```swift
public protocol LighthouseExtension: AnyObject {
    var id: String { get }                  // stable; used for hotkey scopes and usage counts
    var name: String { get }
    var keyword: String? { get }            // "<keyword> <query>" scopes the launcher to it
    var icon: ResultIcon { get }
    var includeInRootSearch: Bool { get }   // results appear without a keyword (apps do)
    var placeholder: String { get }
    var entrySubtitle: String { get }
    var entryAction: ResultAction? { get }  // ↩ on its root-search entry; nil autocompletes
    func results(for query: String, context: SearchContext) -> [ResultItem]
    func prepare()                          // the launcher is opening
}
```

`results` runs on a background queue for every keystroke; check `context.isCancelled()` in slow
work. A `ResultItem` describes its actions; the app carries them out:

| `ResultAction` | Effect |
| --- | --- |
| `.open(URL)` | Open an app, file or URL |
| `.reveal(URL)` | Show in Finder |
| `.paste(String)` | Copy and paste into the previous app (stays on the clipboard) |
| `.copy(String)` | Copy |
| `.insert(InsertRequest)` | Paste or type into the previous app, then restore the clipboard |
| `.autocomplete(String)` | Replace the search text |
| `.show(String)` | Show a short message |
| `.task(label:work:)` | Close the launcher, run `work` in the background, then perform the action it returns |

To add one:

1. Implement `LighthouseExtension` in `Sources/LighthouseCore/Extensions`.
2. Add its settings to `LighthouseConfig` (with defaults, and in `ConfigLoader.defaultJSON`;
   `ConfigTests` checks the two agree).
3. Create it in `ExtensionRegistry.make`.
4. For a hotkey, add an entry to `LighthouseConfig.Hotkeys` and to `registerHotkeys()` in
   `AppDelegate`, using the extension's `id` as the scope.
