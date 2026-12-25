import Foundation
import Observation

/// `AppSettings` 需要的 UserDefaults 子集。
///
/// 抽成 protocol 的唯一理由是**讓測試能用記憶體實作**：`UserDefaults(suiteName:)`
/// 會在 `~/Library/Preferences` 產生實體 plist，而且行程結束時 cfprefsd 會重新 flush
/// 回去，`removePersistentDomain` 清不掉，等於每跑一次測試就在使用者系統留一個檔案。
/// `UserDefaults` 本身已經有全部這些方法，所以擴充是空的。
protocol SettingsStore: AnyObject {
    func object(forKey defaultName: String) -> Any?
    func set(_ value: Any?, forKey defaultName: String)
    func removeObject(forKey defaultName: String)
    func register(defaults registrationDictionary: [String: Any])
    func bool(forKey defaultName: String) -> Bool
    func stringArray(forKey defaultName: String) -> [String]?
}

extension UserDefaults: SettingsStore {}

/// 三種顯示模式（M9 計畫 §4.1）。舊版只有「展開／收合」兩態，遷移規則見 `AppSettings`
enum DisplayMode: String, CaseIterable {
    case full, collapsed, character

    var label: String {
        switch self {
        case .full: "完整"
        case .collapsed: "收合"
        case .character: "角色"
        }
    }
}

/// UserDefaults 包裝（PLAN §5.5）。
/// 存的是「被隱藏的」ID，之後新增的行事曆才會預設顯示。
@MainActor
@Observable
final class AppSettings {
    static let shared = AppSettings()

    static let opacityRange: ClosedRange<Double> = 0.3...1.0
    static let characterScaleRange: ClosedRange<Double> = 0.75...2.0
    /// 下限 0.2：再低就看不清字，要關掉有「顯示對話泡泡」開關
    static let bubbleOpacityRange: ClosedRange<Double> = 0.2...1.0

    private enum Key {
        static let panelVisible = "panelVisible"
        static let panelCollapsed = "panelCollapsed"
        static let opacity = "opacity"
        static let cardThemes = "cardThemes"
        static let hiddenCalendarIDs = "hiddenCalendarIDs"
        static let hiddenReminderListIDs = "hiddenReminderListIDs"
        static let panelTopLeftX = "panelTopLeftX"
        static let panelTopLeftY = "panelTopLeftY"
        static let displayMode = "displayMode"
        static let characterTopRightX = "characterTopRightX"
        static let characterTopRightY = "characterTopRightY"
        static let characterBottomRightX = "characterBottomRightX"
        static let characterBottomRightY = "characterBottomRightY"
        static let showBubble = "showBubble"
        static let characterScale = "characterScale"
        static let bubbleOpacity = "bubbleOpacity"
        static let collapsedSections = "collapsedSections"
        static let twoColumnCard = "twoColumnCard"
        static let hiddenProjectIDs = "hiddenProjectIDs"
        static let showProjectTicker = "showProjectTicker"
        static let showSchedules = "showSchedules"
        static let scheduleOpenCommands = "scheduleOpenCommands"
        static let quickLaunchItems = "quickLaunchItems"
        static let hiddenScheduleLabels = "hiddenScheduleLabels"
        static let autoEventsToReminders = "autoEventsToReminders"
        static let lastEventsToRemindersDay = "lastEventsToRemindersDay"
        static let eventCopyTargetCalendarID = "eventCopyTargetCalendarID"
        static let lastEventCopyDay = "lastEventCopyDay"
    }

    private let defaults: any SettingsStore

    /// 只讀取一次。SwiftUI 透過 Observation 即時更新，不必重建面板或刷新資料。
    var cardThemes: CardThemes {
        didSet {
            guard cardThemes != oldValue else { return }
            let values = cardThemes.stored
            if values.isEmpty {
                defaults.removeObject(forKey: Key.cardThemes)
            } else {
                defaults.set(values, forKey: Key.cardThemes)
            }
        }
    }

    /// 使用者收起的卡片區塊。存「收起的」，以後新增的區塊才會預設展開
    private(set) var collapsedSections: Set<CardSection> {
        didSet {
            guard collapsedSections != oldValue else { return }
            defaults.set(collapsedSections.map(\.rawValue).sorted(), forKey: Key.collapsedSections)
        }
    }

    func setExpanded(_ expanded: Bool, for section: CardSection) {
        if expanded { collapsedSections.remove(section) } else { collapsedSections.insert(section) }
    }

    init(defaults: any SettingsStore = UserDefaults.standard) {
        self.defaults = defaults
        cardThemes = CardThemes(stored: defaults.object(forKey: Key.cardThemes))
        collapsedSections = Set((defaults.stringArray(forKey: Key.collapsedSections) ?? [])
            .compactMap(CardSection.init(rawValue:)))
        defaults.register(defaults: [
            Key.panelVisible: true,
            Key.opacity: 1.0,
            Key.showBubble: true,
            Key.showProjectTicker: true,
            Key.showSchedules: true,
        ])
        Self.migrateDisplayMode(in: defaults)
    }

