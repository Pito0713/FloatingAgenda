import SwiftUI
import XCTest
@testable import FloatingAgenda

final class CardPaletteTests: XCTestCase {
    func testHexInputIsNormalizedAndInvalidEditsCannotBecomeColors() throws {
        for raw in ["#00fFa0", "00FFA0", "  00ffa0\n"] {
            XCTAssertEqual(try XCTUnwrap(CardRGB(hex: raw)).hex, "#00FFA0")
        }
        for text in ["", "#FFF", "#FFFFFG", "+12345", "FFEECC00", "#FF EE12", "##112233", "１２３４５６"] {
            XCTAssertNil(CardRGB(hex: text), text)
        }
    }

    @MainActor
    func testPickerToHexRoundTrip() throws {
        for hex in ["#000000", "#FFFFFF", "#178A9F", "#AC12E1"] {
            let rgb = try XCTUnwrap(CardRGB(hex: hex))
            XCTAssertEqual(CardRGB(color: rgb.color)?.hex, hex)
        }
    }

    @MainActor
    func testSeparateAppearancesSurviveReopeningAndReset() throws {
        let (settings, store) = Fixture.settingsWithStore()
        settings.opacity = 0.65
        let keys = store.allPersistedKeys
        for (index, tone) in CardTone.allCases.enumerated() {
            settings.cardThemes.light.colors[tone] = CardRGB(hex: "#55BB0\(index)")
            settings.cardThemes.dark.colors[tone] = CardRGB(hex: "#22AA0\(index)")
        }
        settings.cardThemes.light.tintPercent = 81
        settings.cardThemes.dark.tintPercent = 15
        let reopened = AppSettings(defaults: store)
        XCTAssertEqual(reopened.cardThemes, settings.cardThemes)
        XCTAssertEqual(reopened.cardThemes.dark.colors.count, 6)
        XCTAssertNotEqual(reopened.cardThemes.light, reopened.cardThemes.dark)
        reopened.cardThemes.light = CardPalette()
        let restored = AppSettings(defaults: store)
        XCTAssertEqual(restored.cardThemes.light, CardPalette())
        XCTAssertEqual(restored.cardThemes.dark, settings.cardThemes.dark)
        restored.cardThemes.dark = CardPalette()
        XCTAssertEqual(store.allPersistedKeys, keys)
        XCTAssertEqual(restored.opacity, 0.65)
    }

    func testMalformedStorageIsIgnoredPerField() {
        let themes = CardThemes(stored: ["light": ["body": "z", "title": "#010203", "tint": "101",
                                                   "extra": "000000"], "dark": 22] as [String: Any])
        XCTAssertEqual(themes.dark, CardPalette())
        XCTAssertEqual(themes.light.stored, ["title": "#010203"])
        XCTAssertEqual(themes.light.tintPercent, 42)
        XCTAssertEqual(CardPalette(stored: ["tint": "-1"]).tintPercent, 42)
    }

    func testContrastFollowsColorAndTint() {
        XCTAssertEqual(CardRGB(0, 0, 0).contrast(with: CardRGB(1, 1, 1)), 21, accuracy: 0.001)
        var palette = CardPalette()
        XCTAssertTrue(palette.lowContrast(dark: false).isEmpty)
        XCTAssertTrue(palette.lowContrast(dark: true).isEmpty)
        palette.colors[.title] = CardRGB(0, 0, 0)
        palette.colors[.background] = CardRGB(0, 0, 0)
        palette.tintPercent = 100
        XCTAssertTrue(palette.lowContrast(dark: false).contains(.title))
        palette.tintPercent = 0
        XCTAssertFalse(palette.lowContrast(dark: false).contains(.title))
    }

    @MainActor
    func testEachColorReachesTheRenderedPreview() throws {
        func pixels(_ palette: CardPalette) throws -> Data {
            let content = CardColorPreview().environment(\.cardPalette, palette)
                .environment(\.colorScheme, .light)
            let image = try XCTUnwrap(ImageRenderer(content: content).cgImage)
            return try XCTUnwrap(image.dataProvider?.data as Data?)
        }
        let base = try pixels(CardPalette())
        for tone in CardTone.allCases {
            var palette = CardPalette()
            palette.colors[tone] = CardRGB(hex: "#CC00FF")
            let changed = try pixels(palette)
            XCTAssertEqual(changed.count, base.count)
            // 忽略漸層邊緣的微小取樣差異，必須有明顯的顏色變化。
            XCTAssertTrue(zip(base, changed).contains { abs(Int($0) - Int($1)) > 40 }, tone.label)
        }
    }
}
