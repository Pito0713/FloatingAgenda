import AppKit
import SwiftUI

/// 角色模式待機時的固定圖片，只負責畫圖與分辨點擊、拖曳、右鍵。沒有計時器。
///
/// 同一塊區域要能**點**、能**拖**、能**右鍵**，三者不能互相吃掉（M9 計畫 §5.4）：
/// - `mouseDown` 記下起點，先不做任何事
/// - `mouseDragged` 超過 3pt 才呼叫 `performDrag`，這之後就不算點擊
/// - `mouseUp` 時若從未超過門檻，就當成點一下
///
/// 刻意不用 SwiftUI 的 `DragGesture` ＋ `onTapGesture`：
/// 在 nonactivating 的面板上，第一下點擊常常被系統吃掉（M1、M3 都踩過）。
final class CharacterHostView: NSView {
    var onClick: (() -> Void)?
    var menuProvider: (() -> NSMenu?)?
    /// 測試用的接縫：系統拖曳不能在單元測試裡真的跑
    var dragWindow: (NSWindow, NSEvent) -> Void = { window, event in
        window.performDrag(with: event)
    }

    private var mouseDownLocation: CGPoint?
    private var didDrag = false

    /// ⚠️ **不要設 `isFlipped = true`**。翻轉的 NSView 會替 CGContext 套上上下翻轉，
    /// 而 `CGContext.draw(_:in:)` 是由下往上畫，疊起來角色會上下顛倒（2026-09-22 踩過，
    /// `CharacterHostViewTests` 已把它釘住）。
    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let padding = PanelMetrics.characterPadding
        context.interpolationQuality = .none   // 像素要銳利
        context.draw(CharacterPicture.image, in: bounds.insetBy(dx: padding, dy: padding))
    }

    /// 面板不搶焦點，沒有這個第一下點擊會被系統吃掉
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        mouseDownLocation = event.locationInWindow
        didDrag = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = mouseDownLocation, !didDrag,
              Self.isDrag(from: start, to: event.locationInWindow), let window else { return }
        didDrag = true
        dragWindow(window, event)
    }

    override func mouseUp(with event: NSEvent) {
        defer {
            mouseDownLocation = nil
            didDrag = false
        }
        guard mouseDownLocation != nil, !didDrag else { return }
        onClick?()
    }

    override func menu(for event: NSEvent) -> NSMenu? { menuProvider?() }

    /// 超過這個距離就算拖曳，不算點擊
    static let dragThreshold: CGFloat = 3

    /// 判定純函式化，才能用單元測試釘住門檻行為
    static func isDrag(from start: CGPoint, to current: CGPoint) -> Bool {
        let dx = current.x - start.x
        let dy = current.y - start.y
        return (dx * dx + dy * dy).squareRoot() > dragThreshold
    }
}

/// 把 `CharacterHostView` 接進 SwiftUI。
struct CharacterLiveView: NSViewRepresentable {
    var onClick: () -> Void = {}
    var menu: () -> NSMenu? = { nil }

    func makeNSView(context: Context) -> CharacterHostView {
        let view = CharacterHostView(frame: .zero)
        apply(to: view)
        return view
    }

    func updateNSView(_ nsView: CharacterHostView, context: Context) { apply(to: nsView) }

    private func apply(to view: CharacterHostView) {
        view.onClick = onClick
        view.menuProvider = menu
    }
}
