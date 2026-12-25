import AppKit
import SwiftUI

/// 顯示／隱藏、尺寸同步、位置記憶、透明度、顯示模式切換。
///
/// **顯示模式的唯一擁有者**：卡片右上角的箭頭與選單列的分段控制都必須走
/// `setDisplayMode`。`@Observable` 讓已經開著的選單能跟著箭頭的切換更新
/// （codex 2026-09-22 指出兩者會不同步）。
@MainActor
@Observable
final class PanelController: NSObject, NSWindowDelegate {
    /// 目前的顯示模式。`AppSettings` 是持久化層，這裡是執行期的單一事實來源
    private(set) var displayMode: DisplayMode

    @ObservationIgnored var onScheduleDemand: ((ScheduleDemand) -> Void)?
    @ObservationIgnored let settings: AppSettings
    @ObservationIgnored private let panel: FloatingPanel
    @ObservationIgnored private let hostingView: FirstMouseHostingView<PanelRootView>
    /// 程式自己調整 frame 時不要把位置寫回設定（避免尺寸同步被當成使用者拖曳）
    @ObservationIgnored private var isAdjustingFrame = false
    @ObservationIgnored private var screenObserver: NSObjectProtocol?
    @ObservationIgnored private var powerObservers: [NSObjectProtocol] = []
    @ObservationIgnored private var escapeMonitor: Any?
    /// 每個模式上次量到的真實內容尺寸。
    ///
    /// 切換模式時拿它當初始尺寸，**不要**先擺一個佔位尺寸再指望
    /// `onGeometryChange` 修正：那個回報只在量到的值**改變**時才觸發，
    /// 而重新指派同型別的 rootView 會保留 SwiftUI 的視圖識別。
    /// 若連續切換讓尺寸繞回原值，回報就不會再來一次，面板會卡在佔位尺寸上
    /// （codex 2026-09-22 指出）。
    @ObservationIgnored private var lastKnownSize: [SizeKey: NSSize] = [:]

    /// 角色模式有兩種尺寸（小精靈與展開的卡片），所以快取的 key 要同時帶上展開狀態
    private struct SizeKey: Hashable {
        let mode: DisplayMode
        let expanded: Bool
    }

    private var currentSizeKey: SizeKey {
        SizeKey(mode: displayMode, expanded: isCharacterExpanded)
    }
    /// 角色模式是不是展開成卡片了。
    ///
    /// **暫時狀態，刻意不存**（M9 計畫 §4.5）：重開 App 一律從小精靈開始。
    /// `@Observable` 追蹤它，選單列與右鍵選單才會跟著顯示「展開」或「收回」
    private(set) var isCharacterExpanded = false
    /// 展開前小精靈的右上角。
    ///
    /// 展開時若卡片會超出螢幕下緣，`constrained` 會把它往上推——
    /// 收回時若直接用「被推上去之後」的右上角，小精靈就回不到原位，
    /// 而且下次切換模式還會把這個位移過的位置存起來，等於小精靈會一路往上爬
    /// （codex 2026-09-22 指出）
    @ObservationIgnored private var anchorBeforeExpand: CGPoint?

    /// 目前可用的皮膚（內建 ＋ 掃描到的外部皮膚）與被拒絕的清單。
    /// 只在**啟動時**與**打開角色選單時**重新掃描，不監聽資料夾（§4.6）
    @ObservationIgnored private var skinGeneration = 0
    private(set) var availableSkins: [Skin] = []
    private(set) var rejectedSkins: [SkinRejection] = []

    /// 目前生效的皮膚。選的那個不見了就退回內建角色
    var activeSkin: Skin {
        availableSkins.first { $0.id == settings.characterSkinID }
            ?? CharacterAnimation.builtinSkin
    }

