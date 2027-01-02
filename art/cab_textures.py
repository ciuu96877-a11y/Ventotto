"""Draw what the driver's cab is covered with: varnished wood, and everything printed - dials, plates and papers.

Run from the repository root on Windows (the letters come from its fonts; needs numpy, scipy and Pillow), then let
Godot import the files:
    python art/cab_textures.py outputs/Ventotto [wood] [print]

  assets/surfaces/cab_wood.png    eight boards one above another, 1.2 m long and 10 cm wide, each sawn from the log in its
                                  own way. Red: how light the wood is, green: open pores, blue: slope across the grain
  assets/surfaces/cab_print.png   all that is printed, on one sheet
  assets/import/cab_print.json    where on the sheet each thing is: [left, top, width, height] in parts of the sheet
"""
import json
import re
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont
from scipy.ndimage import gaussian_filter, gaussian_filter1d

GAME = Path(sys.argv[1])
SURFACES = GAME / 'assets/surfaces'
WANTED = sys.argv[2:] or ['wood', 'print']


def smooth(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


# --- wood

def streaks(rng, h, w, along, across):
    """Noise drawn out along the grain, mean 0 and deviation 1; repeats along the board."""
    a = gaussian_filter1d(rng.standard_normal((h, w)), along, axis=1, mode='wrap')
    a = gaussian_filter1d(a, across, axis=0, mode='reflect')
    return (a - a.mean()) / a.std()


def wave(rng, n, terms, fall):
    """A smooth line that ends where it began."""
    t = np.arange(n) / n * 2 * np.pi
    return sum(np.sin(t * k + rng.uniform(0, 7)) * rng.normal(0, 1) / k ** fall for k in range(1, terms + 1))


def board(rng, w, h, heart, depth, ring):
    """One board. `heart`: how far to the side the middle of the log lies, `depth`: how far below the face, in metres."""
    fine = 4  # Rings are thinner than a texel: work finer and average.
    hh = h * fine
    v = ((np.arange(hh) + .5) / hh - .5)[:, None] * .130
    under = depth * (1 + .30 * wave(rng, w, 4, 1.1))[None, :]
    bend = (.006 * wave(rng, w, 3, 1.4))[None, :]
    r = np.hypot(v - heart - bend, under)
    r = r + .0011 * streaks(rng, hh, w, 130, 14 * fine) + .00035 * streaks(rng, hh, w, 60, 4 * fine)
    years = r / ring
    years = years + .8 * np.interp(years, np.linspace(years.min(), years.max() + 1e-6, 40), gaussian_filter1d(rng.normal(0, 1, 40), 1.2))
    number = np.floor(years).astype(int)
    number -= number.min()
    strength = rng.uniform(.45, 1.0, number.max() + 2)[number]
    part = years - np.floor(years)
    late = smooth(.30, .93, part) * (1 - smooth(.95, 1.0, part)) * strength
    fibre = .6 * streaks(rng, hh, w, 110, .45 * fine) + .4 * streaks(rng, hh, w, 30, .3 * fine)
    dash = streaks(rng, hh, w, 10, .22 * fine)
    pore = smooth(1.25, 2.5, dash + .55 * (1 - late) - .35)
    drift = streaks(rng, hh, w, 220, 22 * fine)
    tone = .80 - .40 * late + .050 * fibre - .30 * pore + .045 * drift
    height = .6 * (1 - pore) + .25 * late + .03 * fibre
    take = lambda a: a.reshape(h, fine, w).mean(1)
    return take(tone), take(pore), take(height)


def wood():
    w, h, boards = 2048, 1024, 8
    rng = np.random.default_rng(1928)
    each = h // boards
    # Mostly flat-sawn boards with arches, some sawn towards the heart, where the lines run straight.
    cuts = [(.004, .026, .0046), (.060, .050, .0042), (-.010, .034, .0052), (.105, .030, .0038),
            (.018, .022, .0050), (-.075, .060, .0044), (-.022, .040, .0056), (.130, .070, .0036)]
    tone, pore, height = (np.concatenate(part) for part in zip(*(board(rng, w, each, *cut) for cut in cuts)))
    slope = np.gradient(height, axis=0) * 1.1
    picture = np.stack([np.clip(tone, 0, 1), np.clip(pore, 0, 1), np.clip(.5 + slope, 0, 1)], -1)
    Image.fromarray((picture * 255 + .5).astype(np.uint8)).save(SURFACES / 'cab_wood.png', optimize=True)
    print('wood  light %.2f +- %.2f' % (tone.mean(), tone.std()))


# --- print

SHEET = (2048, 1024)
FINE = 2  # Drawn twice as large and made smaller, so that letters get soft edges.
FONTS = Path('C:/Windows/Fonts')
INK = (34, 31, 28)
CREAM = (236, 225, 197)
places = {}
sheet = Image.new('RGB', (SHEET[0] * FINE, SHEET[1] * FINE), (0, 0, 0))


def font(name, size, weight=None):
    f = ImageFont.truetype(str(FONTS / name), int(round(size * FINE)))
    if weight: f.set_variation_by_name(weight)
    return f


def din(size, weight='SemiBold'):
    return font('bahnschrift.ttf', size, weight)


def place(name, x, y, w, h):
    """A piece of the sheet to draw on; `put` lays it down."""
    places[name] = [x / SHEET[0], y / SHEET[1], w / SHEET[0], h / SHEET[1]]
    piece = Image.new('RGB', (w * FINE, h * FINE))
    return piece, ImageDraw.Draw(piece), (x, y)


def put(piece, at):
    sheet.paste(piece, (at[0] * FINE, at[1] * FINE))


def write(draw, x, y, words, f, ink=INK, anchor='mm', spread=0.0):
    """Text around a point given in texels of the sheet; `spread` puts air between the letters."""
    if not spread:
        draw.text((x * FINE, y * FINE), words, font=f, fill=ink, anchor=anchor)
        return
    widths = [draw.textlength(c, font=f) + spread * FINE for c in words]
    at = x * FINE - (sum(widths) - spread * FINE) / 2
    for c, wide in zip(words, widths):
        draw.text((at, y * FINE), c, font=f, fill=ink, anchor='lm')
        at += wide


def aged(piece, seed, stains=.05, yellow=.06, rim=None):
    """Years of sun and dust on paper or enamel. `rim`: darker towards the edge of a round thing."""
    a = np.asarray(piece).astype(float) / 255
    h, w = a.shape[:2]
    rng = np.random.default_rng(seed)
    cloud = gaussian_filter(rng.standard_normal((h, w)), 40 * FINE); cloud /= np.abs(cloud).max()
    small = gaussian_filter(rng.standard_normal((h, w)), 2.2 * FINE); small /= small.std()
    dirt = stains * (.6 * cloud + .5 * smooth(1.6, 3.2, small))
    a = a * (1 - np.clip(dirt, -.03, .5)[..., None] * np.array([.8, 1.0, 1.35]))
    a = a * (1 - yellow * (.5 + .5 * cloud)[..., None] * np.array([.15, .45, 1.3]))
    if rim:
        y, x = np.mgrid[0:h, 0:w]
        r = np.hypot(x / w - .5, y / h - .5) * 2
        a = a * (1 - rim * smooth(.72, 1.0, r))[..., None]
    return Image.fromarray((np.clip(a, 0, 1) * 255 + .5).astype(np.uint8))


def around(c, r, turn):
    """A point at `r` from the middle, `turn` radians clockwise from straight up."""
    return c + r * np.sin(turn), c - r * np.cos(turn)


def mark(draw, c, turn, inner, outer, width, ink=INK):
    (x0, y0), (x1, y1) = around(c, inner, turn), around(c, outer, turn)
    draw.line([x0 * FINE, y0 * FINE, x1 * FINE, y1 * FINE], fill=ink, width=max(1, int(round(width * FINE))))


def dial(name, at, top, big, small, unit, caption, red_from=None):
    """An instrument: the needle turns 2.17 radians to either side, as cab.gd moves it."""
    size = 512
    piece, draw, where = place(name, at, 0, size, size)
    c = size / 2
    draw.rectangle([0, 0, size * FINE, size * FINE], fill=CREAM)
    turn = lambda v: -2.17 + 4.34 * v / top
    if red_from is not None:
        box = [(c - 224) * FINE, (c - 224) * FINE, (c + 224) * FINE, (c + 224) * FINE]
        draw.arc(box, np.degrees(turn(red_from)) - 90, np.degrees(turn(top)) - 90, fill=(178, 44, 34), width=14 * FINE)
    edge = [(c - 229) * FINE, (c - 229) * FINE, (c + 229) * FINE, (c + 229) * FINE]
    draw.arc(edge, np.degrees(-2.17) - 90, np.degrees(2.17) - 90, fill=INK, width=int(3.2 * FINE))
    steps = int(round(top / small))
    for i in range(steps + 1):
        v = i * small
        main = abs(v / big - round(v / big)) < 1e-6
        half = not main and abs(v / (big / 2) - round(v / (big / 2))) < 1e-6
        mark(draw, c, turn(v), 186 if main else 198 if half else 206, 229, 7.5 if main else 4.2 if half else 2.6)
        if main: write(draw, *around(c, 150, turn(v)), '%g' % v, din(46, 'SemiBold Condensed'))
    write(draw, c, c + 78, unit, din(30), spread=2)
    write(draw, c, c + 196, caption, din(17, 'SemiBold Condensed'), spread=1.5)
    put(aged(piece, at + 5, .07, .09, .30), where)


def clock(at):
    size = 512
    piece, draw, where = place('clock', at, 0, size, size)
    c = size / 2
    draw.rectangle([0, 0, size * FINE, size * FINE], fill=CREAM)
    for i in range(60):
        turn = i / 60 * 2 * np.pi
        mark(draw, c, turn, 208 if i % 5 == 0 else 219, 231, 8 if i % 5 == 0 else 2.8)
    for hour in range(1, 13):
        write(draw, *around(c, 172, hour / 12 * 2 * np.pi), str(hour), din(54, 'SemiBold Condensed'))
    write(draw, c, c - 78, 'ЛЬВІВ', din(23), spread=4)
    write(draw, c, c + 84, 'ТРАМВАЙНЕ ДЕПО', din(15, 'SemiBold Condensed'), spread=2)
    put(aged(piece, 77, .07, .10, .30), where)


def ring(name, x, y, size, count, turn_of, words, radius):
    """An enamelled ring under a handle: the numbers stand where the handle points, upright for the driver."""
    piece, draw, where = place(name, x, y, size, size)
    c = size / 2
    draw.rectangle([0, 0, size * FINE, size * FINE], fill=CREAM)
    for r, wide in ((.495, 3.0), (.475, 1.2)):
        draw.ellipse([(c - r * size) * FINE, (c - r * size) * FINE, (c + r * size) * FINE, (c + r * size) * FINE], outline=INK, width=int(wide * FINE))
    for i in range(count):
        turn = turn_of(i)
        mark(draw, c, turn, size * .425, size * .470, size * .016)
        write(draw, *around(c, size * radius, turn), str(i), din(size * .092), (172, 40, 30) if i == 0 else INK)
    f = din(size * .055)
    for i, letter in enumerate(words):  # Along the far side of the ring.
        turn = (i - (len(words) - 1) / 2) * .155
        px, py = around(c, size * .405, turn)
        glyph = Image.new('L', (int(size * .12 * FINE),) * 2, 0)
        ImageDraw.Draw(glyph).text((glyph.width / 2, glyph.height / 2), letter, font=f, fill=255, anchor='mm')
        glyph = glyph.rotate(-np.degrees(turn), Image.BICUBIC)
        piece.paste(INK, (int(px * FINE - glyph.width / 2), int(py * FINE - glyph.height / 2)), glyph)
    put(aged(piece, x + y, .10, .10), where)


def plate(name, x, y, w, h, ground, ink, lines, border=None, screws=False, seed=1, stains=.10):
    """A plate or a label. Lines: words, size, height of their middle, air between the letters."""
    piece, draw, where = place(name, x, y, w, h)
    draw.rectangle([0, 0, w * FINE, h * FINE], fill=ground)
    if border:
        gap, wide = border
        draw.rounded_rectangle([gap * FINE, gap * FINE, (w - gap) * FINE, (h - gap) * FINE], radius=gap * 1.5 * FINE, outline=ink, width=int(wide * FINE))
    for words, size, middle, spread in lines:
        f = din(size, 'SemiBold Condensed')
        write(draw, w / 2, middle, words, f, ink, spread=spread)
    if screws:
        for sx in (h * .5, w - h * .5):
            r = h * .11
            draw.ellipse([(sx - r) * FINE, (h / 2 - r) * FINE, (sx + r) * FINE, (h / 2 + r) * FINE], fill=tuple(int(v * .45) for v in ground))
    put(aged(piece, seed, stains, .05), where)


def by_the_clock(seconds):
    """What the clock on the panel shows so long after the beginning of the run; cab.gd starts it at the same hour."""
    minutes = 8 * 60 + -(-seconds // 60)
    return '%d:%02d' % (minutes // 60, minutes % 60)


def timetable(x, y, w, h):
    """The sheet on the clipboard, typed: when to be where. Stops and planned times are read from the game itself."""
    route = (GAME / 'route.gd').read_text(encoding='utf-8')
    plan = [int(v) for v in re.search(r'const PLAN := \[([^\]]+)\]', (GAME / 'timetable.gd').read_text(encoding='utf-8')).group(1).split(',')]
    names = re.findall(r'"([^"]+)"', re.search(r'const NAMES := \[([^\]]+)\]', route).group(1))
    piece, draw, where = place('timetable', x, y, w, h)
    draw.rectangle([0, 0, w * FINE, h * FINE], fill=(240, 233, 214))
    write(draw, w / 2, 34, 'РОЗКЛАД РУХУ', font('courbd.ttf', 27), spread=1)
    write(draw, w / 2, 62, 'маршрут Т01 · вагон 1565', font('cour.ttf', 16))
    left, right, top, row = 22, w - 22, 92, 36
    for line in range(len(names) + 2):
        ly = top + row * line
        draw.line([left * FINE, ly * FINE, right * FINE, ly * FINE], fill=(96, 90, 80), width=FINE)
    for lx in (left, right - 66, right):
        draw.line([lx * FINE, top * FINE, lx * FINE, (top + row * (len(names) + 1)) * FINE], fill=(96, 90, 80), width=FINE)
    write(draw, left + 8, top + row / 2, 'Зупинка', font('courbd.ttf', 16), anchor='lm')
    write(draw, right - 33, top + row / 2, 'Час', font('courbd.ttf', 16))
    total = 0
    for i, stop in enumerate(names):
        if i: total += plan[i - 1] + 30  # Half a minute goes by while people get off and on.
        ly = top + row * (i + 1.5)
        write(draw, left + 8, ly, stop, font('cour.ttf', 15.5 if len(stop) < 20 else 13.8), anchor='lm')
        write(draw, right - 8, ly, by_the_clock(total), font('courbd.ttf', 16), anchor='rm')
    write(draw, left, h - 46, 'Гальмуй завчасно. Двері —', font('segoesc.ttf', 17), (44, 62, 120), anchor='lm')
    write(draw, left, h - 22, 'тільки коли вагон стоїть!', font('segoesc.ttf', 17), (44, 62, 120), anchor='lm')
    stain = [(w - 118) * FINE, (h - 104) * FINE, (w - 8) * FINE, (h + 6) * FINE]
    over = Image.new('L', piece.size, 0)
    ImageDraw.Draw(over).ellipse(stain, outline=120, width=5 * FINE)
    over = over.filter(__import__('PIL.ImageFilter', fromlist=['x']).GaussianBlur(1.6 * FINE))
    piece.paste((168, 128, 84), (0, 0), over)  # Where a cup of coffee stood.
    put(aged(piece, 12, .06, .10), where)


def photograph(name, box, sepia, seed):
    """A picture taken in the game itself (art/cab_photo_*.jpg), as an old print."""
    x, y, w, h = box
    picture = Image.open(Path(__file__).parent / ('cab_photo_%s.jpg' % name)).convert('RGB')
    scale = max(w * FINE / picture.width, h * FINE / picture.height)
    picture = picture.resize((int(picture.width * scale + .5), int(picture.height * scale + .5)), Image.LANCZOS)
    left, top = (picture.width - w * FINE) // 2, (picture.height - h * FINE) // 2
    a = np.asarray(picture.crop((left, top, left + w * FINE, top + h * FINE))).astype(float) / 255
    if sepia:
        grey = a @ np.array([.30, .55, .15])
        lo, hi = np.percentile(grey, [1, 99])
        grey = smooth(-.12, 1.1, np.clip((grey - lo) / (hi - lo), 0, 1))
        rng = np.random.default_rng(seed)
        grey = np.clip(grey + .035 * gaussian_filter(rng.standard_normal(grey.shape), .8 * FINE) * 2, 0, 1)
        a = np.array([.145, .105, .070]) * (1 - grey[..., None]) + np.array([.93, .86, .72]) * grey[..., None]
    return Image.fromarray((np.clip(a, 0, 1) * 255 + .5).astype(np.uint8))


def calendar(x, y, w, h):
    piece, draw, where = place('calendar', x, y, w, h)
    draw.rectangle([0, 0, w * FINE, h * FINE], fill=(243, 238, 224))
    piece.paste(photograph('town', (0, 0, w - 28, 214), False, 3), (14 * FINE, 14 * FINE))
    draw.rectangle([0, 236 * FINE, w * FINE, 276 * FINE], fill=(128, 34, 30))
    write(draw, w / 2, 256, 'ТРАВЕНЬ', font('georgiab.ttf', 27), (246, 236, 214), spread=5)
    column = (w - 36) / 7
    for i, day in enumerate(['пн', 'вт', 'ср', 'чт', 'пт', 'сб', 'нд']):
        write(draw, 18 + column * (i + .5), 295, day, font('georgia.ttf', 17), (150, 40, 32) if i > 4 else (90, 84, 76))
    for day in range(1, 32):
        slot = day + 1  # The first is a Wednesday.
        cx, cy = 18 + column * (slot % 7 + .5), 325 + (slot // 7) * 38
        write(draw, cx, cy, str(day), font('georgiab.ttf', 24), (168, 38, 30) if slot % 7 > 4 else INK)
        if day < 17:  # Crossed out in pencil up to today.
            for a, b in (((-13, 11), (13, -11)),) if day % 3 else (((-13, 11), (13, -11)), ((-12, -10), (12, 11))):
                draw.line([(cx + a[0]) * FINE, (cy + a[1]) * FINE, (cx + b[0]) * FINE, (cy + b[1]) * FINE], fill=(92, 96, 110), width=int(1.7 * FINE))
        if day == 17:
            draw.ellipse([(cx - 18) * FINE, (cy - 16) * FINE, (cx + 18) * FINE, (cy + 17) * FINE], outline=(44, 62, 140), width=int(2.2 * FINE))
    put(aged(piece, 41, .05, .09), where)


def photo(x, y, w, h):
    piece, draw, where = place('photo', x, y, w, h)
    draw.rectangle([0, 0, w * FINE, h * FINE], fill=(238, 228, 206))
    piece.paste(photograph('tram', (0, 0, w - 26, h - 26), True, 5), (13 * FINE, 13 * FINE))
    put(aged(piece, 19, .10, .12), where)


def card(x, y, w, h):
    """What the driver has to do, pasted up in front of them; the same steps as in the first-shift guide."""
    piece, draw, where = place('card', x, y, w, h)
    draw.rectangle([0, 0, w * FINE, h * FINE], fill=(232, 224, 200))
    draw.rectangle([5 * FINE, 5 * FINE, (w - 5) * FINE, (h - 5) * FINE], outline=(120, 40, 32), width=2 * FINE)
    write(draw, w / 2, 22, "ПАМ'ЯТКА ВОДІЄВІ", din(19), (120, 40, 32), spread=1.5)
    for i, words in enumerate(['1. Двері зачинено — живлення увімкнено', '2. Коробка вперед — гальмо на нуль', '3. Тягу додавай плавно, по одному', '4. Перед кривою — скинь і пригальмуй']):
        write(draw, 16, 46 + i * 22, words, din(16, 'SemiBold Condensed'), anchor='lm')
    put(aged(piece, 23, .09, .12), where)


def printed():
    dial('speed', 0, 60, 10, 2, 'КМ/ГОД', 'ШВИДКІСТЬ', 50)
    dial('pressure', 512, 6, 1, .25, 'БАР', 'ТИСК У ГАЛЬМАХ', 5)
    dial('amps', 1024, 400, 100, 20, 'А', 'СТРУМ ДВИГУНА', 320)
    clock(1536)
    # The handles turn about these angles (cab.gd); their knobs hang a little aside, hence the small shares.
    ring('traction', 0, 512, 304, 6, lambda i: np.pi + .78 - .235 * i, 'ТЯГА', .335)
    ring('brake', 0, 816, 208, 5, lambda i: np.pi - .45 + .27 * i, 'ГАЛЬМО', .335)
    timetable(304, 512, 362, 512)
    calendar(666, 512, 362, 512)
    photo(1028, 512, 416, 300)
    brass, black, cream = (176, 138, 74), (30, 31, 32), (232, 226, 208)
    plate('number', 1028, 812, 416, 80, brass, INK, [('ВАГОН 1565', 50, 41, 7)], (7, 2.4), seed=31)
    card(1028, 892, 416, 132)
    plate('attention', 1444, 512, 604, 112, (150, 30, 24), (244, 234, 214), [('УВАГА', 46, 36, 16), ('НЕ ВІДВОЛІКАЙТЕ ВОДІЯ ПІД ЧАС РУХУ', 27, 80, 2)], (7, 2.6), seed=32, stains=.07)
    plate('maker', 1444, 624, 302, 152, brass, INK, [('C.G.E. · MILANO', 33, 38, 2), ('КОНТРОЛЕР К-35', 25, 79, 1.5), ('600 В · № 1565', 25, 113, 1.5)], (8, 2.4), seed=33)
    plate('danger', 1746, 624, 302, 152, (206, 158, 30), INK, [('НЕ ВІДЧИНЯТИ', 32, 42, 2), ('ВИСОКА НАПРУГА', 30, 82, 1), ('600 В', 33, 120, 3)], (8, 3.0), seed=34)
    labels = ['МЕРЕЖА', 'ДВЕРІ', 'ФАРА', 'СКЛООЧИСНИК', 'ДЗВІНОК', 'ПІСОК', 'РУЧНЕ ГАЛЬМО', 'ВОГНЕГАСНИК',
              'ВПЕРЕД', 'НЕЙТРАЛЬ', 'НАЗАД', 'АВТОМАТ', 'СВІТЛО', 'ПОВІТРЯ', 'УВІМКНЕНО', 'ВИМКНЕНО']
    for i, words in enumerate(labels):
        plate('label_' + words.lower().replace(' ', '_'), 1444 + 151 * (i % 4), 776 + 48 * (i // 4), 151, 48, black, cream,
              [(words, min(27, 27 * 9.5 / max(len(words), 9.5)), 24.5, 1.2)], (3.5, 1.3), seed=50 + i, stains=.16)
    # The scale of the radio: 90 to 107 MHz, as radio.gd moves the pointer.
    piece, draw, where = place('scale', 1444, 968, 604, 56)
    draw.rectangle([0, 0, 604 * FINE, 56 * FINE], fill=(238, 206, 140))
    for i in range(90, 108):
        sx = 302 + (i - 98.5) / 17 * 540
        main = i % 2 == 0
        draw.line([sx * FINE, 34 * FINE, sx * FINE, (50 if main else 43) * FINE], fill=(58, 36, 16), width=int((2.6 if main else 1.6) * FINE))
        if i % 4 == 0: write(draw, sx, 18, str(i), din(23, 'SemiBold Condensed'), (58, 36, 16))
    write(draw, 578, 18, 'МГц', din(15, 'SemiBold Condensed'), (58, 36, 16))
    put(aged(piece, 91, .08, .06), where)
    sheet.resize(SHEET, Image.LANCZOS).save(SURFACES / 'cab_print.png', optimize=True)
    (GAME / 'assets/import/cab_print.json').write_text(json.dumps(places, ensure_ascii=False, indent=1), encoding='utf-8')
    print('print', len(places), 'pieces')


if 'wood' in WANTED: wood()
if 'print' in WANTED: printed()
