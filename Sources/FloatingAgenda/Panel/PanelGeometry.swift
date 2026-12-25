import AppKit

private extension NSRect {
    var area: CGFloat { isEmpty ? 0 : width * height }
}

/// 卡片版面常數（PLAN §4.1、§4.2）
enum PanelMetrics {
    static let width: CGFloat = 320
    /// 雙欄的欄距與總寬，每欄內容寬度和單欄相同
    static let columnGap: CGFloat = 24
    static let twoColumnWidth: CGFloat = width * 2 - padding * 2 + columnGap
    static let cornerRadius: CGFloat = 22
    static let padding: CGFloat = 16
    /// 螢幕邊界留白（預設位置用）
    static let screenInset: CGFloat = 20
    /// 建立面板時的暫定高度，第一次 onGeometryChange 就會被實際內容高度取代
    static let initialHeight: CGFloat = 200
    /// 收合模式頂部的專用拖曳區高度（PLAN §4.10）
    static let collapsedDragStripHeight: CGFloat = 24
    /// 角色模式：固定圖片 64×64pt，實際大小再乘上 `AppSettings.characterScale`
    static let characterSize: CGFloat = 64
    /// 角色四周的留白。面板大小＝看得到的內容大小，這段邊距留給角色自己畫的陰影
    static let characterPadding: CGFloat = 8
}

/// 面板用哪個角定位。
///
/// 完整與收合模式用**左上角**：寬度固定，高度隨內容變，使用者拖曳時抓的也是那一角。
///
/// 角色模式用**右下角**。計畫 §5.4 原本寫右上角，但那是在泡泡還沒做出來時定的：
/// 泡泡在角色圖片左邊、底部對齊角色圖片中線，於是**角色圖片的右下角永遠就是面板的右下角**
/// （泡泡高度 ≥ 角色圖片的一半，所以面板上緣一定由泡泡決定）。
/// 錨在右上角的話，泡泡一換行面板高度就變，底部跟著位移，角色圖片就會上下跑
/// （使用者 2026-09-23 實測回報）。錨在右下角，角色圖片才真的釘在定點。
enum PanelAnchor {
    case topLeft
    case topRight
    case bottomRight

    func point(of frame: NSRect) -> CGPoint {
        switch self {
        case .topLeft: CGPoint(x: frame.minX, y: frame.maxY)
        case .topRight: CGPoint(x: frame.maxX, y: frame.maxY)
        case .bottomRight: CGPoint(x: frame.maxX, y: frame.minY)
        }
    }

    func frame(at anchor: CGPoint, size: NSSize) -> NSRect {
        switch self {
        case .topLeft:
            NSRect(x: anchor.x, y: anchor.y - size.height,
                   width: size.width, height: size.height)
        case .topRight:
            NSRect(x: anchor.x - size.width, y: anchor.y - size.height,
                   width: size.width, height: size.height)
        case .bottomRight:
            NSRect(x: anchor.x - size.width, y: anchor.y,
                   width: size.width, height: size.height)
        }
    }
}

extension DisplayMode {
    var anchor: PanelAnchor {
        switch self {
        case .full, .collapsed: .topLeft
        case .character: .bottomRight
        }
    }

    /// 真實內容尺寸回報進來之前的暫定值
    var provisionalSize: NSSize {
        switch self {
        case .full, .collapsed:
            return NSSize(width: PanelMetrics.width, height: PanelMetrics.initialHeight)
        case .character:
            let side = PanelMetrics.characterSize + PanelMetrics.characterPadding * 2
            return NSSize(width: side, height: side)
        }
    }

    /// 角色模式沒有毛玻璃底與邊框，陰影由角色自己畫（計畫 §5.4）
    var wantsWindowShadow: Bool { self != .character }
}

extension PanelController {
    /// 還原時要用哪個錨點：存過而且還看得到就用存的，否則回預設位置。
    ///
    /// 抽成 static 純函式是為了可測——模式切換時「舊模式存什麼、新模式還原到哪」
    /// 是最容易寫錯的地方
    static func resolveAnchorPoint(for mode: DisplayMode,
                                   saved: CGPoint?,
                                   size: NSSize) -> CGPoint {
        if let saved, isUsable(frame: mode.anchor.frame(at: saved, size: size)) {
            return saved
        }
        return defaultAnchorPoint(for: mode, size: size)
    }