    /// 舊版只有 `panelCollapsed` 兩態。第一次跑到有 `displayMode` 的版本時做一次轉換。
    ///
    /// **不用 `register(defaults:)`**：那只提供讀取時的後備值，不會真的寫進去，
    /// 舊的 `panelCollapsed = true` 就會被無聲忽略、使用者的收合狀態憑空消失。
    ///
    /// `panelCollapsed` 刻意**保留不刪**，這樣使用者退回舊版還是能用。
    /// 但新程式碼一律只讀寫 `displayMode`（計畫 §5.5），所以兩者之後會各走各的——
    /// 退回舊版拿到的是「遷移當下」的收合狀態，不是最新的
    private static func migrateDisplayMode(in defaults: any SettingsStore) {
        guard defaults.object(forKey: Key.displayMode) == nil else { return }
        let migrated: DisplayMode = defaults.bool(forKey: Key.panelCollapsed) ? .collapsed : .full
        defaults.set(migrated.rawValue, forKey: Key.displayMode)
    }

    var panelVisible: Bool {
        get {
            access(keyPath: \.panelVisible)
            return defaults.bool(forKey: Key.panelVisible)
        }
        set {
            withMutation(keyPath: \.panelVisible) { defaults.set(newValue, forKey: Key.panelVisible) }
        }
    }

    /// 收合模式（PLAN §4.10）。預設展開
    var panelCollapsed: Bool {
        get { defaults.bool(forKey: Key.panelCollapsed) }
        set { defaults.set(newValue, forKey: Key.panelCollapsed) }
    }

    var opacity: Double {
        get {
            // 只有「真的存了數字」才夾限。缺值或型別不對（例如被寫成字串）
            // 一律回預設全不透明，不要把 double(forKey:) 的 0.0 誤當成使用者選的透明度
            guard let stored = defaults.object(forKey: Key.opacity) as? NSNumber else {
                return Self.opacityRange.upperBound
            }
            return Self.clampOpacity(stored.doubleValue)
        }
        set { defaults.set(Self.clampOpacity(newValue), forKey: Key.opacity) }
    }

    var hiddenCalendarIDs: Set<String> {
        get { Set(defaults.stringArray(forKey: Key.hiddenCalendarIDs) ?? []) }
        set { defaults.set(Array(newValue), forKey: Key.hiddenCalendarIDs) }
    }

    var hiddenReminderListIDs: Set<String> {
        get { Set(defaults.stringArray(forKey: Key.hiddenReminderListIDs) ?? []) }
        set { defaults.set(Array(newValue), forKey: Key.hiddenReminderListIDs) }
    }

    /// 顯示模式。讀到不認得的值（例如使用者用 `defaults write` 塞了錯字）一律回 `.full`
    var displayMode: DisplayMode {
        get {
            guard let raw = defaults.object(forKey: Key.displayMode) as? String,
                  let mode = DisplayMode(rawValue: raw) else { return .full }
            return mode
        }
        set { defaults.set(newValue.rawValue, forKey: Key.displayMode) }
    }

    /// 以專案資料夾名稱識別，標題改名不影響選擇。新專案預設顯示。
    var hiddenProjectIDs: Set<String> {
        get { Set(defaults.stringArray(forKey: Key.hiddenProjectIDs) ?? []) }
        set { defaults.set(newValue.sorted(), forKey: Key.hiddenProjectIDs) }
    }

    /// 完整模式的卡片要不要顯示專案（使用者 2026-09-29 要求）。
    ///
    /// 預設開：沒有 `~/.agent-sessions` 的人本來就看不到那一塊
    ///（`ProjectsSection` 沒有內容時整塊不存在），不需要再多一道開關才看得到
    var showProjectTicker: Bool {
        get { defaults.bool(forKey: Key.showProjectTicker) }
        set { defaults.set(newValue, forKey: Key.showProjectTicker) }
    }

    /// 卡片要不要顯示自己設的 launchd 排程（使用者 2026-10-12 要求）。
    /// 預設開，理由同 `showProjectTicker`：沒有 `local.` 排程的人本來就看不到那一塊
    var showSchedules: Bool {
        get { defaults.bool(forKey: Key.showSchedules) }
        set { defaults.set(newValue, forKey: Key.showSchedules) }
    }

