# Floating 更新效能驗證

2026-12-23，Apple M4、24 GiB、macOS 27.2.1、Swift 6.4.2。基準為 `acb3410`，候選版為同一工作區的 Release 建置。

**交接檔寫入至卡片離屏繪製的 P50 和 P95 都達成縮短至 1% 以內的目標。** 這次沒有證明整體 App 快 100 倍，也尚未驗收長時間資源用量。保留使用中的安裝版，不自動切換。

## 交接更新

同機先後跑兩版的 ProjectStore、WidgetView、NSHostingView。10 個虛構專案共約 29 KB。固定亂數種子，在同一分鐘內分 100 個時段寫入，每次在一個專案標題保留一個新的變化。交替使用原子替換和直接寫入。兩輪相對首筆的實際寫入時刻最大相差 43 ms。

|寫入至畫面回讀|舊版|候選版|舊版 ÷ 候選版|
|---|---:|---:|---:|
|P50|30,300.76 ms|45.20 ms|670 倍|
|P95|56,576.50 ms|128.68 ms|440 倍|
|最慢|59,619.62 ms|178.97 ms|333 倍|

- 從寫入前開始，等待模型中 10 個標題完全符合預期，強制離屏排版與像素回讀，驗證畫面有變化。舊版 60 秒輪詢在最後一次寫入後才更新，100 筆共用一次完成時間。新版每筆都驗證。這是同一輪內 100 次變更，樣本有相關性，不能推算 100 輪獨立輪詢的可靠度。
- 另以每 6 秒一次、每個專案各寫一次的 10 筆對照，兩版中位數為 29,968 和 111 ms，約 270 倍。Release 套件測試另外交替覆寫同一檔案 100 次，逐次核對兩種預期畫面的像素，P50 為 27.00 ms，P95 為 127.96 ms。
- 以上計時包含檔案系統、通知或輪詢、解析、狀態更新及離屏繪製，沒有涵蓋 WindowServer 合成、真實螢幕呈現或其他應用程式遮擋。變更密集時新版會做更多次必要的內容讀取與繪製，延遲收益不能換算成 CPU 節省。
- 一個 FSEvents stream 監看兩個根目錄。通知合併，掃描中收到更多通知只排一輪補掃。每分鐘仍列舉目錄並比對檔案身分、大小、模式與高精度 mtime、ctime。根目錄異動、丟事件、快照不可靠、喚醒與手動更新均保留完整掃描。監看失效時回到分鐘重讀。時間不隨資料變更時仍靠同一分鐘計時器更新。

## 本機真實資料的隔離量測

完整模式，10 個專案顯示 6 個、1 份 review、6 個 local. 排程顯示 3 個。唯讀讀取本機檔案與 launchctl print，輸出只含計數與耗時。背景 utility queue，Swift -O，每組先暖身。下表採 3 輪各自 P50 的中位數。

|每輪工作|基準|候選版|結果|
|---|---:|---:|---|
|專案內容不變，每輪 101 次|1.754 ms|0.143 ms|約 12.3 倍，303 次 metadata 核對一致|
|專案完整掃描，每輪 101 次|1.754 ms|1.308 ms|約 1.34 倍|
|全部 6 筆改為可見 3 筆，每輪 31 次|11.745 ms|6.448 ms|約 1.82 倍，93 次與該輪完整結果篩選後一致|

排程分組測量有兩輪 P95 較慢，舊版三輪為 13.47、85.32、13.01 ms，候選版為 86.81、74.08、71.74 ms。再固定使用候選版實作，交替先跑全查或按需查，每輪 120 對，共 360 對。全查每次重建目錄，按需查重用未變更的 plist，兩者都重新讀取所需的即時狀態。

|逐次交錯|P50|P95|平均 CPU 時間含子程序|
|---|---:|---:|---:|
|全查|11.68 ms|80.24 ms|10.35 ms|
|只查可見|5.66 ms|8.89 ms|5.09 ms|

720 次可見結果皆與起始快照一致。交錯測試的 CPU 時間減少 51%，尾端延遲仍受系統排程影響。若設定不變且設定頁關閉，完整模式每小時例行子程序由 360 降至 180，收合、角色待機或面板隱藏時為 0。這是按每分鐘一次推算，未計手動刷新、喚醒與切換畫面。設定頁可查全部，手動刷新不受顯示範圍限制。查詢失敗及未知輸出不再誤顯示為未載入或正常。

## 正確性與上線限制

- Debug 與 Release 均為 `Executed 452 tests, with 0 failures (0 unexpected)`。基準 429 項。包含重複通知、刪除專案、review 替換、時區、過時結果、權限變動、每日同步重試、排程切換與眨眼像素等案例。
- 兩版各 39 張 mock PNG 逐位元組相同。簽章驗證通過。使用中執行檔 SHA-256 前綴為 `f3b7a429ab47`，建置產物為 `a7ca9a6c3bff`。
- EventKit 雙授權一般更新每輪來源清單最多由 5 次減至 2 次。今天仍有行程就略過明天的預告查詢。未授權時每 3 秒只核對權限，保留正常的每分鐘更新和 300 ms 變更合併。診斷不再啟動每日寫入，查詢既有提醒失敗會中止轉換。沒有在真實帳戶試寫。
- 未新增第三方依賴、常駐程序、持久快取或權限。新增檔案監看及記憶體內的檔案資訊。舊版 181 秒觀察期合計主程序與子程序約 0.125% 單核心，physical footprint 約 76.4 MiB。這只是舊版基準。
- **上線前仍需驗證**四種顯示狀態各三輪 30 分鐘同機對照、8 小時記憶體趨勢、CPU、wakeups、I/O、WindowServer 和能耗。還需實窗首擊、拖曳、捲動、睡眠喚醒和隔離帳戶同步驗收。若資源持續上升，應先定位增加成本的路徑，保留舊版。

## 重現

在 repo 根目錄、可繪圖的 macOS 工作階段執行。下面的命令把量測檔放進兩份暫存副本，不會修改實際交接檔。

```bash
set -e
work=$(mktemp -d)
mkdir -p "$work/old" "$work/new"
git archive acb3410 Package.swift Sources Tests | tar -xf - -C "$work/old"
cp -R Package.swift Sources Tests "$work/new/"
for version in old new; do
    cp scripts/performance/PhaseMeasurement.swift "$work/$version/Tests/FloatingAgendaTests/"
done
PREVIOUS=1 swift test -c release --package-path "$work/old" --filter PhaseMeasurement
PREVIOUS=0 swift test -c release --package-path "$work/new" --filter PhaseMeasurement
swift test
FLOATING_PERF_SAMPLES=100 swift test -c release
bash scripts/build.sh
codesign --verify --strict build/FloatingAgenda.app
```

本機原始紀錄保留於 `build/performance-20261223/`，包含兩版 phase 日誌、三輪 final-ab.log、交錯 pairs.log、量測程式、測試與建置日誌、快照及執行檔雜湊。build 目錄不納入 Git。
