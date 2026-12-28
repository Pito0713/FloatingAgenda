import SwiftUI

enum SettingsPage: String, CaseIterable, Identifiable {
    case appearance = "外觀"
    case projects = "專案"
    case sources = "行事曆與提醒"
    case sync = "行程同步"
    case schedules = "排程"
    case launch = "快速啟動"

    var id: Self { self }

    var symbol: String {
        switch self {
        case .appearance: "paintpalette"
        case .projects: "folder"
        case .sources: "calendar"
        case .sync: "arrow.triangle.2.circlepath"
        case .schedules: "clock"
        case .launch: "bolt"
        }
    }
}

@Observable @MainActor
final class SettingsNavigation {
    var page: SettingsPage = .appearance {
        didSet { publishScheduleVisibility() }
    }
    @ObservationIgnored var onSchedulesVisible: ((Bool) -> Void)?
    @ObservationIgnored var isPresented = false {
        didSet { publishScheduleVisibility() }
    }

    private func publishScheduleVisibility() {
        onSchedulesVisible?(isPresented && page == .schedules)
    }
}

/// 重複開啟沿用同一視窗與上次的頁面，關閉不會影響懸浮面板。
@MainActor
final class SettingsWindow: NSWindow, NSWindowDelegate {
    let navigation = SettingsNavigation()

    init(panel: PanelController) {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 720, height: 500),
                   styleMask: [.titled, .closable, .resizable, .miniaturizable],
                   backing: .buffered, defer: false)
        title = "FloatingAgenda 設定"
        delegate = self
        isReleasedWhenClosed = false
        contentMinSize = NSSize(width: 620, height: 380)
        let host = NSHostingView(rootView: SettingsView(navigation: navigation, panel: panel))
        host.sizingOptions = []
        contentView = host
        center()
    }

    override func makeKeyAndOrderFront(_ sender: Any?) {
        super.makeKeyAndOrderFront(sender)
        navigation.isPresented = !isMiniaturized
    }

    func windowWillClose(_ notification: Notification) { navigation.isPresented = false }
    func windowDidMiniaturize(_ notification: Notification) { navigation.isPresented = false }
    func windowDidDeminiaturize(_ notification: Notification) { navigation.isPresented = true }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
           event.charactersIgnoringModifiers == "w" {
            performClose(nil)
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}

