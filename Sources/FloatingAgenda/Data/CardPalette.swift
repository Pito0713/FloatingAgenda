import SwiftUI

/// 只保存 24 位元 sRGB。透明度另外設定，避免文字被調成不可見。
struct CardRGB: Equatable, Sendable {
    let red: Double
    let green: Double
    let blue: Double

    init(_ red: Double, _ green: Double, _ blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    init?(hex: String) {
        let text = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        let digits = text.dropFirst(text.hasPrefix("#") ? 1 : 0)
        guard digits.utf8.count == 6, digits.allSatisfy({ $0.isASCII && $0.isHexDigit }),
              let value = UInt32(digits, radix: 16) else { return nil }
        self.init(Double(value >> 16) / 255, Double(value >> 8 & 255) / 255, Double(value & 255) / 255)
    }

    @MainActor init?(color: Color) {
        guard let rgb = NSColor(color).usingColorSpace(.sRGB) else { return nil }
        let components = [rgb.redComponent, rgb.greenComponent, rgb.blueComponent]
        guard components.allSatisfy(\.isFinite) else { return nil }
        let values = components.map { (Double(min(1, max(0, $0))) * 255).rounded() / 255 }
        self.init(values[0], values[1], values[2])
    }

    var hex: String {
        let bytes = [red, green, blue].map { Int(($0 * 255).rounded()) }
        return String(format: "#%02X%02X%02X", bytes[0], bytes[1], bytes[2])
    }

    var color: Color { Color(.sRGB, red: red, green: green, blue: blue) }

    func over(_ base: Self, opacity: Double) -> Self {
        func blend(_ a: Double, _ b: Double) -> Double { a * opacity + b * (1 - opacity) }
        return Self(blend(red, base.red), blend(green, base.green), blend(blue, base.blue))
    }

    // WCAG 2.2 相對亮度。實際毛玻璃下的桌布無法由色票推知。
    private var luminance: Double {
        func linear(_ c: Double) -> Double {
            c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }

    func contrast(with other: Self) -> Double {
        let a = luminance, b = other.luminance
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }
}

enum CardTone: String, CaseIterable, Sendable {
    case title, body, detail, accent, warning, background

    var label: String {
        switch self {
        case .title: "主標題"
        case .body: "內文"
        case .detail: "提示文字"
        case .accent: "強調色"
        case .warning: "警告色"
        case .background: "背景色"
        }
    }

    /// 系統文字色以不透明底色上的代表值顯示於色票。未覆寫時實際繪製仍用系統色。
    func sample(dark: Bool) -> CardRGB {
        switch self {
        case .title, .body: dark ? CardRGB(0.87, 0.88, 0.89) : CardRGB(0.14, 0.14, 0.14)
        case .detail: dark ? CardRGB(0.68, 0.69, 0.71) : CardRGB(0.33, 0.34, 0.36)
        case .accent: dark ? CardRGB(0.47, 0.85, 0.84) : CardRGB(0.03, 0.36, 0.39)
        case .warning: dark ? CardRGB(1, 0.58, 0.57) : CardRGB(0.70, 0.10, 0.18)
        case .background: dark ? CardRGB(0.105, 0.13, 0.17) : CardRGB(0.975, 0.983, 0.995)
        }
    }
}

struct CardPalette: Equatable, Sendable {
    static let defaultTint = 42
    var colors: [CardTone: CardRGB] = [:]
    var tintPercent = defaultTint
    var opacity: Double { Double(tintPercent) / 100 }

    init(stored: [String: Any] = [:]) {
        for tone in CardTone.allCases {
            if let text = stored[tone.rawValue] as? String {
                colors[tone] = CardRGB(hex: text)
            }
        }
        if let text = stored["tint"] as? String, let value = Int(text), (0...100).contains(value) {
            tintPercent = value
        }
    }

    var stored: [String: String] {
        var values = Dictionary(uniqueKeysWithValues: colors.map { ($0.key.rawValue, $0.value.hex) })
        if tintPercent != Self.defaultTint { values["tint"] = String(tintPercent) }
        return values
    }

    func sample(_ tone: CardTone, dark: Bool) -> CardRGB {
        colors[tone] ?? tone.sample(dark: dark)
    }

    func previewBackground(dark: Bool) -> CardRGB {
        let base = CardTone.background.sample(dark: dark)
        return colors[.background]?.over(base, opacity: opacity) ?? base
    }

    func lowContrast(dark: Bool) -> [CardTone] {
        let background = previewBackground(dark: dark)
        return CardTone.allCases.filter {
            $0 != .background && sample($0, dark: dark).contrast(with: background) < 4.5
        }
    }
}

struct CardThemes: Equatable, Sendable {
    var light: CardPalette
    var dark: CardPalette

    init(stored: Any? = nil) {
        let values = stored as? [String: Any]
        light = CardPalette(stored: values?["light"] as? [String: Any] ?? [:])
        dark = CardPalette(stored: values?["dark"] as? [String: Any] ?? [:])
    }

    var stored: [String: [String: String]] {
        ["light": light.stored, "dark": dark.stored].filter { !$0.value.isEmpty }
    }
}
