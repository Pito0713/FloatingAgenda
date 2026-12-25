import AppKit

/// snapshot 與 M1 面板骨架用的假資料（PLAN §5.7）。
/// 只在開發期使用；M2 起面板改吃 AgendaStore 的真實資料。
@MainActor
enum MockData {
    /// 基準時間固定為當天 09:00，讓 snapshot 在任何時間跑都長一樣
    static func referenceDate(now: Date = Date()) -> Date {
        Formatting.calendar.date(bySettingHour: 9, minute: 0, second: 0, of: now) ?? now
    }

    static func events(now: Date = Date()) -> [EventItem] {
        let base = referenceDate(now: now)
        let calendar = Formatting.calendar
        let startOfToday = calendar.startOfDay(for: base)

        return [
            EventItem(eventIdentifier: "mock-allday",
                      calendarID: "mock-calendar",
                      title: "範例節日：中秋節",
                      start: startOfToday,
                      end: calendar.date(byAdding: .day, value: 1, to: startOfToday) ?? startOfToday,
                      isAllDay: true,
                      color: .systemPurple,
                      calendarTitle: "範例節日"),
            // 刻意讓這筆包含基準時間，用來檢查「進行中」文案
            EventItem(eventIdentifier: "mock-meeting",
                      calendarID: "mock-calendar",
                      title: "工作會議",
                      start: base.addingTimeInterval(-30 * 60),
                      end: base.addingTimeInterval(30 * 60),
                      isAllDay: false,
                      color: .systemBlue,
                      calendarTitle: "辦公"),
            EventItem(eventIdentifier: "mock-garden",
                      calendarID: "mock-calendar",
                      title: "修剪盆栽",
                      start: calendar.date(byAdding: .hour, value: 5, to: base) ?? base,
                      end: calendar.date(byAdding: .hour, value: 6, to: base) ?? base,
                      isAllDay: false,
                      color: .systemOrange,
                      calendarTitle: "園藝"),
            // 以下刻意讓總數超過 6 筆，用來驗證「還有 N 個行程」的收斂
            EventItem(eventIdentifier: "mock-shipping",
                      calendarID: "mock-calendar",
                      title: "專案討論",
                      start: calendar.date(byAdding: .hour, value: 9, to: base) ?? base,
                      end: calendar.date(byAdding: .hour, value: 9, to: base)?.addingTimeInterval(900) ?? base,
                      isAllDay: false,
                      color: .systemPink),
            EventItem(eventIdentifier: "mock-plants",
                      calendarID: "mock-calendar",
                      title: "澆花",
                      start: calendar.date(byAdding: .hour, value: 12, to: base) ?? base,
                      end: calendar.date(byAdding: .hour, value: 12, to: base)?.addingTimeInterval(900) ?? base,
                      isAllDay: false,
                      color: .systemIndigo),
            EventItem(eventIdentifier: "mock-guitar",
                      calendarID: "mock-calendar",
                      title: "練習吉他",
                      start: calendar.date(byAdding: .hour, value: 13, to: base) ?? base,
                      end: calendar.date(byAdding: .hour, value: 13, to: base)?.addingTimeInterval(900) ?? base,
                      isAllDay: false,
                      color: .systemBrown),
            EventItem(eventIdentifier: "mock-report",
                      calendarID: "mock-calendar",
                      title: "寫週報",
                      start: calendar.date(byAdding: .hour, value: 14, to: base) ?? base,
                      end: calendar.date(byAdding: .hour, value: 14, to: base)?.addingTimeInterval(900) ?? base,
                      isAllDay: false,
                      color: .systemGray),
        ]
    }

