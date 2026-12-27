import Foundation

// Portrait reference at 430 pt wide: one toolbar, then four equally tall
// rows. Use the actual keyboard bounds, including on rotation and on iPad.
struct KeyboardMetrics {
    let bar: CGFloat
    let gap: CGFloat
    let keyHeight: CGFloat
    let previewHeight: CGFloat
    static let inset: CGFloat = 4
    static let belowBar: CGFloat = 4

    init(height: CGFloat) {
        let scale = min(1, max(0, (height - 170) / 102))
        bar = (32 + 13 * scale).rounded()
        gap = (4 + 7 * scale).rounded()
        keyHeight = max(1, (height - 2 * Self.inset - bar - Self.belowBar - gap * 3) / 4)
        previewHeight = min(40, bar - 4)
    }

    var characterHeight: CGFloat { keyHeight * 3 + gap * 2 }

    func centerY(row: Int) -> CGFloat { CGFloat(row) * (keyHeight + gap) + keyHeight / 2 }

    // Treat gaps symmetrically so every row centre maps to its glide template.
    func gridPoint(_ point: CGPoint, width: CGFloat) -> CGPoint {
        CGPoint(x: point.x * 11 / max(1, width), y: (point.y + gap / 2) / (keyHeight + gap))
    }
}

enum KeyWidths {
    static func tools(_ width: CGFloat) -> CGFloat { min(max(102, width * 0.30), 147) }

    static func bottom(width: CGFloat, simple: Bool, rtl: Bool, globe: Bool) -> (space: CGFloat, enter: CGFloat) {
        let ratio: CGFloat = simple ? (globe ? 0.34 : 0.40) : (globe ? 0.25 : 0.30)
        let count = CGFloat(4 + (globe ? 1 : 0) + (rtl ? 1 : 0) + (simple ? 0 : 2))
        let space = max(70, width * ratio)
        let previous = max(0, (width - space - count * 4) / count)
        return (space - previous * 0.2, previous * 1.2)
    }
}
