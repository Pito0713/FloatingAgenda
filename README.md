# FloatingAgenda（懸浮行程）

一張浮在所有視窗最上層的 macOS 卡片，同時顯示**今天的行事曆行程**與**今天的提醒事項**，
外觀仿原生桌面小工具。也可以切成一隻像素小精靈，用對話泡泡提醒你今天的事。

原生小工具（WidgetKit）只能放在桌面或通知中心、會被視窗蓋住，這個 App 用
SwiftUI ＋ AppKit 的 `NSPanel`（floating level）做一般 App，所以能真的懸浮。
資料用 EventKit 讀，跟系統的行事曆與提醒事項 App 即時同步。

沒有網路連線、沒有第三方套件、不會蒐集或傳送任何資料。

## 功能

### 三種顯示模式

從選單列的「顯示模式」切換，狀態會記住。

| 模式 | 樣子 |
|------|------|
| **完整** | 一張卡片：標題、行程、提醒、排程、所有專案，全部攤開看詳情；超過螢幕高度就捲動 |
| **收合** | 只剩兩列：行程（標題顯示「正在進行中」或「即將到來」）＋ 第一筆提醒，字級放大 1.25 倍 |
| **角色** | 一隻 16×16 的像素小精靈，旁邊有對話泡泡；點它展開成完整卡片 |

### 卡片內容

| 區塊 | 內容 |
|------|------|
| 標題 | 紅色星期 ＋ 粗體日期，跨午夜自動換 |
| 行程 | **只有今天**、已結束的不顯示、整天行程排最前面。以「進行中」標記當下的定時行程，每列附長度與行事曆名稱，全部列出。今天沒有行程時預告明天 |
| 提醒 | **逾期 ＋ 今天到期**（沒設到期日的不顯示），分「逾期／今天」兩組、全部列出；每列附清單名稱、優先順序、相對時間（逾期 3 天／還有 2 小時）與備註第一行 |
| 排程 | 自己設的 launchd 排程，一個一列：燈號、觸發規則（「平日 16:30」）、下次執行時間。見下方「排程」 |
| 專案 | 列出勾選的專案（名稱、燈號、進度條、更新時間、卡住的點、待辦）。見下方「專案進度」 |

### 互動

- 完整卡片與角色展開時，日期列固定在頂部。點行程、提醒、排程或專案標題可分別收起、展開。收起後仍顯示筆數，提醒另顯示逾期數
- 行程起訖時間靠左排列，正在進行的行程會標示底色。展開的行程和提醒標題最多顯示三行，滑鼠停在文字上可看完整標題與細節
- 日期列的山景依系統深淺色切換。收合時可直接拖曳日期列移動卡片
- 點行程開行事曆 App、點提醒文字開提醒事項 App
- 點提醒前面的圓圈勾選完成，**1.2 秒內再點一次可以取消**
- 卡片固定寬 320pt、高度隨內容伸縮且上緣不動、可拖曳且記住位置、透明度 30–100%
- 點卡片不會搶走目前 App 的焦點

### 角色模式

- **心情**：有逾期的事或專案卡住 → 橘、今天還有事 → 藍、全部清空 → 綠、讀不到資料 → 灰
- **動畫**：4 fps 逐格動畫與眨眼；開啟系統的「減少動態效果」就不彈跳；面板隱藏或螢幕睡眠時停止
- **對話泡泡**依序輪播逾期 → 今天到期 → 卡住的專案 → 專案待辦 → 總結，每則 10 秒，滑鼠停住暫停。在「設定 → 外觀」可關閉
- **展開**：點小精靈或泡泡展開成完整卡片；點標題列的小精靈或右鍵選單「收回」收回
- **皮膚**：可以換成自己畫的角色，見下方「自製角色」

### 選單列與設定

點巫師帽圖示可以顯示或隱藏懸浮窗、切換模式、執行已加入的快速啟動項目、重新整理與結束。
同步失敗時，點錯誤提示會直接開啟「行程同步」。

點「設定…」開啟獨立視窗。設定即時生效，⌘W 關閉視窗後懸浮卡片仍會運作。再次開啟會回到上次的頁面。

| 頁面 | 功能 |
|------|------|
| 外觀 | 顯示模式、整窗透明度、自訂配色、角色泡泡、皮膚選擇與重新掃描 |
| 專案 | 完整模式的專案區開關、依名稱或資料夾搜尋並逐一勾選專案 |
| 行事曆與提醒 | 按帳號選擇要顯示的行事曆與提醒清單 |
| 行程同步 | 自動轉提醒、手動覆蓋、複製到其他行事曆、執行結果 |
| 排程 | 顯示排程、逐一勾選、設定點擊時開啟的檔案 |
| 快速啟動 | 新增、移除或執行捷徑。加好後也可以從選單列執行 |

### 自訂配色

