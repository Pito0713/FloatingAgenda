import EventKit
import XCTest
@testable import FloatingAgenda

/// 使用記憶體設定與假讀寫介面。全程不向 EventKit 讀取或寫入使用者資料。
@MainActor
final class AgendaRefreshTests: XCTestCase {
    private let now = Fixture.date(2026, 12, 23, 9)
    private let full = AgendaAccess(events: true, reminders: true)

    func testDiagnosticReaderLoadsEachSourceOnceWithoutRunningDueSync() {
        let settings = Fixture.settings()
        settings.autoEventsToReminders = true
        settings.eventCopyTargetCalendarID = "test"
        var calls: [EKEntityType] = []
        let reader = AgendaReader(store: EKEventStore(), settings: settings) {
            calls.append($0)
            return []
        }

        let events = reader.readEvents(now: now, access: full)
        var result: SectionState<ReminderItem> = .loading
        let lists = reader.readReminders(now: now, access: full) { result = $0 }
        XCTAssertEqual(calls, [.event, .reminder])
        XCTAssertEqual(events.state, .loaded(items: [], total: 0))
        XCTAssertTrue(lists.isEmpty)
        XCTAssertEqual(result, .loaded(items: [], total: 0))
        XCTAssertNil(settings.lastEventsToRemindersDay)
        XCTAssertNil(settings.lastEventCopyDay)
    }

    func testDeniedSourcesNeverQueried() {
        let denied = AgendaAccess(events: false, reminders: false)
        let reader = AgendaReader(store: EKEventStore(), settings: Fixture.settings()) { _ in
            XCTFail("缺權限不得讀取來源")
            return []
        }
        XCTAssertEqual(reader.readEvents(now: now, access: denied).state, .needsPermission)
        var result: SectionState<ReminderItem> = .loading
        let lists = reader.readReminders(now: now, access: denied) { result = $0 }
        XCTAssertTrue(lists.isEmpty)
        XCTAssertEqual(result, .needsPermission)
        XCTAssertTrue(denied.requiresPolling)
        XCTAssertTrue(AgendaAccess(events: true, reminders: false).requiresPolling)
        XCTAssertTrue(AgendaAccess(events: false, reminders: true).requiresPolling)
        XCTAssertFalse(full.requiresPolling)
    }

    func testPermissionPollAndFiltersOnlyReadWhenNeeded() {
        let partial = AgendaAccess(events: true, reminders: false)
        let unchanged = AgendaStore.Update.checkPermission
        XCTAssertNil(unchanged.scope(previous: partial, current: partial))
        XCTAssertEqual(unchanged.scope(previous: partial, current: full), .all)
        XCTAssertEqual(AgendaStore.Update.events.scope(previous: full, current: full), .events)
        XCTAssertEqual(AgendaStore.Update.reminders.scope(previous: full, current: full), .reminders)
        XCTAssertEqual(AgendaStore.Update.events.scope(previous: full, current: partial), .all)
        XCTAssertEqual(AgendaStore.Update.all.scope(previous: partial, current: partial), .all)
    }

    func testTomorrowReadOnlyWhenTodayIsEmpty() {
        let event = Fixture.event("today", start: now, end: now.addingTimeInterval(60))
        let preview = Fixture.event("tomorrow", start: Fixture.date(2026, 12, 24, 9),
                                    end: Fixture.date(2026, 12, 24, 10))
        var calls = 0
        func readTomorrow() -> [EventItem] {
            calls += 1
            return [preview]
        }
        let first = AgendaReader.display(today: [event], tomorrow: readTomorrow)
        XCTAssertTrue(first.tomorrow.isEmpty)
        XCTAssertEqual(calls, 0)
        let second = AgendaReader.display(today: [], tomorrow: readTomorrow)
        XCTAssertEqual(second.tomorrow, [preview])
        XCTAssertEqual(calls, 1)
    }

    func testNilExistingRemindersStopsConversionButEmptyIsValid() throws {
        XCTAssertThrowsError(try EventKitEventReminderSync.requireExistingReminders(nil))
        XCTAssertTrue(try EventKitEventReminderSync.requireExistingReminders([]).isEmpty)
    }

    func testDailySyncRetriesFailureAndSuppressesDuplicateRefresh() async throws {
        let settings = Fixture.settings()
        settings.autoEventsToReminders = true
        settings.eventCopyTargetCalendarID = "test"
        var conversions = 0
        var copies = 0
        let sync = DailySyncCoordinator(settings: settings, convert: { _, overwrite in
            conversions += 1
            XCTAssertFalse(overwrite)
            if conversions == 1 { throw EventKitEventReminderSync.SyncError.existingRemindersUnavailable }
            return .init(created: [], skipped: 0, removed: 0, listTitle: "test")
        }, copy: { _ in
            copies += 1
            if copies == 1 { throw EventKitEventCopySync.SyncError.targetMissing }
            return .init(plan: .init(), targetTitle: "test")
        })
        sync.runIfNeeded(now: now, access: .init(events: false, reminders: true))
        sync.runIfNeeded(now: Fixture.date(2026, 12, 23, 8, 29), access: full)
        XCTAssertEqual(copies, 0)

        sync.runIfNeeded(now: now, access: full)
        try await waitUntil { sync.eventSyncError != nil }
        XCTAssertNil(settings.lastEventsToRemindersDay)
        XCTAssertNil(settings.lastEventCopyDay)
        XCTAssertNotNil(sync.copySyncError)
        sync.runIfNeeded(now: now, access: full)
        sync.runIfNeeded(now: now, access: full)
        try await waitUntil { settings.lastEventsToRemindersDay != nil }
        sync.runIfNeeded(now: now, access: full)
        XCTAssertEqual(settings.lastEventCopyDay, "2026-12-23")
        XCTAssertEqual(settings.lastEventsToRemindersDay, "2026-12-23")
        XCTAssertNil(sync.eventSyncError)
        XCTAssertNil(sync.copySyncError)
        XCTAssertEqual(copies, 2)
        XCTAssertEqual(conversions, 2)
    }

    private func waitUntil(_ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(2))
        while !condition() {
            guard ContinuousClock.now < deadline else { return XCTFail("同步結果等待逾時") }
            try await Task.sleep(for: .milliseconds(5))
        }
    }
}