    /// 重新掃描皮膚資料夾。啟動時與外觀設定中手動重新掃描時呼叫
    @discardableResult
    func reloadSkins() -> Task<Void, Never> {
        skinGeneration += 1
        let generation = skinGeneration
        let directory = SkinLoader.defaultDirectory()
        // 掃描要讀 JSON、解 PNG、建 CGImage，皮膚多或磁碟慢時會拖住主執行緒，
        // 連常駐動畫一起卡住（codex 2026-09-22 指出）。丟到背景，結果再切回來
        return Task.detached(priority: .utility) {
            let result = SkinLoader.scan(directory: directory)
            await MainActor.run { [weak self] in
                guard let self, self.skinGeneration == generation else { return }
                self.availableSkins = [CharacterAnimation.builtinSkin] + result.skins
                self.rejectedSkins = result.rejected
                self.rebuildRootView()
            }
        }
    }

    /// 選一個皮膚
    func selectSkin(_ id: String) {
        guard settings.characterSkinID != id else { return }
        settings.characterSkinID = id
        rebuildRootView()
    }

    /// 打開皮膚資料夾。**不存在就先建立**——這是整個專案唯一會建立目錄的地方，
    /// 而且只在使用者主動按下這一項時才會發生（§8 明文允許）
    func openSkinsFolder() {
        let directory = SkinLoader.defaultDirectory()
        SkinLoader.ensureDirectoryExists(directory)
        NSWorkspace.shared.open(directory)
    }
    /// 暫停動畫的原因。螢幕睡眠與工作階段切換是**各自獨立**的：
    /// 共用一個布林值的話，「切換使用者 → 螢幕睡眠 → 另一個使用者喚醒螢幕」
    /// 會讓原本那個工作階段的動畫在看不見的情況下恢復
    /// （codex 2026-09-22 指出）。要全部解除才恢復
    @ObservationIgnored private var screensAsleep = false
    @ObservationIgnored private var sessionInactive = false
    private var isAnimationActive: Bool { !screensAsleep && !sessionInactive }

    /// settings 預設值不能直接寫 `.shared`：預設引數在 nonisolated 情境求值，
    /// Swift 6 語言模式會直接變成錯誤
    init(settings: AppSettings? = nil) {
        let settings = settings ?? .shared
        self.settings = settings
        let mode = settings.displayMode
        displayMode = mode
        panel = FloatingPanel(contentRect: NSRect(origin: .zero, size: mode.provisionalSize))
        hostingView = FirstMouseHostingView(
            rootView: PanelRootView(mode: mode, onToggleCollapsed: {}, onSizeChange: { _ in }, settings: settings))
        super.init()

        // 不設成 [] 的話，hosting view 自己的尺寸約束會跟我們的 setFrame 打架
        hostingView.sizingOptions = []
        panel.contentView = hostingView
        panel.delegate = self
        panel.alphaValue = settings.opacity
        panel.hasShadow = mode.wantsWindowShadow
        availableSkins = [CharacterAnimation.builtinSkin]
        rebuildRootView()
        restoreFrame(size: startingSize(mode: mode, expanded: false))
        reloadSkins()
        observeScreenChanges()
        observeEscape()
    }

    deinit {
        if let screenObserver {
            NotificationCenter.default.removeObserver(screenObserver)
        }
        // 電源與工作階段的通知註冊在 NSWorkspace 自己的 center，
        // 拿去 NotificationCenter.default 移除是無效操作（M2 踩過同一個坑）
        let workspaceCenter = NSWorkspace.shared.notificationCenter
        powerObservers.forEach { workspaceCenter.removeObserver($0) }
        if let escapeMonitor { NSEvent.removeMonitor(escapeMonitor) }
    }

    var isVisible: Bool { panel.isVisible }

    /// 以下兩個唯讀屬性存在的唯一理由是**讓測試能驗證面板幾何的整合路徑**
    /// （切換模式時位置存進哪個 key、還原到哪、陰影有沒有跟著換）。
    /// codex 2026-09-22 指出原本的測試全在純函式層，controller 存錯 key
    /// 或切換順序寫反都測不出來。production 不使用這兩個屬性。
    var panelFrame: NSRect { panel.frame }
    var panelHasShadow: Bool { panel.hasShadow }

