import AppKit

final class RackMenuItem: NSMenuItem {
    private let handler: () -> Void

    init(_ title: String, handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(run), keyEquivalent: "")
        target = self
    }

    required init(coder: NSCoder) { fatalError("RackMenuItem is programmatic") }

    @objc private func run() { handler() }
}

final class RackHandleView: NSView {
    weak var rack: RackPanel?
    private var expanded = true
    private var highlighted = false
    private var count = 0
    private var angle: CGFloat = 0
    private var angleTimer: Timer?

    override init(frame: NSRect) {
        super.init(frame: frame)
        toolTip = "晾衣架 · 单击收起或展开 · 拖动换位置"
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel("晾衣架")
    }

    required init?(coder: NSCoder) { fatalError("RackHandleView is programmatic") }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var acceptsFirstResponder: Bool { false }

    override func mouseDown(with event: NSEvent) {
        guard let window else { return }
        rack?.pressHandle(at: window.convertPoint(toScreen: event.locationInWindow))
    }

    override func mouseDragged(with event: NSEvent) { rack?.dragHandle(to: NSEvent.mouseLocation) }
    override func mouseUp(with event: NSEvent) { rack?.releaseHandle() }
    override func menu(for event: NSEvent) -> NSMenu? { rack?.handleMenu() }

    override func accessibilityPerformPress() -> Bool {
        guard let rack else { return false }
        rack.toggleCollapsed()
        return true
    }

    func update(expanded: Bool, highlighted: Bool, count: Int) {
        guard expanded != self.expanded || highlighted != self.highlighted || count != self.count else { return }
        self.expanded = expanded
        animateAngle(to: expanded ? 0 : 90)
        self.highlighted = highlighted
        self.count = count
        setAccessibilityValue(expanded ? "已展开" : "已收起")
        needsDisplay = true
    }

    private func animateAngle(to target: CGFloat) {
        angleTimer?.invalidate()
        let start = angle
        let began = ProcessInfo.processInfo.systemUptime
        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] timer in
            guard let self else {
                timer.invalidate()
                return
            }
            let progress = min(1, (ProcessInfo.processInfo.systemUptime - began) / 0.26)
            let eased = 1 - pow(1 - progress, 3)
            self.angle = start + (target - start) * CGFloat(eased)
            self.needsDisplay = true
            if progress >= 1 { timer.invalidate() }
        }
        angleTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let size = RackLayout.buttonSize * (highlighted ? 1.08 : 1)
        let circle = CGRect(x: bounds.midX - size / 2, y: bounds.midY - size / 2, width: size, height: size)
        let path = NSBezierPath(ovalIn: circle)
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowBlurRadius = 6
        shadow.shadowOffset = NSSize(width: 0, height: -3)
        shadow.shadowColor = NSColor.black.withAlphaComponent(dark ? 0.32 : 0.18)
        shadow.set()
        (dark ? NSColor(srgbRed: 0.17, green: 0.17, blue: 0.18, alpha: 0.94) : NSColor.white.withAlphaComponent(0.97)).setFill()
        path.fill()
        NSGraphicsContext.restoreGraphicsState()

        (dark ? NSColor.white : .black).withAlphaComponent(dark ? 0.15 : 0.12).setStroke()
        path.lineWidth = 1
        path.stroke()
        let ink = dark ? NSColor(white: 0.95, alpha: 1) : NSColor(white: 0.11, alpha: 1)
        let symbol = NSImage.SymbolConfiguration(pointSize: 17, weight: .medium)
            .applying(.init(paletteColors: [ink]))
        if let image = NSImage(systemSymbolName: "clipboard", accessibilityDescription: nil)?.withSymbolConfiguration(symbol) {
            let rect = CGRect(x: bounds.midX - image.size.width / 2, y: bounds.midY - image.size.height / 2,
                              width: image.size.width, height: image.size.height)
            NSGraphicsContext.saveGraphicsState()
            let transform = NSAffineTransform()
            transform.translateX(by: bounds.midX, yBy: bounds.midY)
            transform.rotate(byDegrees: angle)
            transform.translateX(by: -bounds.midX, yBy: -bounds.midY)
            transform.concat()
            image.draw(in: rect)
            NSGraphicsContext.restoreGraphicsState()
        }
        if !expanded && count > 0 {
            let badge = CGRect(x: circle.maxX - 14, y: circle.maxY - 14, width: 17, height: 17)
            NSColor.systemBlue.setFill()
            NSBezierPath(ovalIn: badge).fill()
            let text = NSAttributedString(string: "\(count)", attributes: [.font: NSFont.systemFont(ofSize: 10, weight: .semibold),
                                                                           .foregroundColor: NSColor.white])
            let textSize = text.size()
            text.draw(at: CGPoint(x: badge.midX - textSize.width / 2, y: badge.midY - textSize.height / 2))
        }
    }
}
