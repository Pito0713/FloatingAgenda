import SwiftUI

/// 面板的根視圖：依注入的顯示模式決定內容，並把量到的**寬與高**回報給 PanelController。
///
/// 完整與收合模式的寬度固定 320pt、高度隨內容；角色模式兩者都隨內容。
/// 回報 `CGSize` 而不是只回報高度，是角色模式的前提（M9 計畫 §5.4）。
///
/// `mode` 是**注入**的，不是自己去讀 `AppSettings`：顯示模式的唯一擁有者是
/// `PanelController`，卡片右上角的箭頭與選單列的分段控制都必須走它，
/// 否則位置記憶與錨點切換會被繞過（codex 2026-09-22 指出箭頭原本就繞過了）。
struct PanelRootView: View {
    let mode: DisplayMode
    let onToggleCollapsed: () -> Void
    let onSizeChange: (CGSize) -> Void
    /// 使用者看不看得到面板。面板隱藏、螢幕睡眠或鎖定時傳 false（M9 計畫 §5.3）
    var isActive = true
    let bubblePulse: BubblePulse
    /// 角色模式是不是展開成卡片了。**暫時狀態，不存**（§4.5）
    var isExpanded = false
    var onToggleExpanded: () -> Void = {}
    var characterMenu: () -> NSMenu? = { nil }
    /// 展開的卡片內容最多多高，超過就捲動（使用者 2026-11-10 同意）。
    /// 由 `PanelController` 依面板所在螢幕的可用高度算好傳進來
    var maxContentHeight: CGFloat?
    private let store = AgendaStore.shared
    var projects: ProjectStore = .shared
    private let schedules = ScheduleStore.shared
    var settings: AppSettings = .shared
    @Environment(\.colorScheme) private var scheme

    /// 輪播用。滑鼠停在泡泡上時暫停（§4.2）
    @State private var rotation = BubbleRotation()
    @State private var isHoveringBubble = false

    var body: some View {
        content
            .environment(\.cardPalette, scheme == .dark ? settings.cardThemes.dark : settings.cardThemes.light)
            .onGeometryChange(for: CGSize.self) { proxy in
                proxy.size
            } action: { size in
                onSizeChange(size)
            }
    }

    @ViewBuilder
    private var content: some View {
        switch mode {
        case .full, .collapsed:
            widget
        case .character:
            if isExpanded { widget } else { idleCharacter }
        }
    }

    /// 專案區只在**角色模式展開時**出現。完整與收合模式一律不顯示（M9 計畫 §4.5）。
    ///
    /// 抽成 static 純函式並讓兩個分支共用同一個來源，是為了讓這條規則可以被測試釘住——
    /// 分散在兩個分支裡寫的話，「完整模式不小心也傳了專案區」這種錯誤
    /// 單元測試與 snapshot 都抓不到（`--snapshot` 直接渲染 `WidgetView`，
    /// 根本不經過 `PanelRootView`）
    static func showsProjects(mode: DisplayMode, expanded: Bool) -> Bool {
        mode == .character && expanded
    }

    private var visibleProjectsState: SectionState<ProjectItem>? {
        guard Self.showsProjects(mode: mode, expanded: isExpanded) else { return nil }
        // 全部隱藏時不顯示「還沒有任何交接紀錄」。
        if case .loaded(let items, _) = projects.state, items.isEmpty, !projects.allProjects.isEmpty {
            return nil
        }
        return projects.state
    }

    /// 完整模式的專案輪播（使用者 2026-09-29 要求）。
    ///
    /// 與 `showsProjects` 畫的是同一個 `ProjectsSection`，差別只在哪個模式看得到：
    /// 收合模式只剩兩列塞不下，角色模式待機時面板只有角色圖片那麼大。
    /// 一樣抽成 static 純函式讓規則能被測試釘住——`--snapshot` 直接渲染 `WidgetView`，
    /// 不經過 `PanelRootView`
    static func showsProjectTicker(mode: DisplayMode, enabled: Bool) -> Bool {
        mode == .full && enabled
    }

    private var visibleProjectTickerState: SectionState<ProjectItem>? {
        Self.showsProjectTicker(mode: mode, enabled: settings.showProjectTicker)
            ? projects.state : nil
    }

