import AppKit
import SwiftUI

private final class RackWindow: NSPanel {
    var handleClick: ((NSEvent) -> Bool)?

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    override func sendEvent(_ event: NSEvent) {
        if handleClick?(event) != true { super.sendEvent(event) }
    }
}

private final class RackHostingView: NSHostingView<RackFan> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

final class RackPanel: ObservableObject {
    @Published private(set) var layout: RackLayout
    @Published private(set) var hovered: UUID?
    @Published private(set) var collapsed: Bool
    @Published private(set) var feedback: (id: UUID, message: String)?

    private unowned let app: AirToolsApp
    private let defaults: UserDefaults
    private let window: RackWindow
    private let handleWindow: RackWindow
    private let handle = RackHandleView(frame: .zero)
    private var anchor: CGPoint?
    private var timer: Timer?
    private var screenObserver: NSObjectProtocol?
    private var drag: RackButtonDrag?
    private var expandedAtPress = false
    private var pressedCard: (id: UUID, action: RackCardAction)?
    private var lastCardHit = TimeInterval.zero
    private var feedbackWork: DispatchWorkItem?
    private var overButton = false
    private var hideWork: DispatchWorkItem?
    private var active = false

    var expanded: Bool { !collapsed }

    init?(app: AirToolsApp, defaults: UserDefaults = .standard) {
        guard let screen = NSScreen.screens.first else { return nil }
        self.app = app
        self.defaults = defaults
        collapsed = defaults.bool(forKey: "rackCollapsed")
        if let saved = defaults.array(forKey: "rackAnchor") as? [Double], saved.count == 2 {
            anchor = CGPoint(x: saved[0], y: saved[1])
        }
        let display = Self.screen(at: anchor) ?? screen
        let initialLayout = RackLayout(anchor: anchor, in: display.visibleFrame)
        layout = initialLayout
        window = RackWindow(contentRect: initialLayout.window, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        handleWindow = RackWindow(contentRect: Self.handleFrame(at: initialLayout.screenAnchor),
                                  styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.title = "AirTools · 晾衣架"
        window.backgroundColor = .clear
        window.isOpaque = false
        window.hasShadow = false
        window.isFloatingPanel = true
        window.hidesOnDeactivate = false
        window.becomesKeyOnlyIfNeeded = true
        window.level = .floating
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        window.ignoresMouseEvents = true
        window.handleClick = { [weak self] event in self?.handleClick(event) ?? false }
        handleWindow.title = "AirTools · 晾衣架按钮"
        handleWindow.backgroundColor = .clear
        handleWindow.isOpaque = false
        handleWindow.hasShadow = false
        handleWindow.isFloatingPanel = true
        handleWindow.hidesOnDeactivate = false
        handleWindow.becomesKeyOnlyIfNeeded = true
        handleWindow.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1)
        handleWindow.collectionBehavior = window.collectionBehavior
        handleWindow.contentView = handle
        handle.rack = self
        screenObserver = NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            self?.reposition()
        }
    }

    deinit {
        timer?.invalidate()
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
    }

    func show() {
        reposition()
        window.contentView = RackHostingView(rootView: RackFan(app: app, rack: self))
        active = true
        if expanded { window.orderFrontRegardless() }
        handleWindow.orderFrontRegardless()
        refreshHandle()
        trackPointer()
        let timer = Timer(timeInterval: 0.035, repeats: true) { [weak self] _ in self?.trackPointer() }
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    func hide() {
        active = false
        timer?.invalidate()
        timer = nil
        hovered = nil
        drag = nil
        pressedCard = nil
        handleWindow.orderOut(nil)
        window.orderOut(nil)
        window.contentView = nil
    }

    func toggleCollapsed() { setCollapsed(expanded) }

    private func setCollapsed(_ value: Bool) {
        hideWork?.cancel()
        if active && !value { window.orderFrontRegardless() }
        withAnimation(.easeInOut(duration: 0.10)) {
            collapsed = value
            hovered = nil
        }
        defaults.set(collapsed, forKey: "rackCollapsed")
        if active && value {
            let work = DispatchWorkItem { [weak self] in self?.window.orderOut(nil) }
            hideWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.10, execute: work)
        }
        refreshHandle()
    }