    /// 用 orderFrontRegardless：面板不搶焦點，也不能讓 App 被啟動起來
    func show() {
        panel.orderFrontRegardless()
        rebuildRootView()   // 隱藏期間動畫是停的，顯示回來要重新接上
    }

    func hide() {
        panel.orderOut(nil)
        rebuildRootView()   // 看不見就不要再畫了
    }

    func setVisible(_ visible: Bool) {
        visible ? show() : hide()
    }

    func setOpacity(_ value: Double) {
        panel.alphaValue = AppSettings.clampOpacity(value)
    }

    // MARK: - 顯示模式

    /// 切換顯示模式。選單列的分段控制與卡片右上角的箭頭都走這裡。
    ///
    /// 順序有意義：**先**把目前模式的位置存起來，再換模式、換陰影、重建畫面，
    /// **量到真實尺寸之後**才擺位置。顛倒過來會把舊位置寫進新模式的 key。
    ///
    /// 特別注意最後一步不能省成「先擺佔位尺寸，等 `onGeometryChange` 再修正」：
    /// `onGeometryChange` 只在量到的值**改變**時才觸發，而重新指派同型別的 rootView
    /// 會保留 SwiftUI 的視圖識別。若連續切換讓尺寸繞回原值，回報就不會再來一次，
    /// 面板會卡在佔位尺寸上（codex 2026-09-22 指出）。
    func setDisplayMode(_ mode: DisplayMode) {
        guard mode != displayMode else { return }

        savePosition(for: displayMode)
        displayMode = mode
        settings.displayMode = mode
        // 離開角色模式時把展開狀態收掉，下次回來才會從小精靈開始（§4.5）
        isCharacterExpanded = false
        anchorBeforeExpand = nil
        panel.hasShadow = mode.wantsWindowShadow

        rebuildRootView()
        restoreFrame(size: startingSize(mode: mode, expanded: false))
        panel.invalidateShadow()
    }

    /// 展開的卡片內容最多多高：面板所在螢幕的可用高度，扣掉上下留白與卡片的 padding。
    /// 螢幕換了（`observeScreenChanges`）會重建 rootView，這個值跟著重算
    private var maxContentHeight: CGFloat? {
        guard let screen = panel.screen ?? NSScreen.main else { return nil }
        return Self.maxContentHeight(screenHeight: screen.visibleFrame.height)
    }

    /// 抽成純函式讓算式能被測試釘住
    static func maxContentHeight(screenHeight: CGFloat) -> CGFloat {
        max(200, screenHeight - PanelMetrics.screenInset * 2 - PanelMetrics.padding * 2)
    }

    var scheduleDemand: ScheduleDemand {
        guard panel.isVisible, isAnimationActive,
              PanelRootView.showsSchedules(mode: displayMode, expanded: isCharacterExpanded,
                                           enabled: settings.showSchedules) else { return .none }
        return .visible(hidden: settings.hiddenScheduleLabels)
    }

    /// 顯示狀態、模式和設定的變動都會經過這裡。相同需求由協調器去重。
    private func rebuildRootView() {
        onScheduleDemand?(scheduleDemand)
        let key = currentSizeKey
        hostingView.rootView = PanelRootView(
            mode: displayMode,
            onToggleCollapsed: { [weak self] in
                guard let self else { return }
                // 卡片右上角那顆箭頭只在完整／收合之間切換，
                // 不把角色模式塞進去（M9 計畫 §4.1）
                setDisplayMode(displayMode == .collapsed ? .full : .collapsed)
            },
            onSizeChange: { [weak self] size in
                // 帶上這個 rootView 是為哪個狀態建的：切換狀態時，
                // 舊內容的最後一次回報可能晚一步才到，不擋掉會被算到新狀態的快取上
                self?.setContentSize(size, from: key)
            },
            skin: activeSkin,
            isAnimating: isAnimationActive && panel.isVisible,
            isExpanded: isCharacterExpanded,
            onToggleExpanded: { [weak self] in self?.toggleCharacterExpanded() },
            characterMenu: { [weak self] in self?.makeCharacterMenu() },
            maxContentHeight: maxContentHeight, settings: settings)
    }

