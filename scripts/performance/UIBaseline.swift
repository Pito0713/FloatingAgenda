// 由 ui-baseline.sh 複製到暫存副本執行，不屬於測試套件。
import AppKit
import SwiftUI
import XCTest
@testable import FloatingAgenda

@MainActor
final class UIBaseline: XCTestCase {
    private func cpu() -> Double {
        var time = timespec()
        clock_gettime(CLOCK_THREAD_CPUTIME_ID, &time)
        return Double(time.tv_sec) * 1000 + Double(time.tv_nsec) / 1e6
    }

    private func pump(_ seconds: Double) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }

    private func summary(_ values: [Double]) -> String {
        let sorted = values.sorted()
        return String(format: "p50 %.2f ms, max %.2f ms", sorted[sorted.count / 2], sorted.last ?? 0)
    }

    /// 行程 6、提醒 6、排程 3、專案 6，內容全部虛構。
    private func fill() {
        let now = Date()
        let events = (0..<6).map {
            Fixture.event("行程 \($0)", start: now.addingTimeInterval(Double($0) * 3600 - 600),
                          end: now.addingTimeInterval(Double($0) * 3600 + 1800))
        }
        let reminders = (0..<6).map {
            Fixture.reminder("提醒 \($0)", due: now.addingTimeInterval(Double($0 - 4) * 7200 - 60), dueHasTime: true)
        }
        let todos = [1, 0, 2, 2, 4, 3]
        let projects = todos.enumerated().map { index, count in
            ProjectItem(id: "P\(index)", name: "專案 \(index)", status: .yellow, statusText: "🟡 進行中",
                        updated: now, done: 3, total: 8,
                        openTodos: (0..<count).map { "第 \($0) 項" + String(repeating: "待辦說明", count: 12) },
                        blocker: index < 3 ? String(repeating: "等待回覆", count: 5 + index * 8) : nil,
                        fileURL: URL(fileURLWithPath: "/tmp/P\(index)/latest.md"))
        }
        let schedules = Array(MockData.schedules().prefix(3))
        AgendaStore.shared.eventsState = .loaded(items: events, total: events.count)
        AgendaStore.shared.setRemindersState(.loaded(items: reminders, total: reminders.count))
        ProjectStore.shared.state = .loaded(items: projects, total: projects.count)
        ScheduleStore.shared.state = .loaded(items: schedules, total: schedules.count)
    }

    private func controller(_ mode: DisplayMode) -> PanelController {
        fill()
        let settings = Fixture.settings()
        settings.displayMode = mode
        let controller = PanelController(settings: settings)
        controller.panel.alphaValue = 0
        controller.panel.ignoresMouseEvents = true
        controller.show()
        pump(0.6)
        return controller
    }

    /// 每次操作後閒置 0.35 秒，接近真人節奏。連續觸發會讓 CPU 維持高頻，數字偏低約一半。
    private func measure(_ settle: Double = 0.35, _ action: () -> Void) -> Double {
        uiProbeCounts = [:]
        let start = cpu()
        action()
        pump(settle)
        return cpu() - start
    }

    private func roundTrip(_ there: String, _ back: String, _ go: () -> Void, _ goBack: () -> Void) {
        var out: [Double] = [], home: [Double] = [], rows = 0
        for index in 0..<9 {
            let first = measure(action: go)
            let count = uiProbeCounts["eventRow"] ?? 0
            let second = measure(action: goBack)
            if index == 0 {
                print("UI \(there) 首次", String(format: "%.2f ms", first), "｜行程列計算", count)
            } else {
                rows = max(rows, count)
                out.append(first)
                home.append(second)
            }
        }
        print("UI \(there)", summary(out), "｜行程列計算最多", rows)
        print("UI \(back)", summary(home))
    }

    private func measure(action: () -> Void) -> Double { measure(0.35, action) }

    func testInteractions() throws {
        guard NSScreen.main != nil else { throw XCTSkip("需要圖形工作階段") }
        let panel = controller(.character)
        defer { panel.hide() }
        var heights: [Int] = []
        let token = NotificationCenter.default.addObserver(
            forName: NSWindow.didResizeNotification, object: panel.panel, queue: nil
        ) { _ in MainActor.assumeIsolated { heights.append(Int(panel.panelFrame.height)) } }
        defer { NotificationCenter.default.removeObserver(token) }

        let idle = cpu()
        pump(6)
        print("UI 角色待機", String(format: "%.3f%% 單核心", (cpu() - idle) / 60))

        roundTrip("角色 → 卡片", "卡片 → 角色", panel.toggleCharacterExpanded, panel.toggleCharacterExpanded)
        heights = []
        panel.toggleCharacterExpanded()
        pump(0.4)
        print("UI 展開時面板高度序列", heights)

        panel.setDisplayMode(.collapsed)
        pump(0.4)
        roundTrip("收合 → 完整", "完整 → 收合", { panel.setDisplayMode(.full) }, { panel.setDisplayMode(.collapsed) })

        panel.setDisplayMode(.full)
        pump(0.4)
        var hover: [Double] = []
        for index in 0..<14 {
            let cost = measure(0.12) { UIProbeHover.shared.on = index.isMultiple(of: 2) }
            if index > 1 { hover.append(cost) }
        }
        print("UI 滑鼠進出卡片", summary(hover))
    }
}
