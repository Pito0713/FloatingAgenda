import XCTest
@testable import FloatingAgenda

/// 複製行程到另一個行事曆的純函式（使用者 2026-12-13 要求）。
/// 真的寫入 EventKit 的 `EventKitEventCopySync` 不在測試裡跑。
final class EventCopySyncTests: XCTestCase {
    @MainActor
    private func copy(_ key: String, _ title: String = "會議", hour: Int = 9) -> EventCopySync.Copy {
        .init(key: key, title: title,
              start: Fixture.date(2026, 12, 13, hour, 0), end: Fixture.date(2026, 12, 13, hour + 1, 0),
              isAllDay: false, location: nil,
              notes: EventCopySync.notes(original: nil, key: key), timeZone: nil)
    }

    @MainActor
    func testMarkerRoundTripsAndKeepsOriginalNotes() {
        let notes = EventCopySync.notes(original: "帶筆電\n", key: "abc|123.0")
        XCTAssertEqual(notes, "帶筆電\n\n[floatingagenda-copy:abc|123.0]")
        XCTAssertEqual(EventCopySync.key(fromNotes: notes), "abc|123.0")
        XCTAssertEqual(EventCopySync.notes(original: "  ", key: "k"), "[floatingagenda-copy:k]")
        XCTAssertNil(EventCopySync.key(fromNotes: "使用者自己的備註"))
        XCTAssertNil(EventCopySync.key(fromNotes: nil))
    }

    @MainActor
    func testCreatesMissingAndSkipsUnchanged() {
        let plan = EventCopySync.plan(sources: [copy("a"), copy("b")],
                                      existing: [.init(id: "x", copy: copy("a"))])
        XCTAssertEqual(plan.create.map(\.key), ["b"])
        XCTAssertTrue(plan.update.isEmpty)
        XCTAssertTrue(plan.delete.isEmpty)
    }

    @MainActor
    func testUpdatesChangedAndDeletesGoneCopies() {
        let plan = EventCopySync.plan(sources: [copy("a", "改名了")],
                                      existing: [.init(id: "x", copy: copy("a")),
                                                 .init(id: "y", copy: copy("gone"))])
        XCTAssertEqual(plan.update.map(\.id), ["x"])
        XCTAssertEqual(plan.update.first?.copy.title, "改名了")
        XCTAssertEqual(plan.delete, ["y"])
        XCTAssertTrue(plan.create.isEmpty)
    }

    @MainActor
    func testDuplicateCopiesAreCollapsed() {
        let plan = EventCopySync.plan(sources: [copy("a")],
                                      existing: [.init(id: "x", copy: copy("a")),
                                                 .init(id: "x2", copy: copy("a"))])
        XCTAssertEqual(plan.delete, ["x2"])
        XCTAssertTrue(plan.create.isEmpty && plan.update.isEmpty)
    }

    @MainActor
    func testAutoRunNeedsTargetAndRunsOncePerDayAfter830() {
        let calendar = Formatting.calendar
        let morning = Fixture.date(2026, 12, 13, 9, 0)
        XCTAssertFalse(EventCopySync.shouldAutoRun(targetID: nil, lastDay: nil, now: morning, calendar: calendar))
        XCTAssertTrue(EventCopySync.shouldAutoRun(targetID: "g", lastDay: "2026-12-12", now: morning, calendar: calendar))
        XCTAssertFalse(EventCopySync.shouldAutoRun(targetID: "g", lastDay: "2026-12-13", now: morning, calendar: calendar))
        XCTAssertFalse(EventCopySync.shouldAutoRun(targetID: "g", lastDay: nil,
                                                   now: Fixture.date(2026, 12, 13, 8, 0), calendar: calendar))
    }
}
