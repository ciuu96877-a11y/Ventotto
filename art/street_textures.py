"""Draw the surfaces of the street and of the old tram: every picture is computed here from noise and geometry.

Run from the repository root (needs numpy, scipy and Pillow), then let Godot import the files:
    python art/street_textures.py outputs/Ventotto/assets/surfaces [name ...]

Each surface is a pair that repeats without seams:
  <name>.jpg         its colour, light on average: the game multiplies it by the colour of the thing
  <name>_relief.png  red and green: slope to the right and down (0.5 is level), blue: height
"""
import sys
from pathlib import Path

import numpy as np
from PIL import Image
from scipy.ndimage import distance_transform_edt, gaussian_filter, map_coordinates

OUT = Path(sys.argv[1])
SIZE = 1024
RNG = np.random.default_rng(1565)


def noise(scale, slope=1.0, size=SIZE, stretch=(1.0, 1.0), rng=None):
    """Smooth periodic noise, mean 0 and deviation 1. `scale`: size of the largest lumps as a part of the picture."""
    rng = rng or RNG
    f = np.fft.fftfreq(size) * size
    fy, fx = np.meshgrid(f * stretch[0], f * stretch[1], indexing='ij')
    r = np.hypot(fx, fy)
    low = 1.0 / scale
    gain = np.where(r > 0, np.exp(-(low / np.maximum(r, 1e-6)) ** 2) / np.maximum(r, low) ** (1.0 + slope), 0)
    field = np.fft.ifft2(np.fft.fft2(rng.standard_normal((size, size))) * gain).real
    return (field - field.mean()) / field.std()


def blur(a, sigma):
    return gaussian_filter(a, sigma, mode='wrap')


