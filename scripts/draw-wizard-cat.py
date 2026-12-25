#!/usr/bin/env python3
"""畫「巫師帽小貓」皮膚：64×64 像素圖 ＋ skin.json。

用法（需要 Pillow）：
    python3 scripts/draw-wizard-cat.py [輸出資料夾] [--preview 預覽圖.png]

輸出資料夾預設是 App 的皮膚位置：
    ~/Library/Application Support/FloatingAgenda/Skins/wizard-cat

圖全部由這支程式畫出來，要改造型就改這裡再重跑，不要手改 PNG。
"""
import argparse
import json
import math
from pathlib import Path

from PIL import Image, ImageChops, ImageDraw

SIDE = 64
SUPER = 8  # 先放大畫再降回來取門檻，邊緣才會是乾淨的像素階梯

OUTLINE = "#4A2F48"
FUR, FUR_SHADE, FUR_LIGHT = "#FBE3BD", "#E9BE8C", "#FFF5E2"
PATCH = "#E8A25C"
INNER_EAR = "#F4A9A0"
BLUSH, BLUSH_STRONG = "#F7AFA4", "#F58C8C"
INK, WHITE = "#3B2540", "#FFFFFF"
MOUTH = "#D9606B"
HAT, HAT_SHADE, HAT_LIGHT = "#6D50B0", "#523A8C", "#8D70D2"
GOLD, GOLD_LIGHT, GOLD_SHADE = "#FFCF55", "#FFECA6", "#E09A35"
BOOK, BOOK_LIGHT, PAGE, PAGE_LINE = "#3E7BD6", "#75A8F0", "#FFFDF4", "#B9C3DA"
HEART, HEART_LIGHT = "#FF6F91", "#FFC2CF"
SWEAT, SWEAT_LIGHT = "#6CC4F5", "#DDF4FF"
ALERT = "#FF8A2A"
SLEEP = "#AEB9E8"
DUST = "#E6DCCB"


# MARK: - 形狀（座標一律是 64×64 的格子座標，左上角是原點）

def ellipse(cx, cy, rx, ry):
    return lambda d: d.ellipse([(cx - rx) * SUPER, (cy - ry) * SUPER,
                                (cx + rx) * SUPER, (cy + ry) * SUPER], fill=255)


def poly(*points):
    return lambda d: d.polygon([(x * SUPER, y * SUPER) for x, y in points], fill=255)


def curve(points, widths):
    """沿二次貝茲曲線放一串圓，畫尾巴與手腳用"""
    (x0, y0), (x1, y1), (x2, y2) = points
    start, end = widths

    def draw(d):
        for i in range(41):
            t = i / 40
            x = (1 - t) ** 2 * x0 + 2 * (1 - t) * t * x1 + t ** 2 * x2
            y = (1 - t) ** 2 * y0 + 2 * (1 - t) * t * y1 + t ** 2 * y2
            r = start + (end - start) * t
            d.ellipse([(x - r) * SUPER, (y - r) * SUPER,
                       (x + r) * SUPER, (y + r) * SUPER], fill=255)
    return draw


def star(cx, cy, outer):
    points = []
    for i in range(10):
        angle = -math.pi / 2 + i * math.pi / 5
        r = outer if i % 2 == 0 else outer * 0.5
        points.append((cx + r * math.cos(angle), cy + r * math.sin(angle)))
    return poly(*points)


def mask(shapes):
    big = Image.new("L", (SIDE * SUPER, SIDE * SUPER), 0)
    draw = ImageDraw.Draw(big)
    for shape in shapes:
        shape(draw)
    return big.resize((SIDE, SIDE), Image.BOX).point(lambda v: 255 if v >= 128 else 0)


def shifted(m, dx, dy):
    moved = Image.new("L", m.size, 0)
    moved.paste(m, (dx, dy))
    return moved


