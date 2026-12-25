import SwiftUI

/// 日期列右側的靜態遠景，左側留給日期與角色。不使用圖片資源、計時器或額外視窗。
struct HorizonView: View {
    @Environment(\.colorScheme) private var scheme
    private var night: Bool { scheme == .dark }

    var body: some View {
        Canvas { context, size in
            let bounds = CGRect(origin: .zero, size: size)
            context.fill(Path(bounds), with: .linearGradient(
                Gradient(colors: night ? [Color(hex: 0x18294a), Color(hex: 0x61709a)]
                                       : [Color(hex: 0xc9e7f2), Color(hex: 0xffe5c4)]),
                startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            context.translateBy(x: size.width - 180, y: 0)
            var skyContext = context
            let scale = size.height / 62
            skyContext.translateBy(x: 97 * (1 - scale), y: 0)
            skyContext.scaleBy(x: scale, y: scale)
            sky(in: &skyContext)
            context.scaleBy(x: 1, y: scale)
            ridge(in: &context, color: night ? 0x434e80 : 0x9abcd0,
                  heights: [49, 40, 36, 26, 30, 25, 36, 34, 27, 30, 22, 25, 15, 19])
            ridge(in: &context, color: night ? 0x273d63 : 0x64a0ab,
                  heights: [50, 46, 39, 41, 34, 32, 40, 42, 37, 39, 30, 28, 32, 21])
            ridge(in: &context, color: night ? 0x182d46 : 0x32767e,
                  heights: [57, 54, 51, 46, 40, 46, 49, 52, 48, 44, 41, 35, 37, 31])
            forest(in: &context)
        }
        .mask {
            LinearGradient(stops: [.init(color: .clear, location: 0.44), .init(color: .black, location: 0.71)],
                           startPoint: .leading, endPoint: .trailing)
        }
        .mask {
            LinearGradient(stops: [.init(color: .black, location: 0.62), .init(color: .clear, location: 1)],
                           startPoint: .top, endPoint: .bottom)
        }
    }

    private func sky(in context: inout GraphicsContext) {
        let disk = Path(ellipseIn: CGRect(x: 87, y: 13, width: 21, height: 21))
        if night {
            let cut = Path(ellipseIn: CGRect(x: 93, y: 9, width: 19, height: 19))
            context.fill(disk.subtracting(cut), with: .color(Color(hex: 0xffedc1)))
            for (x, y) in [(38, 16), (62, 10), (75, 22), (117, 8), (132, 17), (110, 24), (47, 9)] {
                context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: 1, height: 1)), with: .color(.white))
            }
        } else {
            context.fill(disk, with: .color(Color(hex: 0xff995f)))
            for (x, y) in [(52, 13), (64, 18), (71, 10)] {
                var bird = Path()
                bird.move(to: CGPoint(x: x - 3, y: y - 1))
                bird.addQuadCurve(to: CGPoint(x: x, y: y + 1), control: CGPoint(x: x - 1, y: y - 1))
                bird.addQuadCurve(to: CGPoint(x: x + 3, y: y - 1), control: CGPoint(x: x + 1, y: y - 1))
                context.stroke(bird, with: .color(Color(hex: 0x395e72)), lineWidth: 0.85)
            }
        }
    }

    private func ridge(in context: inout GraphicsContext, color: UInt32, heights: [CGFloat]) {
        var path = Path()
        path.move(to: CGPoint(x: -6, y: 62))
        for (index, y) in heights.enumerated() {
            path.addLine(to: CGPoint(x: CGFloat(index) * 14, y: y))
        }
        path.addLine(to: CGPoint(x: 182, y: 62))
        context.fill(path, with: .color(Color(hex: color)))
    }

    private func forest(in context: inout GraphicsContext) {
        var trees = Path()
        for (index, height) in [4, 6, 5, 8, 6, 12, 7, 11, 15, 9, 14, 18, 14, 22, 17, 14, 19].enumerated() {
            let x = CGFloat(116 + index * 4)
            let base = 46 - CGFloat(index) * 0.62
            let h = CGFloat(height)
            trees.move(to: CGPoint(x: x, y: base - h))
            trees.addLine(to: CGPoint(x: x + h * 0.19, y: base))
            trees.addLine(to: CGPoint(x: x - h * 0.19, y: base))
            trees.closeSubpath()
        }
        context.fill(trees, with: .color(Color(hex: night ? 0x10233a : 0x235962)))
    }
}

private extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 255) / 255, green: Double((hex >> 8) & 255) / 255,
                  blue: Double(hex & 255) / 255)
    }
}