    func pressHandle(at screenPoint: CGPoint) {
        expandedAtPress = expanded
        drag = RackButtonDrag(start: screenPoint, anchor: layout.screenAnchor)
    }

    func dragHandle(to screenPoint: CGPoint) {
        guard let destination = drag?.destination(for: screenPoint) else { return }
        hovered = nil
        anchor = destination
        reposition()
    }

    func releaseHandle() {
        guard let drag else { return }
        self.drag = nil
        if drag.moved {
            anchor = layout.screenAnchor
            defaults.set([layout.screenAnchor.x, layout.screenAnchor.y], forKey: "rackAnchor")
        } else {
            setCollapsed(expandedAtPress)
        }
    }

    func handleMenu() -> NSMenu {
        app.refreshPasteAccess()
        let menu = NSMenu()
        let shouldCollapse = expanded
        menu.addItem(RackMenuItem(shouldCollapse ? "收起晾衣架" : "展开晾衣架") { [weak self] in self?.setCollapsed(shouldCollapse) })
        menu.addItem(RackMenuItem("打开剪切板历史") { [weak self] in self?.app.show(.history) })
        menu.addItem(RackMenuItem("设置…") { [weak self] in self?.app.show(.settings) })
        if !app.pasteAccess.canPaste {
            menu.addItem(RackMenuItem(app.pasteAccess.menuTitle) { [weak self] in self?.app.requestPasteAccess() })
        }
        menu.addItem(RackMenuItem("恢复到右下角") { [weak self] in self?.resetPosition() })
        menu.addItem(.separator())
        menu.addItem(RackMenuItem("隐藏晾衣架") { [weak self] in self?.app.toggleRack() })
        return menu
    }

    private func handleClick(_ event: NSEvent) -> Bool {
        switch event.type {
        case .leftMouseDown:
            let point = layout.local(window.convertPoint(toScreen: event.locationInWindow))
            guard let (entry, action) = card(at: point) else { return false }
            pressedCard = (entry.id, action)
            return true
        case .leftMouseDragged:
            return pressedCard != nil
        case .leftMouseUp:
            guard let pressedCard else { return false }
            self.pressedCard = nil
            let point = layout.local(window.convertPoint(toScreen: event.locationInWindow))
            if let (entry, action) = card(at: point), entry.id == pressedCard.id, action == pressedCard.action {
                perform(action, on: entry)
            }
            return true
        default:
            return false
        }
    }

    func perform(_ action: RackCardAction, on entry: ClipboardEntry) {
        switch action {
        case .paste:
            app.copy(entry, paste: true) { [weak self] message in self?.flash(entry, message: message) }
        case .pin:
            if !app.toggleRackPin(entry) { flash(entry, message: "最多固定 4 条，留一格给新内容") }
        case .remove:
            app.removeFromRack(entry)
        }
    }

    private func card(at point: CGPoint) -> (ClipboardEntry, RackCardAction)? {
        guard expanded else { return nil }
        let entries = app.rackEntries
        let tiles = tiles(for: entries)
        guard let index = cardIndex(at: point, entries: entries, tiles: tiles) else { return nil }
        let entry = entries[index]
        let action = entry.id == hovered ? RackCardAction.at(point, in: tiles[index].rect) : .paste
        return (entry, action)
    }

    private func cardIndex(at point: CGPoint, entries: [ClipboardEntry], tiles: [RackTile]) -> Int? {
        if let current = entries.firstIndex(where: { $0.id == hovered }), tiles.indices.contains(current), tiles[current].contains(point) {
            return current
        }
        return tiles.firstIndex { $0.contains(point) }
    }

    func resetPosition() {
        anchor = nil
        defaults.removeObject(forKey: "rackAnchor")
        reposition()
    }