class Canvas:
    def __init__(self):
        self.image = Image.new("RGBA", (SIDE, SIDE), (0, 0, 0, 0))

    def part(self, shapes, fill, details=(), outline=True):
        """畫一個部位：外框 → 底色 → 細節（細節會被裁在部位裡面）"""
        area = mask(shapes)
        if outline:
            ring = area
            for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                ring = ImageChops.lighter(ring, shifted(area, dx, dy))
            self.image.paste(OUTLINE, (0, 0), ring)
        self.image.paste(fill, (0, 0), area)
        for color, inner in details:
            self.image.paste(color, (0, 0), ImageChops.multiply(area, mask(inner)))

    def dots(self, color, points):
        for x, y in points:
            x, y = round(x), round(y)
            if 0 <= x < SIDE and 0 <= y < SIDE:
                self.image.putpixel((x, y), tuple(bytes.fromhex(color[1:])) + (255,))

    def rows(self, x, y, art, colors):
        """小圖案直接用字元格畫，`.` 是透明"""
        for row, line in enumerate(art):
            for column, key in enumerate(line):
                if key != ".":
                    self.dots(colors[key], [(x + column, y + row)])


# MARK: - 貓的部位。hx/hy 是頭的位移、by 是身體的位移

def draw_tail(c, wag, by=0, droop=False):
    if droop:
        points = [(40, 52 + by), (47 + wag, 56 + by), (45 + wag * 2, 61 + by)]
    else:
        points = [(40, 55 + by), (52, 57 + by), (52 + wag, 44 + by)]
    tip = points[2]
    c.part([curve(points, (2.6, 2.2))], FUR,
           [(PATCH, [ellipse(tip[0], tip[1], 3.6, 4.2)])])


def draw_body(c, by=0, squash=0, stretch=0):
    c.part([ellipse(31.5, 51 + by + stretch / 2, 10.5 + squash, 9 - squash / 2 + stretch / 2)], FUR,
           [(FUR_SHADE, [ellipse(31.5, 45 + by, 11, 4)]),
            (FUR_LIGHT, [ellipse(31.5, 53 + by + stretch / 2, 5.5, 6 + stretch / 2)])])


def draw_sitting_paws(c, by=0, spread=0):
    for sign in (-1, 1):
        x = 31.5 + sign * (6 + spread)
        c.part([ellipse(x, 58.5 + by, 4, 2.6)], FUR_LIGHT)
        c.dots(FUR_SHADE, [(x - 1.5, 59 + by), (x + 0.5, 59 + by)])


def draw_ears(c, hx, hy, down=0):
    for sign in (-1, 1):
        def at(x, y):
            return (31.5 + hx + sign * x, y + hy)
        tip = at(18 + down * 1.4, 14.5 + down * 2.6)
        c.part([poly(at(17.5, 34), tip, at(4, 25))], PATCH if sign > 0 else FUR,
               [(INNER_EAR, [poly(at(15.6, 32), at(16.6 + down * 1.3, 18.5 + down * 2.4), at(7.5, 26))])])


def draw_head(c, hx, hy, squash=0):
    cx, cy = 31.5 + hx, 36 + hy
    c.part([ellipse(cx, cy + squash / 2, 17.5 + squash, 12.5 - squash / 2)], FUR,
           [(FUR_SHADE, [ellipse(cx, cy + 15, 14, 5)]),
            (PATCH, [ellipse(cx + 14, cy - 8, 9, 8)]),
            (FUR_LIGHT, [ellipse(cx, cy + 7, 7, 5)])])


