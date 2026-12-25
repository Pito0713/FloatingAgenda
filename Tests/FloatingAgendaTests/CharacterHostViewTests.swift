import AppKit
import XCTest
@testable import FloatingAgenda

/// 角色固定圖片的繪圖與滑鼠。用 `cacheDisplay` 抓 `draw(_:)` 真正畫出來的內容，
/// `ImageRenderer` 畫不出 `NSViewRepresentable`。
@MainActor
final class CharacterHostViewTests: XCTestCase {
    private let side = PanelMetrics.characterSize + PanelMetrics.characterPadding * 2

    /// ⚠️ 角色**不能上下顛倒**。2026-09-22 踩過：`isFlipped = true` 疊上 `CGContext.draw`，
    /// 整隻倒過來而讀碼看不出來。逐點比對內嵌圖片的透明輪廓。
    func testPictureIsDrawnUprightAndInPlace() throws {
        let view = CharacterHostView(frame: NSRect(x: 0, y: 0, width: side, height: side))
        let rep = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: rep)
        let source = NSBitmapImageRep(cgImage: CharacterPicture.image)
        XCTAssertEqual([source.pixelsWide, source.pixelsHigh], [64, 64])

        let backing = CGFloat(rep.pixelsWide) / rep.size.width
        func drawn(_ x: Int, _ y: Int) -> Bool {
            let point = { (value: Int) in Int((PanelMetrics.characterPadding + CGFloat(value) + 0.5) * backing) }
            return (rep.colorAt(x: point(x), y: point(y))?.alphaComponent ?? 0) > 0.5
        }
        func expected(_ x: Int, _ y: Int) -> Bool { (source.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.5 }

        var mismatches = 0, flippedMismatches = 0
        for y in 0..<64 {
            for x in 0..<64 {
                if drawn(x, y) != expected(x, y) { mismatches += 1 }
                if drawn(x, y) != expected(x, 63 - y) { flippedMismatches += 1 }
            }
        }
        XCTAssertEqual(mismatches, 0)
        XCTAssertGreaterThan(flippedMismatches, 200, "圖片要上下不對稱，這條測試才抓得到顛倒")
    }

    // MARK: - 滑鼠

    private func event(_ type: NSEvent.EventType, x: CGFloat = 40) throws -> NSEvent {
        try XCTUnwrap(NSEvent.mouseEvent(with: type, location: NSPoint(x: x, y: 40), modifierFlags: [],
                                         timestamp: 0, windowNumber: 0, context: nil,
                                         eventNumber: 0, clickCount: 1, pressure: 1))
    }

    private func hosted() -> (NSWindow, CharacterHostView) {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: side, height: side),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let view = CharacterHostView(frame: window.contentLayoutRect)
        window.contentView?.addSubview(view)
        return (window, view)
    }

    func testClickExpands() throws {
        let (window, view) = hosted()
        defer { window.close() }
        var clicks = 0
        view.onClick = { clicks += 1 }
        view.mouseDown(with: try event(.leftMouseDown))
        view.mouseUp(with: try event(.leftMouseUp))
        XCTAssertEqual(clicks, 1)
        XCTAssertTrue(view.acceptsFirstMouse(for: nil), "面板不搶焦點，第一下點擊也要有效")
    }

    /// `performDrag` 會立刻返回，之後可能才收到 mouseUp，不能誤觸展開
    func testDragMovesOnceAndNeverClicks() throws {
        let (window, view) = hosted()
        defer { window.close() }
        var clicks = 0, drags = 0
        view.onClick = { clicks += 1 }
        view.dragWindow = { _, _ in drags += 1 }
        view.mouseDown(with: try event(.leftMouseDown))
        view.mouseDragged(with: try event(.leftMouseDragged, x: 50))
        view.mouseDragged(with: try event(.leftMouseDragged, x: 60))
        view.mouseUp(with: try event(.leftMouseUp, x: 60))
        XCTAssertEqual(drags, 1)
        XCTAssertEqual(clicks, 0)
    }

    func testRightClickUsesTheInjectedMenu() throws {
        let (window, view) = hosted()
        defer { window.close() }
        let menu = NSMenu()
        view.menuProvider = { menu }
        XCTAssertTrue(view.menu(for: try event(.rightMouseDown)) === menu)
    }

    // MARK: - 點擊與拖曳的門檻

    func testTinyMovementIsNotADrag() {
        let start = CGPoint(x: 100, y: 100)
        XCTAssertFalse(CharacterHostView.isDrag(from: start, to: start))
        XCTAssertFalse(CharacterHostView.isDrag(from: start, to: CGPoint(x: 102, y: 102)),
                       "對角線 2.8pt 仍在門檻內")
    }

    func testThresholdUsesDistanceNotPerAxis() {
        XCTAssertTrue(CharacterHostView.isDrag(from: .zero, to: CGPoint(x: 4, y: 0)))
        XCTAssertTrue(CharacterHostView.isDrag(from: .zero, to: CGPoint(x: 3, y: 3)),
                      "兩軸各 3pt 的距離是 4.24pt，應該算拖曳")
    }

    func testDragIsSymmetric() {
        let a = CGPoint(x: 10, y: 10), b = CGPoint(x: 20, y: 20)
        XCTAssertEqual(CharacterHostView.isDrag(from: a, to: b), CharacterHostView.isDrag(from: b, to: a))
    }
}
