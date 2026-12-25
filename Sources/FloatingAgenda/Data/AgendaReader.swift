import AppKit
import EventKit

/// 授權檢查與讀取使用同一個狀態。只有完整授權才能讀，部分授權只重試缺少的來源。
struct AgendaAccess: Equatable {
    let events: Bool
    let reminders: Bool

    static var current: Self {
        Self(events: EKEventStore.authorizationStatus(for: .event) == .fullAccess,
             reminders: EKEventStore.authorizationStatus(for: .reminder) == .fullAccess)
    }

    var requiresPolling: Bool { !events || !reminders }
}

/// 卡片與 --dump 共用的唯讀查詢。不請求權限、不啟動監聽，也不持有同步或勾選操作。
@MainActor
final class AgendaReader {
    private let store: EKEventStore
    private let settings: AppSettings
    private let calendars: (EKEntityType) -> [EKCalendar]
    private var reminderGeneration = 0
    private var reminderFetchIdentifier: Any?

    init(store: EKEventStore, settings: AppSettings,
         calendars: ((EKEntityType) -> [EKCalendar])? = nil) {
        self.store = store
        self.settings = settings
        self.calendars = calendars ?? { store.calendars(for: $0) }
    }

    struct Events {
        let state: SectionState<EventItem>
        var tomorrow: [EventItem] = []
        var sources: [CalendarInfo] = []
        var targets: [CalendarInfo] = []
    }

    func readEvents(now: Date, access: AgendaAccess) -> Events {
        guard access.events else { return Events(state: .needsPermission) }
        let all = calendars(.event)
        let hidden = settings.hiddenCalendarIDs
        let visible = all.filter { !hidden.contains($0.calendarIdentifier) }
        var result = loadEvents(now: now, calendars: visible)
        result.sources = Self.info(for: all, hidden: hidden)
        result.targets = Self.info(for: all.filter(EventCopySync.isWritableTarget), hidden: [])
        return result
    }

    private static func info(for calendars: [EKCalendar], hidden: Set<String>) -> [CalendarInfo] {
        calendars
            .map {
                CalendarInfo(id: $0.calendarIdentifier,
                             title: $0.title,
                             sourceTitle: $0.source?.title ?? "未知來源",
                             color: NSColor(cgColor: $0.cgColor) ?? .systemBlue,
                             isHidden: hidden.contains($0.calendarIdentifier))
            }
            // 加上 id 當最後一個鍵：同名行事曆的順序才不會在每次重讀後互換
            .sorted { ($0.sourceTitle, $0.title, $0.id) < ($1.sourceTitle, $1.title, $1.id) }
    }

    private func loadEvents(now: Date, calendars: [EKCalendar]) -> Events {
        // 空查詢範圍不能傳給 EventKit，避免意外取得已隱藏的行程。
        guard !calendars.isEmpty else { return Events(state: .loaded(items: [], total: 0)) }
        let calendar = Formatting.calendar
        let startOfToday = calendar.startOfDay(for: now)
        guard let end = calendar.date(byAdding: .day, value: 1, to: startOfToday) else {
            return Events(state: .failed("讀取失敗：無法計算查詢區間"))
        }

        let predicate = store.predicateForEvents(withStart: startOfToday, end: end, calendars: calendars)
        let items = store.events(matching: predicate)
            .filter { event in
                // 已經結束的不顯示；整天行程只要還涵蓋今天就保留
                event.isAllDay ? event.endDate > startOfToday : event.endDate > now
            }
            .map(Self.item(from:))
            .sorted(by: AgendaStore.eventOrder)

        return Self.display(today: items) {
            guard let endOfTomorrow = calendar.date(byAdding: .day, value: 1, to: end) else { return [] }
            let predicate = store.predicateForEvents(withStart: end, end: endOfTomorrow, calendars: calendars)
            return store.events(matching: predicate)
                .filter { $0.startDate >= end }
                .map(Self.item(from:))
                .sorted(by: AgendaStore.eventOrder)
        }
    }

