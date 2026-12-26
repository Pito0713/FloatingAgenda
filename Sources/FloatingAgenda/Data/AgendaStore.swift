import AppKit
import EventKit
import Observation

/// 維護畫面需要的狀態與勾選緩衝，唯讀查詢由 AgendaReader 處理。
/// 每日同步只在 App 的完整刷新與手動操作執行，--dump 不建立此類別。
@MainActor
@Observable
final class AgendaStore {
    static let shared = AgendaStore()

    /// 整個 App 只有一個 EKEventStore
    @ObservationIgnored private let store: EKEventStore
    @ObservationIgnored private let reader: AgendaReader
    @ObservationIgnored private let sync: DailySyncCoordinator
    @ObservationIgnored private var lastAccess: AgendaAccess?

    private(set) var eventsState: SectionState<EventItem> = .loading
    /// 明天的行程。只在今天沒有行程時拿來預告（展開模式），讀不到就是空陣列
    private(set) var tomorrowEvents: [EventItem] = []
    private(set) var remindersState: SectionState<ReminderItem> = .loading
    private(set) var calendars: [CalendarInfo] = []
    private(set) var reminderLists: [CalendarInfo] = []

    @ObservationIgnored private let settings: AppSettings
    /// 抽成介面只為了讓勾選路徑可測；production 用 `EventKitReminderWriter`
    @ObservationIgnored private let writer: any ReminderWriter
    /// 勾選後到真正寫入之間的緩衝時間（PLAN §4.4 定為 1.2 秒）。
    /// 可注入是為了讓測試不必真的等 1.2 秒
    @ObservationIgnored private let completionDelay: Duration
    /// 以下這些只在主執行緒與 deinit 碰到，不是 UI 狀態，不需要被觀察。
    /// deinit 是 nonisolated，所以要標 nonisolated(unsafe) 才能在裡面收尾。
    @ObservationIgnored nonisolated(unsafe) private var changeObserver: NSObjectProtocol?
    @ObservationIgnored nonisolated(unsafe) private var debounceTask: Task<Void, Never>?
    /// 缺權限時的快速輪詢。只在缺權限期間存在，拿到權限就停
    @ObservationIgnored nonisolated(unsafe) private var permissionPollTask: Task<Void, Never>?

    var eventSyncError: String? { sync.eventSyncError }
    var eventSyncNotice: String? { sync.eventSyncNotice }
    var eventSyncRunning: Bool { sync.eventSyncRunning }
    var copySyncError: String? { sync.copySyncError }
    var copySyncNotice: String? { sync.copySyncNotice }
    /// 可以當複製目標的行事曆（可寫入、非生日／訂閱），選單列的下拉選單用
    private(set) var copyTargetCalendars: [CalendarInfo] = []

    /// 顯示為已勾選的提醒。涵蓋兩個階段：緩衝期內（尚未寫入、可取消），
    /// 以及寫入成功後等待 refresh 把該列移除的短暫期間（已無法取消）。
    /// **是否還能取消要看 `completionTasks` 有沒有存活的 Task，不能只看這個集合。**
    var pendingCompletion: Set<String> { Set(tickedReminders.keys) }
    /// 勾選當下的內容。重複提醒完成後沿用同一個 id、只換到期日，
    /// 所以要靠到期日分辨畫面上的是勾過的那一次，還是下一次。
    private var tickedReminders: [String: ReminderItem] = [:]
    /// 勾選寫入失敗的訊息。刻意不動 `remindersState`——單筆失敗不該讓整個清單消失，
    /// 否則其他還在緩衝期的提醒會連取消入口一起不見，然後照樣被寫入
    private(set) var completionError: String?
    @ObservationIgnored nonisolated(unsafe)
    private var completionTasks: [String: Task<Void, Never>] = [:]
    /// 讓 `completionError` 過幾秒自動消失。不設的話紅字會一直留在卡片上
    @ObservationIgnored nonisolated(unsafe) private var errorDismissTask: Task<Void, Never>?

