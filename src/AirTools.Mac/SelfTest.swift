import AppKit

private struct SelfTestFailure: Error, CustomStringConvertible {
    let description: String
}

func runSelfTest() throws {
    func expect(_ condition: @autoclosure () -> Bool, _ message: String) throws {
        if !condition() { throw SelfTestFailure(description: message) }
    }

    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let file = directory.appendingPathComponent("history.json")
    let board = NSPasteboard.withUniqueName()
    defer {
        board.releaseGlobally()
        try? FileManager.default.removeItem(at: directory)
    }

    let history = ClipboardHistory(file: file, board: board)
    try expect(history.saveError == nil, "missing history should be treated as empty")
    try expect(ClipboardContent.text("AirTools 剪切板").write(to: board), "write text")
    try expect(history.poll(paused: false), "capture text")
    guard let text = history.entries.first else { throw SelfTestFailure(description: "missing text entry") }
    history.togglePin(text.id)
    try expect(history.matching("剪切板").first?.pinned == true, "search and pin text")
    ClipboardContent.text("ignored while paused").write(to: board)
    try expect(!history.poll(paused: true), "pause should ignore new clipboard contents")
    try expect(!history.poll(paused: false), "resume should not backfill paused contents")

    let url = directory.appendingPathComponent("test.txt")
    try Data("sample".utf8).write(to: url)
    ClipboardContent.files([url]).write(to: board)
    try expect(history.poll(paused: false), "capture file URL")
    try expect(history.entries.first?.content == .files([url]), "preserve file URL")

    let png = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+aG7sAAAAASUVORK5CYII=")!
    ClipboardContent.image(png, .png).write(to: board)
    try expect(history.poll(paused: false), "capture image")
    try expect(history.entries.first?.content == .image(png, .png), "preserve PNG data and format")
    let reloaded = ClipboardHistory(file: file, board: board)
    try expect(reloaded.entries.count == 2 && reloaded.entries.contains { $0.id == text.id && $0.pinned }, "persist files and pinned text without persisting images")

    board.clearContents()
    board.setString("private", forType: .string)
    board.setString("", forType: NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"))
    try expect(!history.poll(paused: false), "concealed clipboard contents should be ignored")
    try expect(history.copy(text), "restore history item to clipboard")
    try expect(board.string(forType: .string) == "AirTools 剪切板", "restore exact Unicode text")
    try expect(!history.poll(paused: false), "self-copies should not change history")
    history.clearUnpinned()
    try expect(history.entries.count == 1 && history.entries.first?.id == text.id, "clear should preserve pinned entries")

    let screen = CGRect(x: -1280, y: 20, width: 1280, height: 780)
    var gesture = RackButtonDrag(start: CGPoint(x: 10, y: 20), anchor: CGPoint(x: 30, y: 40))
    try expect(gesture.destination(for: CGPoint(x: 12, y: 22)) == nil && !gesture.moved, "a small click movement must not start a drag")
    try expect(gesture.destination(for: CGPoint(x: 20, y: 25)) == CGPoint(x: 40, y: 45) && gesture.moved, "drag preserves the grab offset")
    let anchors = [CGPoint(x: -1280, y: 20), CGPoint(x: 0, y: 20),
                   CGPoint(x: -1280, y: 800), CGPoint(x: 0, y: 800), CGPoint(x: -640, y: 410)]
    for anchor in anchors {
        let rack = RackLayout(anchor: anchor, in: screen)
        try expect(screen.contains(rack.window), "rack window must fit the display at any corner")
        try expect(rack.buttonContains(rack.local(rack.screenAnchor)), "rack button and pointer coordinates must agree")
        let idle = rack.tiles(itemCount: 5, hovered: nil, hoverHeight: 64)
        try expect(idle.count == 5 && rack.tiles(itemCount: 0, hovered: nil, hoverHeight: 64).isEmpty,
                   "the rack contains clipboard cards only")
        for index in 0..<5 {
            let open = rack.tiles(itemCount: 5, hovered: index, hoverHeight: 176)
            let localBounds = CGRect(origin: .zero, size: rack.window.size)
            try expect(open.allSatisfy { localBounds.contains($0.rect) }, "magnified cards must remain on-screen")
            let idleCenter = CGPoint(x: idle[index].rect.midX, y: idle[index].rect.midY)
            try expect(open[index].contains(idleCenter), "a magnified card must remain under its idle pointer")
            let preview = open[index].rect
            let controlsY = preview.minY + RackCardAction.controlInset + RackCardAction.controlSize / 2
            let removeX = preview.maxX - RackCardAction.controlInset - RackCardAction.controlSize / 2
            try expect(RackCardAction.at(CGPoint(x: removeX, y: controlsY), in: preview) == .remove, "remove control must not paste")
            try expect(RackCardAction.at(CGPoint(x: removeX - RackCardAction.controlSize - RackCardAction.controlSpacing, y: controlsY), in: preview) == .pin, "pin control must not paste")
        }
    }
    try expect(RackPanel.testNativeButtonClick(), "the native nonactivating panel must collapse and reopen on clicks")

    let sampler = SystemSampler()
    let initial = sampler.sample()
    try expect(initial.memory != "—" && initial.disk != "—", "read memory and volume capacity")
    var hasCPU = false
    var hasNetwork = false
    for _ in 0..<8 {
        Thread.sleep(forTimeInterval: 0.20)
        let next = sampler.sample()
        hasCPU = hasCPU || next.cpu.map { (0...100).contains($0) } == true
        hasNetwork = hasNetwork || next.network != "—"
        if hasCPU && hasNetwork { break }
    }
    try expect(hasCPU && hasNetwork, "read CPU and network deltas")
    print("macOS self-test passed: clipboard, persistence, privacy markers, rack layout, system metrics")
}
