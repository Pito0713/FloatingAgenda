import SwiftUI

/// 行程區（PLAN §4.3）。只顯示今天，**全部列出**。
///
/// 2026-11-10 起展開的卡片是「看詳情」的地方（收合模式才負責精簡，使用者要求）：
/// 拿掉 6 筆上限、每列多顯示長度與行事曆名稱；今天沒有行程時預告明天的行程。
/// 放不下就整張卡捲動（`WidgetView.maxContentHeight`）
struct EventsSection: View {
    @Environment(\.cardPalette) private var ink
    let state: SectionState<EventItem>
    @Binding var isExpanded: Bool
    /// 明天的行程，只在今天沒有行程時顯示
    var tomorrow: [EventItem] = []
    let now: Date
    let onOpen: (EventItem) -> Void
    let onOpenSettings: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if !hasEvents {
                SectionTitle(section: .events, title: "今天行程").allowsHitTesting(false)
            }
            content
        }
    }

    private var hasEvents: Bool {
        guard case .loaded(let items, _) = state else { return false }
        return !items.isEmpty || !tomorrow.isEmpty
    }

    @ViewBuilder private var content: some View {
        switch state {
        case .loading:
            note("載入中…")
        case .needsPermission:
            PermissionPrompt(message: "需要行事曆存取權限", openSettings: onOpenSettings)
        case .failed(let message):
            note(message, failure: true)
        case .loaded(let items, _):
            if items.isEmpty && tomorrow.isEmpty {
                note("今天沒有行程")
            } else {
                eventList(items.isEmpty ? tomorrow : items, preview: items.isEmpty)
            }
        }
    }

    private func eventList(_ events: [EventItem], preview: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            AgendaSectionHeader(section: .events, title: preview ? "明天行程" : "今天行程",
                                count: "\(events.count) 個", isExpanded: $isExpanded)
            if preview { note("今天沒有行程") }
            if isExpanded {
                ForEach(events) { event in
                    EventRow(event: event, now: now, dayPrefix: preview ? "明天" : nil,
                             onOpen: { onOpen(event) })
                }
            }
        }
    }

    /// 純顯示文字：關掉 hit testing，讓下層的拖曳區吃到點擊
    private func note(_ text: String, failure: Bool = false) -> some View {
        Text(text)
            .font(.system(size: 11))
            .foregroundStyle(failure ? ink.failure : ink.detail)
            .allowsHitTesting(false)
    }
}

/// 起訖時間靠右對齊，色條保留來源，只有正在進行的行程整列上色。
private struct EventRow: View {
    @Environment(\.cardPalette) private var ink
    let event: EventItem
    let now: Date
    /// 明天的行程在時間前面加「明天」，免得跟今天的搞混
    var dayPrefix: String?
    let onOpen: () -> Void

    @State private var isHovering = false

    var body: some View {
        let detail = [dayPrefix, Formatting.eventDetail(for: event, now: now)]
            .compactMap { $0 }.joined(separator: " ")
        return Button(action: onOpen) {
            label(detail: detail)
        }
        .buttonStyle(.plain)
        .help("\(event.title)\n\(detail)")
        .accessibilityHint("在行事曆中開啟")
    }

    private var isOngoing: Bool {
        !event.isAllDay && event.start <= now && now < event.end
    }

    private func label(detail: String) -> some View {
        let color = Color(nsColor: event.color)
        let metadata = [Formatting.eventDuration(for: event), event.calendarTitle]
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
        return HStack(spacing: 9) {
            timeColumn
            Capsule().fill(color).frame(width: 3)
            VStack(alignment: .leading, spacing: 2) {
                Text(event.title)
                    .foregroundStyle(ink.body)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
                if !metadata.isEmpty {
                    Text(metadata)
                        .font(.system(size: 11))
                        .foregroundStyle(ink.detail)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 0)
            if isOngoing {
                Text("進行中")
                    .foregroundStyle(ink.colors[.accent]?.color ?? ink.body)
                    .font(.system(size: 11, weight: .semibold))
                    .fixedSize()
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(color.opacity(0.16), in: Capsule())
            }
        }
        .frame(minHeight: 31)
        .padding(.vertical, 3)
        .padding(.horizontal, 6)
        .background(color.opacity(isHovering ? 0.16 : isOngoing ? 0.10 : 0),
                    in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(event.title)，\(detail)")
        .onHover { isHovering = $0 }
    }

    private var timeColumn: some View {
        VStack(alignment: .trailing, spacing: 1) {
            if event.isAllDay {
                Text("整天").font(.system(size: 12, weight: .medium))
            } else {
                Text(Formatting.timeString(for: event.start))
                    .font(.system(size: 12, weight: .semibold))
                Text(Formatting.timeString(for: event.end))
                    .font(.system(size: 11))
                    .foregroundStyle(ink.detail)
            }
        }
        .foregroundStyle(ink.colors[.detail]?.color ?? .primary)
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .frame(width: 53, alignment: .trailing)
    }
}