    func tiles(for entries: [ClipboardEntry]) -> [RackTile] {
        let index = entries.firstIndex { $0.id == hovered }
        let height = index.map { Self.previewHeight(entries[$0].content.title) } ?? 62
        return layout.tiles(itemCount: entries.count, hovered: index, hoverHeight: height)
    }

    func flash(_ entry: ClipboardEntry, message: String) {
        feedbackWork?.cancel()
        feedback = (entry.id, message)
        let work = DispatchWorkItem { [weak self] in self?.feedback = nil }
        feedbackWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.6, execute: work)
    }

    private static func previewHeight(_ text: String) -> CGFloat {
        let rect = (String(text.prefix(360)) as NSString).boundingRect(
            with: CGSize(width: 200, height: 200), options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: [.font: NSFont.systemFont(ofSize: 13)])
        return min(176, max(64, ceil(rect.height) + 37))
    }

    private func reposition() {
        guard let display = Self.screen(at: anchor) ?? NSScreen.screens.first else { return }
        let onDisplay = anchor.flatMap { display.frame.contains($0) ? $0 : nil }
        layout = RackLayout(anchor: onDisplay, in: display.visibleFrame)
        window.setFrame(layout.window, display: true)
        handleWindow.setFrame(Self.handleFrame(at: layout.screenAnchor), display: true)
    }

    private static func handleFrame(at center: CGPoint) -> CGRect {
        let size: CGFloat = 62
        return CGRect(x: center.x - size / 2, y: center.y - size / 2, width: size, height: size)
    }

    private func refreshHandle() {
        handle.update(expanded: expanded, highlighted: overButton, count: app.rackEntries.count)
    }

    private static func screen(at point: CGPoint?) -> NSScreen? {
        guard let point else { return nil }
        return NSScreen.screens.first { $0.frame.contains(point) }
    }

    private func trackPointer() {
        guard drag == nil, pressedCard == nil, active else { return }
        let point = layout.local(NSEvent.mouseLocation)
        let now = ProcessInfo.processInfo.systemUptime
        let onButton = layout.buttonContains(point)
        if onButton != overButton {
            overButton = onButton
        }

        let entries = app.rackEntries
        let tiles = expanded ? tiles(for: entries) : []
        let direct = cardIndex(at: point, entries: entries, tiles: tiles)

        window.ignoresMouseEvents = direct == nil
        refreshHandle()
        if let direct, entries.indices.contains(direct), expanded {
            lastCardHit = now
            setHovered(entries[direct].id)
        } else if onButton || now - lastCardHit > 0.16 {
            setHovered(nil)
        }
    }

    private func setHovered(_ id: UUID?) {
        guard hovered != id else { return }
        withAnimation(.easeOut(duration: 0.19)) { hovered = id }
    }

    static func testNativeButtonClick() -> Bool {
        _ = NSApplication.shared
        let suite = "AirTools.SelfTest.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suite) else { return false }
        defer { defaults.removePersistentDomain(forName: suite) }
        let app = AirToolsApp()
        guard let rack = RackPanel(app: app, defaults: defaults) else { return false }
        let point = rack.handleWindow.convertPoint(fromScreen: rack.layout.screenAnchor)
        guard let control = rack.handleWindow.contentView?.hitTest(point) as? RackHandleView else { return false }
        guard let down = NSEvent.mouseEvent(with: .leftMouseDown, location: point, modifierFlags: [], timestamp: 1,
                                            windowNumber: rack.handleWindow.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1),
              let up = NSEvent.mouseEvent(with: .leftMouseUp, location: point, modifierFlags: [], timestamp: 2,
                                          windowNumber: rack.handleWindow.windowNumber, context: nil, eventNumber: 2, clickCount: 1, pressure: 0) else { return false }
        control.mouseDown(with: down)
        control.mouseUp(with: up)
        guard rack.collapsed, defaults.bool(forKey: "rackCollapsed") else { return false }
        control.mouseDown(with: down)
        control.mouseUp(with: up)
        return rack.expanded && !defaults.bool(forKey: "rackCollapsed")
    }
}