    /// 最後一筆行程結束時同一輪補查明天。今天有內容時清掉上一輪的預告。
    static func display(today: [EventItem], tomorrow: () -> [EventItem]) -> Events {
        Events(state: .loaded(items: today, total: today.count),
               tomorrow: today.isEmpty ? tomorrow() : [])
    }

    private static func item(from event: EKEvent) -> EventItem {
        EventItem(eventIdentifier: event.eventIdentifier,
                  calendarID: event.calendar.calendarIdentifier,
                  title: event.title ?? "（無標題）",
                  start: event.startDate,
                  end: event.endDate,
                  isAllDay: event.isAllDay,
                  color: NSColor(cgColor: event.calendar.cgColor) ?? .systemBlue,
                  calendarTitle: event.calendar.title)
    }

    func readReminders(now: Date, access: AgendaAccess,
                       receive: @escaping @MainActor (SectionState<ReminderItem>) -> Void) -> [CalendarInfo] {
        // 世代編號要在任何提前 return 之前就遞增：否則前一次還在飛的查詢結果
        // 會通過世代檢查，把 needsPermission 或空清單蓋回成舊資料
        reminderGeneration += 1
        let generation = reminderGeneration

        if let identifier = reminderFetchIdentifier {
            reminderFetchIdentifier = nil
            store.cancelFetchRequest(identifier)
        }

        guard access.reminders else {
            receive(.needsPermission)
            return []
        }
        let all = calendars(.reminder)
        let hidden = settings.hiddenReminderListIDs
        let sources = Self.info(for: all, hidden: hidden)
        let visible = all.filter { !hidden.contains($0.calendarIdentifier) }
        guard !visible.isEmpty else {
            receive(.loaded(items: [], total: 0))
            return sources
        }

        // 保留目前對未設時間、跨時區及午夜邊界的處理，不以 EventKit 日期 predicate 替換。
        let calendar = Formatting.calendar
        let startOfToday = calendar.startOfDay(for: now)
        guard let cutoff = calendar.date(byAdding: .day, value: 1, to: startOfToday) else {
            receive(.failed("讀取失敗：無法計算今天的範圍"))
            return sources
        }
        let predicate = store.predicateForIncompleteReminders(withDueDateStarting: nil,
                                                              ending: nil,
                                                              calendars: visible)
        reminderFetchIdentifier = store.fetchReminders(matching: predicate) { [weak self] reminders in
            let items = reminders.map { Self.items(from: $0, dueBefore: cutoff) }
            Task { @MainActor [weak self] in
                // cancelFetchRequest 不保證 callback 不會來。只有當代回呼可清掉識別值。
                guard let self, generation == self.reminderGeneration else { return }
                self.reminderFetchIdentifier = nil
                guard let items else {
                    receive(.failed("讀取失敗：無法取得提醒事項"))
                    return
                }
                receive(.loaded(items: items, total: items.count))
            }
        }
        return sources
    }

    /// fetchReminders 在背景 queue 回傳，先轉成值型別資料再交給主執行緒。
    private nonisolated static func items(from reminders: [EKReminder],
                                          dueBefore cutoff: Date) -> [ReminderItem] {
        reminders
            .compactMap { reminder -> ReminderItem? in
                guard let components = reminder.dueDateComponents,
                      let due = Formatting.calendar.date(from: components),
                      due < cutoff else { return nil }
                return ReminderItem(id: reminder.calendarItemIdentifier,
                                    title: reminder.title ?? "（無標題）",
                                    due: due,
                                    dueHasTime: components.hour != nil,
                                    color: NSColor(cgColor: reminder.calendar.cgColor) ?? .systemBlue,
                                    created: reminder.creationDate,
                                    listTitle: reminder.calendar.title,
                                    note: AgendaStore.firstLine(of: reminder.notes),
                                    priority: reminder.priority)
            }
            .sorted(by: AgendaStore.reminderOrder)
    }
}
