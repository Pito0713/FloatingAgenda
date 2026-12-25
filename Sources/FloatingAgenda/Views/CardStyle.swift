import SwiftUI

/// 只傳給懸浮內容，選色器與還原按鈕不吃使用者的配色。
extension EnvironmentValues {
    @Entry var cardPalette = CardPalette()
}

enum CardInk {
    static let detail = Color.primary.opacity(0.76)
    static let accent = dynamic(.accent)
    static let urgent = dynamic(.warning)
    static let warning = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? NSColor(srgbRed: 1, green: 0.75, blue: 0.36, alpha: 1)
            : NSColor(srgbRed: 0.54, green: 0.31, blue: 0.01, alpha: 1)
    })

    private static func dynamic(_ tone: CardTone) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let rgb = tone.sample(dark: appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua)
            return NSColor(srgbRed: rgb.red, green: rgb.green, blue: rgb.blue, alpha: 1)
        })
    }
}

extension CardPalette {
    var title: Color { colors[.title]?.color ?? .primary }
    var weekday: Color { colors[.title]?.color ?? CardInk.urgent }
    var body: Color { colors[.body]?.color ?? .primary }
    var detail: Color { colors[.detail]?.color ?? CardInk.detail }
    var accent: Color { colors[.accent]?.color ?? CardInk.accent }
    var urgent: Color { colors[.warning]?.color ?? CardInk.urgent }
    var warning: Color { colors[.warning]?.color ?? CardInk.warning }
    var failure: Color { colors[.warning]?.color ?? detail }
    var button: Color { colors[.accent]?.color ?? detail }
}
