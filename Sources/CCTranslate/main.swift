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

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)  // menu bar only, no Dock icon
    app.run()
}