    /// 排程區：完整模式，以及角色模式展開後（兩邊畫的是同一個 `ToolsSection`）。
    /// 收合模式只剩兩列、角色模式待機只有角色圖片，都放不下。
    /// 抽成 static 純函式的理由同 `showsProjectTicker`
    static func showsSchedules(mode: DisplayMode, expanded: Bool, enabled: Bool) -> Bool {
        enabled && (mode == .full || (mode == .character && expanded))
    }

    /// 拿掉使用者在選單取消勾選的排程。全部隱藏就是空清單，排程區整塊不出現
    static func hidingSchedules(_ state: SectionState<ScheduleItem>,
                                labels: Set<String>) -> SectionState<ScheduleItem> {
        guard case .loaded(let items, _) = state, !labels.isEmpty else { return state }
        let visible = items.filter { !labels.contains($0.id) }
        return .loaded(items: visible, total: visible.count)
    }

    /// 沒有定時、點擊指令又和某個快速啟動相同的排程，只留啟動按鈕，不重複列出。
    /// 上次失敗的照樣列出，按鈕上看不到錯誤
    static func withoutLaunchers(_ state: SectionState<ScheduleItem>, launchers: [QuickLaunchItem],
                                 commands: [String: [String]]) -> SectionState<ScheduleItem> {
        guard case .loaded(let items, _) = state, !launchers.isEmpty else { return state }
        let launchable = Set(launchers.map(\.command))
        let kept = items.filter { item in
            guard item.trigger == .none, let command = commands[item.id], launchable.contains(command) else {
                return true
            }
            if case .idle(let exit?) = item.run { return exit != 0 }
            return false
        }
        return .loaded(items: kept, total: kept.count)
    }

    private func visibleSchedulesState(launchers: [QuickLaunchItem]) -> SectionState<ScheduleItem>? {
        guard Self.showsSchedules(mode: mode, expanded: isExpanded, enabled: settings.showSchedules) else { return nil }
        return Self.withoutLaunchers(Self.hidingSchedules(schedules.state, labels: settings.hiddenScheduleLabels),
                                     launchers: launchers, commands: settings.scheduleOpenCommands)
    }

    /// 點排程列：有設定指令就跑指令（例如台股儀表板），否則開 log。
    /// 有 log 開 log（交給系統預設的程式，通常是「終端機」或「Console」）。
    /// log 是空的就在 Finder 選取它——腳本常把真正的內容寫到同資料夾的別的檔案
    /// （台股排程的 launchd.log 是空的，內容在 update-YYYYMMDD.log，使用者 2026-10-12 回報）。
    /// 沒有 log 就在 Finder 選取 plist
    private func openSchedule(_ item: ScheduleItem) {
        if let command = command(for: item.id) {
            ScheduleCommandLauncher.run(command)
        } else if let log = item.logURL,
           let size = (try? log.resourceValues(forKeys: [.fileSizeKey]))?.fileSize {
            if size > 0 {
                NSWorkspace.shared.open(log)
            } else {
                NSWorkspace.shared.activateFileViewerSelecting([log])
            }
        } else {
            NSWorkspace.shared.activateFileViewerSelecting([item.plistURL])
        }
    }

    /// 點擊指令。執行檔不存在的那一條當作沒設定，點了退回開 log，而不是點了沒反應
    private func command(for id: String) -> [String]? {
        guard let command = settings.scheduleOpenCommands[id],
              let executable = command.first,
              FileManager.default.isExecutableFile(atPath: executable) else { return nil }
        return command
    }

    private func actionableIDs(in state: SectionState<ScheduleItem>?) -> Set<String> {
        guard case .loaded(let items, _) = state, !items.isEmpty else { return [] }
        let commands = settings.scheduleOpenCommands
        return Set(items.compactMap { item in
            guard let path = commands[item.id]?.first,
                  FileManager.default.isExecutableFile(atPath: path) else { return nil }
            return item.id
        })
    }

    private var now: Date {
        isActive ? RefreshCoordinator.shared.clock.now : Date()
    }

    // MARK: - 完整／收合模式

