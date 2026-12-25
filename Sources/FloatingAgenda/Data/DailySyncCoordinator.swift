import EventKit
import Observation

/// 僅由 App 建立。每日任務必須重新取得完整來源，不能用卡片已過濾的行程。
/// 成功才記錄當地日期。失敗時保留原日期，在下一次校正或喚醒重試。
@MainActor
@Observable
final class DailySyncCoordinator {
    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private let convert: (Date, Bool) async throws -> EventKitEventReminderSync.Result
    @ObservationIgnored private let copy: (Date) throws -> EventKitEventCopySync.Result

    convenience init(store: EKEventStore, settings: AppSettings) {
        let reminders = EventKitEventReminderSync(store: store, settings: settings)
        let events = EventKitEventCopySync(store: store, settings: settings)
        self.init(settings: settings,
                  convert: { try await reminders.run(now: $0, dryRun: false, overwrite: $1) },
                  copy: { try events.run(now: $0, dryRun: false) })
    }

    init(settings: AppSettings,
         convert: @escaping (Date, Bool) async throws -> EventKitEventReminderSync.Result,
         copy: @escaping (Date) throws -> EventKitEventCopySync.Result) {
        self.settings = settings
        self.convert = convert
        self.copy = copy
    }

    /// 行程轉提醒是非同步的；跑完前別的 refresh 再進來不能重跑一次
    @ObservationIgnored private var eventSyncInFlight = false
    /// 最後一次行程轉提醒失敗的訊息，選單列開關底下顯示；成功就清掉
    private(set) var eventSyncError: String?
    /// 手動轉換的結果（「已建立 N 筆…」），選單列按鈕底下顯示
    private(set) var eventSyncNotice: String?
    /// 手動轉換跑的期間按鈕要停用
    private(set) var eventSyncRunning = false
    /// 以下是「複製行程到另一個行事曆」的狀態，跟行程轉提醒分開。
    /// EventKit 寫入是同步呼叫，不需要「執行中」狀態
    @ObservationIgnored private var copySyncInFlight = false
    private(set) var copySyncError: String?
    private(set) var copySyncNotice: String?

    func runIfNeeded(now: Date, access: AgendaAccess) {
        guard access.events else { return }
        let calendar = Formatting.calendar
        if access.reminders,
           EventReminderSync.shouldAutoRun(enabled: settings.autoEventsToReminders,
                                           lastDay: settings.lastEventsToRemindersDay,
                                           now: now, calendar: calendar) {
            runConversion(now: now, overwrite: false)
        }
        if EventCopySync.shouldAutoRun(targetID: settings.eventCopyTargetCalendarID,
                                       lastDay: settings.lastEventCopyDay,
                                       now: now, calendar: calendar) {
            runEventCopy(now: now, manual: false)
        }
    }

    func runEventCopy(now: Date, manual: Bool) {
        guard !copySyncInFlight else { return }
        let calendar = Formatting.calendar
        copySyncInFlight = true
        if manual { copySyncNotice = nil }
        defer { copySyncInFlight = false }
        do {
            let result = try copy(now)
            settings.lastEventCopyDay = EventReminderSync.dayStamp(for: now, calendar: calendar)
            copySyncError = nil
            if manual {
                let p = result.plan
                copySyncNotice = "「\(result.targetTitle)」：新增 \(p.create.count)、更新 \(p.update.count)、刪除 \(p.delete.count) 筆"
            }
        } catch {
            copySyncError = "複製行程失敗：\(error.localizedDescription)"
        }
    }

    func runConversion(now: Date, overwrite: Bool) {
        guard !eventSyncInFlight else { return }
        let calendar = Formatting.calendar
        eventSyncInFlight = true
        eventSyncRunning = overwrite
        if overwrite { eventSyncNotice = nil }
        Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                eventSyncInFlight = false
                eventSyncRunning = false
            }
            do {
                let result = try await convert(now, overwrite)
                settings.lastEventsToRemindersDay = EventReminderSync.dayStamp(for: now, calendar: calendar)
                eventSyncError = nil
                if overwrite {
                    eventSyncNotice = "已覆蓋 \(result.removed) 筆、建立 \(result.created.count) 筆提醒"
                }
            } catch {
                eventSyncError = "行程轉提醒失敗：\(error.localizedDescription)"
            }
        }
    }
}