struct SettingsView: View {
    let navigation: SettingsNavigation
    let panel: PanelController
    private var settings: AppSettings { panel.settings }
    @Environment(\.colorScheme) private var scheme
    @State private var editingColors = false
    @State private var revision = 0

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            VStack(alignment: .leading, spacing: 0) {
                Text(navigation.page.rawValue)
                    .font(.title2.bold())
                    .padding(.horizontal, 20)
                    .padding(.top, 20)
                Form { detail }
                    .formStyle(.grouped)
                    .id(navigation.page)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Color(nsColor: .windowBackgroundColor))
        }
    }

    private var sidebar: some View {
        VStack(spacing: 4) {
            ForEach(SettingsPage.allCases) { page in
                let selected = navigation.page == page
                Button {
                    navigation.page = page
                } label: {
                    HStack(spacing: 9) {
                        Image(systemName: page.symbol)
                            .frame(width: 18)
                            .foregroundStyle(CardInk.accent)
                        Text(page.rawValue).fontWeight(selected ? .semibold : .regular)
                    }
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 10)
                    .frame(maxWidth: .infinity, minHeight: 34, alignment: .leading)
                    .background(selected ? CardInk.accent.opacity(0.14) : .clear, in: RoundedRectangle(cornerRadius: 8))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
            Spacer()
        }
        .padding(12)
        .frame(width: 170)
        .background(Color(nsColor: .controlBackgroundColor))
    }

    @ViewBuilder private var detail: some View {
        let _ = revision
        switch navigation.page {
        case .appearance:
            appearance
        case .projects:
            Section {
                Toggle("在完整模式顯示專案待辦", isOn: panelToggle(\.showProjectTicker))
            }
            ProjectVisibilityList(store: .shared, settings: settings)
        case .sources:
            SourceSettings()
        case .sync:
            SyncSettings()
        case .schedules:
            Section {
                Toggle("顯示排程", isOn: panelToggle(\.showSchedules))
            } footer: {
                Text("完整模式與角色展開時，卡片的「工具」區會顯示勾選的排程。點右側檔名可變更執行動作。")
            }
            scheduleActions
        case .launch:
            Section {
                QuickLaunchSection(items: settings.quickLaunchItems,
                                   onRun: { ScheduleCommandLauncher.run($0.command) },
                                   onAdd: { settings.quickLaunchItems.append($0) },
                                   onRemove: { settings.quickLaunchItems.remove(at: $0) })
            } footer: {
                Text("加入檔案後，會出現在卡片的「工具」區和選單列的「快速啟動」，點一下就執行。移除捷徑會保留原始檔案。")
            }
        }
    }

    private func panelToggle(_ key: ReferenceWritableKeyPath<AppSettings, Bool>) -> Binding<Bool> {
        Binding(get: { settings[keyPath: key] }, set: {
            settings[keyPath: key] = $0
            panel.reloadPanelContent()
            revision += 1
        })
    }

    private func percentSlider(_ title: String, _ key: ReferenceWritableKeyPath<AppSettings, Double>,
                               in range: ClosedRange<Double>) -> some View {
        HStack {
            Slider(value: Binding(get: { settings[keyPath: key] }, set: {
                settings[keyPath: key] = $0
                panel.reloadPanelContent()
                revision += 1
            }), in: range) { Text(title) }
            Text(settings[keyPath: key].formatted(.percent.precision(.fractionLength(0))))
                .monospacedDigit()
                .frame(width: 48, alignment: .trailing)
        }
    }

    private var appearance: some View {
        Group {
            Section("懸浮窗") {
                Picker("顯示模式", selection: Binding(get: { panel.displayMode }, set: panel.setDisplayMode)) {
                    ForEach(DisplayMode.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                HStack {
                    Slider(value: Binding(get: { settings.opacity }, set: {
                        settings.opacity = $0
                        panel.setOpacity($0)
                        revision += 1
                    }), in: AppSettings.opacityRange) { Text("整窗透明度") }
                    Text(settings.opacity.formatted(.percent.precision(.fractionLength(0))))
                        .monospacedDigit()
                        .frame(width: 48, alignment: .trailing)
                }
            }
            Section {
                Toggle("寬版雙欄", isOn: panelToggle(\.twoColumnCard))
            } footer: {
                Text("工具與專案移到右欄，減少捲動。兩者都沒有時維持單欄。")
            }
            Section("配色") {
                HStack {
                    Text("卡片文字與底色")
                    Spacer()
                    Button("自訂配色…", systemImage: "paintpalette") { editingColors = true }
                }
                .sheet(isPresented: $editingColors) {
                    CardColorEditor(settings: settings, dark: scheme == .dark)
                }
            }
            Section {
                percentSlider("角色大小", \.characterScale, in: AppSettings.characterScaleRange)
                Toggle("顯示對話泡泡", isOn: panelToggle(\.showBubble))
                if settings.showBubble {
                    percentSlider("泡泡不透明度", \.bubbleOpacity, in: AppSettings.bubbleOpacityRange)
                }
            } header: {
                Text("角色")
            } footer: {
                Text("只在角色模式生效。")
            }
        }
    }

    @ViewBuilder private var scheduleActions: some View {
        Section("點擊動作") {
            switch ScheduleStore.shared.state {
            case .loading: ProgressView()
            case .failed(let message): Text(message).foregroundStyle(.red)
            case .needsPermission: Text("需要存取排程的權限")
            case .loaded(let items, _) where items.isEmpty: Text("目前沒有排程")
            case .loaded(let items, _):
                ScheduleActionsSection(schedules: items,
                                       commands: settings.scheduleOpenCommands,
                                       hiddenLabels: settings.hiddenScheduleLabels,
                                       onSetHidden: setScheduleHidden,
                                       onSetCommand: { setCommand($1, for: $0) })
            }
        }
    }

    private func setScheduleHidden(_ item: ScheduleItem, _ hidden: Bool) {
        if hidden {
            settings.hiddenScheduleLabels.insert(item.id)
        } else {
            settings.hiddenScheduleLabels.remove(item.id)
        }
        panel.reloadPanelContent()
        revision += 1
    }

    private func setCommand(_ command: [String]?, for item: ScheduleItem) {
        var commands = settings.scheduleOpenCommands
        commands[item.id] = command
        settings.scheduleOpenCommands = commands
        panel.reloadPanelContent()
        revision += 1
    }
}