def smooth(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def warp(a, dx, dy):
    y, x = np.mgrid[0:SIZE, 0:SIZE].astype(float)
    return map_coordinates(a, [y + dy, x + dx], order=1, mode='grid-wrap')


def edge_distance(labels):
    """Texels to the nearest border between differently numbered areas, across the seams too."""
    wide = np.pad(labels, 64, mode='wrap')
    same = np.ones_like(wide, bool)
    for axis in (0, 1):
        for step in (1, -1):
            same &= wide == np.roll(wide, step, axis)
    return distance_transform_edt(same)[64:-64, 64:-64]


def cells(count, rng=None, squash=1.0):
    """Periodic Voronoi cells: number of the nearest point, distance to it and to the border of the cell (in texels)."""
    from scipy.spatial import cKDTree
    rng = rng or RNG
    points = rng.random((count, 2)) * SIZE
    tiled = np.concatenate([points + [i * SIZE, j * SIZE] for i in (-1, 0, 1) for j in (-1, 0, 1)])
    y, x = np.mgrid[0:SIZE, 0:SIZE]
    at = np.stack([y.ravel(), x.ravel()], 1)
    scale = np.array([1.0, squash])
    d, i = cKDTree(tiled * scale).query(at * scale, k=2, workers=-1)
    return (i[:, 0] % count).reshape(SIZE, SIZE), d[:, 0].reshape(SIZE, SIZE), ((d[:, 1] - d[:, 0]) * .5).reshape(SIZE, SIZE)


def save(name, colour, height, depth, span):
    """`height` 0..1 stands for `depth` metres, the picture for `span` metres."""
    OUT.mkdir(parents=True, exist_ok=True)
    Image.fromarray((np.clip(colour, 0, 1) * 255 + .5).astype(np.uint8)).save(OUT / (name + '.jpg'), quality=90, subsampling=0)
    texel = span / SIZE
    dx = (np.roll(height, -1, 1) - np.roll(height, 1, 1)) * depth / (2 * texel)
    dy = (np.roll(height, -1, 0) - np.roll(height, 1, 0)) * depth / (2 * texel)
    length = np.sqrt(1 + dx * dx + dy * dy)
    relief = np.stack([.5 - .5 * dx / length, .5 - .5 * dy / length, np.clip(height, 0, 1)], -1)
    half = (SIZE // 2, SIZE // 2)  # Nobody gets close enough to tell it from the full size.
    Image.fromarray((relief * 255 + .5).astype(np.uint8)).resize(half, Image.BOX).save(OUT / (name + '_relief.png'), optimize=True)
    print('%-10s colour %s  steepest %.2f' % (name, colour.reshape(-1, 3).mean(0).round(2), np.sqrt((dx ** 2 + dy ** 2).max())))


def tinted(light, hue, amount):
    """Grey `light` with a slow drift between a warm and a cold shade."""
    warm, cold = np.array([1.05, 1.0, .93]), np.array([.95, 1.0, 1.06])
    mix = np.clip(.5 + hue * amount, 0, 1)[..., None]
    return light[..., None] * (warm * mix + cold * (1 - mix))


def setts():
    """Worn granite setts in rows, two metres across."""
    rows, rng = 14, np.random.default_rng(3)
    y, x = np.mgrid[0:SIZE, 0:SIZE].astype(float)
    bend = noise(.25, 1.2) * 2.4
    yy = (y + bend) % SIZE
    row = np.floor(yy / SIZE * rows).astype(int) % rows
    number = np.zeros((SIZE, SIZE), int)
    total = 0
    for r in range(rows):
        count = rng.integers(10, 13)
        ends = (np.cumsum(rng.uniform(.75, 1.25, count)))
        ends = ends / ends[-1] * SIZE
        shift = rng.uniform(0, SIZE)
        here = row == r
        number[here] = total + np.searchsorted(ends, (x + bend * .7 + shift)[here] % SIZE, side='right')
        total += count
    border = edge_distance(number)
    grain = noise(.02, .2)
    wobble = noise(.03, .6) * 1.6
    gap = 3.2
    top = 1 - np.exp(-np.maximum(border + wobble - gap, 0) / 7.5)
    lift, tilt_x, tilt_y = (rng.uniform(-1, 1, total + 1) for _ in range(3))
    # Every stone sits a little askew and is rounded by a century of wheels.
    cy = np.zeros(total + 1); cx = np.zeros(total + 1)
    ang_y, ang_x = np.exp(2j * np.pi * y / SIZE), np.exp(2j * np.pi * x / SIZE)
    for n in range(total):
        m = number == n
        if m.any(): cy[n], cx[n] = np.angle(ang_y[m].mean()) / (2 * np.pi) * SIZE, np.angle(ang_x[m].mean()) / (2 * np.pi) * SIZE
    oy = (y - cy[number] + SIZE / 2) % SIZE - SIZE / 2
    ox = (x - cx[number] + SIZE / 2) % SIZE - SIZE / 2
    height = top * (.74 + .10 * lift[number] + (tilt_x[number] * ox + tilt_y[number] * oy) / 420) + .030 * grain * top + .02 * noise(.06, .5) * top
    height = np.where(border + wobble > gap, height, .10 + .05 * noise(.02, .3))
    height = blur(np.clip(height, 0, 1), .8)
    tone = rng.normal(0, 1, total + 1)
    hue = rng.normal(0, 1, total + 1)
    light = .80 + .075 * tone[number] + .035 * grain + .03 * noise(.05, .4)
    specks = smooth(1.5, 2.6, noise(.006, -.4))
    light = light - .22 * specks + .10 * smooth(1.6, 2.6, noise(.007, -.4))
    light = light * (.40 + .60 * smooth(gap - 2.5, gap + 5, border + wobble)) * (.90 + .10 * smooth(.2, .8, height))
    colour = tinted(light, hue[number], .55)
    moss = smooth(.6, 1.6, noise(.35, .9)) * (1 - smooth(gap - 1, gap + 5, border + wobble))
    colour = colour * (1 - moss[..., None]) + np.array([.36, .40, .24]) * moss[..., None]
    save('setts', colour, height, .022, 2.0)


def slabs():
    """Concrete pavement slabs, 50 cm, laid in rows with shifted joints; three metres across."""
    rng = np.random.default_rng(8)
    y, x = np.mgrid[0:SIZE, 0:SIZE].astype(float)
    n = 6
    wob = noise(.3, 1.2) * .9
    row = np.floor((y + wob) / SIZE * n).astype(int) % n
    col = np.floor(((x + wob + (row % 2) * SIZE / n / 2) % SIZE) / SIZE * n).astype(int) % n
    number = row * n + col
    border = edge_distance(number)
    chips = np.maximum(noise(.03, .4), 0) * 1.5
    lift, tx, ty, tone, hue = (rng.normal(0, 1, n * n) for _ in range(5))
    ox = ((x + wob + (row % 2) * SIZE / n / 2) % (SIZE / n)) - SIZE / n / 2
    oy = ((y + wob) % (SIZE / n)) - SIZE / n / 2
    sand = noise(.012, .0)
    height = .72 + .05 * lift[number] + (tx[number] * ox + ty[number] * oy) / 2600 + .028 * sand + .02 * noise(.08, .6)
    joint = smooth(1.2, 4.5, border - chips)
    height = blur(height * joint + .12 * (1 - joint), .7)
    light = .84 + .035 * tone[number] + .035 * sand + .030 * noise(.2, .8)
    light -= .10 * smooth(1.2, 2.6, noise(.18, .8))  # Old stains.
    light -= .13 * smooth(1.9, 2.5, noise(.004, -.5))
    cracked, _, edge = cells(26, np.random.default_rng(21))
    hair = (1 - smooth(.3, 1.3, np.abs(edge + noise(.05, .6) * 2))) * np.isin(number, rng.choice(n * n, 7, replace=False))
    light -= .30 * hair
    height -= .18 * hair
    light *= .45 + .55 * joint
    save('slabs', tinted(light, hue[number] * .6 + noise(.4, 1) * .4, .30), height, .010, 3.0)


def asphalt():
    """Old asphalt: fine stones in worn bitumen, here and there a light one; three metres across."""
    a, da, ea = cells(60000, np.random.default_rng(5))
    b, db, eb = cells(140000, np.random.default_rng(6))
    rng = np.random.default_rng(7)
    ta, tb = rng.random(60000), rng.random(140000)
    big = np.where((rng.random(60000) < .42)[a], smooth(.1, 1.3, ea), 0)
    small = smooth(.05, .8, eb) * (rng.random(140000) < .6)[b] * (1 - big)
    worn = np.tanh(noise(.3, 1.0))
    height = .28 + .40 * big * (.5 + .5 * ta[a]) + .24 * small + .05 * noise(.03, .3)
    light = .70 + .17 * big * (ta[a] - .35) + .15 * small * (tb[b] - .45) + .035 * worn + .012 * noise(.02, .2)
    light += .22 * big * (ta[a] > .965)
    light -= .10 * (1 - np.maximum(big, small)) * smooth(-1, 1, noise(.1, .8))
    save('asphalt', tinted(light, (ta[a] - .5) * big, .5), blur(np.clip(height, 0, 1), .55), .0050, 3.0)


def plaster():
    """Lime plaster put on by hand long ago: trowel waves, pits, hairline cracks; four metres across."""
    waves = noise(.16, 1.3, stretch=(1.0, .55))
    fine = noise(.012, .1)
    pits = smooth(2.1, 3.0, noise(.010, -.2))
    number, _, edge = cells(70, np.random.default_rng(12))
    edge = np.abs(edge + noise(.06, .7) * 5)
    hair = (1 - smooth(.3, 1.6, edge)) * smooth(.2, 1.3, noise(.3, 1.0))
    height = .55 + .085 * waves + .050 * fine - .22 * pits - .20 * hair
    light = .90 + .020 * waves + .022 * fine - .10 * pits - .16 * hair + .022 * noise(.45, 1.2)
    save('plaster', tinted(light, noise(.3, 1.0), .05), blur(np.clip(height, 0, 1), .6), .010, 4.0)


def brick():
    """Old brickwork in running bond, as it shows where the plaster has come off; four metres across."""
    rng = np.random.default_rng(31)
    rows, count = 52, 15
    y, x = np.mgrid[0:SIZE, 0:SIZE].astype(float)
    bend = noise(.2, 1.2) * .8
    yy = (y + bend) % SIZE
    row = np.floor(yy / SIZE * rows).astype(int) % rows
    shift = np.where(np.arange(rows) % 2 == 0, 0, .5) + rng.uniform(-.06, .06, rows)
    col = np.floor(((x + bend) / SIZE * count + shift[row]) % count).astype(int)
    number = row * count + col
    border = edge_distance(number) + noise(.02, .4) * .6
    brickish = smooth(1.3, 2.9, border)
    tone, hue, lift = rng.normal(0, 1, rows * count), rng.normal(0, 1, rows * count), rng.normal(0, 1, rows * count)
    grain = noise(.01, .1)
    light = .80 + .10 * tone[number] + .05 * grain
    red = np.stack([light * (.98 + .03 * hue[number]), light * (.60 + .05 * hue[number]), light * (.46 + .05 * hue[number])], -1)
    lime = (.74 + .05 * grain + .04 * noise(.1, .7))[..., None] * np.array([1.0, .95, .86])
    height = np.clip((.66 + .07 * lift[number] + .06 * grain) * brickish + (.30 + .05 * grain) * (1 - brickish), 0, 1)
    save('brick', red * brickish[..., None] + lime * (1 - brickish[..., None]), blur(height, .6), .014, 4.0)


def worn():
    """How paint ages on sheet iron. Not a colour: red is where it flakes first, green dust and run-off,
    blue fine scratches. The relief holds the orange peel of brushed paint. Two metres across."""
    flakes = noise(.05, .45) * .62 + noise(.012, .2) * .34 + noise(.3, 1.0) * .45
    flakes = smooth(-2.6, 2.8, flakes)
    dust = smooth(-2.4, 2.6, noise(.06, .5, stretch=(1.0, .12)) * .75 + noise(.02, .25, stretch=(1.0, .2)) * .55)
    lines = np.zeros((SIZE, SIZE))
    rng = np.random.default_rng(44)
    for _ in range(420):
        length = int(rng.gamma(2.0, 45)) + 12
        angle = rng.normal(0, .35) + (np.pi / 2 if rng.random() < .12 else 0)
        px, py, strength = rng.random() * SIZE, rng.random() * SIZE, rng.uniform(.25, 1.0)
        bend = rng.normal(0, .002)
        t = np.arange(length)
        yy = (py + t * np.sin(angle) + bend * t * t) % SIZE
        xx = (px + t * np.cos(angle)) % SIZE
        fade = strength * np.sin(np.pi * (t + .5) / length) ** .5
        np.maximum.at(lines, (yy.astype(int) % SIZE, xx.astype(int) % SIZE), fade)
    lines = np.clip(blur(lines, .55) * 2.1, 0, 1)
    brushed = noise(.012, .3, stretch=(1.0, .45)) * .5 + noise(.05, .8) * .5
    save('worn', np.stack([flakes, dust, lines], -1), np.clip(.5 + .12 * brushed, 0, 1), .0012, 2.0)


def clouds():
    """Four independent periodic noises for the shaders: clouds, stains and puddles. Saved without loss."""
    layers = [noise(.5, .9, 512), noise(.25, .55, 512), noise(.08, .5, 512), noise(.5, 1.5, 512)]
    data = np.stack([np.clip(.5 + .2 * a, 0, 1) for a in layers], -1)
    OUT.mkdir(parents=True, exist_ok=True)
    Image.fromarray((data * 255 + .5).astype(np.uint8), 'RGBA').save(OUT / 'noise.png', optimize=True)
    print('noise', data.reshape(-1, 4).mean(0).round(2), data.reshape(-1, 4).std(0).round(2))


def stack(name, tiles):
    """Put tiles one under another: Godot imports the strip as a texture array."""
    for kind in ('.jpg', '_relief.png'):
        sheets = [np.asarray(Image.open(OUT / (tile + kind)).convert('RGB')) for tile in tiles]
        strip = Image.fromarray(np.concatenate(sheets))
        if kind == '.jpg': strip.save(OUT / (name + '.jpg'), quality=90, subsampling=0)
        else: strip.save(OUT / (name + '_relief.png'), optimize=True)
        for tile in tiles: (OUT / (tile + kind)).unlink()
    print(name, 'layers:', *tiles)


SURFACES = {f.__name__: f for f in (asphalt, setts, slabs, plaster, brick, worn, clouds)}

if __name__ == '__main__':
    for name in sys.argv[2:] or SURFACES:
        RNG = np.random.default_rng(1565)
        SURFACES[name]()
    if not sys.argv[2:]: stack('street', ['asphalt', 'setts', 'slabs', 'plaster', 'brick'])