def draw_hat(c, hx, hy, swing=0, tilt=0):
    """帽尖往右彎、垂著一顆星星，跟選單列圖示同一頂帽子"""
    x, y = 31.5 + hx, hy
    tip_x, tip_y = x + 13 + tilt, 7.5 + y
    c.part([poly((x - 11, 25 + y), (x - 5, 13 + y), (x + 1 + tilt / 2, 4.5 + y),
                 (x + 7 + tilt, 2.5 + y), (tip_x, tip_y), (x + 7 + tilt / 2, 9 + y),
                 (x + 9, 16 + y), (x + 11, 25 + y))], HAT,
           [(HAT_SHADE, [poly((x + 3, 26 + y), (x + 4, 12 + y), (tip_x + 1, tip_y + 1),
                              (x + 13, 26 + y))]),
            (HAT_LIGHT, [curve([(x - 7, 19 + y), (x - 4, 11 + y), (x + 2, 6.5 + y)], (0.8, 0.8))]),
            (GOLD, [poly((x - 14, 18 + y), (x + 14, 18 + y), (x + 14, 21 + y), (x - 14, 21 + y))]),
            (GOLD_SHADE, [poly((x + 4, 18 + y), (x + 14, 18 + y), (x + 14, 21 + y), (x + 4, 21 + y))])])
    c.part([ellipse(x, 25 + y, 15.5, 3)], HAT,
           [(HAT_LIGHT, [ellipse(x - 3, 23.4 + y, 11, 1)]),
            (HAT_SHADE, [ellipse(x + 2, 27.6 + y, 14.5, 1.4)])])
    c.dots(GOLD_LIGHT, [(x - 3.5, 14 + y), (x - 4.5, 15 + y), (x - 3.5, 15 + y),
                        (x - 2.5, 15 + y), (x - 3.5, 16 + y)])
    c.dots(GOLD_SHADE, [(tip_x + swing * 0.4, tip_y + 2), (tip_x + swing * 0.7, tip_y + 3)])
    c.part([star(tip_x + swing, tip_y + 7, 3.9)], GOLD,
           [(GOLD_LIGHT, [ellipse(tip_x + swing - 0.8, tip_y + 5.8, 1.3, 1.3)])])


EYES = {
    # 每隻眼睛 5 欄；K 墨色、W 亮點、P 腮紅色反光
    "open": [".KKK.", "KWWKK", "KWKKK", "KKKKK", "KKKPK", ".KKK."],
    "wide": [".KKK.", "KWWKK", "KWWKK", "KKKKK", "KKKWK", "KPPKK", ".KKK."],
    "down": [".....", ".....", ".KKK.", "KWKKK", "KKKKK", ".KKK."],
    "closed": [".....", ".....", ".....", "K...K", ".KKK.", "....."],
    "smile": [".....", ".....", ".KKK.", "K...K", "K...K", "....."],
    "round": [".KKK.", "KWWWK", "KWKWK", "KWWWK", ".KKK.", "....."],
    "squeeze_l": ["KK...", "..KK.", "....K", "..KK.", "KK...", "....."],
    "squeeze_r": ["...KK", ".KK..", "K....", ".KK..", "...KK", "....."],
}
MOUTHS = {
    "cat": ["K..K..K", ".KK.KK."],
    "open": ["K..K..K", ".KKKKK.", ".KMMMK.", "..KKK.."],
    "tiny": ["..KKK.."],
    "wavy": [".KK.KK.", "K..K..K"],
    "oh": ["..KKK..", ".KMMMK.", ".KMMMK.", "..KKK.."],
}


