import SwiftUI
import XCTest
@testable import FloatingAgenda

final class ReminderDisplayTimeTests: XCTestCase {
    private let noon = Fixture.date(2026, 12, 23, 12)

    func testOnlyReuseWhenRelativeTextIsStillCorrect() {
        let item = Fixture.reminder("r", due: noon, dueHasTime: true)
        func matches(_ before: Double, _ after: Double) -> Bool {
            let a = ReminderDisplayTime(now: noon.addingTimeInterval(before))
            let b = ReminderDisplayTime(now: noon.addingTimeInterval(after))
            return a.matches(b, for: item)
        }
        XCTAssertTrue(matches(-25, -2))
        XCTAssertTrue(matches(60, 119))
        for (a, b) in [(-3600, -3599), (-60, -59), (-1, 0), (0, 1), (-1, 1), (59, 60), (3599, 3600)] {
            XCTAssertFalse(matches(Double(a), Double(b)))
        }
    }

    func testDayBoundaryAndTimeZoneInvalidateDateOnlyText() throws {
        let today = Formatting.calendar.startOfDay(for: noon)
        let item = Fixture.reminder("r", due: today, dueHasTime: false)
        let atNoon = ReminderDisplayTime(now: noon)
        XCTAssertTrue(atNoon.matches(ReminderDisplayTime(now: today), for: item))
        XCTAssertFalse(atNoon.matches(ReminderDisplayTime(now: today.addingTimeInterval(-1)), for: item))
        var a = Calendar(identifier: .gregorian)
        var b = a
        a.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        b.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 7200))
        XCTAssertFalse(ReminderDisplayTime(now: noon, calendar: a)
            .matches(ReminderDisplayTime(now: noon, calendar: b), for: item))
    }
}

@MainActor
final class CardPresentationTests: XCTestCase {
    func testLongNamesKeepTheCardWidthAndWrap() throws {
        let sample = try XCTUnwrap(MockData.stateVariants(reminders: []).first { $0.name == "long" })
        let card = WidgetView(eventsState: sample.events, remindersState: sample.reminders,
                              background: .opaque, now: MockData.referenceDate())
        let view = NSHostingView(rootView: card.fixedSize())
        view.layoutSubtreeIfNeeded()
        XCTAssertEqual(view.fittingSize.width, PanelMetrics.width, accuracy: 0.5)
        XCTAssertGreaterThan(view.fittingSize.height, 210)
    }

    func testPinnedHeaderReservesSpaceForCharacterAndList() {
        XCTAssertEqual(WidgetView.listHeight(limit: 400), 352)
        XCTAssertGreaterThan(WidgetView.listHeight(limit: 200), 120)
    }

    func testScheduleStatusKeepsExitCodeAndPIDWithoutEmoji() throws {
        let failed = try XCTUnwrap(MockData.schedules().first { $0.run == .idle(lastExit: 1) })
        XCTAssertEqual(Formatting.scheduleRunStatus(for: failed, symbols: false), "上次結束失敗（代碼 1）")
        let running = try XCTUnwrap(MockData.schedules().first { $0.run == .running(pid: 4242) })
        XCTAssertEqual(Formatting.scheduleRunStatus(for: running, symbols: false), "執行中 · PID 4242")
    }
}