    /// 勾選後到寫入之間的緩衝時間，PLAN §4.4 定為 1.2 秒。
    /// 具名常數而非寫死在預設引數裡，是為了讓測試能鎖住這個規格值——
    /// 變異測試發現只把預設值改掉不會讓任何測試失敗（codex 於 2026-09-18 指出的延伸）。
    /// `nonisolated` 是必要的：預設引數在 nonisolated 情境求值，
    /// 不標的話 Swift 6 語言模式會直接變成錯誤（M1 也踩過同一個坑）
    nonisolated static let defaultCompletionDelay: Duration = .milliseconds(1200)

    init(settings: AppSettings? = nil,
         writer: (any ReminderWriter)? = nil,
         completionDelay: Duration = AgendaStore.defaultCompletionDelay) {
        let store = EKEventStore()
        let settings = settings ?? .shared
        self.store = store
        self.settings = settings
        self.reader = AgendaReader(store: store, settings: settings)
        self.sync = DailySyncCoordinator(store: store, settings: settings)
        self.writer = writer ?? EventKitReminderWriter(store: store)
        self.completionDelay = completionDelay
    }

    deinit {
        if let changeObserver { NotificationCenter.default.removeObserver(changeObserver) }
        debounceTask?.cancel()
        permissionPollTask?.cancel()
        errorDismissTask?.cancel()
        completionTasks.values.forEach { $0.cancel() }
    }

    // MARK: - 啟動

    /// ⚠️ 順序很重要，不要把 `await requestAccessIfNeeded()` 移回最前面。
    ///
    /// ad-hoc 簽章每次重建都讓 cdhash 改變，TCC 會把它當成新 App 重新評估權限，
    /// `requestFullAccessToEvents()` 這個 await **實測要 30 秒到 4 分鐘以上**才回來，
    /// 而且那段期間畫面上不一定會出現授權對話框。
    ///
    /// 舊版把 refresh／observer／計時器全排在那個 await 後面，結果是：
    /// 那幾分鐘內沒有資料、沒有變更監聽、連 60 秒重讀的計時器都還沒建立，
    /// 使用者只看到一張寫著「載入中…」的空卡片，而且**沒有任何機制能重試**
    /// （M7 加的「缺權限每 3 秒重試」也救不了，因為它是在 `refresh()` 裡排的）。
    ///
    /// 現在先把重試機制全部架好再去要權限：第一次 `refresh()` 會因為還沒授權而顯示
    /// 「需要 X 存取權限」＋「打開系統設定」按鈕（比空白的載入中清楚得多），
    /// 同時啟動 3 秒輪詢；權限一到手就會自動補上資料。
    func start() async {
        guard changeObserver == nil else { return }
        observeChanges()
        refresh()
        await requestAccessIfNeeded()
        update(.checkPermission)
    }

    private func requestAccessIfNeeded() async {
        if EKEventStore.authorizationStatus(for: .event) == .notDetermined {
            _ = try? await store.requestFullAccessToEvents()
        }
        if EKEventStore.authorizationStatus(for: .reminder) == .notDetermined {
            _ = try? await store.requestFullAccessToReminders()
        }
    }

    // MARK: - 讀取

    enum Update {
        case all, events, reminders, checkPermission

        /// 篩選只影響單一區塊。若同時撤銷另一區的權限，立即完整校正以取消消失的勾選。
        func scope(previous: AgendaAccess?, current: AgendaAccess) -> Update? {
            guard previous == current else { return .all }
            return self == .checkPermission ? nil : self
        }
    }

    func refresh(now: Date = Date()) {
        update(.all, now: now)
    }

    private func update(_ request: Update, now: Date = Date()) {
        let access = AgendaAccess.current
        guard let scope = request.scope(previous: lastAccess, current: access) else { return }
        if scope == .events { return loadEvents(now: now, access: access) }
        if scope == .reminders { return loadReminders(now: now, access: access) }
        lastAccess = access
        loadEvents(now: now, access: access)
        loadReminders(now: now, access: access)
        schedulePermissionPollIfNeeded(access)
        sync.runIfNeeded(now: now, access: access)
    }