def draw_face(c, hx, hy, eyes="open", mouth="cat", blush=BLUSH, look=0, brows=False):
    x, y = 24 + hx + 7.5, hy
    colors = {"K": INK, "W": WHITE, "P": "#9C6BA8", "M": MOUTH}
    left = "squeeze_l" if eyes == "squeeze" else eyes
    right = "squeeze_r" if eyes == "squeeze" else eyes
    c.rows(math.floor(x - 11 + look), 33 + hy, EYES[left], colors)
    c.rows(math.floor(x + 7 + look), 33 + hy, EYES[right], colors)
    for sign in (-1, 1):
        bx = math.floor(x - 14 if sign < 0 else x + 12)
        c.dots(blush, [(bx + i, 40 + y) for i in range(3)] + [(bx + i, 41 + y) for i in range(3)])
    c.dots(MOUTH, [(math.floor(x) - 0 + i, 39 + y) for i in (-1, 0, 1)] + [(math.floor(x), 40 + y)])
    c.rows(math.floor(x) - 3, 41 + hy, MOUTHS[mouth], colors)
    if brows:
        middle = math.floor(x)
        for sign in (-1, 1):
            c.dots(INK, [(middle + sign * (12 - i), 32 - i // 2 + y) for i in range(6)])


# MARK: - 道具與特效

def draw_book(c, flip=0):
    c.part([poly((18, 48), (31.5, 50), (45, 48), (45, 59), (31.5, 61), (18, 59))], BOOK,
           [(BOOK_LIGHT, [poly((18, 48), (31.5, 50), (31.5, 51.4), (18, 49.4))])])
    c.part([poly((20, 46.5), (31, 48.5), (31, 58.5), (20, 56.5))], PAGE,
           [(PAGE_LINE, [poly((22, y), (29, y + 1.2), (29, y + 2.2), (22, y + 1))]) for y in (49, 52)])
    c.part([poly((32, 48.5), (43, 46.5), (43, 56.5), (32, 58.5))], PAGE,
           [(PAGE_LINE, [poly((34, y + 1.2), (41, y), (41, y + 1), (34, y + 2.2))]) for y in (49, 52)])
    if flip:
        lift = {1: (39, 41), 2: (31.5, 39), 3: (24, 41)}[flip]
        c.part([poly((31, 57), (31, 48), lift, (lift[0] + 1.5, lift[1] + 9))], WHITE)
    for x in (18.5, 44.5):
        c.part([ellipse(x, 54, 2.8, 2.6)], FUR_LIGHT)


def draw_sparkle(c, x, y, size, color=GOLD):
    c.dots(color, [(x, y)])
    for i in range(1, size + 1):
        c.dots(color if i < size else GOLD_LIGHT, [(x + i, y), (x - i, y), (x, y + i), (x, y - i)])


def draw_heart(c, x, y, small=False):
    art = [".H.H.", "HLHHH", "HHHHH", ".HHH.", "..H.."] if small else \
          [".HH.HH.", "HLLHHHH", "HLHHHHH", "HHHHHHH", ".HHHHH.", "..HHH..", "...H..."]
    c.rows(x, y, art, {"H": HEART, "L": HEART_LIGHT})


def draw_sweat(c, x, y):
    c.rows(x, y, ["..S..", ".SSS.", ".SLS.", "SLSSS", "SSSSS", ".SSS."],
           {"S": SWEAT, "L": SWEAT_LIGHT})


def draw_alert(c, x, y):
    c.rows(x, y, ["OOOOO", "OAAAO", "OAAAO", "OAAAO", "OAAAO", "OOAOO", ".OOO.",
                  ".....", ".OOO.", "OAAAO", "OAAAO", ".OOO."], {"O": OUTLINE, "A": ALERT})


def draw_z(c, x, y, size):
    art = {3: ["ZZZ", ".Z.", "ZZZ"], 4: ["ZZZZ", "..Z.", ".Z..", "ZZZZ"],
           5: ["ZZZZZ", "...Z.", "..Z..", ".Z...", "ZZZZZ"]}[size]
    c.rows(x, y, art, {"Z": SLEEP})


# MARK: - 姿勢

def cat(eyes="open", mouth="cat", *, hx=0, hy=0, wag=0, swing=0, ears=0, hat=0, tilt=0,
        look=0, blush=BLUSH, brows=False, squash=0, props=None):
    """坐姿。props 在身體之後、頭之前之後都可能要畫，所以傳函式進來最後畫"""
    c = Canvas()
    draw_tail(c, wag)
    draw_body(c, squash=squash)
    draw_sitting_paws(c, spread=squash)
    draw_ears(c, hx, hy, ears)
    draw_head(c, hx, hy, squash)
    draw_face(c, hx, hy, eyes, mouth, blush, look, brows)
    draw_hat(c, hx, hy + hat, swing, tilt)
    if props:
        props(c)
    return c.image


def held_cat(swing, eyes="wide", stretch=2, hat=-1):
    """被拎起來：身體拉長、四肢懸空、帽子浮起來"""
    c = Canvas()
    draw_tail(c, swing, by=-6, droop=True)
    for sign in (-1, 1):
        x = 31.5 + sign * 5
        c.part([curve([(x, 50), (x + swing * 0.4, 54), (x + swing, 58)], (3, 2.8))], FUR,
               [(FUR_LIGHT, [ellipse(x + swing, 60, 4, 3.2)])])
    draw_body(c, by=-8, squash=-2, stretch=stretch)
    for sign in (-1, 1):
        x = 31.5 + sign * 9
        c.part([curve([(x, 44), (x + sign * 4, 46), (x + sign * 5 + swing * 0.6, 50)], (2.6, 2.7))],
               FUR_LIGHT)
    draw_ears(c, 0, -1, 1)
    draw_head(c, 0, -1)
    draw_face(c, 0, -1, eyes, "oh")
    draw_hat(c, 0, hat, -swing)
    return c.image


def wave(paw_dx):
    def props(c):
        c.part([curve([(43, 51), (49, 48), (50 + paw_dx, 42)], (2.6, 3))], FUR_LIGHT)
        c.dots(INNER_EAR, [(49 + paw_dx, 41), (51 + paw_dx, 41), (50 + paw_dx, 43)])
    return props


def happy(i):
    wag, swing = [-3, -1, 1, 3, 1][i % 5], [-1, 0, 1, 1, 0][i % 5]

    def props(c):
        draw_sparkle(c, 8, 22 - i % 5, 1 + (i % 3 == 0))
        draw_sparkle(c, 56, 33 + i % 4, 1 + (i % 3 == 1))
    return cat("closed" if i == 7 else "open", "open", wag=wag, swing=swing, props=props)


def busy(i):
    # 眼睛跟著字左右掃，掃完翻一頁
    look = [-1, -1, 0, 1, 1, 1, 0, 0, -1, -1][i]
    flip = {5: 1, 6: 2, 7: 3}.get(i, 0)
    return cat("closed" if i == 6 else "down", "tiny", hy=-1, look=look, wag=[0, 1][i // 5],
               swing=[0, 1, 0, -1][i % 4], props=lambda c: draw_book(c, flip))


def worried(i):
    def props(c):
        draw_sweat(c, 7, 27 + i % 5)
        if i % 5 != 4:
            draw_alert(c, 55, 25 - i % 2)
    return cat("closed" if i == 7 else "open", "wavy", ears=2, hat=-1, brows=True,
               look=[0, 0, -1, -1, 0, 0, 1, 1, 0, 0][i], wag=-2, swing=[0, 1][i % 2], props=props)


def sleepy(i):
    rise = [0, 1, 1, 0][i]

    def props(c):
        draw_z(c, 50, 30 - i, 3)
        draw_z(c, 54, 22 - i, 4)
        if i > 0:
            draw_z(c, 57, 13 - i, 5)
    return cat("closed", "tiny", hy=2 + rise, hat=1, ears=1, wag=-4, props=props)


def approach(i):
    return cat("wide", "open", hy=[0, -1, 0, -1][i], wag=[0, 2, 3, 1][i], swing=[0, 1, 0, -1][i],
               props=wave([-1, 2, -1, 2][i]))


def attentive(i):
    return cat("wide", "cat", hx=[0, 1, 0, -1][i], hy=-1, wag=[-3, 0, 3, 0][i],
               swing=[-1, 0, 1, 0][i])


def pet(i):
    press = [1, 2, 1, 2, 1, 2, 1, 0][i]

    def props(c):
        for start, x, small in ((0, 4, False), (2, 54, True), (4, 7, True)):
            age = i - start
            if 0 <= age < 5:
                draw_heart(c, x + (age % 2), 32 - age * 4, small)
    return cat("smile", "cat", hx=[-1, 0, 1, 0][i % 4], hy=press, hat=0, wag=[-3, 0, 3, 0][i % 4],
               swing=[-1, 0, 1, 0][i % 4], blush=BLUSH_STRONG, props=props)


def lift(i):
    return held_cat(0, eyes="round", stretch=[0, 2][i], hat=[0, -1][i])


def held(i):
    return held_cat([-3, 0, 3, 0][i], hat=[-1, 0, -1, 0][i])


def drop(i):
    squash = [3, 2, 1, 0][i]

    def props(c):
        if i < 3:
            for sign in (-1, 1):
                x = 31.5 + sign * (19 + i * 3)
                c.part([ellipse(x, 59 - i, 3 - i * 0.7, 2.2 - i * 0.5)], DUST, outline=False)
    return cat("squeeze" if i < 3 else "open", "wavy" if i < 2 else "cat",
               hy=[4, 3, 1, 0][i], hat=[-4, -1, 1, 0][i], squash=squash, wag=[4, 2, 0, 0][i],
               props=props)


# 心情一律 10 格（睡著 4 格）：App 沒有「每種心情各一張眨眼格」的概念，
# 眨眼直接畫進第 7 格，道具才不會在眨眼時消失
MOODS = {"happy": (happy, 10), "busy": (busy, 10), "worried": (worried, 10), "sleepy": (sleepy, 4)}
INTERACTIONS = {  # 名稱: (畫法, 格數, fps)
    "approach": (approach, 4, 6),
    "attentive": (attentive, 4, 4),
    "pet": (pet, 8, 5),
    "lift": (lift, 2, 8),
    "held": (held, 4, 5),
    "drop": (drop, 4, 8),
}


def build():
    frames = {}
    manifest = {"formatVersion": 1, "name": "巫師帽小貓", "pixelSize": SIDE, "fps": 4,
                "frames": {}, "interactions": {}}
    for name, (pose, count) in MOODS.items():
        files = [f"{name}-{i}.png" for i in range(count)]
        frames.update({file: pose(i) for i, file in enumerate(files)})
        manifest["frames"][name] = files
    for name, (pose, count, fps) in INTERACTIONS.items():
        files = [f"{name}-{i}.png" for i in range(count)]
        frames.update({file: pose(i) for i, file in enumerate(files)})
        manifest["interactions"][name] = {"fps": fps, "frames": files}
    return manifest, frames


def save_preview(frames, path, zoom=3):
    """每個動作一列，左半淺色底、右半深色底，檢查兩種桌面都看得清楚"""
    names = list(MOODS) + list(INTERACTIONS)
    columns, cell = 10, SIDE * zoom
    sheet = Image.new("RGB", (cell * columns, cell * len(names)), "#E9EDF3")
    ImageDraw.Draw(sheet).rectangle([cell * 5, 0, sheet.width, sheet.height], fill="#1E2430")
    for row, name in enumerate(names):
        count = (MOODS.get(name) or INTERACTIONS[name])[1]
        for column in range(columns):
            image = frames[f"{name}-{column % count}.png"].resize((cell, cell), Image.NEAREST)
            sheet.paste(image, (column * cell, row * cell), image)
    sheet.save(path)


def main():
    default = Path.home() / "Library/Application Support/FloatingAgenda/Skins/wizard-cat"
    parser = argparse.ArgumentParser(description="畫巫師帽小貓皮膚")
    parser.add_argument("output", nargs="?", type=Path, default=default)
    parser.add_argument("--preview", type=Path, help="另存一張所有動作的對照圖")
    arguments = parser.parse_args()

    manifest, frames = build()
    arguments.output.mkdir(parents=True, exist_ok=True)
    for file, image in frames.items():
        image.save(arguments.output / file)
    (arguments.output / "skin.json").write_text(
        json.dumps(manifest, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    if arguments.preview:
        save_preview(frames, arguments.preview)
    print(f"✅ {len(frames)} 張圖 → {arguments.output}")


if __name__ == "__main__":
    main()
