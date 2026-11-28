# CCTranslate

Select text in any Mac app → click the small **译** button → see the translation.

![Selected English sentence with the CCTranslate popup showing the Chinese translation](docs/screenshot.png)

- English (or any non-Chinese text) → Simplified Chinese
- Chinese → English
- Engine: Apple's on-device translator, the one Safari uses. Free, works offline, and
  the text never leaves your Mac. Needs macOS 26 or later.

## Install

```bash
scripts/build-app.sh
open ~/Applications/CCTranslate.app
```

On first launch macOS asks for **Accessibility** access. Turn on CCTranslate in
System Settings → Privacy & Security → Accessibility. The app needs it to read the
text you select.

Translation uses the language packs in System Settings → General → Language & Region →
Translation Languages. English and Chinese (Simplified) must be downloaded there.

## Use

| Action | What happens |
| --- | --- |
| Drag-select text, double-click a word, or shift-click | **译** button appears next to the cursor for 4 s |
| Click **译** | Translation popup opens |
| **⌥D** | Translates the current selection directly, no button |
| Esc or click outside | Closes the popup |

Menu bar icon: turn the button on/off, Launch at Login, permission status, Quit.

Speed: about 0.5 s per translation; the first one after launch takes about 1 s while
the language model loads.

## How it reads the selection

1. Accessibility API (`AXSelectedText`, or text markers for web content).
   Electron apps (Claude desktop, Slack, VS Code) get `AXManualAccessibility` turned on.
2. If an app exposes nothing, CCTranslate sends Cmd+C, reads the text, and puts
   your previous clipboard back.

Ignored apps: Finder, Dock, Control Center, Spotlight and other system UI.

## Develop

```bash
swift test                                         # unit tests
swift run CCTranslate --translate "Hello world"    # translate from the terminal
swift run CCTranslate --render-screenshot docs/screenshot.png   # redraw the README image
```

The README image is drawn by the app's own popup code with a live translation. The
frosted-glass background can't be drawn offscreen, so the image uses a solid fill.

Code: `Sources/CCTranslateCore/Translator.swift` (language direction, text clean-up,
cache), `Sources/CCTranslateCore/AppleEngine.swift` (on-device translation sessions),
`Sources/CCTranslate/` (selection reading, button, popup, hotkey, menu bar).

## Known issues

- **Rebuilding resets the Accessibility permission.** The app is ad-hoc signed, so its
  signature changes on each build. `build-app.sh` clears the old entry; grant it again
  after launching.
- **⌥D replaces typing ∂.** Change the key in `AppDelegate.swift` (`kVK_ANSI_D`,
  `optionKey`) if you need it.
- Other languages (Japanese, French, …) translate to Chinese only if their language
  pack is downloaded; otherwise the popup says which setting to change.

## License

MIT. See [LICENSE](LICENSE).
