import AppKit
import ApplicationServices
import Carbon.HIToolbox
import CCTranslateCore
import ServiceManagement

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let axQueue = DispatchQueue(label: "cctranslate.ax", qos: .userInitiated)
    private let reader = SelectionReader()
    private lazy var watcher = SelectionWatcher(reader: reader, axQueue: axQueue)
    private let button = FloatingButton()
    private let panel = ResultPanel()
    private var statusItem: NSStatusItem!
    private var hotKey: HotKey?
    private var trustTimer: Timer?
    private var requestID = 0

    private var buttonEnabled: Bool {
        get { UserDefaults.standard.object(forKey: "buttonEnabled") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "buttonEnabled") }
    }

    private var savedEngine: Engine {
        get { Engine(rawValue: UserDefaults.standard.string(forKey: "engine") ?? "") ?? .google }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "engine") }
    }

    /// nil = not read from the Keychain yet.
    private var deepLKeyCache: String??

    func applicationDidFinishLaunching(_ notification: Notification) {
        setUpStatusItem()

        hotKey = HotKey(keyCode: kVK_ANSI_D, modifiers: optionKey) { [weak self] in
            self?.translateCurrentSelection()
        }
        if hotKey == nil { NSLog("CCTranslate: could not register ⌥D (another app may own it)") }

        watcher.onSelection = { [weak self] event in self?.selectionMade(event) }
        watcher.onMouseDown = { [weak self] in
            self?.button.hide()
            self?.panel.close()
        }
        watcher.onKeyDown = { [weak self] event in
            self?.button.hide()
            if event.keyCode == UInt16(kVK_Escape) { self?.panel.close() }
        }
        watcher.onScroll = { [weak self] in self?.button.hide() }

        if AXIsProcessTrusted() {
            watcher.start()
        } else {
            requestAccessibility()
        }
        Translator.shared.engine = savedEngine
        Translator.shared.deepLKeyProvider = { [weak self] in self?.deepLKey() }
        Translator.shared.warmUp()
    }

    // MARK: Flow

    private func selectionMade(_ event: SelectionEvent) {
        guard buttonEnabled else { return }
        Translator.shared.warmUp()
        button.show(at: event.point) { [weak self] in self?.buttonClicked(event) }
    }

    private func buttonClicked(_ event: SelectionEvent) {
        button.hide()
        if let text = event.text {
            translate(text, at: event.point)
            return
        }
        Task { @MainActor in
            if let text = await reader.readViaCopy(),
               !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                translate(text, at: event.point)
            }
        }
    }

    /// ⌥D or the menu item: translate whatever is selected in the frontmost app.
    private func translateCurrentSelection() {
        let point = NSEvent.mouseLocation
        guard AXIsProcessTrusted() else {
            panel.showMessage("CCTranslate needs Accessibility access to read selected text.\nMenu bar 译 → Grant Accessibility Access…", at: point)
            return
        }
        guard let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier != getpid() else { return }
        let pid = app.processIdentifier
        button.hide()
        axQueue.async { [reader] in
            let selection = reader.readAX(pid: pid)
            DispatchQueue.main.async {
                if case .text(let text) = selection {
                    self.translate(text, at: point)
                    return
                }
                Task { @MainActor in
                    if let text = await self.reader.readViaCopy(),
                       !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        self.translate(text, at: point)
                    } else {
                        self.panel.showMessage("No text selected.", at: point)
                    }
                }
            }
        }
    }

    private func translate(_ text: String, at point: NSPoint) {
        requestID += 1
        let id = requestID
        panel.showLoading(original: TextPrep.normalize(text), at: point)
        Task { @MainActor in
            do {
                let result = try await Translator.shared.translate(text)
                guard id == requestID, panel.isVisible else { return }
                panel.showResult(result)
            } catch {
                guard id == requestID, panel.isVisible else { return }
                panel.showError(error.localizedDescription)
            }
        }
    }

    // MARK: Permission

    private func requestAccessibility() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        trustTimer?.invalidate()
        trustTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] timer in
            guard AXIsProcessTrusted() else { return }
            timer.invalidate()
            Task { @MainActor in self?.watcher.start() }
        }
    }

    // MARK: Menu bar

    private func setUpStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let image = NSImage(systemSymbolName: "translate", accessibilityDescription: "CCTranslate") {
            image.isTemplate = true
            statusItem.button?.image = image
        } else {
            statusItem.button?.title = "译"
        }
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        let toggle = item("Show 译 Button on Selection", #selector(toggleButton))
        toggle.state = buttonEnabled ? .on : .off
        menu.addItem(toggle)

        let translateItem = item("Translate Selection", #selector(menuTranslate), key: "d")
        translateItem.keyEquivalentModifierMask = [.option]
        menu.addItem(translateItem)

        menu.addItem(.separator())

        let header = NSMenuItem(title: "Translation Engine", action: nil, keyEquivalent: "")
        menu.addItem(header)
        for engine in Engine.allCases {
            let title: String
            switch engine {
            case .google: title = "Google (free)"
            case .deepl: title = "DeepL (API key)"
            case .apple: title = "Apple (on-device)"
            }
            let engineItem = item(title, #selector(chooseEngine(_:)))
            engineItem.representedObject = engine.rawValue
            engineItem.state = Translator.shared.engine == engine ? .on : .off
            engineItem.indentationLevel = 1
            menu.addItem(engineItem)
        }
        menu.addItem(item("DeepL API Key…", #selector(editDeepLKey)))

        menu.addItem(.separator())

        let login = item("Launch at Login", #selector(toggleLaunchAtLogin))
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)

        if AXIsProcessTrusted() {
            menu.addItem(NSMenuItem(title: "Accessibility Access: Granted ✓", action: nil, keyEquivalent: ""))
        } else {
            menu.addItem(item("Grant Accessibility Access…", #selector(openAccessibilitySettings)))
        }

        menu.addItem(.separator())
        menu.addItem(item("Quit CCTranslate", #selector(quit), key: "q"))
    }

    private func item(_ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        return item
    }

    @objc private func toggleButton() {
        buttonEnabled.toggle()
        if !buttonEnabled { button.hide() }
    }

    @objc private func menuTranslate() {
        // Let the menu close so the source app has focus again.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { self.translateCurrentSelection() }
    }

    @objc private func toggleLaunchAtLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            let alert = NSAlert()
            alert.messageText = "Couldn't change Launch at Login"
            alert.informativeText = error.localizedDescription
            alert.runModal()
        }
    }

    @objc private func openAccessibilitySettings() {
        requestAccessibility()
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }

    @objc private func quit() { NSApp.terminate(nil) }

    // MARK: DeepL

    private func deepLKey() -> String? {
        if case .some(let cached) = deepLKeyCache { return cached }
        let key = KeychainStore.readDeepLKey()
        deepLKeyCache = .some(key)
        return key
    }

    private func setEngine(_ engine: Engine) {
        Translator.shared.engine = engine
        savedEngine = engine
    }

    @objc private func chooseEngine(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let engine = Engine(rawValue: raw) else { return }
        if engine == .deepl && (deepLKey() ?? "").isEmpty {
            askForDeepLKey(thenUseDeepL: true)
        } else {
            setEngine(engine)
        }
    }

    @objc private func editDeepLKey() {
        askForDeepLKey(thenUseDeepL: false)
    }

    /// Asks for a key, checks it against DeepL, then stores it in the Keychain.
    private func askForDeepLKey(thenUseDeepL: Bool) {
        let hasKey = !(deepLKey() ?? "").isEmpty
        let alert = NSAlert()
        alert.messageText = "DeepL API Key"
        alert.informativeText = """
            Paste your DeepL API key. A free key (500,000 characters a month) is at \
            deepl.com/pro-api. CCTranslate keeps it in your Keychain.
            """
        let field = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 320, height: 24))
        field.placeholderString = hasKey ? "A key is saved. Paste a new one to replace it." : "xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx:fx"
        alert.accessoryView = field
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        if hasKey { alert.addButton(withTitle: "Remove Key") }
        alert.window.initialFirstResponder = field
        NSApp.activate()

        switch alert.runModal() {
        case .alertFirstButtonReturn:
            let key = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !key.isEmpty else { return }
            Task { @MainActor in await self.verifyAndSave(key, thenUseDeepL: thenUseDeepL || savedEngine == .deepl) }
        case .alertThirdButtonReturn:
            KeychainStore.deleteDeepLKey()
            deepLKeyCache = .some(nil)
            setEngine(.google)
            showInfo("DeepL key removed", "CCTranslate is back on Google.")
        default:
            break
        }
    }

    private func verifyAndSave(_ key: String, thenUseDeepL: Bool) async {
        do {
            let usage = try await Translator.shared.deepLUsage(key: key)
            guard KeychainStore.saveDeepLKey(key) else {
                showInfo("Couldn't save the key", "The Keychain refused to store it.")
                return
            }
            deepLKeyCache = .some(key)
            if thenUseDeepL { setEngine(.deepl) }
            let fmt = NumberFormatter()
            fmt.numberStyle = .decimal
            let used = fmt.string(from: usage.used as NSNumber) ?? "\(usage.used)"
            let limit = fmt.string(from: usage.limit as NSNumber) ?? "\(usage.limit)"
            showInfo("DeepL is ready",
                     "Used \(used) of \(limit) characters this month." +
                     (thenUseDeepL ? " Translations now use DeepL." : ""))
        } catch {
            showInfo("DeepL didn't accept this key", error.localizedDescription + " The key was not saved.")
        }
    }

    private func showInfo(_ title: String, _ message: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        NSApp.activate()
        alert.runModal()
    }
}