    /// 依到期時間遞增排列，與 AgendaStore 的排序結果一致，
    /// 這樣 snapshot 才能代表真實畫面（mock 本身不會經過排序器）
    static func reminders(now: Date = Date()) -> [ReminderItem] {
        let base = referenceDate(now: now)
        let calendar = Formatting.calendar

        func today(_ hour: Int, _ minute: Int = 0) -> Date? {
            calendar.date(bySettingHour: hour, minute: minute, second: 0, of: base)
        }

        return [
            // 前幾天就逾期：驗證「逾期 N 天」
            ReminderItem(id: "mock-overdue-days", title: "繳水費",
                         due: calendar.date(byAdding: .day, value: -3, to: today(10) ?? base),
                         dueHasTime: true,
                         color: .systemRed, created: base.addingTimeInterval(-604800),
                         listTitle: "辦公"),
            // 只有日期沒有時間 → 排在當天最前面，且不算逾期（灰字）
            ReminderItem(id: "mock-dateonly", title: "買牛奶",
                         due: calendar.startOfDay(for: base), dueHasTime: false,
                         color: .systemOrange, created: base.addingTimeInterval(-86400),
                         listTitle: "雜貨"),
            // 逾期：早於基準時間 09:00 → 紅字
            ReminderItem(id: "mock-overdue", title: "回覆訊息",
                         due: today(7), dueHasTime: true,
                         color: .systemRed, created: base.addingTimeInterval(-172800),
                         listTitle: "辦公", note: "記得附上報價單", priority: 1),
            ReminderItem(id: "mock-today", title: "領包裹",
                         due: today(14), dueHasTime: true,
                         color: .systemBlue, created: base.addingTimeInterval(-3600),
                         listTitle: "生活"),
            ReminderItem(id: "mock-shipping", title: "寄送包裹",
                         due: today(18), dueHasTime: true,
                         color: .systemPink, created: base),
            ReminderItem(id: "mock-evening", title: "日用品補貨",
                         due: today(21, 30), dueHasTime: true,
                         color: .systemTeal, created: base),
            ReminderItem(id: "mock-review", title: "回顧今日",
                         due: today(22), dueHasTime: true,
                         color: .systemIndigo, created: base),
            // 第 7 筆，用來驗證「還有 N 項」的收斂
            ReminderItem(id: "mock-read", title: "閱讀",
                         due: today(23), dueHasTime: true,
                         color: .systemGreen, created: base),
        ]
    }

    /// 今天沒有行程時預告的明天行程（2026-11-10）
    static func tomorrowEvents(now: Date = Date()) -> [EventItem] {
        let base = referenceDate(now: now)
        let calendar = Formatting.calendar
        guard let tomorrow = calendar.date(byAdding: .day, value: 1, to: base) else { return [] }
        return [
            EventItem(eventIdentifier: "mock-tomorrow-standup", calendarID: "mock-calendar",
                      title: "晨會", start: tomorrow, end: tomorrow.addingTimeInterval(1800),
                      isAllDay: false, color: .systemBlue, calendarTitle: "辦公"),
            EventItem(eventIdentifier: "mock-tomorrow-dentist", calendarID: "mock-calendar",
                      title: "看牙醫", start: tomorrow.addingTimeInterval(5 * 3600),
                      end: tomorrow.addingTimeInterval(6.5 * 3600),
                      isAllDay: false, color: .systemGreen, calendarTitle: "生活"),
        ]
    }

    /// snapshot 用：哪幾筆要畫成「勾選中」（圓圈填滿＋刪除線）
    static var pendingReminderIDs: Set<String> { ["mock-today"] }

    /// 選單列 snapshot 用：兩個來源、其中一個刻意是隱藏狀態
    static func calendars() -> [CalendarInfo] {
        [
            CalendarInfo(id: "c1", title: "生活", sourceTitle: "iCloud",
                         color: .systemBlue, isHidden: false),
            CalendarInfo(id: "c2", title: "辦公", sourceTitle: "iCloud",
                         color: .systemRed, isHidden: false),
            CalendarInfo(id: "c3", title: "園藝", sourceTitle: "iCloud",
                         color: .systemOrange, isHidden: true),
            CalendarInfo(id: "c4", title: "Sample Holidays", sourceTitle: "Google",
                         color: .systemGreen, isHidden: false),
            CalendarInfo(id: "c5", title: "社團", sourceTitle: "Google",
                         color: .systemPurple, isHidden: false),
        ]
    }

