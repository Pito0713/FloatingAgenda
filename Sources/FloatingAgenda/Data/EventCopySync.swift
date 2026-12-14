import AppKit
import EventKit
import Foundation

/// 每天把今天的行程複製到另一個行事曆（使用者 2026-12-13 要求，用途是複製到 Google 行事曆）。
///
/// 不用 Google API：使用者在「系統設定 → 網際網路帳號」加入 Google 後，Google 行事曆會出現在
/// EventKit 裡，直接寫進去就會經 CalDAV 同步到 Google。
///
/// 防重複靠複本備註最後一行的標記 `[floatingagenda-copy:<EventItem.id>]`。
/// 每次執行都把目標行事曆裡「今天、帶標記」的複本對齊來源：缺的建、變了的改、來源沒了的刪。
/// 沒帶標記的行程（使用者自己在 Google 建的）一律不碰。
@MainActor
enum EventCopySync {
    /// 複本要長成的樣子；`notes` 已經含標記
    struct Copy: Equatable {
        let key: String
        let title: String
        let start: Date
        let end: Date
        let isAllDay: Bool
        let location: String?
        let notes: String
        let timeZone: TimeZone?
    }

    /// 目標行事曆裡已有的複本
    struct Existing: Equatable {
        /// `calendarItemIdentifier`
        let id: String
        let copy: Copy
    }

    struct Plan: Equatable {
        var create: [Copy] = []
        var update: [(id: String, copy: Copy)] = []
        var delete: [String] = []

        static func == (lhs: Plan, rhs: Plan) -> Bool {
            lhs.create == rhs.create && lhs.delete == rhs.delete
                && lhs.update.map(\.id) == rhs.update.map(\.id)
                && lhs.update.map(\.copy) == rhs.update.map(\.copy)
        }
    }

    private static let markerPrefix = "[floatingagenda-copy:"

    static func marker(for key: String) -> String { "\(markerPrefix)\(key)]" }

    /// 原備註後面接標記；原本沒有備註就只有標記
    static func notes(original: String?, key: String) -> String {
        let trimmed = original?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? marker(for: key) : "\(trimmed)\n\n\(marker(for: key))"
    }

    /// 從備註找標記；取最後一個，避免原備註裡剛好有同樣字串
    static func key(fromNotes notes: String?) -> String? {
        guard let notes, let start = notes.range(of: markerPrefix, options: .backwards),
              let end = notes[start.upperBound...].firstIndex(of: "]") else { return nil }
        let key = String(notes[start.upperBound..<end])
        return key.isEmpty ? nil : key
    }

    /// 純函式：對齊來源與既有複本。同一個 key 有多筆複本時留第一筆、其餘刪掉
    static func plan(sources: [Copy], existing: [Existing]) -> Plan {
        var plan = Plan()
        var kept: [String: Existing] = [:]
        for item in existing {
            if kept[item.copy.key] == nil {
                kept[item.copy.key] = item
            } else {
                plan.delete.append(item.id)
            }
        }
        var wanted = Set<String>()
        for source in sources where wanted.insert(source.key).inserted {
            if let current = kept[source.key] {
                if current.copy != source { plan.update.append((current.id, source)) }
            } else {
                plan.create.append(source)
            }
        }
        for item in existing where !wanted.contains(item.copy.key) && kept[item.copy.key]?.id == item.id {
            plan.delete.append(item.id)
        }
        return plan
    }

    /// 時間規則跟行程轉提醒一樣：每天 8:30 後跑一次，沒選目標行事曆就是關閉
    static func shouldAutoRun(targetID: String?, lastDay: String?, now: Date, calendar: Calendar) -> Bool {
        EventReminderSync.shouldAutoRun(enabled: targetID != nil, lastDay: lastDay,
                                        now: now, calendar: calendar)
    }

    /// 能當目標的行事曆：可寫入，而且不是生日或訂閱行事曆
    static func isWritableTarget(_ calendar: EKCalendar) -> Bool {
        calendar.allowsContentModifications
            && calendar.type != .birthday && calendar.type != .subscription
    }
}

/// 實際讀寫 EventKit 的部分。`dryRun` 時只回傳計畫，完全不寫入。
@MainActor
struct EventKitEventCopySync {
    let store: EKEventStore
    let settings: AppSettings

    struct Result {
        let plan: EventCopySync.Plan
        let targetTitle: String
    }

    enum SyncError: LocalizedError {
        case noAccess
        case noTarget
        case targetMissing

