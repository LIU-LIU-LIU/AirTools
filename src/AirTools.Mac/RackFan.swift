import SwiftUI

struct RackFan: View {
    @ObservedObject var app: AirToolsApp
    @ObservedObject var rack: RackPanel
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let dots: [UInt32] = [0xFF7A6B, 0xFFB454, 0xF5D04C, 0x6FCF8E, 0x5AB0F0]
    private var dark: Bool { colorScheme == .dark }
    private var surface: Color { color(dark ? 0x2B2B2F : 0xFCFCFD).opacity(dark ? 0.94 : 0.97) }
    private var stroke: Color { (dark ? Color.white : Color.black).opacity(dark ? 0.15 : 0.12) }
    private var ink: Color { color(dark ? 0xF3F3F3 : 0x1B1B1F) }
    private var secondary: Color { color(dark ? 0xA8A8AE : 0x5F6168) }
    private var accent: Color { color(dark ? 0x6CB4FF : 0x0F6CBD) }

    var body: some View {
        let entries = app.rackEntries
        let tiles = rack.tiles(for: entries)
        ZStack(alignment: .topLeading) {
            Color.clear.allowsHitTesting(false)
            ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                let tile = tiles[index]
                let expanded = rack.hovered == entry.id
                item(entry, index: index, expanded: expanded)
                    .frame(width: tile.rect.width, height: tile.rect.height)
                    .background { shape(radius: 11) }
                    .rotationEffect(.degrees(tile.angle))
                    .modifier(TilePosition(tile: tile, rack: rack, index: index, count: entries.count))
                    .zIndex(expanded ? 2 : 1)
            }
        }
        .frame(width: rack.layout.window.width, height: rack.layout.window.height)
        .transaction { if reduceMotion { $0.animation = nil } }
    }

    private func item(_ entry: ClipboardEntry, index: Int, expanded: Bool) -> some View {
        let preview = String(entry.content.title.prefix(360)).trimmingCharacters(in: .whitespacesAndNewlines)
        let oneLine = preview.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let feedback = rack.feedback.flatMap { $0.id == entry.id ? $0.message : nil }
        return ZStack(alignment: .topTrailing) {
            Button {
                rack.perform(.paste, on: entry)
            } label: {
                HStack(alignment: expanded ? .top : .center, spacing: 9) {
                    Circle().fill(color(dots[index])).frame(width: 8, height: 8)
                        .padding(.top, expanded ? 5 : 0)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(expanded ? preview : oneLine)
                            .font(.system(size: expanded ? 13 : 12))
                            .lineLimit(expanded ? 7 : 1)
                            .foregroundStyle(ink)
                            .frame(maxWidth: .infinity, maxHeight: expanded ? .infinity : nil, alignment: .topLeading)
                        if expanded {
                            Text(feedback ?? "点击粘贴 · ⌥⌘\(index + 1)")
                                .font(.system(size: 11)).lineLimit(1)
                                .foregroundStyle(feedback != nil ? accent : secondary)
                        }
                    }
                    if !expanded && app.isRackPinned(entry) {
                        Image(systemName: "pin.fill").font(.system(size: 10)).foregroundStyle(accent)
                    }
                }
                .padding(.leading, 12).padding(.trailing, expanded ? 53 : 10)
                .padding(.vertical, expanded ? 9 : 0)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: expanded ? .topLeading : .leading)
                .contentShape(RoundedRectangle(cornerRadius: 11))
            }
            .buttonStyle(.plain)
            if expanded {
                HStack(spacing: RackCardAction.controlSpacing) {
                    miniButton(app.isRackPinned(entry) ? "pin.fill" : "pin", label: app.isRackPinned(entry) ? "取消固定" : "固定") {
                        rack.perform(.pin, on: entry)
                    }
                    miniButton("xmark", label: "取下（历史中仍保留）") { rack.perform(.remove, on: entry) }
                }
                .padding(RackCardAction.controlInset)
            }
        }
        .contextMenu {
            Button(app.isRackPinned(entry) ? "取消固定" : "固定") { rack.perform(.pin, on: entry) }
            Button("取下（历史中仍保留）") { rack.perform(.remove, on: entry) }
            Divider()
            Button("复制") { app.copy(entry, paste: false) { rack.flash(entry, message: $0) } }
            Button("打开剪切板历史") { app.show(.history) }
            if !app.pasteAccess.canPaste {
                Button(app.pasteAccess.menuTitle, action: app.requestPasteAccess)
            }
        }
    }

    private func miniButton(_ icon: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 10, weight: .medium))
                .foregroundStyle(icon == "pin.fill" ? accent : secondary)
                .frame(width: RackCardAction.controlSize, height: RackCardAction.controlSize).contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(label).accessibilityLabel(label)
    }

    private func shape(radius: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: radius)
            .fill(surface)
            .overlay(RoundedRectangle(cornerRadius: radius).strokeBorder(stroke))
            .shadow(color: .black.opacity(dark ? 0.32 : 0.18), radius: 6, y: 3)
    }

    private func color(_ hex: UInt32) -> Color {
        Color(red: Double((hex >> 16) & 255) / 255, green: Double((hex >> 8) & 255) / 255, blue: Double(hex & 255) / 255)
    }
}

private struct TilePosition: ViewModifier {
    let tile: RackTile
    let rack: RackPanel
    let index: Int
    let count: Int

    func body(content: Content) -> some View {
        content.scaleEffect(rack.expanded ? 1 : 0.25)
            .opacity(rack.expanded ? 1 : 0)
            .position(rack.expanded ? CGPoint(x: tile.rect.midX, y: tile.rect.midY) : rack.layout.button)
            .animation(.spring(response: 0.34, dampingFraction: 0.72)
                .delay(Double(rack.expanded ? index : count - 1 - index) * 0.03), value: rack.expanded)
            .allowsHitTesting(rack.expanded)
            .accessibilityHidden(!rack.expanded)
    }
}