從「設定 → 外觀 → 自訂配色…」選擇淺色或深色。兩套分開保存，懸浮卡片跟隨系統外觀。
點色塊開啟[系統選色器](https://developer.apple.com/documentation/swiftui/colorpicker)，
也能輸入六位 HEX，例如 `#167A81`。輸入完整才會自動套用，未完成的色碼離開欄位後會回復。

- 主標題、內文、提示文字、強調色、警告色、背景色都可單獨調整。角色泡泡沿用內文與自訂底色，行事曆色條、提醒圓圈與角色皮膚保留原色。
- 「底色不透明度」控制毛玻璃上的顏色濃度。只有「整窗透明度」會讓整張卡片連文字一起變淡。
- 預覽使用範例資料。文字與預覽底色對比低於 [4.5:1](https://www.w3.org/WAI/WCAG22/Understanding/contrast-minimum.html) 會提醒，實際效果也受桌布和透明度影響。
- 每列右側的回轉箭頭還原該色。「還原淺色」或「還原深色」同時重設該套的六種顏色與底色不透明度，保留另一套。

## 建置與安裝

需要 macOS 15 以上，以及 **Swift 6.0 以上的工具鏈**（Xcode 16＋或對應的 Command Line Tools）。
用 `swift --version` 確認；版本太舊會在 `swift build` 一開始就失敗。

```bash
bash scripts/build.sh     # swift build → 組成 .app → ad-hoc 簽章，產物在 build/
bash scripts/install.sh   # 關掉舊行程 → 複製到 ~/Applications → 啟動
```

App 是 accessory（`LSUIElement`），**Dock 不會有圖示**，只有選單列的巫師帽圖示。
要結束就從選單列選「結束 FloatingAgenda」。

日常使用請跑 `install.sh`，讓 App 從 `~/Applications` 執行。`build.sh` 每次開頭會
`rm -rf build`，直接開 `build/` 裡的 App 的話，一重建就會把正在跑的那份刪掉。

### 用自己的 bundle identifier

預設是 `io.github.pito0713.floatingagenda`。要換成自己的：

```bash
BUNDLE_ID=com.yourname.floatingagenda bash scripts/build.sh
```

`build.sh` 只改建置產物裡的那一份，`Resources/Info.plist` 不動，所以不會有本機修改
卡在 git 裡。**換 ID 等於換身分**：macOS 會重新詢問行事曆與提醒事項的授權，
UserDefaults 也會換一個 domain（面板位置、透明度、篩選設定回到預設值）。
下面疑難排解與「設定項目」那兩節的指令，請把 ID 換成你建置時用的那一個。

## 權限

第一次啟動會分別要求「行事曆」與「提醒事項」的存取權。兩者都需要**完整存取**：
只給「僅新增」（write-only）等於沒有讀取權限，卡片會顯示「需要行事曆存取權限」。

要事後調整：**系統設定 → 隱私權與安全性 → 行事曆／提醒事項**。
改完不必重開 App，卡片最多 3 秒就會自己載入資料。

整個 App 只有三個會寫入的動作：**你自己點圓圈勾選提醒**、你打開「每天把行程轉成提醒」後
建立的提醒（只新增、不修改或刪除任何既有資料；唯一例外是你按「立即轉換今天的行程（覆蓋）」並確認後，
會刪掉「行程」清單裡今天轉過的提醒再重建），以及你選了「每天複製行程到」之後，在那個行事曆裡
新增、更新、刪除**自己複製過去的**今天的複本。其他行程一律唯讀。

## 行程轉提醒（可選）

在「設定 → 行程同步」打開「每天把行程轉成提醒」後，每天把今天的行程建成提醒，放在提醒事項的「行程」清單
（沒有就自動建立，建在預設提醒清單所在的帳號）。

- **每天早上 8:30 轉**。8:30 起由下一輪更新觸發，通常約一分鐘內。8:30 時沒開機或在睡眠，
  就在之後第一次啟動或喚醒時補轉。8:30 之前打開開關要等到 8:30
- **一天只轉一次**：今天成功轉過就不再轉。
  當天刪掉的提醒不會被建回來；當天才新增的行程也不會補轉
- **轉今天的所有行程**：開始時間在今天的都轉，已經結束的也照轉；昨天開始、跨過午夜的不算。到期時間是行程的開始時間，
  整天行程只設日期
- **不重複**：每筆提醒的 URL 記著對應的行程（重複行程每天各算一筆），已經在「行程」清單裡的
  （含已完成）一律跳過
- 在「設定 → 行事曆與提醒」隱藏的行事曆不轉。只新增，不會跟著行程的修改或刪除同步
- App 要在執行中才會轉；那一天整天沒開就不會補
- **手動覆蓋**：「設定 → 行程同步」的「立即轉換今天的行程（覆蓋）…」不看開關與時間，確認後先刪掉「行程」清單裡
  今天轉過的提醒（key 對得上今天的行程，或到期日在今天；含已完成或改過的），再從今天的所有行程
  全部重建。其他天轉的提醒與自己建的提醒不動。成功也算今天轉過，8:30 不會再自動轉一次
- 想從命令列手動跑一次：`FloatingAgenda --events-to-reminders`（加 `--dry-run` 只列出不寫入）。
  從 `build/` 或 `.build/` 直接執行時讀不到 App 的 UserDefaults，不會套用隱藏的行事曆

## 複製行程到 Google 行事曆（可選）

先在 **系統設定 → 網際網路帳號** 加入 Google 帳號並打開「行事曆」，Google 行事曆就會出現在 EventKit 裡。
「設定 → 行程同步」的「每天複製行程到」選一個行事曆後，每天把今天的行程複製過去，經 CalDAV 同步到 Google。不用 Google API。

- **每天早上 8:30 跑一次**，時間規則同行程轉提醒；換目標行事曆會重算，選好後已過 8:30 就立刻跑
- **立即複製今天的行程**：不看時間與今天跑過沒，馬上對齊一次（只動自己的複本，不需要確認）
- **對齊、不只新增**：複本備註最後一行有 `[floatingagenda-copy:<行程 id>]`。每次把目標行事曆裡
  今天、帶標記的複本對齊來源：缺的建、標題／時間／地點／備註變了的改、來源沒了或改到別天的刪
- 來源是「設定 → 行事曆與提醒」中勾選的行事曆，**排除目標帳號裡的行事曆**（本來就在 Google 上）與本身就是複本的行程。
  其他 Google 帳號的行事曆會被複製
- 沒帶標記的行程（你自己在 Google 建的）一律不碰；選「不複製」就關閉
- 想從命令列手動跑一次：`FloatingAgenda --copy-events`（加 `--dry-run` 只列出不寫入）。
  從 `build/` 或 `.build/` 直接執行時讀不到 App 的 UserDefaults，會回報「還沒選要複製到哪個行事曆」

## 專案進度（可選）

App 會唯讀掃描 `~/.agent-sessions/<專案>/latest.md` 這種交接文件，把各專案的燈號、
完成比例與待辦顯示出來。這是作者自己的工作流程慣例，**完全是可選的**：

- 沒有這個目錄是正常的，不是安裝失敗。專案區不會出現，`--dump` 會印「❌ 找不到 ~/.agent-sessions」，
  App 的其他功能（行程、提醒）完全不受影響
- 掃描**只讀不寫**：不會新增、修改或刪除那些檔案，也不會改變它們的權限
- 透過 FSEvents 監看交接檔和 review，變更後合併重讀。每分鐘核對目錄與檔案資訊，補抓漏報。喚醒、手動刷新或監看失效時完整重讀
- 超過 256 KiB 的交接檔和超過 64 KiB 的 review 會略過，標題含「已搬遷」的專案會被忽略

格式是一般的 markdown：`# 標題`、`> 狀態：🟢 順暢`、`> 最後更新：2026-09-18 15:20`、
`## 進行中` 底下的 `- [x]` / `- [ ]` 清單、`## 卡住的點` 區段。缺欄位不會壞，會用預設值。

勾選的專案**一次攤開**（2026-11-10 起，原本是 8 秒輪播），順序是有卡住的點 → 🔴 → 🟡 → 🟢。
每張卡跟著內容長高：待辦全部列出、卡住的點最多 3 行；點專案名稱會打開那個 `latest.md`。

有登記 Agent_skill project-review 的專案（`~/.agent-reports/project-review/<專案>/status.json`，
只讀不寫）會在進度條下面多一行 review 狀態，依序取最嚴重的一個：
🔴 失敗 → 💥 執行錯誤 → ⏳ 超過 36 小時沒跑 → ⚠️ 注意 → ✅ 正常 → 💤 沒有變更，
交接落後時附「· 交接落後 N commits」。點這一行打開報告。燈號與進度條仍然只看 `latest.md`。

從「設定 → 專案」的「選擇專案」清單，逐一勾選要顯示的專案。括號內是勾選數與專案總數。
取消勾選會隱藏完整卡片與角色展開卡片中的該專案，角色泡泡、心情和選單列狀態點也會略過它。
再次勾選就能恢復。設定依資料夾名稱保存，新增的專案預設顯示，交接文件維持唯讀。

完整模式另有「顯示專案待辦」總開關。關閉只會收起完整卡片的專案區，個別選擇會保留。

## 排程（可選）

卡片會列出你自己設的 launchd 排程：`~/Library/LaunchAgents` 裡 Label 以 **`local.`** 開頭的
plist（App 自動安裝的排程都用自家的反向網域，所以不會混進來）。之後新增的排程照這個前綴命名就會自動出現。

- 一個一列：燈號（藍＝執行中、紅＝上次失敗、綠＝正常、灰＝未載入）、觸發規則、下次執行時間
- 點一列執行該排程設定的指令，沒設定就開 log（log 是空的就改在 Finder 選取）。
  在「設定 → 排程」替每個排程選一個檔案：.py 用 python3、.sh 用 bash 在背景執行，
  其他檔案用預設 App 打開。有設定的列右邊會有箭頭
- 完整模式與角色模式展開後才有；沒有排程時整塊不出現。「設定 → 排程」有「顯示排程」開關，
  也可以在「點擊動作」取消勾選個別排程（例如常駐型的 App），只從卡片上拿掉
- **只讀不寫**：只讀 plist 與跑 `launchctl print`，不會 load／unload／觸發排程
- 卡片只查顯示中的排程。收合、角色待機、關閉排程區或隱藏面板時暫停例行查詢。開啟排程設定頁或手動刷新會查全部，回到卡片時按需要補查

## 自製角色

角色模式的小精靈可以換成自己畫的。皮膚放在：

```
~/Library/Application Support/FloatingAgenda/Skins/<你的皮膚名稱>/
```

從「設定 → 外觀 → 打開資料夾…」可以直接開啟（資料夾不存在會先建立）。

### 資料夾結構

```
Skins/my-cat/
├── skin.json
├── happy-0.png    happy-1.png
├── busy-0.png     busy-1.png
├── worried-0.png  worried-1.png
├── sleepy-0.png
└── blink.png          # 選用；沒有就不眨眼
```

### skin.json

```json
{
  "formatVersion": 1,
  "name": "我的貓",
  "pixelSize": 16,
  "fps": 4,
  "frames": {
    "happy":   ["happy-0.png", "happy-1.png"],
    "busy":    ["busy-0.png", "busy-1.png"],
    "worried": ["worried-0.png", "worried-1.png"],
    "sleepy":  ["sleepy-0.png"]
  },
  "blink": "blink.png"
}
```

四種心情的意思：`worried` 有逾期的事或專案卡住、`busy` 今天還有事、
`happy` 全部清空、`sleepy` 讀不到資料。

### 互動（選用）

`skin.json` 加上 `interactions`，角色就會對滑鼠有反應。每段各自宣告 `fps`，沒列的片段會跳過：

```json
"interactions": {
  "pet": { "fps": 5, "frames": ["pet-0.png", "pet-1.png"] }
}
```

| 名稱 | 什麼時候播 |
|------|------------|
| `approach` → `attentive` | 滑鼠移上來播一次，停在身上時循環 |
| `pet` | 在頭上左右來回摸，播一次 |
| `lift` → `held` | 拎起來播一次，拖著走時循環 |
| `drop` | 放下時播一次 |

播完會回到當下的心情。點一下展開、右鍵選單照舊。

### 巫師帽小貓

`python3 scripts/draw-wizard-cat.py`（需要 Pillow）會把一隻會互動的小貓畫進皮膚資料夾，
可以直接用，也可以當自製皮膚的範例。

### 規則

| 項目 | 限制 |
|------|------|
| `formatVersion` | 必須是 `1` |
| `pixelSize` | 8–64。每張圖的尺寸要**剛好**是 `pixelSize × pixelSize` |
| `fps` | 1–12 |
| `frames` | 四種心情都要有，每種至少 1 格 |
| 圖片格式 | PNG |
| 檔名 | 只能是同一個資料夾裡的檔案。不接受 `/`、`..`，也不跟隨指到資料夾外面的捷徑 |
| `interactions` | 選用。名稱只能是上表那六個，每段至少 1 格、`fps` 1–12 |
| 大小 | `skin.json` 最大 64KB、單張圖片最大 256KB、一個皮膚最多 64 張圖（含互動）；最多讀 32 個皮膚 |

**任何一條不符合，那個皮膚就不會出現在選單裡，App 不會因此出錯。**
用 `--dump` 的 `== Skins ==` 區段可以看到每個皮膚是有效還是無效、以及無效的原因。

啟動時會掃描皮膚資料夾。放進新皮膚後，點「設定 → 外觀 → 重新掃描」。

渲染一律用最近鄰插值放大到 64pt，所以像素會是銳利的方塊，不會被模糊化。

## 疑難排解

### 重建後卡片變空白、或又跳出授權視窗

**這是預期行為。** 本機沒有 Apple 開發者簽章憑證，只能用 ad-hoc 簽章
（`codesign --sign -`），而 ad-hoc 簽章的 cdhash 每次重建都不一樣，
macOS 會把重建後的 App 當成另一個程式，重新詢問授權。

按下「允許」就好。如果沒有跳出視窗、系統設定裡看起來有開但實際讀不到資料，
把這個 App 的授權記錄清掉再重開：

```bash
tccutil reset Calendar io.github.pito0713.floatingagenda
tccutil reset Reminders io.github.pito0713.floatingagenda
```

**長期解法**（本專案未實作，需要時自行處理）：用「鑰匙圈存取」建立一張自簽的
程式碼簽章憑證，把 `scripts/build.sh` 裡的 `codesign --sign -` 改成
`codesign --sign "<憑證名稱>"`。同一張憑證簽出來的 cdhash 穩定，授權就不會每次重設。

### 卡片不見了

1. 選單列 →「顯示懸浮窗」是否被關掉
2. 透明度是否被拉到很低（下限是 30%，不會完全透明）
3. 卡片可能被拖到已經拔掉的外接螢幕上——螢幕配置變更時會自動移回主螢幕右上角，
   若仍找不到，清掉記住的位置再重開：

```bash
defaults delete io.github.pito0713.floatingagenda
```

### 卡片拖不動

行程列與提醒列會吃掉點擊（因為要能點開原生 App 與勾選）。
**完整模式**請從標題區、卡片邊緣的留白、或提醒區的空白處拖曳。
**收合模式**從頂部那條拖曳條拖。**角色模式**直接拖小精靈（移動超過 3pt 才算拖曳，否則算點擊）。

### 角色模式按 Esc 收不回來

已知限制。面板刻意不搶焦點（點它不會讓你正在用的 App 失去焦點），
代價是一般情況下收不到鍵盤事件。請點標題列的小精靈，或用右鍵選單的「收回」。

## 開發

### 測試

```bash
swift test
# 有圖形工作階段時，可量測 100 次交接檔寫入到離屏卡片繪製完成的時間
FLOATING_PERF_SAMPLES=100 swift test -c release --filter ProjectRefreshTests
```

測試使用虛構資料。讀取測試會建立 `EKEventStore`，透過注入的空來源清單避免查詢真實行程或提醒，不要求授權。

- EventKit 寫入抽成 `ReminderWriter` protocol，測試注入 `SpyReminderWriter` 只記錄呼叫
- 設定層抽成 `SettingsStore` protocol，測試用 `InMemorySettingsStore`
- 皮膚與專案掃描的測試一律在暫存目錄進行，測完刪除

涵蓋範圍：日期與到期文案、排序、收合挑選、設定讀寫與遷移、**勾選完成的整條路徑**
（1.2 秒緩衝、取消、權限被撤時拒寫）、面板錨點與幾何、`latest.md` 解析與專案掃描、
專案區與卡片排版、review 狀態解析、展開卡片的捲動、心情判定、像素角色、動畫、對話泡泡、皮膚驗證、選單列圖示。

`PanelAnchorTests` 裡有一個測試需要接兩個螢幕，只有一個螢幕時會自動略過。

### 開發輔助指令

```bash
build/FloatingAgenda.app/Contents/MacOS/FloatingAgenda --dump
# 只用現有授權，不請求權限，不啟動每日同步
# 唯讀印出：授權狀態、行事曆與提醒清單（含 ID／來源／是否隱藏）、今天的行程、今天的提醒、
# ~/.agent-sessions 底下各專案的進度，以及皮膚資料夾裡每個皮膚是否有效
#
# ⚠️ 輸出包含你真實的行程、提醒與專案內容，**不會自動去識別化**。
#    貼到 issue、聊天室或任何公開的地方之前請先自行檢查

build/FloatingAgenda.app/Contents/MacOS/FloatingAgenda --snapshot /tmp/fa
# 用 mock 資料輸出 PNG（scale 2），不讀取也不寫入任何真實資料。
# 每張都有 -light / -dark 兩個版本（char-sprites 除外）：
#   /tmp/fa-light|dark.png              完整卡片
#   /tmp/fa-ticker-*.png                卡片 ＋ 專案區（含 review 狀態）
#   /tmp/fa-tomorrow-*.png              今天沒有行程時預告明天
#   /tmp/fa-menu-*.png                  選單列
#   /tmp/fa-settings-schedules-*.png    設定中的排程動作
#   /tmp/fa-collapsed-*.png             收合模式（另有 -upcoming、-empty 變體）
#   /tmp/fa-permission|failed|writefail-*.png  缺權限、讀取失敗、勾選寫入失敗
#   /tmp/fa-char-<心情>-*.png           角色模式四種心情
#   /tmp/fa-char-bubble-*.png           角色 ＋ 對話泡泡
#   /tmp/fa-char-expanded-*.png         角色展開成卡片
#   /tmp/fa-char-sprites.png            內建角色的所有格子
```

### 設計原則

1. **懸浮卡片不直接讀寫 store**。卡片互動都是注入的
   closure，`--snapshot` 傳空實作 → **結構上不可能寫入使用者資料**。
2. **EventKit 讀寫分開**。卡片和 `--dump` 共用唯讀的 `AgendaReader`。勾選完成交給
   `EventKitReminderWriter`，行程轉提醒與複製行程分別由 `EventKitEventReminderSync`
   和 `EventKitEventCopySync` 寫入。若查不到既有提醒是因為查詢失敗，轉換會中止以免重複建立。
3. **純顯示的文字一律 `.allowsHitTesting(false)`**，否則會蓋住下層的 `WindowDragArea`
   讓卡片拖不動。可點的列（行程、提醒、按鈕）才保留 hit testing。

## 設定項目（UserDefaults，domain `io.github.pito0713.floatingagenda`）

| Key | 型別 | 預設 | 說明 |
|-----|------|------|------|
| `panelVisible` | Bool | `true` | 是否顯示懸浮卡片 |
| `displayMode` | String | `full` | `full`／`collapsed`／`character`；不認得的值一律回 `full` |
| `opacity` | Double | `1.0` | 透明度，讀寫都夾限在 0.3–1.0 |
| `cardThemes` | Dictionary | 未設定 | light、dark 各自保存已自訂的 HEX 與底色不透明度百分比，預設 42% |
| `hiddenCalendarIDs` | [String] | `[]` | **被隱藏的**行事曆 ID（所以新增的行事曆預設顯示） |
| `hiddenReminderListIDs` | [String] | `[]` | 被隱藏的提醒清單 ID |
| `hiddenProjectIDs` | [String] | `[]` | 隱藏的專案資料夾名稱 |
| `showProjectTicker` | Bool | `true` | 完整模式是否顯示專案區（名稱沿用輪播時代） |
| `showSchedules` | Bool | `true` | 是否顯示排程區 |
| `hiddenScheduleLabels` | [String] | 空 | 不顯示在卡片上的排程 Label，存「被隱藏的」，新排程預設顯示 |
| `scheduleOpenCommands` | [String: [String]] | 無 | 點排程列時要執行的指令，key 是排程的 Label，value 是「執行檔絕對路徑 ＋ 參數」。通常從「設定 → 排程」選檔案設定；要帶參數時用 `defaults write io.github.pito0713.floatingagenda scheduleOpenCommands -dict-add local.my-job '("/usr/bin/python3", "/path/to/script.py", "--flag")'` |
| `quickLaunchItems` | [[String: Any]] | 無 | 選單列快速啟動的項目，照順序；每項是 `name`（String）＋ `command`（執行檔絕對路徑 ＋ 參數）。從「設定 → 快速啟動 → 新增…」選檔案加入 |
| `showBubble` | Bool | `true` | 角色模式要不要顯示對話泡泡 |
| `characterSkinID` | String | `builtin.pixel` | 選用的角色皮膚。外部皮膚是 `skin.<資料夾名稱>`；找不到就退回內建角色 |
| `panelTopLeftX` / `panelTopLeftY` | Double | 無 | 卡片左上角座標，兩者缺一即視為沒有記錄 |
| `characterBottomRightX` / `characterBottomRightY` | Double | 無 | 角色模式小精靈的**右下角**，與卡片的位置分開存 |
| `characterTopRightX` / `characterTopRightY` | Double | 無 | **舊版遺留**。第一次啟動新版時換算成 `characterBottomRight`，保留不刪 |
| `panelCollapsed` | Bool | `false` | **舊版遺留**。第一次啟動新版時轉成 `displayMode`，保留不刪（方便退回舊版） |

## 專案結構

```
FloatingAgenda/
├── README.md
├── VERIFICATION.md          開發時的驗證流程（四道關卡）與各里程碑結果總表
├── Package.swift            SwiftPM，macOS 15+，零第三方依賴
├── Resources/Info.plist     LSUIElement、bundle id、4 個權限說明
├── scripts/
│   ├── build.sh             swift build → 組 .app → ad-hoc 簽章
│   └── install.sh           關舊行程 → 複製到 ~/Applications → 啟動
├── docs/verification/       每個里程碑的逐條驗證紀錄
├── Tests/FloatingAgendaTests/
└── Sources/FloatingAgenda/  約 5,800 行
```

### Sources/FloatingAgenda

| 檔案 | 職責 |
|------|------|
| `Entry.swift` | `@main`。先看 `--dump` / `--snapshot` / `--events-to-reminders` / `--copy-events` / `--help`，都沒有才啟動 App |
| `FloatingAgendaApp.swift` | SwiftUI `App` ＋ `MenuBarExtra` |
| `AppDelegate.swift` | 建立 `PanelController`、依設定決定是否顯示、啟動各個 store |
| `RefreshCoordinator.swift` | 共用分鐘計時器、喚醒與時間變更通知、手動刷新、彙整排程顯示需求 |
| **Panel/** | |
| `FloatingPanel.swift` | `NSPanel` 子類（borderless ＋ nonactivating ＋ `.floating`）＋ `FirstMouseHostingView` |
| `PanelController.swift` | 顯示／隱藏、三種模式的錨點與尺寸同步、位置記憶、透明度、螢幕配置變更救援 |
| `PanelGeometry.swift` / `PanelRootView.swift` | 面板定位計算、模式切換與卡片內容 |
| `WidgetBackground.swift` | `NSVisualEffectView` ＋ 圓角遮罩 |
| `WindowDragArea.swift` | 覆寫 `mouseDown` 呼叫 `performDrag` 的拖曳層 |
| **Data/** | |
| `AgendaStore.swift` | EventKit 權限與讀取、變更監聽、篩選、開啟原生 App、勾選完成的漏斗 |
| `AgendaReader.swift` / `DailySyncCoordinator.swift` | 唯讀行程和提醒查詢、每日同步與失敗重試 |
| `ReminderWriter.swift` | 勾選寫入的 protocol 與 production 實作 |
| `EventReminderSync.swift` | 行程轉提醒：要轉哪些、一天一次的判斷（純函式）與 EventKit 寫入 |
| `EventCopySync.swift` | 複製行程到另一個行事曆：標記、對齊計畫（純函式）與 EventKit 寫入 |
| `Models.swift` | `EventItem` / `ReminderItem` / `CalendarInfo` / `SectionState` 等值型別 |
| `AppSettings.swift` | UserDefaults 包裝與舊設定遷移 |
| `CardPalette.swift` | 色碼驗證、深淺色儲存與對比估算 |
| `SessionParser.swift` | `latest.md` → `ProjectItem`，純函式 |
| `ProjectStore.swift` | 唯讀掃描 `~/.agent-sessions` 與 review，合併變更並拒絕過時結果 |
| `ProjectFileObserver.swift` / `FileStamp.swift` | 監看檔案變更、比對檔案身分與時間戳記 |
| `ProjectTicker.swift` | 專案區要顯示哪些專案、沒有時說什麼 |
| `ReviewStatus.swift` | 讀 project-review 的 `status.json`（唯讀）與卡片上那一行的顯示規則 |
| `LaunchSchedule.swift` | launchd plist 與 `launchctl print` 的解析、下次執行時間，純函式 |
| `ScheduleStore.swift` / `ScheduleCatalog.swift` | 重用未變更的 plist 定義，按顯示需求查詢即時狀態、處理排程點擊 |
| `QuickLaunch.swift` | 選單列快速啟動的項目與「選了檔案要怎麼執行」 |
| **Character/** | |
| `Mood.swift` | 心情判定（純函式） |
| `PixelSprite.swift` / `BuiltinCharacter.swift` | 用字元格定義的內建像素角色 |
| `Skin.swift` | 皮膚型別與 `SkinLoader`（外部皮膚的載入與驗證） |
| `CharacterAnimation.swift` | 逐格、眨眼、彈跳的純計算 |
| `CharacterInteraction.swift` | 靠近、摸頭、拎起、放下的狀態機 |
| `CharacterHostView.swift` | 正式 App 裡的小精靈：NSView 自己繪圖、計時、處理點擊與拖曳 |
| `CharacterView.swift` | 小精靈的靜態畫面，只給 `--snapshot` 用 |
| `BubbleComposer.swift` / `BubbleView.swift` | 對話泡泡的輪播清單與畫面 |
| **Views/** | |
| `WidgetView.swift` | 卡片根視圖，分派完整／收合模式 |
| `HeaderView.swift` | 星期與日期 |
| `CardStyle.swift` / `CardColorEditor.swift` | 卡片配色、色票與範例預覽 |
| `EventsSection.swift` / `RemindersSection.swift` | 行程區與提醒區 |
| `CollapsedCardView.swift` | 收合模式的兩列 |
| `ProjectsSection.swift` / `ProjectCardView.swift` | 專案區與單一專案卡片（兩種模式共用） |
| `SchedulesSection.swift` | 排程區 |
| `SettingsWindow.swift` | 獨立設定視窗與六頁側欄 |
| `SourceSettings.swift` / `SyncSettings.swift` / `ProjectVisibilityList.swift` | 行事曆與提醒篩選、行程同步與專案選擇 |
| `QuickLaunchSection.swift` | 設定中的「快速啟動」區塊 |
| `ScheduleActionsSection.swift` | 設定中的排程區（顯示勾選與點擊動作） |
| `PermissionPrompt.swift` | 「需要 X 存取權限」＋「打開系統設定」 |
| `MenuBarView.swift` / `MenuBarIcon.swift` | 選單列內容與巫師帽圖示 |
| **Support/** | |
| `Formatting.swift` | 日期／時間／到期文字、逾期判定，跟隨系統的 12/24 小時制與 Locale |
| **Dev/** | |
| `DevDump.swift` / `DevSnapshot.swift` / `MockData.swift` | `--dump`、`--snapshot` 與假資料 |
| `EventsToReminders.swift` | `--events-to-reminders`，手動跑一次行程轉提醒 |
| `CopyEvents.swift` | `--copy-events`，手動跑一次複製行程 |

## 版本紀錄

| 版本 | 日期 | 里程碑 | 變更摘要 |
|------|------|--------|---------|
| 0.17.0 | 2026-12-23 | 更新效能與卡片改版 | 專案與 review 改用 FSEvents 監看，交接檔寫入後約 0.05 秒更新（原本最多等 60 秒），沒變的檔案不重讀；`RefreshCoordinator` 統一每分鐘更新與睡眠喚醒，只查看得到的排程。卡片換成固定日期列加深淺色山景，行程時間靠左並標示進行中，標題最多三行。「設定 → 外觀 → 自訂配色」可改六種顏色，深淺色分開。新增巫師帽小貓皮膚與角色互動。紀錄見 `docs/verification/` 的三份 `20261223` 文件。測試 429 → 479 |
| 0.16.0 | 2026-12-14 | 複製行程到 Google | 選單列新增「每天複製行程到 [行事曆]」（預設不複製，使用者要求）：每天 8:30 後一次（`EventCopySync.shouldAutoRun`，記 `lastEventCopyDay`）把今天的行程複製到選定的可寫入行事曆（通常是經網際網路帳號加入的 Google），另有「立即複製今天的行程」。複本備註帶 `[floatingagenda-copy:<EventItem.id>]`，`EventCopySync.plan` 對齊今天的複本（新增／更新／刪除，同 key 多筆只留一筆）；來源排除目標帳號的行事曆與複本本身。新增 `--copy-events [--dry-run]`。App 新增第三條寫入路徑（只動自己的複本）。測試 411 → 416 |
| 0.15.0 | 2026-11-30 | 手動覆蓋轉換 | 選單列新增「立即轉換今天的行程（覆蓋）…」（使用者要求）：NSAlert 確認後 `EventKitEventReminderSync.run(overwrite: true)` 刪掉今天轉過的提醒（`EventReminderSync.shouldReplace`：本 App 的 url，且 key 是今天的行程或到期日在今天）再全部重建，成功也記 `lastEventsToRemindersDay`。另外要轉的行程改成今天的全部行程，已結束的也照轉（自動與手動都適用，使用者要求）。App 的提醒寫入路徑多了刪除（只限「行程」清單裡今天轉出來的）。測試 410 → 411 |
| 0.14.2 | 2026-11-23 | 行程轉提醒定時 | 「每天把行程轉成提醒」改成每天早上 8:30 才轉（使用者要求）：`EventReminderSync.shouldAutoRun` 多一個時間門檻（`runHour`/`runMinute`），60 秒定時重讀讓它在 8:30 後一分鐘內觸發，8:30 時沒開機或在睡眠就在之後第一次 refresh 補轉；過午夜不再立刻轉。選單 tooltip 與 README 說明同步。測試 409 → 410 |
| 0.14.1 | 2026-11-11 | 卡住判定 | 「卡住的點」第一個子句明講沒有卡點（例如「無技術卡點。push 前三件待使用者決定」）時不再當成卡住，卡片不再誤標 ⚠️、也不會被排到最前面；「無法…」開頭仍算卡住。測試 407 → 409 |
| 0.14.0 | 2026-11-10 | 展開看詳情 | 收合模式負責精簡、展開就看詳情（使用者要求）。行程全部列出並附長度與行事曆名稱，今天沒行程時預告明天；提醒全部列出、分逾期／今天兩組，附清單名稱、優先順序、相對時間與備註第一行；排程全部列出，多一行 PID／上次結束代碼；專案從 8 秒輪播改成全部攤開，卡片不再固定 90pt，待辦全部列出；新增 project-review 狀態列（讀 `~/.agent-reports/project-review/<專案>/status.json`，36 小時算過期，點了開報告）。內容超過螢幕高度時整張卡捲動。完整模式與角色模式展開共用同一套排版，其 snapshot 全部換新；收合模式、選單、小精靈的 snapshot 逐位元組不變。新增 `fa-tomorrow` snapshot。測試 390 → 407 |
| 0.13.0 | 2026-11-06 | 行程轉提醒 | 選單列新增「每天把行程轉成提醒」（預設關閉）：每天一次把今天還沒結束的行程建成「行程」清單裡的提醒，到期時間＝開始時間、整天行程只設日期；提醒 URL 記著行程 ID＋開始時間防重複，設定 `lastEventsToRemindersDay` 讓一天只成功跑一次，失敗下一輪 refresh 重試並在選單列顯示錯誤。新增 `--events-to-reminders [--dry-run]`。App 新增第二條寫入路徑（只新增提醒與清單）。測試 384 → 390 |
| 0.12.6 | 2026-10-28 | 選單瘦身 | 選單列太長太擠（使用者回報）：行事曆與提醒篩選改成可收合、預設收起，標題列顯示「已隱藏 N 個」，展開時高度上限 320 → 240pt；排程每個只佔一列（勾選＋名稱＋右側檔名，點檔名選檔、× 清除），抽到 `ScheduleActionsSection.swift`；快速啟動一項一列，點名稱執行、× 移除、「＋ 新增…」；重新整理與結束併成一列。只有選單三組 snapshot 改變。測試 384 不變 |
| 0.12.5 | 2026-10-28 | 隱藏個別排程 | 選單列「排程點擊動作」每個排程前面加勾選，取消勾選只從卡片上拿掉（設定存 `hiddenScheduleLabels`，存被隱藏的，新排程預設顯示）；全部取消時排程區整塊不出現。`--dump` 的 Schedules 區段標出被隱藏的。只有 menu-schedules 兩張 snapshot 因勾選框而變，其他逐位元組不變。測試 379 → 384 |
| 0.12.4 | 2026-10-27 | 快速啟動 | 選單列「排程點擊動作」下方新增「快速啟動」區塊：放沒有排程的常用工具，每列「執行」「移除」，底部「新增…」用選檔視窗加入（不提供自由輸入指令），名稱預設為檔名去掉副檔名，照新增順序存在 UserDefaults `quickLaunchItems`。`.command` 用 `open` 在終端機視窗執行（TUI 需要終端機），其他副檔名沿用排程點擊動作的規則；排程那邊的 `.command` 仍是背景 `/bin/bash`。`--snapshot` 新增 menu-quicklaunch 一組圖，既有 34 張 snapshot 逐位元組不變。測試 370 → 379 |
| 0.12.3 | 2026-10-12 | 排程區 | 卡片新增排程區：`~/Library/LaunchAgents` 裡 Label 以 `local.` 開頭的 launchd 排程，一個一列顯示燈號（執行中／上次失敗／正常／未載入）、觸發規則與下次執行時間，只讀 plist 與 `launchctl print`。點一列執行該排程設定的指令（選單列「排程點擊動作」選檔案，.py／.sh 在背景執行、其他檔案用預設 App 開），沒設定就開 log（空 log 改在 Finder 選取）。選單列新增「顯示排程」開關；`--dump` 新增 Schedules 區段、`--snapshot` 新增 schedules 與 menu-schedules 兩組圖。測試 348 → 370。完整與收合模式的既有 snapshot 逐位元組不變 |
| 0.12.2 | 2026-09-29 | 專案輪播 | 完整模式的卡片最下面新增專案區（原本只有角色模式展開後才看得到），一次顯示一個專案、每 8 秒換下一個、滑鼠停住暫停、點名稱開 `latest.md`；角色模式展開後原本的「攤開 4 張卡 ＋ 捲動」一併改成同一套輪播，兩個模式共用 `ProjectCardView`。卡片固定 90pt 以免換頁時面板上下跳（實測真實資料落差 98pt），列得下幾項待辦是先算再少列。選單列新增「顯示專案待辦」開關。完整與收合模式的 snapshot 與前一版逐位元組相同 |
| 0.12.1 | 2026-09-29 | 選單列 icon | 改用 07 垂星巫師帽向量模板；保留忙碌／逾期狀態點，支援深淺色選單列；6 項 icon 測試通過 |
| 0.12.0 | 2026-09-22 | M9.5 皮膚擴充與交付 | 小精靈可以換成自己畫的：`~/Library/Application Support/FloatingAgenda/Skins/` 底下放 skin.json ＋ PNG，選單列「角色」下拉選單切換、「打開皮膚資料夾…」；不合格的皮膚不會出現在選單裡，`--dump` 的 Skins 區段會說明原因。M9 §7.1 十一條總驗收全部通過 |
| 0.11.3 | 2026-09-22 | M9.4 泡泡與展開 | 小精靈左邊出現對話泡泡（逾期 → 今天到期 → 卡住的專案 → 專案待辦 → 總結，每則 8 秒、滑鼠停住暫停），選單列可關閉；點小精靈或泡泡展開成完整卡片，提醒區下方多一個唯讀的專案區（燈號、進度、更新時間、卡住原因、前 3 項待辦），點標題列的小精靈收回 |
| 0.11.2 | 2026-09-22 | M9.3 像素小精靈 | 角色模式換成 16×16 的原創像素角色「小方」：四種心情（有逾期或卡住→橘、今天有事→藍、全部清空→綠、讀不到→灰）、4 fps 逐格動畫與眨眼、支援「減少動態效果」、面板隱藏與螢幕睡眠時停止動畫、3pt 門檻區分點擊與拖曳、右鍵選單。常駐 CPU 實測 0.4% |
| 0.11.1 | 2026-09-22 | M9.2 顯示模式 | 「展開／收合」兩態改成**完整／收合／角色**三態：選單列新增顯示模式分段控制、舊 `panelCollapsed` 自動遷移成 `displayMode`、面板改為錨點感知（卡片錨左上角、角色錨右上角且寬高都隨內容、無視窗陰影），兩者的位置分開記憶；角色模式目前是 64×64 佔位色塊 |
| 0.11.0 | 2026-09-22 | M9.1 專案資料層 | 唯讀掃描 `~/.agent-sessions/<專案>/latest.md`：`SessionParser`（純函式，容錯 BOM／CRLF／空檔／格式漂移）、`ProjectStore`（60 秒重讀、睡眠喚醒重讀、256KB 上限、世代守衛、相等性守衛）、`--dump` 新增 `== Projects ==` 區段；測試 76 → 128 |
| 0.10.1 | 2026-09-21 | 收合區塊標題 | 行程列上方加動態標題（正在進行中／即將到來），並拉開行程與提醒之間的區隔 |
| 0.10.0 | 2026-09-21 | 收合顯示即將到來 | 收合模式沒有進行中的行程時，改為顯示今天接下來最近的一筆；今天都結束了才顯示「今天沒有行程」 |
| 0.9.1 | 2026-09-18 | EventKit seam | 抽出 `ReminderWriter` protocol（寫入面積收斂到 5 行的 `EventKitReminderWriter`），補 13 個勾選路徑測試共 63 個；緩衝時間可注入且預設值由測試鎖住 |
| 0.9.0 | 2026-09-18 | 補測試 | 新增 testTarget 與 49 個單元測試（逾期判定／到期文案／排序／收合挑選／設定夾限），用變異測試驗證抓得到原始 bug；為可測性放寬兩個排序函式的可見性、AppSettings 抽出 SettingsStore protocol |
| 0.8.2 | 2026-09-18 | 收合放大 | 收合模式的兩列字級與尺寸放大 1.25 倍（13→16／11→14／圓圈 16→20），完整模式維持原狀；移除拖曳條的可見握把 |
| 0.8.1 | 2026-09-18 | 收合拖曳條 | 使用者實測回報收合後難拖：頂部改成 24pt 專用拖曳條，中間有常駐握把，頂部共 40pt 全寬可拖 |
| 0.8.0 | 2026-09-18 | M8 收合模式 | 卡片右上角圖示可收合成兩列（正在進行的行程 ＋ 第一筆提醒）；沒有進行中的行程時顯示「目前沒有行程」；狀態存在 `panelCollapsed` |
| 0.7.1 | 2026-09-18 | M7 打磨交付 | 完整 README（用途／建置／安裝／權限／疑難排解）、缺權限時每 3 秒快速重試（原本最慢要等 60 秒）、PLAN §7.1 總驗收 |
| 0.7.0 | 2026-09-17 | M6 權限與異常 | PermissionPrompt：權限不足時顯示說明與「打開系統設定」（Privacy_Calendars／Privacy_Reminders 深層連結，實測可用）；讀取失敗顯示原因不 crash；View 層改為全注入；`--snapshot` 新增 permission／failed／writefail 三個狀態變體 |
| 0.6.0 | 2026-09-16 | M5 選單列 | MenuBarView：顯示懸浮窗開關、透明度滑桿（30–100% 即時生效）、行事曆與提醒清單依來源分組的篩選（存被隱藏的 ID）、重新整理、結束；`--snapshot` 加輸出選單列圖 |
| 0.5.0 | 2026-09-16 | M4 提醒區 | RemindersSection：上限 6 筆與「還有 N 項」、到期文案（今天／逾期／只有日期）、逾期紅字、總數顯示、1.2 秒延遲勾選與取消、淡出過場、點標題用 `x-apple-reminderkit://` 開提醒事項 App（實測 macOS 27 可用）|
| 0.4.0 | 2026-09-16 | M3 行程區 | EventsSection：上限 6 筆與「還有 N 個行程」、「今天沒有行程」空狀態、hover 加深底色、點一列用 `ical://ekevent/` 開行事曆 App（實測 macOS 27 可用，失敗退回只開 App）；hit testing 改為逐區塊控制以保留拖曳 |
| 0.3.1 | 2026-09-16 | 需求變更 | 顯示範圍縮成只有今天：行程今天 00:00–24:00、提醒為逾期 ＋ 今天到期（無到期日不顯示）；修正只有日期沒有時間的提醒被誤判逾期 |
| 0.3.0 | 2026-09-16 | M2 資料層 | AgendaStore（EventKit 唯讀：權限判定、7 天行程、未完成提醒、0.3 秒 debounce 變更監聽、60 秒重讀、過午夜與睡眠喚醒重讀）、CalendarInfo 值型別、`--dump` 唯讀輸出；面板接上真實資料 |
| 0.2.0 | 2026-09-16 | M1 懸浮面板 | NSPanel 懸浮卡片（floating／nonactivating／不搶焦點）、NSVisualEffectView 毛玻璃圓角遮罩、拖曳移動與位置記憶（畫面外自動回主螢幕右上角）、高度跟內容伸縮且上緣不動、透明度 0.3–1.0 夾限、`--snapshot` 輸出 light／dark PNG |
| 0.1.0 | 2026-09-16 | M0 專案骨架 | SwiftPM 專案、Info.plist（LSUIElement + 4 個權限說明）、build.sh／install.sh（ad-hoc 簽章）、Entry 旗標分派、選單列圖示與「結束」 |