        var errorDescription: String? {
            switch self {
            case .noAccess: "需要行事曆的完整存取權限"
            case .noTarget: "還沒選要複製到哪個行事曆"
            case .targetMissing: "找不到選定的行事曆（帳號被移除或已無法寫入？）"
            }
        }
    }

    func run(now: Date = Date(), dryRun: Bool) throws -> Result {
        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else { throw SyncError.noAccess }
        guard let targetID = settings.eventCopyTargetCalendarID else { throw SyncError.noTarget }
        guard let target = store.calendar(withIdentifier: targetID),
              EventCopySync.isWritableTarget(target) else { throw SyncError.targetMissing }

        let calendar = Formatting.calendar
        let startOfToday = calendar.startOfDay(for: now)
        guard let endOfToday = calendar.date(byAdding: .day, value: 1, to: startOfToday) else {
            return Result(plan: .init(), targetTitle: target.title)
        }
        func startsToday(_ event: EKEvent) -> Bool { calendar.isDate(event.startDate, inSameDayAs: now) }

        // 來源：跟卡片同一套篩選（隱藏的行事曆不複製），排除目標帳號裡的行事曆——
        // 那些本來就在 Google 上，再複製一次只會重複
        let hidden = settings.hiddenCalendarIDs
        let sourceCalendars = store.calendars(for: .event).filter {
            !hidden.contains($0.calendarIdentifier)
                && $0.source?.sourceIdentifier != target.source?.sourceIdentifier
        }
        var sources: [EventCopySync.Copy] = []
        if !sourceCalendars.isEmpty {
            let predicate = store.predicateForEvents(withStart: startOfToday, end: endOfToday,
                                                     calendars: sourceCalendars)
            sources = store.events(matching: predicate)
                .filter { startsToday($0) && EventCopySync.key(fromNotes: $0.notes) == nil }
                .sorted { ($0.startDate, $0.title ?? "") < ($1.startDate, $1.title ?? "") }
                .map { event in
                    let key = EventItem(eventIdentifier: event.eventIdentifier,
                                        calendarID: event.calendar.calendarIdentifier,
                                        title: event.title ?? "",
                                        start: event.startDate, end: event.endDate,
                                        isAllDay: event.isAllDay, color: .systemBlue).id
                    return EventCopySync.Copy(key: key,
                                              title: event.title ?? "（無標題）",
                                              start: event.startDate, end: event.endDate,
                                              isAllDay: event.isAllDay,
                                              location: event.location,
                                              notes: EventCopySync.notes(original: event.notes, key: key),
                                              timeZone: event.timeZone)
                }
        }

        let targetPredicate = store.predicateForEvents(withStart: startOfToday, end: endOfToday,
                                                       calendars: [target])
        var existingEvents: [String: EKEvent] = [:]
        let existing: [EventCopySync.Existing] = store.events(matching: targetPredicate)
            .filter(startsToday)
            .compactMap { event in
                guard let key = EventCopySync.key(fromNotes: event.notes) else { return nil }
                existingEvents[event.calendarItemIdentifier] = event
                return .init(id: event.calendarItemIdentifier,
                             copy: .init(key: key, title: event.title ?? "",
                                         start: event.startDate, end: event.endDate,
                                         isAllDay: event.isAllDay, location: event.location,
                                         notes: event.notes ?? "", timeZone: event.timeZone))
            }

        let plan = EventCopySync.plan(sources: sources, existing: existing)
        let result = Result(plan: plan, targetTitle: target.title)
        guard !dryRun, !plan.create.isEmpty || !plan.update.isEmpty || !plan.delete.isEmpty else {
            return result
        }

        for id in plan.delete {
            if let event = existingEvents[id] { try store.remove(event, span: .thisEvent, commit: false) }
        }
        for (id, copy) in plan.update {
            if let event = existingEvents[id] {
                apply(copy, to: event)
                try store.save(event, span: .thisEvent, commit: false)
            }
        }
        for copy in plan.create {
            let event = EKEvent(eventStore: store)
            event.calendar = target
            apply(copy, to: event)
            try store.save(event, span: .thisEvent, commit: false)
        }
        try store.commit()
        return result
    }

    private func apply(_ copy: EventCopySync.Copy, to event: EKEvent) {
        event.title = copy.title
        event.isAllDay = copy.isAllDay
        event.timeZone = copy.timeZone
        event.startDate = copy.start
        event.endDate = copy.end
        event.location = copy.location
        event.notes = copy.notes
    }
}
