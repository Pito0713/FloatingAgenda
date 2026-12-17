import SwiftUI
import XCTest
@testable import FloatingAgenda

final class AgendaCardTests: XCTestCase {
    private let now = Fixture.date(2026, 12, 17, 9, 0)

    func testDueMinuteKeepsTheCorrectDirection() {
        func relative(_ offset: TimeInterval) -> String? {
            let item = Fixture.reminder("提醒", due: now.addingTimeInterval(offset), dueHasTime: true)
            return Formatting.reminderRelative(for: item, now: now)
        }
        XCTAssertEqual(relative(-60), "逾期 1 分鐘")
        XCTAssertEqual(relative(-1), "逾期不到 1 分鐘")
        XCTAssertEqual(relative(0), "現在到期")
        XCTAssertEqual(relative(59), "不到 1 分鐘到期")
        XCTAssertEqual(relative(60), "還有 1 分鐘")
    }

    func testReminderGroupsPreserveOrderAndDateOnlyRules() {
        let old = Fixture.reminder("昨天", due: Fixture.date(2026, 12, 16), dueHasTime: false)
        let today = Fixture.reminder("今天", due: Fixture.date(2026, 12, 17), dueHasTime: false)
        let late = Fixture.reminder("剛過期", due: now.addingTimeInterval(-1), dueHasTime: true)
        let current = Fixture.reminder("準時", due: now, dueHasTime: true)
        let groups = ReminderGroups([old, today, late, current], now: now)
        XCTAssertEqual(groups.overdue, [old, late])
        XCTAssertEqual(groups.today, [today, current])
    }

    func testHelpOmitsMissingFields() {
        var item = Fixture.reminder("寄信", due: now, dueHasTime: true)
        XCTAssertEqual(item.cardHelp, "寄信")
        item.note = "確認附件"
        XCTAssertEqual(item.cardHelp, "寄信\n確認附件")
        item.listTitle = "工作"
        XCTAssertEqual(item.cardHelp, "寄信\n工作\n確認附件")
    }

    @MainActor
    func testEventRowsWrapLongTitlesAndCanBeFolded() {
        let short = Fixture.event("讀書", start: now, end: now.addingTimeInterval(600))
        let long = Fixture.event(String(repeating: "讀書會討論", count: 12),
                                 start: now, end: now.addingTimeInterval(600))
        @MainActor func height(_ item: EventItem, expanded: Bool) -> CGFloat {
            measure(EventsSection(state: .loaded(items: [item], total: 1),
                                  isExpanded: .constant(expanded), now: now,
                                  onOpen: { _ in }, onOpenSettings: {}))
        }
        XCTAssertGreaterThan(height(long, expanded: true), height(short, expanded: true))
        XCTAssertGreaterThan(height(short, expanded: true), height(short, expanded: false))
        XCTAssertEqual(height(long, expanded: false), height(short, expanded: false))
    }

    @MainActor
    func testFoldedRemindersKeepErrorsVisible() {
        let items = MockData.reminders(now: now)
        @MainActor func height(expanded: Bool, error: String? = nil) -> CGFloat {
            measure(RemindersSection(state: .loaded(items: items, total: items.count),
                                     isExpanded: .constant(expanded), pendingIDs: [],
                                     errorMessage: error, now: now,
                                     onToggle: { _ in }, onOpen: { _ in }, onOpenSettings: {}))
        }
        XCTAssertGreaterThan(height(expanded: true), height(expanded: false))
        XCTAssertGreaterThan(height(expanded: false, error: "勾選失敗"), height(expanded: false))
    }

    @MainActor
    private func measure(_ view: some View) -> CGFloat {
        let hosting = NSHostingView(rootView: view
            .frame(width: PanelMetrics.width - 2 * PanelMetrics.padding)
            .fixedSize(horizontal: false, vertical: true))
        hosting.layoutSubtreeIfNeeded()
        return hosting.fittingSize.height
    }
}
