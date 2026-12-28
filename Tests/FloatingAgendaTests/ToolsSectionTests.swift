import AppKit
import SwiftUI
import XCTest
@testable import FloatingAgenda

/// 卡片的工具區：排程 ＋ 快速啟動（使用者 2026-12-28 要求）。
/// 啟動動作一律用注入的替身，不執行任何指令。
@MainActor
final class ToolsSectionTests: XCTestCase {
    private let kickstart = ["/bin/launchctl", "kickstart", "gui/501/local.tool"]

    private func schedule(_ trigger: ScheduleTrigger, _ run: ScheduleRunState = .idle(lastExit: 0)) -> ScheduleItem {
        ScheduleItem(id: "local.tool", name: "tool", trigger: trigger, run: run, logURL: nil,
                     plistURL: URL(fileURLWithPath: "/tmp/local.tool.plist"))
    }

    private func shown(_ item: ScheduleItem, launcher: [String]) -> Int? {
        let state = PanelRootView.withoutLaunchers(.loaded(items: [item], total: 1),
                                                   launchers: [QuickLaunchItem(name: "tool", command: launcher)],
                                                   commands: ["local.tool": kickstart])
        guard case .loaded(let items, let total) = state, items.count == total else { return nil }
        return total
    }

    /// 同一個工具兩邊都有設定時只列一次
    func testManualScheduleWithTheSameCommandIsShownOnlyAsAButton() {
        XCTAssertEqual(shown(schedule(.none), launcher: kickstart), 0)
        XCTAssertEqual(shown(schedule(.none, .running(pid: 7)), launcher: kickstart), 0)
    }

    /// 按鈕看不到時刻與錯誤，這些資訊不能因為去重而消失
    func testScheduleKeepsItsRowWhenItSaysMoreThanTheButton() {
        XCTAssertEqual(shown(schedule(.interval(3600)), launcher: kickstart), 1, "有定時")
        XCTAssertEqual(shown(schedule(.none, .idle(lastExit: 1)), launcher: kickstart), 1, "上次失敗")
        XCTAssertEqual(shown(schedule(.none), launcher: ["/usr/bin/open", "/x"]), 1, "指令不同")
    }

    func testNoToolsMeansNoSection() {
        XCTAssertEqual(height(launchers: []), 0, accuracy: 0.5)
        XCTAssertGreaterThan(height(launchers: MockData.quickLaunchItems()), 50)
    }

    private func section(_ launchers: [QuickLaunchItem],
                         onLaunch: @escaping (QuickLaunchItem) -> Void = { _ in }) -> some View {
        ToolsSection(schedules: [], launchers: launchers, isExpanded: .constant(true), now: Date(), onLaunch: onLaunch)
            .frame(width: PanelMetrics.width - PanelMetrics.padding * 2)
    }

    private func height(launchers: [QuickLaunchItem]) -> CGFloat {
        NSHostingView(rootView: section(launchers)).fittingSize.height
    }

    /// 名稱與指令都可能重複，點哪一顆就要執行那一顆
    func testClickingAButtonLaunchesThatItemOnce() throws {
        guard NSScreen.main != nil else { throw XCTSkip("需要圖形工作階段") }
        let items = ["左", "右"].map { QuickLaunchItem(name: $0, command: ["/x/\($0)"]) }
        var launched: [String] = []
        let host = NSHostingView(rootView: section(items) { launched.append($0.name) })
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: host.fittingSize),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        // SwiftUI 只在已排上畫面的視窗處理點擊。全透明且不收真實滑鼠
        window.alphaValue = 0
        window.ignoresMouseEvents = true
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))

        for x in [host.frame.width * 0.75, host.frame.width * 0.25] {
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                window.sendEvent(try XCTUnwrap(NSEvent.mouseEvent(
                    with: type, location: NSPoint(x: x, y: 14), modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                    context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
                RunLoop.main.run(until: Date().addingTimeInterval(0.05))
            }
        }
        XCTAssertEqual(launched, ["右", "左"])
    }
}
