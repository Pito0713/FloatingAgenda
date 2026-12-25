import AppKit
import XCTest
@testable import FloatingAgenda

/// 逗小精靈時的反應：狀態機本身，以及滑鼠事件有沒有接對。
@MainActor
final class CharacterInteractionTests: XCTestCase {

    // MARK: - 素材

    private func image() throws -> CGImage {
        let context = try XCTUnwrap(CGContext(data: nil, width: 8, height: 8,
                                              bitsPerComponent: 8, bytesPerRow: 32,
                                              space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        return try XCTUnwrap(context.makeImage())
    }

    /// 每段兩格、2 fps ＝ 剛好 1 秒
    private func clips() throws -> [CharacterInteractionClip: CharacterClip] {
        var clips: [CharacterInteractionClip: CharacterClip] = [:]
        for clip in CharacterInteractionClip.allCases {
            clips[clip] = CharacterClip(frames: [try image(), try image()], fps: 2)
        }
        return clips
    }

    private func skin(_ interactions: [CharacterInteractionClip: CharacterClip]) throws -> Skin {
        let still = try image()
        return Skin(id: "skin.test", name: "測試",
                    frames: Dictionary(uniqueKeysWithValues: Mood.allCases.map { ($0, [still]) }),
                    blink: nil, fps: 4, interactions: interactions)
    }

    // MARK: - 狀態機

    func testApproachLeadsToAttentiveUntilThePointerLeaves() throws {
        let clips = try clips()
        var interaction = CharacterInteraction()
        interaction.setHovering(true, at: 10)
        XCTAssertEqual(interaction.clip, .approach)
        interaction.advance(at: 10.9, clips: clips)
        XCTAssertEqual(interaction.clip, .approach, "還沒播完不能換")
        interaction.advance(at: 11, clips: clips)
        XCTAssertEqual(interaction.clip, .attentive)
        interaction.advance(at: 100, clips: clips)
        XCTAssertEqual(interaction.clip, .attentive, "滑鼠還在就一直看著")
        interaction.setHovering(false, at: 100)
        XCTAssertNil(interaction.clip)
    }

    /// 單純滑過去不算摸，來回才算
    func testPettingNeedsBackAndForthMovement() {
        var interaction = CharacterInteraction()
        interaction.setHovering(true, at: 0)
        for x in [0.2, 0.35, 0.5, 0.65, 0.8] {
            XCTAssertFalse(interaction.stroke(to: CGPoint(x: x, y: 0.7), at: 0))
        }
        XCTAssertFalse(interaction.stroke(to: CGPoint(x: 0.4, y: 0.7), at: 0), "只換一次方向還不夠")
        XCTAssertTrue(interaction.stroke(to: CGPoint(x: 0.7, y: 0.7), at: 0))
        XCTAssertEqual(interaction.clip, .pet)
    }

    /// 摸腳不算摸頭
    func testStrokingTheFeetDoesNotCount() {
        var interaction = CharacterInteraction()
        interaction.setHovering(true, at: 0)
        for x in [0.2, 0.7, 0.2, 0.7, 0.2, 0.7] {
            XCTAssertFalse(interaction.stroke(to: CGPoint(x: x, y: 0.1), at: 0))
        }
    }

    /// 摸到一半滑鼠離開：把這段播完，然後回到心情動畫
    func testPettingFinishesAfterThePointerLeaves() throws {
        let clips = try clips()
        var interaction = CharacterInteraction()
        interaction.setHovering(true, at: 0)
        interaction.start(.pet, at: 0)
        interaction.setHovering(false, at: 0.5)
        XCTAssertEqual(interaction.clip, .pet)
        interaction.advance(at: 1, clips: clips)
        XCTAssertNil(interaction.clip)
    }

    /// 皮膚可以只提供其中幾段，缺的直接跳過，不能卡住
    func testMissingClipsAreSkipped() throws {
        let onlyHeld = try clips().filter { $0.key == .held }
        var interaction = CharacterInteraction()
        interaction.start(.lift, at: 0)
        interaction.advance(at: 0, clips: onlyHeld)
        XCTAssertEqual(interaction.clip, .held)
        interaction.start(.drop, at: 5)
        interaction.advance(at: 5, clips: onlyHeld)
        XCTAssertNil(interaction.clip)
    }

    func testSingleShotClipsStopOnTheLastFrameAndLoopsWrap() throws {
        let frames = [try image(), try image(), try image()]
        let clip = CharacterClip(frames: frames, fps: 2)
        XCTAssertTrue(clip.frame(elapsed: 0.5, loops: false) === frames[1])
        XCTAssertTrue(clip.frame(elapsed: 9, loops: false) === frames[2])
        XCTAssertTrue(clip.frame(elapsed: 1.5, loops: true) === frames[0])
        XCTAssertTrue(clip.frame(elapsed: -1, loops: true) === frames[0])
    }

    // MARK: - 滑鼠接線

    private func host(_ skin: Skin) -> (NSWindow, CharacterHostView) {
        let side = PanelMetrics.characterSize + PanelMetrics.characterPadding * 2
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: side, height: side),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        let view = CharacterHostView(frame: window.contentLayoutRect)
        view.skin = skin
        window.contentView?.addSubview(view)
        return (window, view)
    }

    private func event(_ type: NSEvent.EventType, x: CGFloat = 40, y: CGFloat = 56) throws -> NSEvent {
        if type == .mouseEntered || type == .mouseExited {
            return try XCTUnwrap(NSEvent.enterExitEvent(
                with: type, location: CGPoint(x: x, y: y), modifierFlags: [], timestamp: 0,
                windowNumber: 0, context: nil, eventNumber: 0, trackingNumber: 0, userData: nil))
        }
        return try XCTUnwrap(NSEvent.mouseEvent(
            with: type, location: CGPoint(x: x, y: y), modifierFlags: [], timestamp: 0,
            windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 0))
    }

    func testHoveringThenStrokingPetsTheCharacter() throws {
        let clips = try clips()
        let (window, view) = host(try skin(clips))
        defer { view.removeFromSuperview(); window.orderOut(nil) }
        view.interactionClock = { 10 }

        view.mouseEntered(with: try event(.mouseEntered))
        XCTAssertEqual(view.interaction.clip, .approach)
        XCTAssertTrue(view.displayedImage === clips[.approach]?.frames[0], "要真的畫出互動的圖")
        for x in [24, 56, 24, 56] as [CGFloat] {
            view.mouseMoved(with: try event(.mouseMoved, x: x))
        }
        XCTAssertEqual(view.interaction.clip, .pet)
    }

    /// SDK 說明 `performDrag` 會**立刻返回**，而且可能收不到 mouseUp。
    /// 所以「放下」要看滑鼠鍵有沒有真的放開，不能看它返回了沒
    func testStaysHeldUntilTheButtonIsReleased() throws {
        let (window, view) = host(try skin(try clips()))
        defer { view.removeFromSuperview(); window.orderOut(nil) }
        var time: TimeInterval = 10
        var isPressed = true
        var clicks = 0
        view.interactionClock = { time }
        view.isMouseButtonDown = { isPressed }
        view.onClick = { clicks += 1 }
        view.dragWindow = { _, _ in }

        view.mouseDown(with: try event(.leftMouseDown))
        view.mouseDragged(with: try event(.leftMouseDragged, x: 50))
        XCTAssertEqual(view.interaction.clip, .lift, "返回了但還沒放開，不能播放下")
        time += 1
        view.advanceInteraction()
        XCTAssertEqual(view.interaction.clip, .held)

        isPressed = false
        view.advanceInteraction()
        XCTAssertEqual(view.interaction.clip, .drop, "沒有 mouseUp 也要發現已經放開")
        time += 1
        view.advanceInteraction()
        XCTAssertNil(view.interaction.clip)
        XCTAssertEqual(clicks, 0)
    }

    /// 反過來，若 `performDrag` 卡到放開才返回，結果要一樣；晚到的 mouseUp 不能誤觸展開
    func testDropsOnceWhenDraggingBlocksUntilRelease() throws {
        let (window, view) = host(try skin(try clips()))
        defer { view.removeFromSuperview(); window.orderOut(nil) }
        var time: TimeInterval = 10
        var isPressed = true
        var clicks = 0
        view.interactionClock = { time }
        view.isMouseButtonDown = { isPressed }
        view.onClick = { clicks += 1 }
        view.dragWindow = { _, _ in
            time += 1
            view.advanceInteraction()
            XCTAssertEqual(view.interaction.clip, .held)
            isPressed = false
        }

        view.mouseDown(with: try event(.leftMouseDown))
        view.mouseDragged(with: try event(.leftMouseDragged, x: 50))
        XCTAssertEqual(view.interaction.clip, .drop)
        time += 0.5
        view.mouseUp(with: try event(.leftMouseUp, x: 50))
        XCTAssertEqual(clicks, 0)
        time += 0.5
        view.advanceInteraction()
        XCTAssertNil(view.interaction.clip, "mouseUp 晚到不能讓放下重播")
    }

    /// 靠近的反應不能吃掉原本的「點一下展開」
    func testClickStillExpandsWhileReacting() throws {
        let (window, view) = host(try skin(try clips()))
        defer { view.removeFromSuperview(); window.orderOut(nil) }
        var clicks = 0
        view.onClick = { clicks += 1 }
        view.mouseEntered(with: try event(.mouseEntered))
        view.mouseDown(with: try event(.leftMouseDown))
        view.mouseUp(with: try event(.leftMouseUp))
        XCTAssertEqual(clicks, 1)
    }

    /// 沒有互動圖的皮膚（內建的小方、舊的自製皮膚）行為完全不變
    func testSkinsWithoutInteractionsIgnoreThePointer() throws {
        let (window, view) = host(CharacterAnimation.builtinSkin)
        defer { view.removeFromSuperview(); window.orderOut(nil) }
        var drags = 0
        view.dragWindow = { _, _ in drags += 1 }
        view.mouseEntered(with: try event(.mouseEntered))
        view.mouseMoved(with: try event(.mouseMoved))
        XCTAssertNil(view.interaction.clip)
        view.mouseDown(with: try event(.leftMouseDown))
        view.mouseDragged(with: try event(.leftMouseDragged, x: 50))
        XCTAssertEqual(drags, 1, "拖曳本身要照常運作")
        XCTAssertNil(view.interaction.clip)
    }

    func testHidingOrRemovingCancelsTheReaction() throws {
        let (window, view) = host(try skin(try clips()))
        defer { window.orderOut(nil) }
        view.mouseEntered(with: try event(.mouseEntered))
        view.isAnimating = false
        XCTAssertNil(view.interaction.clip)
        view.mouseEntered(with: try event(.mouseEntered))
        XCTAssertNil(view.interaction.clip, "動畫停用時不該有反應")

        view.isAnimating = true
        view.mouseEntered(with: try event(.mouseEntered))
        XCTAssertEqual(view.interaction.clip, .approach)
        view.removeFromSuperview()
        XCTAssertNil(view.interaction.clip)
        XCTAssertFalse(view.hasRunningTimer)
    }
}