    /// 右鍵選單（M9 計畫 §4.2）
    private func makeCharacterMenu() -> NSMenu {
        let menu = NSMenu()
        menu.addItem(withTitle: isCharacterExpanded ? "收回" : "展開",
                     action: #selector(toggleExpandedFromMenu), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "重新整理", action: #selector(refreshFromMenu), keyEquivalent: "")
            .target = self
        menu.addItem(withTitle: "切換成完整模式",
                     action: #selector(switchToFullFromMenu), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "結束 FloatingAgenda",
                     action: #selector(quitFromMenu), keyEquivalent: "").target = self
        return menu
    }

    @objc private func toggleExpandedFromMenu() {
        toggleCharacterExpanded()
    }

    @objc private func refreshFromMenu() {
        RefreshCoordinator.shared.update(.manual)
    }

    @objc private func switchToFullFromMenu() {
        setDisplayMode(.full)
    }

    @objc private func quitFromMenu() {
        NSApplication.shared.terminate(nil)
    }

    /// 設定改了（例如「顯示對話泡泡」）之後讓面板重畫。
    /// rootView 是值型別，重新指派才會讓 SwiftUI 重新求值
    func reloadPanelContent() {
        rebuildRootView()
    }

    /// 點小精靈或泡泡展開成卡片，再點標題列的小精靈或按 Esc 收回（§4.5）。
    ///
    /// 錨點不變（角色模式一律右上角），所以卡片會往**左下**長，小精靈原本的位置不動。
    /// 真實尺寸稍後由 onSizeChange 補正；若卡片會超出螢幕下緣，
    /// `constrained` 會把它往上推（§5.4），而**存起來的小精靈位置不受影響**——
    /// `savePosition` 只在切換顯示模式與使用者拖曳時才呼叫
    func toggleCharacterExpanded() {
        guard displayMode == .character else { return }
        if isCharacterExpanded {
            // 收回：回到展開前的位置，不要用被螢幕邊界推上去之後的位置
            isCharacterExpanded = false
            panel.hasShadow = false
            rebuildRootView()
            let size = startingSize(mode: displayMode, expanded: false)
            if let anchor = anchorBeforeExpand {
                applyAnchor(anchor, size: size, mode: displayMode)
                anchorBeforeExpand = nil
            } else {
                setContentSize(size)
            }
            panel.invalidateShadow()
            return
        }

        anchorBeforeExpand = displayMode.anchor.point(of: panel.frame)
        isCharacterExpanded = true
        // 展開的卡片要有毛玻璃與陰影，收回小精靈時再拿掉
        panel.hasShadow = true
        rebuildRootView()
        // 立刻套上目標尺寸，不要停在舊尺寸等 onGeometryChange 來救——
        // 那個回報只在值**改變**時才觸發（M9.2 踩過同一個坑）。
        // 用 setContentSize 而不是 restoreFrame：展開要以**目前**的右上角為錨點，
        // 不是跳回存起來的位置
        setContentSize(startingSize(mode: displayMode, expanded: isCharacterExpanded))
        panel.invalidateShadow()
    }

    /// Esc 收回小精靈（§4.5）。
    ///
    /// ⚠️ **實測在一般情況下不會生效**，這是刻意接受的限制：
    /// 面板是 `.nonactivatingPanel` 且 `canBecomeKey = false`，點它不會讓 App 變成作用中
    /// （實測 `NSApp.isActive == false`、`keyWindow == nil`），
    /// 所以 local monitor 收不到鍵盤事件。
    ///
    /// 要讓它可靠運作只有兩條路，兩條都不划算：
    /// 讓面板可以成為 key window（等於點一下小精靈就搶走使用者當前 App 的焦點，
    /// 與整個懸浮視窗的設計前提相反），或改用 global monitor
    /// （需要輔助使用權限，而且會攔截整個系統的 Esc）。
    ///
    /// 保留這段是因為它在 App 剛好是作用中時仍然有效（例如剛開過選單列）；
    /// 可靠的收回入口是**標題列的小精靈**與**右鍵選單的「收回」**，兩者都不需要焦點。
    /// UI 上已經不再宣傳 Esc（codex 2026-09-22 指出，實測確認）
    private func observeEscape() {
        escapeMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, event.keyCode == 53 else { return event }   // 53 = Esc
            guard !(event.window is SettingsWindow), !(event.window?.sheetParent is SettingsWindow),
                  displayMode == .character, isCharacterExpanded else { return event }
            toggleCharacterExpanded()
            return nil
        }
    }

    /// 螢幕睡眠／鎖定時停掉動畫，醒來再恢復（§5.3）。
    /// 兩個原因分開記，全部解除才恢復
    private func setPaused(screensAsleep asleep: Bool? = nil,
                           sessionInactive inactive: Bool? = nil) {
        let before = isAnimationActive
        if let asleep { screensAsleep = asleep }
        if let inactive { sessionInactive = inactive }
        guard isAnimationActive != before else { return }
        rebuildRootView()
    }

    /// 切換到某個模式時要用的起始尺寸：優先用上次量到的真實值。
    ///
    /// 試過改用 `hostingView.fittingSize` 同步量測，**實測回傳 (0, 0)**——
    /// `sizingOptions = []` 把 hosting view 的內建尺寸計算關掉了，
    /// 而那個設定是必要的（否則它會跟我們的 `setFrame` 打架）。
    /// 所以改用快取：第一次進某個模式仍走靜態佔位值，但那一次尺寸一定會改變，
    /// `onGeometryChange` 必然觸發；之後每次切換都有真實值可用。
    private func startingSize(mode: DisplayMode, expanded: Bool) -> NSSize {
        lastKnownSize[SizeKey(mode: mode, expanded: expanded)]
            ?? (expanded ? DisplayMode.full.provisionalSize : mode.provisionalSize)
    }

    // MARK: - 尺寸同步

    /// 面板尺寸跟著內容伸縮，但**目前模式的錨點不動**。
    ///
    /// 完整／收合模式錨在左上角（寬度固定，只有高度會變）；
    /// 角色模式錨在右上角（寬高都會變）。
    private func setContentSize(_ size: CGSize, from key: SizeKey? = nil) {
        guard size.width.isFinite, size.height.isFinite,
              size.width > 0, size.height > 0 else { return }
        // 過期的回報（來自已經被換掉的 rootView）一律丟掉
        if let key, key != currentSizeKey { return }

        // 先記起來再判斷要不要調整：即使這次不用動 frame，
        // 下次切回這個狀態時就有真實尺寸可用
        lastKnownSize[currentSizeKey] = size

        let frame = panel.frame
        guard abs(frame.width - size.width) > 0.5
                || abs(frame.height - size.height) > 0.5 else { return }

        let anchor = displayMode.anchor
        let target = anchor.frame(at: anchor.point(of: frame), size: size)

        isAdjustingFrame = true
        // 保持錨點不動是規則，但若那會讓面板長到畫面外就必須夾回來——
        // 實際會遇到的情境是「把收合的卡片拖到螢幕底部，再展開」
        panel.setFrame(Self.constrained(target, anchor: anchor), display: true, animate: false)
        isAdjustingFrame = false
        // 透明視窗的陰影不會自己跟著內容更新
        panel.invalidateShadow()
    }

    // MARK: - 位置記憶

    /// 執行期間拔掉外接螢幕、改顯示配置後，面板可能被留在畫面外，
    /// 只在 init 檢查一次不夠（PLAN §4.1）
    private func observeScreenChanges() {
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            // queue 指定 .main，所以這裡確定在主執行緒上
            MainActor.assumeIsolated {
                self?.recoverIfOffscreen()
                // 螢幕解析度或排列變了，捲動的高度上限要重算
                self?.rebuildRootView()
            }
        }
        observePowerAndSession()
    }

