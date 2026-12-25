import AppKit

/// 使用者直接逗小精靈時播放的片段。皮膚的 `interactions` 用這些名稱當 key
enum CharacterInteractionClip: String, CaseIterable {
    /// 滑鼠剛移上來（播一次，接著進 `attentive`）
    case approach
    /// 滑鼠停在身上（循環）
    case attentive
    /// 在頭上來回摸（播一次）
    case pet
    /// 剛被拎起來（播一次，接著進 `held`）
    case lift
    /// 拎在半空中（循環）
    case held
    /// 放下落地（播一次）
    case drop

    var loops: Bool { self == .attentive || self == .held }
}

/// 一段互動動畫。fps 各自宣告，不跟待機動畫共用
struct CharacterClip {
    let frames: [CGImage]
    let fps: Int

    var duration: TimeInterval { Double(frames.count) / Double(max(1, fps)) }

    /// 循環片段繞回開頭，單次片段停在最後一格
    func frame(elapsed: TimeInterval, loops: Bool) -> CGImage? {
        guard !frames.isEmpty else { return nil }
        let index = Int(max(0, elapsed) * Double(max(1, fps)))
        return frames[loops ? index % frames.count : min(index, frames.count - 1)]
    }
}

/// 互動的狀態機：現在播哪一段、何時換下一段、怎樣才算「摸」。
///
/// 純計算、不碰 NSView 也不讀時鐘，時間一律由外面傳進來，才能用單元測試釘住。
/// 跟心情互相獨立：互動播完就回到當下的心情動畫。
struct CharacterInteraction {
    private(set) var clip: CharacterInteractionClip?
    private(set) var startedAt: TimeInterval = 0
    private(set) var isHovering = false
    var isLifted: Bool { clip == .lift || clip == .held }

    /// 摸頭要來回移動，單純滑過去不算。位置與距離都以角色邊長為 1 計算
    private static let strokeArea = CGRect(x: 0.15, y: 0.4, width: 0.7, height: 0.6)
    private static let strokeTravel: CGFloat = 0.6
    private static let strokeReversals = 2
    /// 小於這個距離當成手抖，不算換方向
    private static let strokeStep: CGFloat = 0.015

    private var previousPoint: CGPoint?
    private var direction: CGFloat = 0
    private var travel: CGFloat = 0
    private var reversals = 0

    mutating func start(_ next: CharacterInteractionClip?, at time: TimeInterval) {
        clip = next
        startedAt = time
        clearStroke()
    }

    mutating func setHovering(_ inside: Bool, at time: TimeInterval) {
        isHovering = inside
        clearStroke()
        // 摸頭與落地要播完，不因滑鼠進出而中斷；拎著的時候滑鼠一定在身上
        switch clip {
        case .pet, .lift, .held, .drop: return
        case .approach, .attentive, nil: start(inside ? .approach : nil, at: time)
        }
    }

    /// 單次片段播完就換下一段。皮膚沒提供的片段長度是 0，會直接跳過
    mutating func advance(at time: TimeInterval,
                          clips: [CharacterInteractionClip: CharacterClip]) {
        while let clip, !clip.loops {
            let end = startedAt + (clips[clip]?.duration ?? 0)
            guard time >= end else { return }
            start(clip == .lift ? .held : (isHovering ? .attentive : nil), at: end)
        }
    }

    /// 滑鼠在身上移動。`point` 是 0…1 的相對位置，y 往上。回傳這一下有沒有觸發摸頭
    mutating func stroke(to point: CGPoint, at time: TimeInterval) -> Bool {
        guard clip == .approach || clip == .attentive,
              Self.strokeArea.contains(point) else {
            clearStroke()
            return false
        }
        guard let previousPoint else {
            self.previousPoint = point
            return false
        }
        let distance = point.x - previousPoint.x
        guard abs(distance) >= Self.strokeStep else { return false }
        self.previousPoint = point

        let newDirection: CGFloat = distance > 0 ? 1 : -1
        if direction != 0, direction != newDirection { reversals += 1 }
        direction = newDirection
        travel += abs(distance)
        guard travel >= Self.strokeTravel, reversals >= Self.strokeReversals else { return false }
        start(.pet, at: time)
        return true
    }

    private mutating func clearStroke() {
        previousPoint = nil
        direction = 0
        travel = 0
        reversals = 0
    }
}
