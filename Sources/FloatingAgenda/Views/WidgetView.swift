import SwiftUI

enum CardBackground {
    /// App 內：NSVisualEffectView 毛玻璃
    case blur
    /// snapshot：ImageRenderer 畫不出 NSVisualEffectView，改用不透明底色
    case opaque
}

/// 卡片根視圖：標題 ＋ 行程區 ＋ 提醒區（PLAN §4.2）。
struct WidgetView: View {
    @Environment(\.cardPalette) private var ink
    let eventsState: SectionState<EventItem>
    /// 明天的行程，只在今天沒有行程時預告（2026-11-10）。收合模式不用
    var tomorrowEvents: [EventItem] = []
    let remindersState: SectionState<ReminderItem>
    /// 顯示為已勾選的提醒，涵蓋緩衝期與寫入成功後等待 refresh 移除的期間
    var pendingReminderIDs: Set<String> = []
    /// 單筆勾選寫入失敗的訊息
    var reminderError: String?
    let background: CardBackground
    var now: Date = Date()
    /// 收合模式（PLAN §4.10）
    var isCollapsed = false
    var onToggleCollapsed: () -> Void = {}

    /// 提醒區下方的專案區（M9 計畫 §4.5）。**完整模式與角色模式展開後共用這一個參數**
    /// ——兩邊畫的是同一個 `ProjectsSection`（所有專案一次攤開），
    /// 一邊一個參數就會開始不同步（使用者 2026-09-29 要求）。
    /// 收合模式與角色模式待機一律傳 nil
    var projectsState: SectionState<ProjectItem>?
    /// 點專案卡上的 review 狀態，開啟報告（ADR-032）
    var onOpenReview: (URL) -> Void = { _ in }
    /// 展開的卡片最多多高（不含外圍 padding），超過就捲動（使用者 2026-11-10 同意）。
    /// App 依螢幕可用高度傳入；nil ＝ 不捲動、照內容長高——snapshot 走這條，
    /// `ImageRenderer` 畫 `ScrollView` 只會畫出可視範圍
    var maxContentHeight: CGFloat?
    /// 提醒區與專案區之間的工具區：排程（使用者 2026-10-12 要求）。
    /// 規則同 `projectsState`：完整模式與角色模式展開後共用，其他情況傳 nil
    var schedulesState: SectionState<ScheduleItem>?
    var onOpenSchedule: (ScheduleItem) -> Void = { _ in }
    /// 有設定點擊指令的排程 Label，見 `ToolsSection.actionableIDs`
    var actionableScheduleIDs: Set<String> = []
    /// 工具區下半部的快速啟動按鈕（使用者 2026-12-28 要求）
    var quickLaunchItems: [QuickLaunchItem] = []
    var onLaunch: (QuickLaunchItem) -> Void = { _ in }
    /// 角色模式展開時，標題列最左邊放一張 24pt 的角色圖片，點它收回（§4.5）
    var showsCharacter = false
    var onCollapseToCharacter: () -> Void = {}
    /// 右上角的收合箭頭要不要出現。
    /// 角色模式展開時傳 false——那裡的收回入口是標題列的角色圖片，
    /// 留著箭頭會是一顆滑過去就浮現、寫著「收合」卻按了沒反應的按鈕
    /// （codex 2026-09-22 指出）
    var showsCollapseButton = true
    /// 使用者收起的區塊。存在設定裡，切換模式與重開 App 都記得
    var collapsedSections: Set<CardSection> = []
    var onSetExpanded: (CardSection, Bool) -> Void = { _, _ in }
    /// 工具與專案移到右欄，減少捲動。右欄沒有內容時維持單欄
    var prefersTwoColumns = false
    var onOpenProject: (ProjectItem) -> Void = { _ in }
    /// 所有互動都用注入的方式傳進來，View 層完全不認識 AgendaStore。
    /// snapshot 傳空實作 → 結構上不可能誤觸寫入，也不會開啟任何 App
    var onOpenEvent: (EventItem) -> Void = { _ in }
    var onToggleReminder: (ReminderItem) -> Void = { _ in }
    var onOpenReminder: (ReminderItem) -> Void = { _ in }
    var onOpenCalendarSettings: () -> Void = {}
    var onOpenReminderSettings: () -> Void = {}

    @Environment(\.colorScheme) private var scheme
    @State private var hover = CardHover()
    /// 展開內容的自然高度，用來決定要不要換成捲動
    @State private var expandedContentHeight: CGFloat = 0

