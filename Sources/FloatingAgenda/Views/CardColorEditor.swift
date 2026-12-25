import SwiftUI

/// 只編輯所選外觀。系統的深淺色與整窗透明度不因預覽而改變。
struct CardColorEditor: View {
    @Bindable var settings: AppSettings
    @Environment(\.dismiss) private var dismiss
    @State private var dark: Bool
    @State private var resetCount = 0

    init(settings: AppSettings, dark: Bool) {
        self.settings = settings
        _dark = State(initialValue: dark)
    }

    private var selection: Binding<CardPalette> {
        dark ? $settings.cardThemes.dark : $settings.cardThemes.light
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("自訂配色").font(.title2.bold())
                Spacer()
                Picker("編輯外觀", selection: $dark) {
                    Text("淺色").tag(false)
                    Text("深色").tag(true)
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 160)
            }
            HStack(alignment: .top, spacing: 24) {
                controls.frame(width: 260)
                VStack(alignment: .leading, spacing: 10) {
                    Text("即時預覽 · 範例資料").font(.subheadline).foregroundStyle(.secondary)
                    CardColorPreview()
                        .environment(\.cardPalette, selection.wrappedValue)
                        .environment(\.colorScheme, dark ? .dark : .light)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            contrastHint
            Divider()
            HStack {
                Button(dark ? "還原深色" : "還原淺色") {
                    selection.wrappedValue = CardPalette()
                    resetCount += 1
                }
                .help("還原目前編輯的六種顏色與底色不透明度")
                Spacer()
                Text("有效色碼會自動儲存").font(.callout).foregroundStyle(.secondary)
                Button("完成") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(22)
        .fixedSize()
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(CardTone.allCases, id: \.self) { tone in
                ToneEditor(tone: tone, dark: dark, palette: selection)
            }
            Divider()
            HStack {
                Text("底色不透明度")
                Spacer()
                Text("\(selection.wrappedValue.tintPercent)%").monospacedDigit()
            }
            Slider(value: tint, in: 0...100)
                .accessibilityLabel("底色不透明度")
            Text("點色塊選色，或輸入六位 HEX。行事曆色條和提醒圓圈保留來源色。")
                .font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .id(dark)
        .id(resetCount)
    }

    private var tint: Binding<Double> {
        let palette = selection
        return Binding(get: { Double(palette.wrappedValue.tintPercent) },
                       set: { palette.wrappedValue.tintPercent = Int($0.rounded()) })
    }

    @ViewBuilder private var contrastHint: some View {
        let low = selection.wrappedValue.lowContrast(dark: dark)
        if low.isEmpty {
            Text("預覽以標準底色估算對比。桌布、毛玻璃與整窗透明度都會影響實際效果。")
                .font(.callout).foregroundStyle(.secondary)
        } else {
            let names = low.map(\.label).joined(separator: "、")
            Label("\(names)與預覽底色的對比低於 4.5:1，建議加大明暗差。",
                  systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(CardInk.warning)
                .font(.callout)
        }
    }
}

private struct ToneEditor: View {
    let tone: CardTone
    let dark: Bool
    @Binding var palette: CardPalette
    @State private var draft: String?
    @FocusState private var editing: Bool

    private var sample: CardRGB { palette.sample(tone, dark: dark) }
    private var invalid: Bool { draft.map { CardRGB(hex: $0) == nil } ?? false }

    var body: some View {
        HStack(spacing: 8) {
            Text(tone.label)
            Spacer()
            ColorPicker(tone.label, selection: nativeColor, supportsOpacity: false)
                .labelsHidden()
                .help("選擇\(tone.label)顏色")
            TextField("#RRGGBB", text: hex)
                .font(.system(.body, design: .monospaced))
                .frame(width: 88)
                .focused($editing)
                .onSubmit { editing = false }
                .onChange(of: editing) { if !editing { draft = nil } }
                .accessibilityLabel("\(tone.label) HEX")
                .help("請輸入六位 HEX，例如 #167A81。未完成的色碼不會儲存。")
                .overlay {
                    if invalid {
                        RoundedRectangle(cornerRadius: 5)
                            .stroke(CardInk.urgent).allowsHitTesting(false)
                    }
                }
            Button {
                draft = nil
                palette.colors[tone] = nil
            } label: {
                Image(systemName: "arrow.counterclockwise").frame(width: 20, height: 22)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("還原\(tone.label)")
            .help("還原\(tone.label)")
            .disabled(palette.colors[tone] == nil && draft == nil)
        }
    }

    private var nativeColor: Binding<Color> {
        Binding(get: { sample.color }, set: { color in
            guard let rgb = CardRGB(color: color) else { return }
            draft = nil
            palette.colors[tone] = rgb
        })
    }

    /// 允許暫時留空或輸入部分色碼，只有完整色碼才套用。
    private var hex: Binding<String> {
        Binding(get: { draft ?? sample.hex }, set: { value in
            draft = value
            if let rgb = CardRGB(hex: value) { palette.colors[tone] = rgb }
        })
    }
}

/// 用正式卡片驗證樣式。沒有資料來源與寫入 callback。
struct CardColorPreview: View {
    private let now = MockData.referenceDate()

    var body: some View {
        let events = Array(MockData.events(now: now).dropFirst().prefix(1))
        let reminders = Array(MockData.reminders(now: now).prefix(2))
        WidgetView(eventsState: .loaded(items: events, total: events.count),
                   remindersState: .loaded(items: reminders, total: reminders.count),
                   background: .opaque, now: now, showsCollapseButton: false)
            .fixedSize()
    }
}