    /// 螢幕睡著或使用者切換帳號／鎖定時，常駐動畫沒有理由繼續跑
    private func observePowerAndSession() {
        let center = NSWorkspace.shared.notificationCenter
        let events: [(NSNotification.Name, Bool, Bool)] = [
            (NSWorkspace.screensDidSleepNotification, true, true),
            (NSWorkspace.screensDidWakeNotification, true, false),
            (NSWorkspace.sessionDidResignActiveNotification, false, true),
            (NSWorkspace.sessionDidBecomeActiveNotification, false, false),
        ]
        for (name, isScreens, paused) in events {
            powerObservers.append(center.addObserver(forName: name, object: nil, queue: .main) {
                [weak self] _ in
                MainActor.assumeIsolated {
                    if isScreens {
                        self?.setPaused(screensAsleep: paused)
                    } else {
                        self?.setPaused(sessionInactive: paused)
                    }
                }
            })
        }
    }

    private func recoverIfOffscreen() {
        let mode = displayMode
        let anchor = mode.anchor
        guard !Self.isUsable(frame: panel.frame) else {
            // 還看得到但可能有一部分超出邊界 → 夾回來就好，不必跳回預設位置
            let fitted = Self.constrained(panel.frame, anchor: anchor)
            if fitted != panel.frame {
                isAdjustingFrame = true
                panel.setFrame(fitted, display: true, animate: false)
                isAdjustingFrame = false
                savePosition(for: mode)
            }
            return
        }
        let size = panel.frame.size
        applyAnchor(Self.defaultAnchorPoint(for: mode, size: size), size: size, mode: mode)
        // applyAnchor 期間 windowDidMove 被 isAdjustingFrame 擋掉，位置要自己寫回去
        savePosition(for: mode)
    }

