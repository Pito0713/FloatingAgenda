import SwiftUI

/// 提醒區（PLAN §4.4）。只顯示逾期與今天到期，**全部列出**，分成「逾期」「今天」兩組。
///
/// 2026-11-10 起展開的卡片是看詳情的地方（使用者要求）：拿掉 6 筆上限，
/// 每列多顯示清單名稱、優先順序、相對時間（逾期 3 天）與備註第一行。
///
/// 勾選與開啟都用 callback 注入，View 本身不認識 AgendaStore——
/// 這讓 `--snapshot` 能傳空實作，**結構上不可能誤觸寫入路徑**。
struct RemindersSection: View {
    let state: SectionState<ReminderItem>
    @Binding var isExpanded: Bool
    /// 顯示為已勾選的提醒，涵蓋緩衝期與寫入成功後等待 refresh 移除的期間
    let pendingIDs: Set<String>
    /// 單筆勾選寫入失敗的訊息。顯示在清單上方，清單本身保留——
    /// 否則其他還在緩衝期的提醒會連取消入口一起消失
    var errorMessage: String?
    let now: Date
    let onToggle: (ReminderItem) -> Void
    let onOpen: (ReminderItem) -> Void
    let onOpenSettings: () -> Void

    var body: some View {
        let ids = visibleIDs
        return VStack(alignment: .leading, spacing: 4) {
            if ids.isEmpty {
                Text("提醒事項")
                    .font(.system(size: 13, weight: .semibold))
                    .allowsHitTesting(false)
            }
            if let errorMessage {
                Text(errorMessage)
                    .font(.system(size: 11))
                    .foregroundStyle(.red)
                    .allowsHitTesting(false)
            }
            content
        }
        // 動畫掛在最外層：最後一筆被勾掉時是「清單分支 → 空狀態分支」的切換，
        // 掛在清單分支內部的動畫會跟著那個分支一起被移除，最後一列就不會淡出
        .animation(.easeOut(duration: 0.25), value: ids)
    }

    /// 目前畫面上那幾列的 id，當作動畫的觸發值
    private var visibleIDs: [String] {
        guard case .loaded(let items, _) = state else { return [] }
        return items.map(\.id)
    }

    @ViewBuilder
    private var content: some View {
        switch state {
        case .loading:
            note("載入中…")
        case .needsPermission:
            PermissionPrompt(message: "需要提醒事項存取權限", openSettings: onOpenSettings)
        case .failed(let message):
            note(message)
        case .loaded(let items, _):
            if items.isEmpty {
                note("今天沒有待辦事項 🎉")
            } else {
                let overdueCount = isExpanded ? 0 : items.count { Formatting.isOverdue($0, now: now) }
                AgendaSectionHeader(title: "提醒事項", count: "\(items.count) 項",
                                    overdueCount: overdueCount, isExpanded: $isExpanded)
                if isExpanded {
                    let groups = ReminderGroups(items, now: now)
                    VStack(alignment: .leading, spacing: 6) {
                        group("逾期", groups.overdue, overdue: true)
                        group("今天", groups.today, overdue: false)
                    }
                }
            }
        }
    }

    /// 一組（逾期／今天）。空的那組整個不畫，連小標題一起
    @ViewBuilder
    private func group(_ title: String, _ items: [ReminderItem], overdue: Bool) -> some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(title) \(items.count)")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(overdue ? Color.red : Color.secondary)
                    .padding(.leading, 6)
                    .allowsHitTesting(false)
                ForEach(items) { reminder in
                    ReminderRow(reminder: reminder,
                                isOverdue: overdue,
                                isPending: pendingIDs.contains(reminder.id),
                                now: now,
                                onToggle: { onToggle(reminder) },
                                onOpen: { onOpen(reminder) })
                        .transition(.opacity)
                }
            }
        }
    }

    /// 純顯示文字：關掉 hit testing，讓下層拖曳區吃到點擊
    private func note(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
            .allowsHitTesting(false)
    }
}

/// 一次分類，保留每組在資料來源中的順序。列的顏色直接沿用分組結果。
struct ReminderGroups {
    private(set) var overdue: [ReminderItem] = []
    private(set) var today: [ReminderItem] = []

    init(_ items: [ReminderItem], now: Date) {
        for item in items {
            if Formatting.isOverdue(item, now: now) {
                overdue.append(item)
            } else {
                today.append(item)
            }
        }
    }
}

/// 兩種卡片共用勾選區，留足點擊空間，與旁邊開啟提醒的按鈕分開。
struct ReminderRowButtons<Details: View>: View {
    let reminder: ReminderItem
    let isPending: Bool
    let size: CGFloat
    let onToggle: () -> Void
    let onOpen: () -> Void
    @ViewBuilder let details: () -> Details

    var body: some View {
        HStack(alignment: .top, spacing: 4) {
            completionButton
            Button(action: onOpen) {
                details()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(reminder.cardHelp)
            .accessibilityHint("在提醒事項中開啟")
        }
    }

    private var completionButton: some View {
        Button(action: onToggle) {
            Image(systemName: isPending ? "checkmark.circle.fill" : "circle")
                .font(.system(size: size))
                .foregroundStyle(Color(nsColor: reminder.color))
                .frame(width: size + 8, height: size + 8)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(reminder.title)，\(isPending ? "已勾選" : "標記完成")")
        .help(isPending ? "已勾選（僅緩衝期間可再點一次取消）" : "標記完成，1.2 秒內再點可取消")
    }
}

/// 單一提醒列：圓圈按鈕 ＋ 標題（優先順序、清單名稱）＋ 到期 · 相對時間 ＋ 備註。
/// 點圓圈＝勾選（延遲寫入），點標題＝開提醒事項 App。
private struct ReminderRow: View {
    let reminder: ReminderItem
    let isOverdue: Bool
    let isPending: Bool
    let now: Date
    let onToggle: () -> Void
    let onOpen: () -> Void

    @State private var isHovering = false

    var body: some View {
        ReminderRowButtons(reminder: reminder, isPending: isPending, size: 16,
                           onToggle: onToggle, onOpen: onOpen) {
            details
        }
        .padding(.vertical, 3)
        .padding(.horizontal, 6)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Color.primary.opacity(isHovering ? 0.06 : 0))
        )
        .onHover { isHovering = $0 }
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                if let mark = Formatting.priorityMark(reminder.priority) {
                    Text(mark)
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(Color(nsColor: reminder.color))
                }
                Text(reminder.title)
                    .font(.system(size: 13))
                    .strikethrough(isPending)
                    .foregroundStyle(isPending ? Color.secondary : Color.primary)
                    .lineLimit(2)
                Spacer(minLength: 4)
                if !reminder.listTitle.isEmpty {
                    Text(reminder.listTitle)
                        .font(.system(size: 10))
                        .foregroundStyle(Color(nsColor: reminder.color))
                        .lineLimit(1)
                        .layoutPriority(-1)
                }
            }
            if let due = dueText {
                Text(due)
                    .font(.system(size: 11))
                    .foregroundStyle(isOverdue ? Color.red : Color.secondary)
            }
            if let note = reminder.note {
                Text(note)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }

    /// 11月7日 14:30 · 逾期 3 天
    private var dueText: String? {
        let parts = [Formatting.reminderDueLabel(for: reminder, now: now),
                     Formatting.reminderRelative(for: reminder, now: now)].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

extension ReminderItem {
    var cardHelp: String {
        [title, listTitle, note].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "\n")
    }
}
