#!/usr/bin/env bash
# 量 UI 操作的主執行緒成本。用法：
#   bash scripts/performance/ui-baseline.sh [專案根目錄，預設是這個 repo]
# 把專案複製到暫存資料夾，只在副本加計數器，不改原始碼。資料全部虛構，視窗完全透明。
# 需要圖形工作階段，約 1 分鐘。前後比較請在同一台機器、相同電源狀態下先後各跑一次。
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
source_root="$(cd "${1:-$here/../..}" && pwd)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
cp -R "$source_root/Package.swift" "$source_root/Sources" "$source_root/Tests" "$work/"
cp "$here/UIBaseline.swift" "$work/Tests/FloatingAgendaTests/"
app="$work/Sources/FloatingAgenda"

cat > "$app/UIProbe.swift" <<'SWIFT'
import SwiftUI
@Observable @MainActor final class UIProbeHover { static let shared = UIProbeHover(); var on = false }
nonisolated(unsafe) var uiProbeCounts: [String: Int] = [:]
func uiProbe(_ key: String) { uiProbeCounts[key, default: 0] += 1 }
struct UIProbeHoverDriver: View {
    let set: (Bool) -> Void
    var body: some View { Color.clear.onChange(of: UIProbeHover.shared.on) { set(UIProbeHover.shared.on) } }
}
SWIFT

# 每個替換都必須剛好命中一次。原始碼改名時在這裡停下，不要量到沒裝上計數器的版本。
patch_once() {
    PATTERN="$2" REPLACEMENT="$3" perl -0pi -e '
        BEGIN { $p = $ENV{PATTERN}; $r = $ENV{REPLACEMENT} }
        $n = s/$p/my ($a, $b) = ($1 \/\/ "", $2 \/\/ ""); my $t = $r; $t =~ s{\@1}{$a}g; $t =~ s{\@2}{$b}g; $t/gse;
        END { die "探針替換命中 " . ($n || 0) . " 次，應為 1：$p\n" unless $n == 1 }' "$1"
}
patch_once "$app/Data/AgendaStore.swift" 'private\(set\) var eventsState' 'var eventsState'
patch_once "$app/Data/ProjectStore.swift" 'private\(set\) var state:' 'var state:'
patch_once "$app/Data/ScheduleStore.swift" 'private\(set\) var state:' 'var state:'
patch_once "$app/Panel/PanelController.swift" 'private let panel: FloatingPanel' 'let panel: FloatingPanel'
patch_once "$app/Views/EventsSection.swift" '(struct EventRow: View \{.*?var body: some View \{\n)' '@1        let _ = uiProbe("eventRow")
'
patch_once "$app/Views/WidgetView.swift" '\.onHover \{ (\w+(?:\.\w+)?) = \$0 \}' '.onHover { @1 = $0 }
            .background(UIProbeHoverDriver { @1 = $0 })'

cd "$work"
swift test -c release --filter UIBaseline 2>&1 | tee "$work/log" | grep -E '^UI |error:' || true
grep -q "Executed .* 0 failures" "$work/log" || { tail -20 "$work/log" >&2; exit 1; }