    /// 存的位置還能不能用。
    ///
    /// 只檢查錨點那一個點是不夠的（2026-09-18 code review 第 3 條）：
    /// 面板尺寸會隨內容變動，錨點在畫面內、整個面板卻大半在畫面外是做得到的。
    /// 這裡要求面板與某個螢幕的可視範圍有足夠的交集，否則就回預設位置。
    ///
    /// 高度門檻取 `min(40, 面板高度)`：角色模式的面板只有 80pt 見方，
    /// 寫死 40 對它仍然成立，但若之後有更小的內容，寫死值會讓它永遠判為不可用。
    static func isUsable(frame: NSRect) -> Bool {
        NSScreen.screens.contains { screen in
            let overlap = screen.visibleFrame.intersection(frame)
            return overlap.width >= frame.width / 2
                && overlap.height >= min(40, frame.height)
        }
    }

    /// 夾限要以哪個螢幕為基準。
    ///
    /// 用**目前模式的錨點**選，而不是用「交集面積最大」：上下排列的雙螢幕上，
    /// 卡片變高會讓下方螢幕的交集變大，依面積選就會把原本完整在上方螢幕的卡片
    /// 整個搬到下面去（codex 2026-09-21 指出）。錨點是使用者拖曳時定位的那個角，
    /// 也是尺寸伸縮時保持不動的點，拿它當基準最穩定。
    private static func anchorScreen(for frame: NSRect, anchor: PanelAnchor) -> NSScreen? {
        // 往內縮 1pt，避免面板上緣剛好貼齊 visibleFrame.maxY 時 contains 判為 false
        let point = anchor.point(of: frame)
        let probe = CGPoint(x: anchor == .topLeft ? point.x + 1 : point.x - 1,
                            y: point.y - 1)
        if let screen = NSScreen.screens.first(where: { $0.visibleFrame.contains(probe) }) {
            return screen
        }
        // 錨點不在任何螢幕上（例如面板大部分已在畫面外）才退回看交集
        return NSScreen.screens
            .filter { $0.visibleFrame.intersects(frame) }
            .max { $0.visibleFrame.intersection(frame).area < $1.visibleFrame.intersection(frame).area }
    }

    static func constrained(_ frame: NSRect, anchor: PanelAnchor) -> NSRect {
        guard let screen = anchorScreen(for: frame, anchor: anchor) else {
            return frame   // 完全不在任何螢幕上，交給 recoverIfOffscreen 處理
        }

        let visible = screen.visibleFrame
        var result = frame
        if result.maxX > visible.maxX { result.origin.x = visible.maxX - result.width }
        if result.minX < visible.minX { result.origin.x = visible.minX }
        if result.maxY > visible.maxY { result.origin.y = visible.maxY - result.height }
        if result.minY < visible.minY { result.origin.y = visible.minY }
        // 比螢幕還高時貼齊上緣——寧可露出上半部，日期與最近的行程都在上面
        if result.height > visible.height { result.origin.y = visible.maxY - result.height }
        return result
    }

    /// 預設位置。
    ///
    /// 「主螢幕」取 `NSScreen.screens.first`（有選單列的主要顯示器），
    /// 不是 `NSScreen.main`——後者是「目前有鍵盤焦點的螢幕」，多螢幕時會把面板丟到副螢幕。
    ///
    /// 完整／收合模式放右上角；角色模式放**右下角**（計畫 §5.4），
    /// 這樣泡泡往左長、卡片往左上長都還在畫面內。
    static func defaultAnchorPoint(for mode: DisplayMode, size: NSSize) -> CGPoint {
        guard let screen = NSScreen.screens.first ?? NSScreen.main else {
            return CGPoint(x: PanelMetrics.screenInset + size.width,
                           y: size.height + PanelMetrics.screenInset)
        }
        let visible = screen.visibleFrame
        let inset = PanelMetrics.screenInset
        switch mode {
        case .full, .collapsed:
            return CGPoint(x: visible.maxX - size.width - inset, y: visible.maxY - inset)
        case .character:
            // 右下角內縮。錨點就是右下角，所以不必再加上高度
            return CGPoint(x: visible.maxX - inset, y: visible.minY + inset)
        }
    }
}