    private func loadEvents(now: Date, access: AgendaAccess) {
        let events = reader.readEvents(now: now, access: access)
        if events.state != eventsState { eventsState = events.state }
        if events.tomorrow != tomorrowEvents { tomorrowEvents = events.tomorrow }
        if events.sources != calendars { calendars = events.sources }
        if events.targets != copyTargetCalendars { copyTargetCalendars = events.targets }
    }

    private func loadReminders(now: Date, access: AgendaAccess) {
        let sources = reader.readReminders(now: now, access: access) { [weak self] state in
            self?.setRemindersState(state)
        }
        if sources != reminderLists { reminderLists = sources }
    }

    /// 持續缺少一種權限時，只檢查授權狀態，不重查另一種資料。分鐘校正不重設輪詢時間。
    private func schedulePermissionPollIfNeeded(_ access: AgendaAccess) {
        guard access.requiresPolling else {
            permissionPollTask?.cancel()
            permissionPollTask = nil
            return
        }
        guard permissionPollTask == nil else { return }
        permissionPollTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(3)) }
                catch { return }
                guard !Task.isCancelled, let self else { return }
                self.update(.checkPermission)
            }
        }
    }

    func copyEventsNow(now: Date = Date()) {
        sync.runEventCopy(now: now, manual: true)
    }

    func convertEventsToRemindersNow(now: Date = Date()) {
        sync.runConversion(now: now, overwrite: true)
    }

    /// 整天行程一律排最前面，其餘依開始時間、標題排序（PLAN §4.3）。
    ///
    /// 不再先比開始日期：那是「顯示 7 天」時代的遺留，在只顯示今天的現在會造成
    /// 昨天開始、跨過午夜的定時行程排到今天的整天行程之前，與規則矛盾。
    /// 保留完整開始時間比較，同類型內的跨午夜與多日行程先後仍然正確。
    ///
    /// internal 而非 private：為了讓 `FloatingAgendaTests` 能直接測這條排序規則。
    /// 它是純函式、沒有副作用，放寬可見性的代價很小，換到的是日期邊界有回歸測試。
    static func eventOrder(_ lhs: EventItem, _ rhs: EventItem) -> Bool {
        if lhs.isAllDay != rhs.isAllDay { return lhs.isAllDay }
        if lhs.start != rhs.start { return lhs.start < rhs.start }
        return lhs.title < rhs.title
    }

    /// 保留 `visibleIDs` 內的 pending，其餘連計時 Task 一起取消。
    ///
    /// 三處共用：非同步結果回來時，以及 `loadReminders` 兩個同步的提前 return
    /// （那兩處使用者看不到任何提醒，所以可見集合是空的）。
    ///
    /// **為什麼一定要共用**：2026-09-18 的全專案 code review 抓到，M4 當時只修了
    /// 非同步那條路徑，兩個同步 return 留下了漏洞——緩衝期內把清單隱藏或權限被撤，
    /// 使用者看不到那一列、無法取消，1.2 秒後卻仍會被寫成已完成。
    /// 同一條規則寫在三處必然再次漂移。
    private func prunePendingCompletion(keeping visibleIDs: Set<String>) {
        let stale = pendingCompletion.subtracting(visibleIDs)
        guard !stale.isEmpty else { return }
        for staleID in stale {
            completionTasks.removeValue(forKey: staleID)?.cancel()
        }
        tickedReminders = tickedReminders.filter { visibleIDs.contains($0.key) }
    }

    /// **所有**對 `remindersState` 的寫入都必須走這裡。
    ///
    /// 只要新狀態不是「使用者看得到清單」，就把 pending 連計時 Task 一起清掉。
    /// 用漏斗而不是在每個出口各寫一次 prune，是因為「逐個出口補」這件事已經失敗兩次：
    /// M4 只補了非同步成功那條；2026-09-18 的 review 抓到兩個同步提前 return；
    /// 同日的複審又抓到非同步失敗那條，我自己再查才發現 cutoff 失敗也是同一類。
    /// 有漏斗之後就不可能再有第 N 條漏掉的路徑。
    /// internal 而非 private：這是整個專案最安全關鍵的一條不變式，
    /// 必須有單元測試直接驗證它（見 `CompletionTests`）
    func setRemindersState(_ state: SectionState<ReminderItem>) {
        switch state {
        case .loaded(let items, _):
            if !tickedReminders.isEmpty {
                let sameOccurrence = items.filter { tickedReminders[$0.id]?.due == $0.due }
                prunePendingCompletion(keeping: Set(sameOccurrence.map(\.id)))
            }
        case .loading, .needsPermission, .failed:
            // 畫面上不會有任何一列，使用者無法取消 → 一律不准寫入
            prunePendingCompletion(keeping: [])
        }
        if remindersState != state { remindersState = state }
    }

    /// 備註只取第一個非空白行：卡片上只給一行，整段貼上來會把版面撐爆
    nonisolated static func firstLine(of notes: String?) -> String? {
        notes?
            .split(whereSeparator: \.isNewline)
            .lazy
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty }
    }

    /// 顯示中的提醒依到期時間由早到晚，同到期時間依標題排序。
    ///
    /// PLAN §4.4 規定沒有到期日的不顯示，實際過濾在 `items(from:dueBefore:)`。
    /// 但 `ReminderItem.due` 型別上仍是 Optional，所以這裡保留防禦性的 nil 排序
    /// （nil 排在有到期日之後；兩者皆 nil 時依建立時間再依標題）。
    /// **這不代表允許顯示無到期日的提醒**——未來若改需求，要重新確認一次規格。
    ///
    /// internal 而非 private：理由同 `eventOrder`
    nonisolated static func reminderOrder(_ lhs: ReminderItem, _ rhs: ReminderItem) -> Bool {
        switch (lhs.due, rhs.due) {
        case let (lhsDue?, rhsDue?):
            if lhsDue != rhsDue { return lhsDue < rhsDue }
        case (nil, _?):
            return false
        case (_?, nil):
            return true
        case (nil, nil):
            let lhsCreated = lhs.created ?? .distantFuture
            let rhsCreated = rhs.created ?? .distantFuture
            if lhsCreated != rhsCreated { return lhsCreated < rhsCreated }
        }
        return lhs.title < rhs.title
    }

    // MARK: - 篩選（選單列用）

    /// 存的是「被隱藏的」ID，所以之後新增的行事曆會預設顯示（PLAN §4.5）
    func setCalendarHidden(_ id: String, _ hidden: Bool) {
        var ids = settings.hiddenCalendarIDs
        if hidden { ids.insert(id) } else { ids.remove(id) }
        settings.hiddenCalendarIDs = ids
        update(.events)
    }

    func setReminderListHidden(_ id: String, _ hidden: Bool) {
        var ids = settings.hiddenReminderListIDs
        if hidden { ids.insert(id) } else { ids.remove(id) }
        settings.hiddenReminderListIDs = ids
        update(.reminders)
    }

    // MARK: - 勾選完成（PLAN §4.4）

    /// 點圓圈。第一次點只做本地標記，1.2 秒後才真的寫入；
    /// 1.2 秒內再點一次就取消，完全不寫入。
    func toggleCompletion(_ reminder: ReminderItem) {
        let id = reminder.id
        if tickedReminders[id] != nil {
            // 只有還有存活的 Task 才取消得掉。寫入已經送出去的（Task 已移除）
            // 不能把本地標記拿掉——那會讓畫面顯示「取消了」但資料其實已完成
            guard let task = completionTasks.removeValue(forKey: id) else { return }
            task.cancel()
            tickedReminders[id] = nil
            return
        }

        setCompletionError(nil)
        tickedReminders[id] = reminder
        let delay = completionDelay
        completionTasks[id] = Task { @MainActor [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            self?.commitCompletion(id)
        }
    }

    /// ⚠️ 寫入勾選狀態的唯一入口。
    /// 只會由 `toggleCompletion` 在緩衝期結束且未被取消時呼叫。
    private func commitCompletion(_ id: String) {
        completionTasks.removeValue(forKey: id)
        // 緩衝期間這筆可能已被取消，或被 refresh 移出今天的範圍。
        // 只要本地標記已經不在，就代表使用者看到的狀態不是「勾選中」，一律不寫入。
        guard tickedReminders[id] != nil else { return }

        do {
            try writer.markCompleted(id: id)
            // 寫入成功後 .EKEventStoreChanged 會觸發 refresh，這一列淡出消失，
            // 或（重複提醒）換成下一次。勾選標記留到那時，避免短暫空窗閃回未完成。
        } catch {
            failCompletion(id, message: "勾選失敗：\(error.localizedDescription)")
        }
    }

    private func failCompletion(_ id: String, message: String) {
        tickedReminders[id] = nil
        setCompletionError(message)
    }

    /// 錯誤訊息要停留夠久讓人讀完，但不能無限期殘留在卡片上。
    /// `refresh()` 不會清它（那會在寫入失敗後立刻被 .EKEventStoreChanged 觸發的重讀吃掉訊息），
    /// 所以改用計時自動消失。
    private func setCompletionError(_ message: String?) {
        errorDismissTask?.cancel()
        errorDismissTask = nil
        completionError = message
        guard message != nil else { return }
        errorDismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(6))
            guard !Task.isCancelled else { return }
            self?.completionError = nil
        }
    }

    // MARK: - 開啟原生 App（PLAN §5.6）

    /// 點行程 → 打開行事曆 App 到那一筆。
    /// `ical://` 深層連結沒有官方文件，開不起來就退回只開 App。
    func openInCalendar(_ event: EventItem) {
        // 沒有 eventIdentifier 就無法指向那一筆（部分生日／訂閱行事曆會這樣），
        // 直接開 App 比送一個假的 identifier 好
        guard let identifier = event.eventIdentifier else {
            openApp(at: "/System/Applications/Calendar.app")
            return
        }
        let encoded = identifier
            .addingPercentEncoding(withAllowedCharacters: Self.identifierAllowed) ?? identifier
        if let url = URL(string: "ical://ekevent/\(encoded)?method=show&options=more"),
           NSWorkspace.shared.open(url) {
            return
        }
        openApp(at: "/System/Applications/Calendar.app")
    }

    /// 打開對應的隱私權設定頁（PLAN §4.6）。開不起來就退回只開系統設定。
    func openPrivacySettings(for entity: EKEntityType) {
        let anchor = entity == .event ? "Privacy_Calendars" : "Privacy_Reminders"
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)"),
           NSWorkspace.shared.open(url) {
            return
        }
        openApp(at: "/System/Applications/System Settings.app")
    }

    /// 點提醒標題 → 打開提醒事項 App 到那一筆。開不起來就退回只開 App。
    func openInReminders(_ reminder: ReminderItem) {
        let encoded = reminder.id
            .addingPercentEncoding(withAllowedCharacters: Self.identifierAllowed) ?? reminder.id
        if let url = URL(string: "x-apple-reminderkit://REMCDReminder/\(encoded)"),
           NSWorkspace.shared.open(url) {
            return
        }
        openApp(at: "/System/Applications/Reminders.app")
    }

    /// EventKit 的 eventIdentifier 形如 `<UUID>:<UUID>`，而 `.urlPathAllowed`
    /// 實測會把冒號編成 `%3A`。實測可用的形式是原始冒號，所以把它加回允許集合。
    private nonisolated static let identifierAllowed: CharacterSet =
        .urlPathAllowed.union(CharacterSet(charactersIn: ":"))

    private func openApp(at path: String) {
        NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: path),
                                           configuration: NSWorkspace.OpenConfiguration(),
                                           completionHandler: nil)
    }

    // MARK: - 即時更新

    private func observeChanges() {
        changeObserver = NotificationCenter.default.addObserver(
            forName: .EKEventStoreChanged, object: store, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.scheduleDebouncedRefresh() }
        }
    }

    /// 行事曆／提醒事項 App 一次改動會連發多則通知，等 0.3 秒再重讀
    private func scheduleDebouncedRefresh() {
        debounceTask?.cancel()
        debounceTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            self?.refresh()
        }
    }
}