    private func restoreFrame(size: NSSize) {
        let mode = displayMode
        let target = Self.resolveAnchorPoint(for: mode,
                                             saved: savedAnchorPoint(for: mode, size: size),
                                             size: size)
        // 尺寸已經是量到的真實值，所以水平垂直都可以當場夾限。
        // （舊版在這裡用佔位高度，垂直夾限會把卡片推到錯的地方——實測存 y=200 會變成 286——
        //   所以當時只夾水平，把垂直交給 setContentSize。現在不需要那個妥協了。）
        applyAnchor(target, size: size, mode: mode)
    }

    /// - Parameter size: 角色模式從舊的「右上角」設定遷移時要用到，
    ///   右上角減掉高度才是右下角
    private func savedAnchorPoint(for mode: DisplayMode, size: NSSize) -> CGPoint? {
        switch mode {
        case .full, .collapsed:
            return settings.panelTopLeft
        case .character:
            if let bottomRight = settings.characterBottomRight { return bottomRight }
            // 舊版存的是右上角（2026-09-23 之前）。換算成右下角，只做這一次；
            // 之後 savePosition 寫的就是新的 key 了
            return settings.characterTopRight.map {
                CGPoint(x: $0.x, y: $0.y - size.height)
            }
        }
    }

    private func savePosition(for mode: DisplayMode) {
        let point = mode.anchor.point(of: panel.frame)
        switch mode {
        case .full, .collapsed: settings.panelTopLeft = point
        case .character: settings.characterBottomRight = point
        }
    }

    private func applyAnchor(_ point: CGPoint, size: NSSize, mode: DisplayMode) {
        let desired = Self.constrained(mode.anchor.frame(at: point, size: size),
                                       anchor: mode.anchor)
        isAdjustingFrame = true
        panel.setFrame(desired, display: true)
        isAdjustingFrame = false
    }

    // MARK: - NSWindowDelegate

    /// 拖到另一個螢幕：捲動的高度上限要照新螢幕重算
    func windowDidChangeScreen(_ notification: Notification) {
        rebuildRootView()
    }

    func windowDidMove(_ notification: Notification) {
        guard !isAdjustingFrame else { return }
        savePosition(for: displayMode)
    }
}
