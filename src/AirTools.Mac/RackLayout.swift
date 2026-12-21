import AppKit

struct RackTile {
    var rect: CGRect
    var angle: Double

    func contains(_ point: CGPoint) -> Bool {
        let radians = -angle * .pi / 180
        let x = point.x - rect.midX
        let y = point.y - rect.midY
        let unrotated = CGPoint(x: rect.midX + x * cos(radians) - y * sin(radians),
                                y: rect.midY + x * sin(radians) + y * cos(radians))
        return CGPath(roundedRect: rect, cornerWidth: 11, cornerHeight: 11, transform: nil).contains(unrotated)
    }
}

enum RackCardAction: Equatable {
    case paste, pin, remove

    static let controlSize: CGFloat = 21
    static let controlSpacing: CGFloat = 1
    static let controlInset: CGFloat = 5

    static func at(_ point: CGPoint, in expandedCard: CGRect) -> Self {
        let right = expandedCard.maxX - controlInset
        let top = expandedCard.minY + controlInset
        let remove = CGRect(x: right - controlSize, y: top, width: controlSize, height: controlSize)
        let pin = remove.offsetBy(dx: -controlSize - controlSpacing, dy: 0)
        if remove.contains(point) { return .remove }
        if pin.contains(point) { return .pin }
        return .paste
    }
}

struct RackButtonDrag {
    let start: CGPoint
    let anchor: CGPoint
    private(set) var moved = false

    mutating func destination(for point: CGPoint) -> CGPoint? {
        let dx = point.x - start.x
        let dy = point.y - start.y
        guard moved || hypot(dx, dy) > 4 else { return nil }
        moved = true
        return CGPoint(x: anchor.x + dx, y: anchor.y + dy)
    }
}

struct RackLayout {
    static let buttonSize: CGFloat = 44
    private static let margin: CGFloat = 32
    private static let gap: CGFloat = 8
    let screenAnchor: CGPoint
    let window: CGRect
    let button: CGPoint
    let inward: CGFloat
    let vertical: CGFloat

    init(anchor: CGPoint?, in screen: CGRect) {
        let margin = Self.margin
        let requested = anchor ?? CGPoint(x: screen.maxX - margin, y: screen.minY + margin)
        let x = min(max(requested.x, screen.minX + margin), screen.maxX - margin)
        let y = min(max(requested.y, screen.minY + margin), screen.maxY - margin)
        let opensLeft = x >= screen.midX
        let opensUp = y <= screen.midY
        let roomX = opensLeft ? x - screen.minX : screen.maxX - x
        let roomY = opensUp ? screen.maxY - y : y - screen.minY
        let width = min(414, roomX + margin)
        let height = min(445, roomY + margin)
        window = CGRect(x: opensLeft ? x + margin - width : x - margin,
                        y: opensUp ? y - margin : y + margin - height, width: width, height: height)
        screenAnchor = CGPoint(x: x, y: y)
        button = CGPoint(x: x - window.minX, y: window.maxY - y)
        inward = opensLeft ? -1 : 1
        vertical = opensUp ? -1 : 1
    }

    func local(_ point: CGPoint) -> CGPoint {
        CGPoint(x: point.x - window.minX, y: window.maxY - point.y)
    }

    func buttonContains(_ point: CGPoint) -> Bool {
        hypot(point.x - button.x, point.y - button.y) <= Self.buttonSize / 2 + 1
    }

    func tiles(itemCount: Int, hovered: Int?, hoverHeight: CGFloat) -> [RackTile] {
        let start: CGFloat = Self.buttonSize / 2 + 12
        let end = window.height - Self.margin - 8
        let normalHeight: CGFloat = 32
        let previewHeight = max(36, min(hoverHeight, end - start - CGFloat(max(0, itemCount - 1)) * (36 + Self.gap)))
        let sizes: [CGSize] = (0..<itemCount).map { index in
            if index == hovered { return CGSize(width: 292, height: previewHeight) }
            if let hovered, abs(hovered - index) == 1 { return CGSize(width: 200, height: 36) }
            return CGSize(width: 156, height: normalHeight)
        }
        var cursor = start
        let centers = sizes.map { size in
            let center = cursor + size.height / 2
            cursor += size.height + Self.gap
            return center
        }
        var shift: CGFloat = 0
        if let hovered, centers.indices.contains(hovered) {
            let idle = start + normalHeight / 2 + CGFloat(hovered) * (normalHeight + Self.gap)
            shift = min(max(idle - centers[hovered], -8), end - (cursor - Self.gap))
        }
        let span = CGFloat(max(5, itemCount)) * (normalHeight + Self.gap)
        return sizes.enumerated().map { index, size in
            let distance = centers[index] + shift
            let t = min(max((distance - start) / span, 0), 1)
            let bow = 64 * sin(.pi * t)
            let width = min(size.width, window.width - Self.margin - bow + 10)
            let edge = button.x - inward * 22 + inward * bow
            let centerX = edge + inward * width / 2
            let centerY = button.y + vertical * distance
            let angle = index == hovered ? 0 : -inward * vertical * 7 * cos(.pi * t)
            return RackTile(rect: CGRect(x: centerX - width / 2, y: centerY - size.height / 2, width: width, height: size.height),
                            angle: angle)
        }
    }
}
