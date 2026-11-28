import AppKit
import CCTranslateCore

// Debug mode: `CCTranslate --translate "some text"` prints the translation and exits.
if let i = CommandLine.arguments.firstIndex(of: "--translate"), i + 1 < CommandLine.arguments.count {
    let text = CommandLine.arguments[i + 1]
    Task { @MainActor in
        do {
            let r = try await Translator.shared.translate(text)
            print("[\(r.sourceLanguage ?? "?") → \(r.targetLanguage)] \(r.text)")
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
