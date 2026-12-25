import SwiftUI

/// 同一張固定圖片的純 SwiftUI 版本，給卡片標題列與 `--snapshot` 用。
/// `ImageRenderer` 畫不出 `NSViewRepresentable`，所以不能共用 `CharacterLiveView`。
struct CharacterView: View {
    var body: some View {
        Image(decorative: CharacterPicture.image, scale: 1)
            .interpolation(.none)
            .resizable()
            .frame(width: PanelMetrics.characterSize, height: PanelMetrics.characterSize)
            .padding(PanelMetrics.characterPadding)
    }
}