    private var widget: some View {
        let character = mode == .character
        let launchers = mode == .collapsed ? [] : settings.quickLaunchItems
        let visibleSchedules = visibleSchedulesState(launchers: launchers)
        return WidgetView(eventsState: store.eventsState,
                   tomorrowEvents: mode == .collapsed ? [] : store.tomorrowEvents,
                   remindersState: store.remindersState,
                   pendingReminderIDs: store.pendingCompletion,
                   reminderError: store.completionError,
                   background: .blur,
                   now: now,
                   isCollapsed: mode == .collapsed,
                   onToggleCollapsed: onToggleCollapsed,
                   projectsState: character ? visibleProjectsState : visibleProjectTickerState,
                   onOpenReview: { NSWorkspace.shared.open($0) },
                   maxContentHeight: maxContentHeight,
                   schedulesState: visibleSchedules,
                   onOpenSchedule: { openSchedule($0) },
                   actionableScheduleIDs: actionableIDs(in: visibleSchedules),
                   quickLaunchItems: launchers,
                   onLaunch: { ScheduleCommandLauncher.run($0.command) },
                   showsCharacter: character,
                   onCollapseToCharacter: onToggleExpanded,
                   showsCollapseButton: !character,
                   collapsedSections: settings.collapsedSections,
                   onSetExpanded: { settings.setExpanded($1, for: $0) },
                   prefersTwoColumns: settings.twoColumnCard,
                   onOpenProject: { NSWorkspace.shared.open($0.fileURL) },
                   onOpenEvent: { store.openInCalendar($0) },
                   onToggleReminder: { store.toggleCompletion($0) },
                   onOpenReminder: { store.openInReminders($0) },
                   onOpenCalendarSettings: { store.openPrivacySettings(for: .event) },
                   onOpenReminderSettings: { store.openPrivacySettings(for: .reminder) })
            .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: - 角色模式：待機

    /// 泡泡在角色圖片**左邊**、垂直置中（§4.2）。
    /// 沒有泡泡時，面板大小就等於角色圖片的大小——點擊穿透靠的就是這件事（§5.4）
    private var idleCharacter: some View {
        // 泡泡的**底部**對齊角色圖片的**垂直中線**（使用者 2026-09-23 定案）。
        //
        // 置中對齊會讓長泡泡把角色圖片擠到中間、上下都是框；
        // 頂端對齊則會讓長泡泡整片往下長，角色圖片卡在最上面。
        // 只有「泡泡底部 ＝ 人物中線」能讓泡泡**一律往上長**、
        // 人物永遠在泡泡的右下方，也就是漫畫對話框的相對位置。
        HStack(alignment: .bubbleBottomToCharacterCenter, spacing: 6) {
            if settings.showBubble, let line = rotation.current {
                BubbleView(text: line.text, opacity: settings.bubbleOpacity) { isHoveringBubble = $0 }
                    // 點泡泡的效果跟點角色圖片一樣（§4.2）
                    .onTapGesture(perform: onToggleExpanded)
                    .transition(.opacity)
                    .id(line.id)
                    .alignmentGuide(.bubbleBottomToCharacterCenter) { $0[.bottom] }
            }
            characterSprite
                .alignmentGuide(.bubbleBottomToCharacterCenter) { $0[VerticalAlignment.center] }
        }
        // **一定要 fixedSize**：沒有它，這一塊會撐滿被提議的寬度
        // （例如剛從展開的卡片收回來時是 320pt），面板就會比看得到的內容大一圈，
        // 旁邊多出一片看不見卻擋住桌面的區域——那正是 §5.4 的點擊穿透要避免的
        .fixedSize()
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: rotation.current?.id)
        .onChange(of: settings.showBubble && isActive, initial: true) { rebuildLines() }
        .onChange(of: bubbleTick) { rebuildLines() }
        .onChange(of: store.remindersState) { rebuildLines() }
        .onChange(of: projects.state) { rebuildLines() }
        // 每則顯示 10 秒。滑鼠停在泡泡上時暫停（§4.2、§4.4）。
        // 節拍由 PanelController 控制，只在真的看得到泡泡時才跑
        .onChange(of: bubblePulse.beat) {
            guard !isHoveringBubble else { return }
            rotation.advance()
        }
    }

    private var characterSprite: some View {
        let side = PanelMetrics.characterSize * settings.characterScale + PanelMetrics.characterPadding * 2
        return CharacterLiveView(onClick: onToggleExpanded, menu: characterMenu)
            .frame(width: side, height: side)
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var bubbleTick: Date? {
        settings.showBubble && isActive ? RefreshCoordinator.shared.clock.tick : nil
    }

    private func rebuildLines() {
        guard settings.showBubble, isActive else { return }
        rotation.update(lines: BubbleComposer.lines(reminders: store.remindersState,
                                                    projects: projects.state,
                                                    now: Date()))
    }
}