    /// 不顯示在卡片上的排程 Label（使用者 2026-10-28 要求）。
    /// 跟行事曆一樣存「被隱藏的」，之後新增的排程才會預設顯示
    var hiddenScheduleLabels: Set<String> {
        get { Set(defaults.stringArray(forKey: Key.hiddenScheduleLabels) ?? []) }
        set { defaults.set(Array(newValue), forKey: Key.hiddenScheduleLabels) }
    }

    /// 每天把今天的行程轉成提醒（使用者 2026-11-06 要求）。會寫入使用者資料，所以預設關閉
    var autoEventsToReminders: Bool {
        get { defaults.bool(forKey: Key.autoEventsToReminders) }
        set { defaults.set(newValue, forKey: Key.autoEventsToReminders) }
    }

    /// 最後一次成功轉換的日期（`EventReminderSync.dayStamp`），一天只轉一次靠它
    var lastEventsToRemindersDay: String? {
        get { defaults.object(forKey: Key.lastEventsToRemindersDay) as? String }
        set { defaults.set(newValue, forKey: Key.lastEventsToRemindersDay) }
    }

    /// 每天把今天的行程複製到哪個行事曆（使用者 2026-12-13 要求，通常是 Google 行事曆）。
    /// nil 就是關閉；會寫入使用者資料，所以預設 nil
    var eventCopyTargetCalendarID: String? {
        get { defaults.object(forKey: Key.eventCopyTargetCalendarID) as? String }
        set {
            if let newValue { defaults.set(newValue, forKey: Key.eventCopyTargetCalendarID) }
            else { defaults.removeObject(forKey: Key.eventCopyTargetCalendarID) }
        }
    }

    /// 最後一次成功複製的日期（`EventReminderSync.dayStamp`），一天只自動跑一次靠它
    var lastEventCopyDay: String? {
        get { defaults.object(forKey: Key.lastEventCopyDay) as? String }
        set { defaults.set(newValue, forKey: Key.lastEventCopyDay) }
    }

    /// 點排程列時要執行的指令，key 是排程的 Label（例如 `local.tw-stock-tracker.update`），
    /// value 的第一個元素是執行檔的絕對路徑，其餘是參數。沒設的排程點了開 log。
    ///
    /// 每個排程各自一條（使用者 2026-10-12 要求）：原本是標題列一顆共用的「排程資料」按鈕，
    /// 排程一多就只能接一個功能。
    ///
    /// **刻意只能用 `defaults write` 設定、不寫死在程式碼裡**：指令指向使用者自己的
    /// 腳本（例如台股儀表板的 `open_dashboard.py`），別人的機器上沒有那支檔案。
    /// 不是絕對路徑的那一條直接丟掉——`Process` 不會幫你找 PATH
    var scheduleOpenCommands: [String: [String]] {
        get {
            guard let raw = defaults.object(forKey: Key.scheduleOpenCommands) as? [String: Any] else {
                return [:]
            }
            return raw.compactMapValues { value in
                guard let command = value as? [String],
                      command.first?.hasPrefix("/") == true else { return nil }
                return command
            }
        }
        set { defaults.set(newValue, forKey: Key.scheduleOpenCommands) }
    }

    /// 選單列「快速啟動」的項目，照使用者新增的順序（使用者 2026-10-27 要求）。
    ///
    /// 每一項存成 `["name": String, "command": [String]]`。與 `scheduleOpenCommands`
    /// 一樣只能從選單選檔新增，不寫死在程式碼裡。壞掉的那一項（缺名稱、
    /// 指令不是絕對路徑、型別不對）丟掉，其他項照常可用、順序不變
    var quickLaunchItems: [QuickLaunchItem] {
        get {
            // 選單與設定視窗同時存在，讓兩者都能觀察這個由 UserDefaults 支援的計算屬性。
            access(keyPath: \.quickLaunchItems)
            guard let raw = defaults.object(forKey: Key.quickLaunchItems) as? [Any] else { return [] }
            return raw.compactMap { entry in
                guard let dict = entry as? [String: Any],
                      let name = dict["name"] as? String, !name.isEmpty,
                      let command = dict["command"] as? [String],
                      command.first?.hasPrefix("/") == true else { return nil }
                return QuickLaunchItem(name: name, command: command)
            }
        }
        set {
            withMutation(keyPath: \.quickLaunchItems) {
                defaults.set(newValue.map { ["name": $0.name, "command": $0.command] as [String: Any] },
                             forKey: Key.quickLaunchItems)
            }
        }
    }

    /// 排程與專案放到右欄，減少捲動。預設關閉
    var twoColumnCard: Bool {
        get { defaults.bool(forKey: Key.twoColumnCard) }
        set { defaults.set(newValue, forKey: Key.twoColumnCard) }
    }

    /// 角色圖片的縮放倍率
    var characterScale: Double {
        get { number(forKey: Key.characterScale, in: Self.characterScaleRange, default: 1) }
        set { defaults.set(Self.clamp(newValue, to: Self.characterScaleRange, default: 1), forKey: Key.characterScale) }
    }