    /// 展開卡片的專案區用（M9 計畫 §5.7 指定：3 個專案，其中一個卡住、一個超過 3 項待辦）
    static func projects() -> [ProjectItem] {
        let base = referenceDate()
        return [
            ProjectItem(id: "專案 A", name: "專案 A", status: .red, statusText: "🔴 卡住",
                        updated: base.addingTimeInterval(-3600),
                        done: 3, total: 8,
                        openTodos: ["等待外部回覆", "補上設定說明"],
                        blocker: "等對方開通權限，預計下週",
                        fileURL: URL(fileURLWithPath: "/tmp/專案 A/latest.md"),
                        review: review(.fail, ranAt: base, l1: "fail", failed: ["test"], lag: 2)),
            ProjectItem(id: "專案 B", name: "專案 B", status: .yellow, statusText: "🟡 進行中",
                        updated: base.addingTimeInterval(-86_400),
                        done: 5, total: 9,
                        openTodos: ["第一件待辦", "第二件待辦", "第三件待辦",
                                    "第四件待辦", "第五件待辦"],
                        blocker: nil,
                        fileURL: URL(fileURLWithPath: "/tmp/專案 B/latest.md"),
                        review: review(.ok, ranAt: base, l1: "pass")),
            ProjectItem(id: "專案 C", name: "專案 C", status: .green, statusText: "🟢 順暢",
                        updated: base.addingTimeInterval(-172_800),
                        done: 6, total: 6, openTodos: [], blocker: nil,
                        fileURL: URL(fileURLWithPath: "/tmp/專案 C/latest.md")),
        ]
    }

    private static func review(_ overall: ReviewStatus.Overall, ranAt: Date, l1: String,
                               failed: [String] = [], lag: Int? = nil) -> ReviewStatus {
        ReviewStatus(overall: overall, ranAt: ranAt, l1Result: l1, failedChecks: failed,
                     carried: false, newFindings: 0, lagCommits: lag,
                     reportURL: URL(fileURLWithPath: "/tmp/review.md"), firstError: nil)
    }

    /// 選單列快速啟動用：Terminal 開的 .command 一個、背景跑的腳本一個
    static func quickLaunchItems() -> [QuickLaunchItem] {
        [QuickLaunchItem(name: "swarmtide", command: ["/usr/bin/open", "/Users/me/tools/launchers/swarmtide.command"]),
         QuickLaunchItem(name: "bg-remover", command: ["/usr/bin/open", "/Users/me/tools/bg-remover/start.command"])]
    }

    /// 排程區用：失敗、執行中、正常、未載入各一個
    static func schedules() -> [ScheduleItem] {
        let weekdays = ScheduleTrigger.calendar((1...5).map {
            CalendarSlot(weekday: $0, hour: 16, minute: 30)
        })
        func item(_ name: String, _ trigger: ScheduleTrigger,
                  _ run: ScheduleRunState) -> ScheduleItem {
            ScheduleItem(id: "local.\(name)", name: name, trigger: trigger, run: run,
                         logURL: nil,
                         plistURL: URL(fileURLWithPath: "/tmp/local.\(name).plist"))
        }
        return [
            item("backup.nightly", .calendar([CalendarSlot(hour: 2, minute: 0)]),
                 .idle(lastExit: 1)),
            item("stock-tracker.update", weekdays, .running(pid: 4242)),
            item("notes.sync", .interval(3600), .idle(lastExit: 0)),
            item("photos.export", .calendar([CalendarSlot(weekday: 0, hour: 9, minute: 0)]),
                 .notLoaded),
        ]
    }

