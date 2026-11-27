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
}
