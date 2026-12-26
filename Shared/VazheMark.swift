import SwiftUI

// The app's waveform and smile, rendered at toolbar scale.
struct VazheMark: View {
    var body: some View {
        Canvas { context, size in
            let scale = min(size.width, size.height) / 1024
            var wave = Path()
            for (x, y, end) in [(206, 407, 479), (358, 295, 582), (510, 394, 692), (662, 295, 582), (814, 407, 479)] {
                wave.move(to: CGPoint(x: CGFloat(x) * scale, y: CGFloat(y) * scale))
                wave.addLine(to: CGPoint(x: CGFloat(x) * scale, y: CGFloat(end) * scale))
            }
            let stroke = StrokeStyle(lineWidth: 76 * scale, lineCap: .round)
            context.stroke(wave, with: .color(.mintKey), style: stroke)
            var smile = Path()
            smile.move(to: CGPoint(x: 270 * scale, y: 733 * scale))
            smile.addQuadCurve(
                to: CGPoint(x: 750 * scale, y: 733 * scale), control: CGPoint(x: 510 * scale, y: 889 * scale))
            context.stroke(smile, with: .color(.white), style: stroke)
        }
        .aspectRatio(1, contentMode: .fit)
        .background(
            LinearGradient(
                colors: [Color(red: 0.067, green: 0.212, blue: 0.29), .night],
                startPoint: .topLeading, endPoint: .bottomTrailing), in: Circle())
    }
}
