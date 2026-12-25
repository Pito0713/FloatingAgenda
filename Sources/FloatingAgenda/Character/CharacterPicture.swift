import AppKit

/// 角色模式的固定圖片：巫師帽小貓，64×64 透明底 PNG（使用者 2026-12-25 決定不要動畫與皮膚）。
///
/// 直接內嵌，App、測試與 `--snapshot` 才會畫同一張，不必處理資源包的路徑。
/// 要換圖就把新的 PNG 轉成 base64 貼進來，原圖由 `scripts/draw-wizard-cat.py` 畫出（happy-0.png）。
@MainActor
enum CharacterPicture {
    static let image: CGImage = {
        guard let data = Data(base64Encoded: encoded, options: .ignoreUnknownCharacters),
              let image = NSBitmapImageRep(data: data)?.cgImage else {
            preconditionFailure("內嵌的角色圖片損壞")
        }
        return image
    }()

    private static let encoded = """
        iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAYAAACqaXHeAAAE1ElEQVR4nO1bTWgUMRR+MwQUfy6tCKIF/9qLBxUUQT1YFZFWKCIW
        8VBbESkWBCsiiJ6Egj9FEJRSxIoHEUWKYItIfzxoQRS0oJf60+oqYqle/EFRWHm7m93MTDKTSTLTGe0HYWezL8l877285GVmAabw
        f8OChKFm+dYs+713+G6k90ggYaSXLGp2/gaQjVIJFiSAvJu0G69HOyLzBBsSTh6BMu6pkXoF1BTIL1y4OFcmSwk2TDL5MIhCCQQm
        CZT82NibQFmMARSmY4EFMQMtuKn6tBR5SjzKVcCGhJKnYMlj+7HO1f/GFPDDh/FXnjok33NlNtQ2AqRyCtRIWJ9H/Of3vtxnT39D
        viLTDbWNX41NDQsS5PpuBSB5tDpUbC9VZrqLl6gIXSXYqoRUl6Pzl35Iy06fuTlvbUqaQ17nXpQUgIPdvnMEsMgMzFq/9fjz0EpA
        OJTgIn/58BzAoqoEGzRAlSA7+MF9MxyfsshNA9d3Sl4Xlkoj6gUs6rad8czHsMseLwiygZCFm/ze9gmleEDAEFAhddu8qWvrnpPS
        fbx9PMatP3Ch3OHyJkF0Gv8aysC0tRUeJYhcVwc88rOmbYZvv7zeYTQGZCeuZYOUwIIGSJO42PLZU4fk4/GATCn6BimBegPGA8zc
        ahtLSYwcyrlLYR59QuKq899XATnLF8hnn+7M4mbEmrNbOEh923VPIkMDoCx4gZLNBJEowHW4cWwXmAIR/UDJInlr5U0L4KYv8bBk
        eXCfD6BCeCdG9W15pZhQBAmUyG1DxeTpDfotc34HH7JZIQs6JipCd1UgQQJ+bi8LFZJxgeg0Rhek7ig63BRtblQxf+7SYlzA8XWX
        QaLTGKM+nYdUEd7orQ92J/h6tM8YeWM7QYwFvK2xKfDmOY5pYldIoiCP0NkMfR7sCpRB8rgs6irB1mmMVja964sbdprJUy9I7aMx
        Ecqrm8AUgnIZy9R5AIsNG0sp8P2BEypDePq5dWKBUE6UCxS38z7beBsMA2/6wchgrtDvJvrZcfJ96D5ypANyGBsiwvqq6kT0E7ST
        JZAi8sLY0H4mmUGwaUtzovqJRQH3maDXda+DGwRJWSW3hO3HBCzVhkErAQ8syZGWU8XrqgtHHXJ/vryU7pN3Gh27B/x58rFYeOBZ
        mJJ2k6fyKuPEqoDe4buWSsKzfkVDaf1++IJbLws6vs7jMaLSyNPJqnnSsg+eXXWQpddY7+izrNIzFXjjsMnQ3vatoV+pI6CBvBdA
        6FiAuLxuGdcTwlg/Eelwb0EJeC2rCLcXuK0fFAhNnjVYxnryWRlEQc0PPAVQ4n6PycI+IyBgECJvGH90A+auqZfuB+XLKldyiYNh
        WBAB2Ijcdc55NuinCCTOoulQ6cyP9+TZ7QG4VQ67LyBgGO5p4J2vfR6luMlSOPvxPnk2cW5AIGKwJGgsqF273yPXM9QZeheY2tfk
        egpkeeCt/1HCjmsglZXAZB6Sqhclg4KriLxKYkQgRYjiFNo23aFqkqR7BK+aFhOIEDxF+AVA3uoQ9bMHK6qOcy83c8giybD1fkqI
        cpeoRT77/Z2wuH+Xkf+d6XcU3VdkKSyIyfIii4ssz5NnkSiLu8Fa9NPAWccnz6Iy8vAvxQARRPKp/eNkDcdyfmTCyk9hCqCNv4qx
        I3FOCWhyAAAAAElFTkSuQmCC
        """
}
