import AppKit
import Carbon
import SwiftUI

struct QuickCommand: Codable, Identifiable {
    var id = UUID()
    var name = ""
    var aliases = ""
    var script = ""
}

enum Page: String, CaseIterable, Identifiable {
    case history = "剪切板历史"
    case commands = "快速命令"
    case settings = "设置"

    var id: Self { self }
    var icon: String {
        switch self {
        case .history: return "clipboard"
        case .commands: return "terminal"
        case .settings: return "gearshape"
        }
    }
}

final class AirToolsApp: NSObject, NSApplicationDelegate, ObservableObject {
    @Published var page = Page.history
    @Published var query = ""
    @Published var entries: [ClipboardEntry] = []
    @Published var commands: [QuickCommand] = []
    @Published var sample = SystemSample()
    @Published var status = ""
    @Published private(set) var pasteAccess = PasteAccess()
    @Published var hotkeyErrors: [String] = []
    @Published var paused = UserDefaults.standard.bool(forKey: "clipboardPaused") {
        didSet {
            _ = history.poll(paused: true)
            UserDefaults.standard.set(paused, forKey: "clipboardPaused")
        }
    }
    @Published var rackVisible = false
    @Published private(set) var rackEntries: [ClipboardEntry] = []
    @Published var monitorVisible = false
    @Published var commandOutput: String?
    @Published var commandRunning = false

    let dataDirectory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("AirTools", isDirectory: true)
    private lazy var history = ClipboardHistory(file: dataDirectory.appendingPathComponent("history.json"))
    private let sampler = SystemSampler()
    private var hotkeys: GlobalHotkeys?
    private var statusItem: NSStatusItem?
    private var window: NSWindow?
    private var rack: RackPanel?
    private var monitor: NSPanel?
    private var pasteTarget: NSRunningApplication?
    private var activationObserver: NSObjectProtocol?
    private var rackPins = (UserDefaults.standard.stringArray(forKey: "rackPins") ?? []).compactMap(UUID.init(uuidString:))
    private var rackDismissals = UserDefaults.standard.dictionary(forKey: "rackDismissals") as? [String: Date] ?? [:]
    private var clipboardTimer: Timer?
    private var pasteAccessTimer: Timer?
    private var sampleTimer: Timer?
    private var process: Process?

    var visibleHistory: [ClipboardEntry] {
        let filter = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return entries.filter { filter.isEmpty || $0.content.title.localizedStandardContains(filter) }
    }

    private func refreshRack() {
        let candidates = entries.filter { entry in
            guard case .text(let text) = entry.content, text.contains(where: { !$0.isWhitespace }) else { return false }
            return rackDismissals[entry.id.uuidString].map { entry.date > $0 } ?? true
        }.sorted { $0.date > $1.date }
        let pinned = rackPins.compactMap { id in candidates.first { $0.id == id } }
        rackEntries = pinned + candidates.filter { !rackPins.contains($0.id) }.prefix(max(0, 5 - pinned.count))
    }

