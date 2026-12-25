import Foundation
import Observation

/// 對話泡泡的換頁節拍，由擁有顯示狀態的 `PanelController` 開關，畫面只跟著 `beat` 換下一則。
///
/// 不放在 View 裡：`PanelController` 會保留藏起來的畫面，而 SwiftUI 不再更新離開視窗的畫面，
/// 它裡面的計時器就停不下來（2026-12-25 原型實測，展開成卡片後仍持續觸發）。
@MainActor
@Observable
final class BubblePulse {
    private(set) var beat = 0
    @ObservationIgnored private nonisolated(unsafe) var timer: Timer?

    var isRunning: Bool { timer != nil }

    deinit { timer?.invalidate() }

    func setActive(_ active: Bool) {
        guard active != isRunning else { return }
        timer?.invalidate()
        timer = nil
        guard active else { return }
        let timer = Timer(timeInterval: BubbleRotation.interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.beat += 1 }
        }
        timer.tolerance = 1
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }
}
