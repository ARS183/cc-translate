import AppKit
import CCTranslateCore

// Debug mode: `CCTranslate --translate "some text" [--engine deepl]` prints the translation
// and exits. DeepL reads its key from the DEEPL_API_KEY environment variable here.
if let i = CommandLine.arguments.firstIndex(of: "--translate"), i + 1 < CommandLine.arguments.count {
    let text = CommandLine.arguments[i + 1]
    let args = CommandLine.arguments
    let engineName = args.firstIndex(of: "--engine").flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil }
    Task { @MainActor in
        do {
            Translator.shared.engine = Engine(rawValue: engineName ?? "google") ?? .google
            Translator.shared.deepLKeyProvider = { ProcessInfo.processInfo.environment["DEEPL_API_KEY"] }
            let r = try await Translator.shared.translate(text)
            let note = r.note.map { " (\($0))" } ?? ""
            print("[\(r.engine.displayName)\(note): \(r.sourceLanguage ?? "?") → \(r.targetLanguage)] \(r.text)")
            exit(0)
        } catch {
            FileHandle.standardError.write(Data("error: \(error.localizedDescription)\n".utf8))
            exit(1)
        }
    }
    dispatchMain()
}

// `CCTranslate --render-screenshot docs/screenshot.png` draws the README image and exits.
if let i = CommandLine.arguments.firstIndex(of: "--render-screenshot"), i + 1 < CommandLine.arguments.count {
    let path = CommandLine.arguments[i + 1]
    _ = NSApplication.shared
    Task { @MainActor in
        do {
            try await ScreenshotRenderer.render(to: path)
            print("Wrote \(path)")
            exit(0)
        } catch {
            FileHandle.standardError.write(Data("error: \(error.localizedDescription)\n".utf8))
            exit(1)
        }
    }
    RunLoop.main.run()  // AppKit drawing must happen on the main thread (dispatchMain() leaves it)
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)  // menu bar only, no Dock icon
    app.run()
}