    var visibleCommands: [QuickCommand] {
        let filter = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return commands.filter { filter.isEmpty || $0.name.localizedStandardContains(filter) || $0.aliases.localizedStandardContains(filter) }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        refreshPasteAccess()
        if CommandLine.arguments.contains("--check-paste-access") {
            let accessibility = pasteAccess.accessibility ? "granted" : "required"
            let keyboard = pasteAccess.canPaste ? "granted" : "required"
            FileHandle.standardOutput.write(Data("AirTools accessibility: \(accessibility); keyboard events: \(keyboard)\n".utf8))
        }
        if let data = UserDefaults.standard.data(forKey: "quickCommands") {
            do { commands = try JSONDecoder().decode([QuickCommand].self, from: data) }
            catch { status = "无法读取快速命令：\(error.localizedDescription)" }
        }
        refreshHistory()
        installMenu()
        installHotkeys()
        rememberPasteTarget()
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] event in
            guard let app = event.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  app.processIdentifier != getpid() else { return }
            self?.pasteTarget = app
        }
        let timer = Timer(timeInterval: 0.4, repeats: true) { [weak self] _ in
            guard let self, self.history.poll(paused: self.paused, preserving: Set(self.rackPins)) else { return }
            self.refreshHistory()
        }
        clipboardTimer = timer
        RunLoop.main.add(timer, forMode: .common)
        let permissions = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.refreshPasteAccess() }
        pasteAccessTimer = permissions
        RunLoop.main.add(permissions, forMode: .common)
        if CommandLine.arguments.contains("--show") { show(.history) }
        if CommandLine.arguments.contains("--show-rack") || UserDefaults.standard.bool(forKey: "rackVisible") {
            toggleRack()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        show(.history)
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        stopCommand()
        pasteAccessTimer?.invalidate()
        if let activationObserver { NSWorkspace.shared.notificationCenter.removeObserver(activationObserver) }
    }

    func applicationDidBecomeActive(_ notification: Notification) { refreshPasteAccess() }

    func refreshPasteAccess() {
        let access = PasteAccess.check()
        if pasteAccess != access { pasteAccess = access }
    }

    func show(_ destination: Page) {
        rememberPasteTarget()
        query = ""
        page = destination
        if window == nil {
            let main = NSWindow(contentViewController: NSHostingController(rootView: MainView(app: self)))
            main.title = "AirTools"
            main.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
            main.titlebarAppearsTransparent = true
            main.titleVisibility = .hidden
            main.setContentSize(NSSize(width: 790, height: 540))
            main.minSize = NSSize(width: 670, height: 440)
            main.isReleasedWhenClosed = false
            main.center()
            window = main
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    func switchPage(_ destination: Page) {
        query = ""
        page = destination
    }

    private func refreshHistory() {
        entries = history.matching("")
        let ids = Set(entries.map(\.id))
        let validPins = rackPins.filter { ids.contains($0) }
        if validPins != rackPins {
            rackPins = validPins
            persistRackPins()
        }
        let validDismissals = rackDismissals.filter { key, _ in UUID(uuidString: key).map(ids.contains) ?? false }
        if validDismissals != rackDismissals {
            rackDismissals = validDismissals
            UserDefaults.standard.set(rackDismissals, forKey: "rackDismissals")
        }
        refreshRack()
        if let error = history.saveError { status = error }
    }

    func togglePin(_ entry: ClipboardEntry) {
        history.togglePin(entry.id)
        refreshHistory()
    }

    func delete(_ entry: ClipboardEntry) {
        history.delete(entry.id)
        refreshHistory()
    }

    func clearHistory() {
        history.clearUnpinned(preserving: Set(rackPins))
        refreshHistory()
    }

    func isRackPinned(_ entry: ClipboardEntry) -> Bool { rackPins.contains(entry.id) }

    func toggleRackPin(_ entry: ClipboardEntry) -> Bool {
        if isRackPinned(entry) { rackPins.removeAll { $0 == entry.id } }
        else {
            guard rackPins.count < 4 else { return false }
            rackPins.append(entry.id)
        }
        persistRackPins()
        refreshRack()
        return true
    }

    private func persistRackPins() {
        UserDefaults.standard.set(rackPins.map(\.uuidString), forKey: "rackPins")
    }

    func removeFromRack(_ entry: ClipboardEntry) {
        rackDismissals[entry.id.uuidString] = entry.date
        UserDefaults.standard.set(rackDismissals, forKey: "rackDismissals")
        if isRackPinned(entry) { _ = toggleRackPin(entry) }
        else { refreshRack() }
    }

    func copy(_ entry: ClipboardEntry, paste: Bool, feedback: ((String) -> Void)? = nil) {
        func report(_ message: String) {
            status = message
            feedback?(message)
        }
        rememberPasteTarget()
        guard history.copy(entry) else {
            report("无法写入系统剪切板")
            return
        }
        guard paste else {
            report("已复制到剪切板")
            return
        }
        refreshPasteAccess()
        guard pasteAccess.canPaste || pasteAccess.accessibility else {
            report("已复制 · 右键打开辅助功能设置")
            return
        }
        guard let target = pasteTarget, !target.isTerminated else {
            report("已复制 · 请先聚焦要粘贴的输入框")
            return
        }
        if !target.isActive {
            if window?.isKeyWindow == true { window?.orderOut(nil) }
            if #available(macOS 14, *) { NSApp.yieldActivation(to: target) }
            target.activate(options: [])
        }
        postPaste(to: target, changeCount: NSPasteboard.general.changeCount, attempts: 12, report: report)
    }

    private func rememberPasteTarget() {
        if let frontmost = NSWorkspace.shared.frontmostApplication, frontmost.processIdentifier != getpid() {
            pasteTarget = frontmost
        }
    }

    private func postPaste(to target: NSRunningApplication, changeCount: Int, attempts: Int, report: @escaping (String) -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            guard let self else { return }
            guard NSPasteboard.general.changeCount == changeCount else {
                report("剪切板已改变 · 本次未粘贴")
                return
            }
            guard target.isActive else {
                if attempts > 1 { self.postPaste(to: target, changeCount: changeCount, attempts: attempts - 1, report: report) }
                else { report("已复制 · 无法恢复原应用的焦点") }
                return
            }
            self.refreshPasteAccess()
            if self.pasteAccess.accessibility && self.pasteAccess.pasteUsingMenu(in: target.processIdentifier) {
                report("已发送粘贴")
                return
            }
            guard self.simulateKeyboardPaste(to: target.processIdentifier) else {
                report("已复制 · 无法模拟粘贴按键")
                return
            }
            report("已发送粘贴")
        }
    }

    private func simulateKeyboardPaste(to pid: pid_t) -> Bool {
        guard let source = CGEventSource(stateID: .privateState),
              let down = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: false) else {
            return false
        }
        down.flags = .maskCommand
        up.flags = .maskCommand
        down.postToPid(pid)
        up.postToPid(pid)
        return true
    }

    func requestPasteAccess() {
        PasteAccess.request()
        refreshPasteAccess()
        if let settings = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(settings)
        }
    }

    func openDataDirectory() {
        do {
            try FileManager.default.createDirectory(at: dataDirectory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            NSWorkspace.shared.open(dataDirectory)
        } catch { status = error.localizedDescription }
    }

    func saveCommand(_ command: QuickCommand) {
        var updated = commands
        if let index = updated.firstIndex(where: { $0.id == command.id }) { updated[index] = command }
        else { updated.append(command) }
        persistCommands(updated)
    }

    func deleteCommand(_ id: UUID) { persistCommands(commands.filter { $0.id != id }) }

    private func persistCommands(_ updated: [QuickCommand]) {
        do {
            let data = try JSONEncoder().encode(updated)
            UserDefaults.standard.set(data, forKey: "quickCommands")
            commands = updated
        } catch { status = error.localizedDescription }
    }

    func runCommand(_ command: QuickCommand) {
        guard process == nil else { return }
        let task = Process()
        let output = Pipe()
        task.executableURL = URL(fileURLWithPath: "/bin/zsh")
        task.arguments = ["-lc", command.script]
        task.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser
        task.standardOutput = output
        task.standardError = output
        task.standardInput = FileHandle.nullDevice
        do { try task.run() }
        catch {
            commandOutput = error.localizedDescription
            return
        }
        process = task
        commandRunning = true
        commandOutput = "正在运行 \(command.name)…"
        DispatchQueue.global(qos: .utility).async { [weak self] in
            var captured = Data()
            var truncated = false
            let limit = 128 * 1024
            while let chunk = try? output.fileHandleForReading.read(upToCount: 8192), !chunk.isEmpty {
                let available = limit - captured.count
                captured.append(contentsOf: chunk.prefix(available))
                truncated = truncated || chunk.count > available
            }
            task.waitUntilExit()
            var result = String(decoding: captured, as: UTF8.self)
            if truncated { result += "\n输出已达到 128 KiB 上限。" }
            result += "\n退出状态 \(task.terminationStatus)"
            let display = result.trimmingCharacters(in: .newlines)
            DispatchQueue.main.async {
                self?.process = nil
                self?.commandRunning = false
                self?.commandOutput = display
            }
        }
    }

    func stopCommand() { if process?.isRunning == true { process?.terminate() } }

    @objc func toggleRack() {
        if rackVisible { rack?.hide() }
        else {
            if rack == nil { rack = RackPanel(app: self) }
            guard let rack else { return }
            rack.show()
        }
        rackVisible.toggle()
        UserDefaults.standard.set(rackVisible, forKey: "rackVisible")
    }

    @objc func toggleMonitor() {
        if monitorVisible {
            monitor?.orderOut(nil)
            sampleTimer?.invalidate()
            sampleTimer = nil
        } else {
            if monitor == nil {
                monitor = overlay(MonitorView(app: self), size: NSSize(width: 435, height: 87), name: "monitor")
                if let monitor, let frame = NSScreen.main?.visibleFrame, !monitor.setFrameUsingName("monitor") {
                    monitor.setFrameOrigin(NSPoint(x: frame.maxX - monitor.frame.width - 18, y: frame.maxY - monitor.frame.height - 18))
                }
            }
            sample = sampler.sample()
            monitor?.orderFrontRegardless()
            sampleTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
                guard let self else { return }
                self.sample = self.sampler.sample()
            }
        }
        monitorVisible.toggle()
    }

    private func overlay<V: View>(_ root: V, size: NSSize, name: String) -> NSPanel {
        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled, .nonactivatingPanel, .fullSizeContentView], backing: .buffered, defer: false)
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.contentViewController = NSHostingController(rootView: root)
        panel.setContentSize(size)
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.isMovableByWindowBackground = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.setFrameAutosaveName(name)
        return panel
    }

    private func installMenu() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "clipboard", accessibilityDescription: "AirTools")
        item.button?.toolTip = "AirTools"
        let menu = NSMenu()
        let items: [(String, Selector)] = [
            ("剪切板历史", #selector(openHistory)), ("快速命令", #selector(openCommands)),
            ("显示 / 隐藏晾衣架", #selector(toggleRack)), ("显示 / 隐藏资源监控", #selector(toggleMonitor)),
            ("设置", #selector(openSettings)), ("退出 AirTools", #selector(quit))
        ]
        for (title, action) in items {
            let entry = NSMenuItem(title: title, action: action, keyEquivalent: "")
            entry.target = self
            menu.addItem(entry)
        }
        item.menu = menu
        statusItem = item
    }

    private func installHotkeys() {
        let keys = GlobalHotkeys()
        let modifiers = cmdKey | optionKey
        let bindings: [(Int, String, (AirToolsApp) -> Void)] = [
            (kVK_ANSI_V, "⌥⌘V", { $0.show(.history) }),
            (kVK_ANSI_K, "⌥⌘K", { $0.show(.commands) }),
            (kVK_ANSI_R, "⌥⌘R", { $0.toggleRack() })
        ]
        for (key, label, action) in bindings {
            if !keys.register(key, modifiers: modifiers, action: { [weak self] in if let self { action(self) } }) {
                hotkeyErrors.append(label)
            }
        }
        for (index, key) in [kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5].enumerated() {
            if !keys.register(key, modifiers: modifiers, action: { [weak self] in
                guard let self, self.rackEntries.indices.contains(index) else { return }
                let entry = self.rackEntries[index]
                self.copy(entry, paste: true) { [weak self] message in self?.rack?.flash(entry, message: message) }
            }) {
                hotkeyErrors.append("⌥⌘\(index + 1)")
            }
        }
        hotkeys = keys
    }

    @objc private func openHistory() { show(.history) }
    @objc private func openCommands() { show(.commands) }
    @objc private func openSettings() { show(.settings) }
    @objc private func quit() { NSApp.terminate(nil) }
}

if CommandLine.arguments.contains("--self-test") {
    do { try runSelfTest() }
    catch {
        FileHandle.standardError.write(Data("macOS self-test failed: \(error)\n".utf8))
        exit(1)
    }
} else {
    let application = NSApplication.shared
    let delegate = AirToolsApp()
    application.delegate = delegate
    withExtendedLifetime(delegate) { application.run() }
}