    var body: some View {
        content
            .overlay(alignment: .topTrailing) {
                if showsCollapseButton {
                    CollapseButton(hover: hover, isCollapsed: isCollapsed, action: onToggleCollapsed)
                }
            }
            .padding(PanelMetrics.padding)
            .frame(width: isTwoColumn ? PanelMetrics.twoColumnWidth : PanelMetrics.width, alignment: .leading)
            .background(alignment: .topTrailing) {
                HorizonView()
                    .frame(height: isCollapsed ? 45 : 62)
                    .clipShape(UnevenRoundedRectangle(topLeadingRadius: PanelMetrics.cornerRadius,
                                                      topTrailingRadius: PanelMetrics.cornerRadius))
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            .background(alignment: .center) { backgroundLayer }
            .overlay {
                RoundedRectangle(cornerRadius: PanelMetrics.cornerRadius, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
                    .allowsHitTesting(false)
            }
            .onHover { hover.isInside = $0 }
    }

    @ViewBuilder
    private var content: some View {
        if isCollapsed {
            collapsedContent
        } else {
            expandedCard
        }
    }

    /// 保留固定的日期列與角色收回按鈕。短卡片不包 ScrollView，讓空白處仍可拖曳。
    private var expandedCard: some View {
        let measured = expandedContent.onGeometryChange(for: CGFloat.self) { $0.size.height } action: {
            expandedContentHeight = $0
        }
        return VStack(alignment: .leading, spacing: Self.headerGap) {
            header
            if let maxContentHeight, expandedContentHeight > Self.listHeight(limit: maxContentHeight) {
                ScrollView(.vertical) { measured }
                    .frame(height: Self.listHeight(limit: maxContentHeight))
            } else {
                measured
            }
        }
    }

    private static let headerHeight: CGFloat = 40
    private static let headerGap: CGFloat = 8

    static func listHeight(limit: CGFloat) -> CGFloat {
        max(1, limit - headerHeight - headerGap)
    }

    /// 收合模式。不捲動：只有兩列
    private var collapsedContent: some View {
        VStack(alignment: .leading, spacing: 4) {
            collapsedDragStrip
            CollapsedCardView(eventsState: eventsState,
                              remindersState: remindersState,
                              pendingIDs: pendingReminderIDs,
                              errorMessage: reminderError,
                              now: now,
                              onOpenEvent: onOpenEvent,
                              onToggleReminder: onToggleReminder,
                              onOpenReminder: onOpenReminder,
                              onOpenCalendarSettings: onOpenCalendarSettings,
                              onOpenReminderSettings: onOpenReminderSettings)
        }
    }

    /// 完整模式與角色模式展開共用同一套排版（2026-11-10 起）。
    ///
    /// 原本完整模式刻意自己寫一份、不共用 `fixedSections`，是為了守住
    /// §7.1「完整模式 snapshot 逐位元組不變」——多一層 VStack 就會讓反鋸齒差 1–2/255。
    /// 改成看詳情的版面時使用者同意換掉那批基準圖，兩份就沒有理由再分開維護。
    /// 唯一的差別：角色模式展開是特地點開來看專案的，讀不到資料要說一句話
    @ViewBuilder
    private var expandedContent: some View {
        if isTwoColumn {
            HStack(alignment: .top, spacing: PanelMetrics.columnGap) {
                fixedSections.frame(maxWidth: .infinity, alignment: .leading)
                VStack(alignment: .leading, spacing: 10) { extraSections }
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else {
            VStack(alignment: .leading, spacing: 10) {
                fixedSections
                extraSections
            }
        }
    }

    @ViewBuilder
    private var extraSections: some View {
        if hasTools { toolsSection }
        if let projectsState {
            projectsSection(projectsState, showsStatusNotes: showsCharacter)
        }
    }

    private var isTwoColumn: Bool {
        prefersTwoColumns && !isCollapsed && (hasTools || Self.hasItems(projectsState))
    }

    private static func hasItems<Item>(_ state: SectionState<Item>?) -> Bool {
        guard case .loaded(let items, _) = state else { return false }
        return !items.isEmpty
    }

    /// 排程還在讀或讀不到時，快速啟動照常可用
    private var hasTools: Bool { Self.hasItems(schedulesState) || !quickLaunchItems.isEmpty }

    private func expansion(_ section: CardSection) -> Binding<Bool> {
        Binding(get: { !collapsedSections.contains(section) }, set: { onSetExpanded(section, $0) })
    }

    private func projectsSection(_ state: SectionState<ProjectItem>,
                                 showsStatusNotes: Bool) -> some View {
        ProjectsSection(state: state, isExpanded: expansion(.projects),
                        now: now,
                        showsStatusNotes: showsStatusNotes,
                        showsDivider: !isTwoColumn || hasTools,
                        onOpen: onOpenProject,
                        onOpenReview: onOpenReview)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var toolsSection: some View {
        var schedules: [ScheduleItem] = []
        if case .loaded(let items, _) = schedulesState { schedules = items }
        return ToolsSection(schedules: schedules, launchers: quickLaunchItems,
                            isExpanded: expansion(.schedules), now: now,
                            actionableIDs: actionableScheduleIDs,
                            showsDivider: !isTwoColumn,
                            onOpen: onOpenSchedule, onLaunch: onLaunch)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var fixedSections: some View {
        VStack(alignment: .leading, spacing: 10) {
            EventsSection(state: eventsState,
                          isExpanded: expansion(.events),
                          tomorrow: tomorrowEvents,
                          now: now,
                          onOpen: onOpenEvent,
                          onOpenSettings: onOpenCalendarSettings)
            Divider()
                .allowsHitTesting(false)
            RemindersSection(state: remindersState,
                             isExpanded: expansion(.reminders),
                             pendingIDs: pendingReminderIDs,
                             errorMessage: reminderError,
                             now: now,
                             onToggle: onToggleReminder,
                             onOpen: onOpenReminder,
                             onOpenSettings: onOpenReminderSettings)
        }
    }

    /// 角色模式展開時，標題左邊多一張 24pt 的角色圖片當「收回」的入口（§4.5）
    private var header: some View {
        HStack(spacing: 6) {
            if showsCharacter {
                Button(action: onCollapseToCharacter) {
                    CharacterView()
                        .scaleEffect(24.0 / PanelMetrics.characterSize)
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("收回成角色")
                .help("收回成角色")
            }
            HeaderView(date: now)
                .allowsHitTesting(false)
            Spacer(minLength: 0)
        }
        .padding(.trailing, 126)
        .frame(height: Self.headerHeight)
    }

    /// 收合模式的專用拖曳區。
    ///
    /// 日期文字不攔截點擊，整條 24 pt 的區域仍交給底下的 WindowDragArea。
    private var collapsedDragStrip: some View {
        HeaderView(date: now, compact: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: PanelMetrics.collapsedDragStripHeight)
            .allowsHitTesting(false)
    }

    private var surface: Color {
        ink.sample(.background, dark: scheme == .dark).color
    }

    @ViewBuilder
    private var backgroundLayer: some View {
        switch background {
        case .blur:
            ZStack {
                WidgetBackground(cornerRadius: PanelMetrics.cornerRadius)
                RoundedRectangle(cornerRadius: PanelMetrics.cornerRadius, style: .continuous)
                    .fill(surface.opacity(ink.opacity))
                    .allowsHitTesting(false)
                // 圖層順序：毛玻璃 → 拖曳區 → 內容
                WindowDragArea()
            }
        case .opaque:
            RoundedRectangle(cornerRadius: PanelMetrics.cornerRadius, style: .continuous)
                .fill(ink.previewBackground(dark: scheme == .dark).color)
        }
    }
}

/// 滑鼠在不在卡片上。獨立成物件，滑鼠進出時只重畫讀它的 `CollapseButton`，不重算整張卡片
@MainActor
@Observable
final class CardHover {
    var isInside = false
}

private struct CollapseButton: View {
    @Environment(\.cardPalette) private var ink
    @Environment(\.colorScheme) private var scheme
    let hover: CardHover
    let isCollapsed: Bool
    let action: () -> Void

    /// 收合時常駐，完整模式只在滑過卡片時浮現（跟原生小工具一樣）
    private var isVisible: Bool { isCollapsed || hover.isInside }

    var body: some View {
        Button(action: action) {
            Image(systemName: isCollapsed ? "chevron.down" : "chevron.up")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(ink.button)
                .frame(width: 24, height: 24)
                .background(
                    Circle().fill(ink.sample(.background, dark: scheme == .dark).color
                        .opacity(hover.isInside ? 0.96 : 0.80))
                )
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .opacity(isVisible ? 1 : 0)
        // .opacity(0) 不會關閉 hit testing：不加這行，完整模式下右上角會有一個
        // 看不見但可點、而且擋住拖曳的按鈕
        .allowsHitTesting(isVisible)
        .accessibilityLabel(isCollapsed ? "展開" : "收合")
        .help(isCollapsed ? "展開" : "收合")
    }
}