    static func reminderLists() -> [CalendarInfo] {
        [
            CalendarInfo(id: "r1", title: "例行清單", sourceTitle: "iCloud",
                         color: .systemTeal, isHidden: false),
            CalendarInfo(id: "r2", title: "收件匣", sourceTitle: "iCloud",
                         color: .systemIndigo, isHidden: false),
            CalendarInfo(id: "r3", title: "雜貨清單", sourceTitle: "iCloud",
                         color: .systemPink, isHidden: true),
        ]
    }

    /// `--snapshot` 的異常狀態變體（PLAN §4.6）
    struct StateVariant {
        let name: String
        let events: SectionState<EventItem>
        let reminders: SectionState<ReminderItem>
        var reminderError: String?
    }

    private static func longTitles() -> StateVariant {
        let now = referenceDate()
        let event = EventItem(eventIdentifier: "long", calendarID: "office",
                              title: "產品設計與工程團隊共同確認下一季度的開發時程",
                              start: now.addingTimeInterval(-1800), end: now.addingTimeInterval(3600),
                              isAllDay: false, color: .systemBlue, calendarTitle: "產品設計團隊")
        let reminder = ReminderItem(id: "long", title: "整理會議決議，列出負責人與下次追蹤時間",
                                    due: now.addingTimeInterval(7200), dueHasTime: true, color: .systemPurple,
                                    created: nil, listTitle: "辦公", note: "附上設計稿與最新測試結果", priority: 1)
        return StateVariant(name: "long", events: .loaded(items: [event], total: 1),
                            reminders: .loaded(items: [reminder], total: 1))
    }

    static func stateVariants(reminders: [ReminderItem]) -> [StateVariant] {
        [
            longTitles(),
            // 沒有權限：兩區都要顯示說明與「打開系統設定」
            StateVariant(name: "permission",
                         events: .needsPermission,
                         reminders: .needsPermission),
            // 讀取失敗 ＋ 空狀態
            StateVariant(name: "failed",
                         events: .failed("讀取失敗：無法計算查詢區間"),
                         reminders: .loaded(items: [], total: 0)),
            // 有資料但勾選寫入失敗 → 紅色錯誤行（M4 留到 M6 驗證的那一條）
            StateVariant(name: "writefail",
                         events: .loaded(items: [], total: 0),
                         reminders: .loaded(items: Array(reminders.prefix(3)), total: 3),
                         reminderError: "勾選失敗：找不到這筆提醒，可能已被刪除"),
        ]
    }

    /// 收合模式的 snapshot 變體（PLAN §4.10）。
    /// `collapsed` 用完整 mock（其中「工作會議」涵蓋基準時間 → 進行中）；
    /// `collapsed-idle` 把進行中的那筆拿掉，驗「目前沒有行程」
    struct CollapsedVariant {
        let name: String
        let events: SectionState<EventItem>
        let reminders: SectionState<ReminderItem>
    }

    static func collapsedVariants() -> [CollapsedVariant] {
        let all = events()
        // 2026-11-10 為了展開模式的「逾期 N 天」多加的那一筆不放進收合模式：
        // 收合模式的排版沒改，它的 snapshot 要與改版前逐位元組相同才驗得出這件事
        let reminders = MockData.reminders().filter { $0.id != "mock-overdue-days" }
        let now = referenceDate()
        // 沒有進行中的，但今天稍後還有 → 應顯示即將到來的那一筆
        let upcomingOnly = all.filter { $0.start > now }
        return [
            CollapsedVariant(name: "collapsed",
                             events: .loaded(items: all, total: all.count),
                             reminders: .loaded(items: reminders, total: reminders.count)),
            CollapsedVariant(name: "collapsed-upcoming",
                             events: .loaded(items: upcomingOnly, total: upcomingOnly.count),
                             reminders: .loaded(items: reminders, total: reminders.count)),
            // 今天的行程都結束了
            CollapsedVariant(name: "collapsed-empty",
                             events: .loaded(items: [], total: 0),
                             reminders: .loaded(items: reminders, total: reminders.count)),
        ]
    }
}
