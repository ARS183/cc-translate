# CCTranslate

Select text in any Mac app → click the small **译** button → see the translation.

![Selected English sentence with the CCTranslate popup showing the Chinese translation](docs/screenshot.png)

- English (or any non-Chinese text) → Simplified Chinese
- Chinese → English
- Engines: Google Translate (free, no key; default), DeepL (your API key), or Apple's
  on-device translator (free, offline, macOS 26+)

## Install

```bash
scripts/build-app.sh
open ~/Applications/CCTranslate.app
```

On first launch macOS asks for **Accessibility** access. Turn on CCTranslate in
System Settings → Privacy & Security → Accessibility. The app needs it to read the
text you select.

## Use

| Action | What happens |
| --- | --- |
| Drag-select text, double-click a word, or shift-click | **译** button appears next to the cursor for 4 s |
| Click **译** | Translation popup opens |
| **⌥D** | Translates the current selection directly, no button |
| Esc or click outside | Closes the popup |

Menu bar icon: turn the button on/off, pick the engine, DeepL API key, Launch at Login,
permission status, Quit.

## Engines

| Engine | Cost | Speed | If it fails, falls back to |
| --- | --- | --- | --- |
| Google (default) | free, no key | ~0.1 s | Apple |
| DeepL | your API key (free plan: 500,000 chars/month) | one network request (not measured) | Google, then Apple |
| Apple (on-device) | free, offline, private | ~0.5 s (first one ~1 s) | Google |

When a fallback answers, the popup says why, e.g. `English → 中文 · Apple · Google 429`.
After a 429 from Google, CCTranslate leaves Google alone for 10 minutes.

Apple's engine uses the language packs in System Settings → General → Language &
Region → Translation Languages. English and Chinese must be downloaded there.

### DeepL key

1. Get an API key at [deepl.com/pro-api](https://www.deepl.com/pro-api). The free plan
   covers 500,000 characters a month; free keys end in `:fx`.
2. Menu bar icon → **DeepL (API key)**, paste the key, **Save**. CCTranslate checks the
   key with DeepL, shows this month's usage, and stores the key in your Keychain.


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
DEEPL_API_KEY=… swift run CCTranslate --translate "Hello" --engine deepl
swift run CCTranslate --translate "Hello" --engine apple
swift run CCTranslate --render-screenshot docs/screenshot.png   # redraw the README image
```

The README image is drawn by the app's own popup code with a live translation. The
frosted-glass background can't be drawn offscreen, so the image uses a solid fill.

Code: `Sources/CCTranslateCore/Translator.swift` (language direction, Google request,
engine choice and fallback, cache), `Sources/CCTranslateCore/DeepL.swift` (DeepL request
and parsing), `Sources/CCTranslateCore/AppleEngine.swift` (on-device translation),
`Sources/CCTranslate/` (selection reading, button, popup, hotkey, menu bar,
Keychain).

## Known issues

- **Rebuilding resets the Accessibility permission.** The app is ad-hoc signed, so its
  signature changes on each build. `build-app.sh` clears the old entry; grant it again
  after launching. For the same reason macOS asks once whether the new build may read
  the DeepL key from the Keychain; click **Always Allow**.
- **⌥D replaces typing ∂.** Change the key in `AppDelegate.swift` (`kVK_ANSI_D`,
  `optionKey`) if you need it.
- Google's free endpoint is unofficial and can rate-limit you (HTTP 429). On the dev
  Mac it started rejecting requests from any `.app` bundle while command-line tools on
  the same connection still worked; the cause is unknown. The Apple fallback covers it.

## License

MIT. See [LICENSE](LICENSE).