    /// 泡泡自己的不透明度，與整窗的 `opacity` 相乘
    var bubbleOpacity: Double {
        get { number(forKey: Key.bubbleOpacity, in: Self.bubbleOpacityRange, default: 1) }
        set { defaults.set(Self.clamp(newValue, to: Self.bubbleOpacityRange, default: 1), forKey: Key.bubbleOpacity) }
    }

    /// 缺值或型別不對回預設值，不要把 `double(forKey:)` 的 0.0 當成使用者選的
    private func number(forKey key: String, in range: ClosedRange<Double>, default fallback: Double) -> Double {
        guard let stored = defaults.object(forKey: key) as? NSNumber else { return fallback }
        return Self.clamp(stored.doubleValue, to: range, default: fallback)
    }

    /// NaN 要先擋掉：`min`/`max` 對 NaN 的比較全是 false，會原封不動穿過去
    private static func clamp(_ value: Double, to range: ClosedRange<Double>, default fallback: Double) -> Double {
        value.isFinite ? min(max(value, range.lowerBound), range.upperBound) : fallback
    }

    /// 角色模式要不要顯示對話泡泡（M9 計畫 §4.4）。關掉只剩角色圖片
    var showBubble: Bool {
        get { defaults.bool(forKey: Key.showBubble) }
        set { defaults.set(newValue, forKey: Key.showBubble) }
    }

    /// 角色模式的面板**右下角**（2026-09-23 起）。
    ///
    /// 泡泡在角色圖片左邊、底部對齊角色圖片中線，所以角色圖片的右下角就是面板的右下角——
    /// 錨在這裡角色圖片才會釘在定點，不會隨泡泡換行而上下跑。
    /// 舊的 `characterTopRight` 保留不刪，第一次啟動新版時由 `PanelController` 換算過來
    var characterBottomRight: CGPoint? {
        get {
            guard let x = defaults.object(forKey: Key.characterBottomRightX) as? Double,
                  let y = defaults.object(forKey: Key.characterBottomRightY) as? Double else {
                return nil
            }
            return CGPoint(x: x, y: y)
        }
        set {
            guard let newValue else {
                defaults.removeObject(forKey: Key.characterBottomRightX)
                defaults.removeObject(forKey: Key.characterBottomRightY)
                return
            }
            defaults.set(Double(newValue.x), forKey: Key.characterBottomRightX)
            defaults.set(Double(newValue.y), forKey: Key.characterBottomRightY)
        }
    }

    /// 角色模式的面板右上角（**舊版遺留**，2026-09-23 起改存右下角）。
    ///
    /// 與 `panelTopLeft` 分開存（計畫 §5.5）：角色模式的面板寬高都會隨內容變，
    /// 靠右上角定位泡泡往左長、卡片往左下長，角色圖片才不會跳。
    /// 兩個座標缺一即視為沒有記錄。
    var characterTopRight: CGPoint? {
        get {
            guard let x = defaults.object(forKey: Key.characterTopRightX) as? Double,
                  let y = defaults.object(forKey: Key.characterTopRightY) as? Double else {
                return nil
            }
            return CGPoint(x: x, y: y)
        }
        set {
            guard let newValue else {
                defaults.removeObject(forKey: Key.characterTopRightX)
                defaults.removeObject(forKey: Key.characterTopRightY)
                return
            }
            defaults.set(Double(newValue.x), forKey: Key.characterTopRightX)
            defaults.set(Double(newValue.y), forKey: Key.characterTopRightY)
        }
    }

    /// 面板左上角。兩個座標缺一即視為沒有記錄（回預設位置）。
    var panelTopLeft: CGPoint? {
        get {
            guard let x = defaults.object(forKey: Key.panelTopLeftX) as? Double,
                  let y = defaults.object(forKey: Key.panelTopLeftY) as? Double else { return nil }
            return CGPoint(x: x, y: y)
        }
        set {
            guard let newValue else {
                defaults.removeObject(forKey: Key.panelTopLeftX)
                defaults.removeObject(forKey: Key.panelTopLeftY)
                return
            }
            defaults.set(Double(newValue.x), forKey: Key.panelTopLeftX)
            defaults.set(Double(newValue.y), forKey: Key.panelTopLeftY)
        }
    }

    /// 讀寫都夾限，外部（含 defaults write）塞進超範圍的值也不會讓面板看不見。
    /// NaN 一定要先擋掉——`min`/`max` 對 NaN 的比較全是 false，會讓 NaN 原封不動穿過去。
    static func clampOpacity(_ value: Double) -> Double {
        guard value.isFinite else { return opacityRange.upperBound }
        return min(max(value, opacityRange.lowerBound), opacityRange.upperBound)
    }
}
