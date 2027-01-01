"""Synthesise the eight tracks of the tram radio. Everything is generated here from notes and noise.

Run from the repository root (needs numpy, scipy and ffmpeg), then let Godot import the files:
    python art/radio_music.py outputs/Ventotto/assets/radio [track ...]

«Щедрик» uses the traditional four-note tune as Leontovych (d. 1921) set it; the other seven are original.
"""
import subprocess
import sys
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

import numpy as np
from scipy.io import wavfile
from scipy.signal import butter, fftconvolve, sosfilt

SR = 32000
OUT = Path(sys.argv[1])
NAMES = {'C': 0, 'C#': 1, 'Db': 1, 'D': 2, 'D#': 3, 'Eb': 3, 'E': 4, 'F': 5, 'F#': 6, 'Gb': 6, 'G': 7, 'G#': 8,
         'Ab': 8, 'A': 9, 'A#': 10, 'Bb': 10, 'B': 11}


def hz(note):
    return 440.0 * 2 ** ((NAMES[note[:-1]] + 12 * (int(note[-1]) + 1) - 69) / 12)


def times(seconds):
    return np.arange(int(seconds * SR)) / SR


def edges(sig, attack, release):
    a, r = max(1, int(attack * SR)), max(1, int(release * SR))
    sig = sig.copy()
    sig[:a] *= np.linspace(0, 1, a)[:len(sig)]
    sig[-r:] *= np.linspace(1, 0, r)[-len(sig):]
    return sig


def struck(f, dur, decay=1.2, bright=1.0, stretch=.0004, partials=14):
    """A string or bar that is hit and rings: upper partials are weaker and die sooner."""
    t = times(dur)
    out = np.zeros_like(t)
    for k in range(1, partials + 1):
        fk = f * k * np.sqrt(1 + stretch * k * k)
        if fk > SR * .45:
            break
        out += np.exp(-t * (1 + .55 * (k - 1)) / decay) * np.sin(2 * np.pi * fk * t + k) / k ** (1.9 - .8 * bright)
    return edges(out, .003, .04)


def bell(f, dur):
    t = times(dur)
    out = sum(a * np.exp(-t / d) * np.sin(2 * np.pi * f * r * t)
              for r, a, d in [(1, 1, 1.1), (2, .55, .8), (2.76, .3, .45), (5.4, .16, .2), (.5, .18, 1.2)])
    return edges(out, .002, .05)


def reeds(f, dur, bright=.9):
    """Accordion: two reeds a few cents apart, with the bellows swelling a little."""
    t = times(dur)
    out = np.zeros_like(t)
    for cents, gain in [(-5, .5), (6, .5)]:
        fd = f * 2 ** (cents / 1200)
        for k in range(1, 13):
            if fd * k > SR * .45:
                break
            out += gain * (1.0 if k % 2 else .7) * np.sin(2 * np.pi * fd * k * t + k * .7) / k ** (1.75 - .5 * bright)
    return edges(out * (1 + .06 * np.sin(2 * np.pi * 5.2 * t)), .03, .06)


def tine(f, dur, decay=1.4):
    """Electric piano by phase modulation."""
    t = times(dur)
    body = np.sin(2 * np.pi * f * t + 1.5 * np.exp(-t / .35) * np.sin(2 * np.pi * f * t))
    return edges(np.exp(-t / decay) * (body + .12 * np.exp(-t / .06) * np.sin(2 * np.pi * f * 7 * t)), .004, .06)


def saws(f, dur, cutoff, spread=9, attack=.01, release=.05):
    t = times(dur)
    out = np.zeros_like(t)
    for i, cents in enumerate((-spread, 0, spread)):
        phase = f * 2 ** (cents / 1200) * t + i * .31
        out += 2 * (phase % 1) - 1
    return edges(sosfilt(butter(2, min(cutoff, SR * .45), fs=SR, output='sos'), out / 3), attack, release)


def bass(f, dur, bright=600):
    t = times(dur)
    return edges(saws(f, dur, bright, 3) * .7 * np.exp(-t / .5) + .8 * np.sin(2 * np.pi * f * t) * np.exp(-t / .9), .004, .04)


RNG = np.random.default_rng(1565)


def noise(dur, low, high):
    return sosfilt(butter(2, [low, min(high, SR * .48)], 'band', fs=SR, output='sos'), RNG.standard_normal(int(dur * SR)))


def kick(deep=48):
    t = times(.32)
    f = deep + 95 * np.exp(-t / .028)
    return edges(np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-t / .11), .001, .03)


def snare(tone=185, length=.2):
    t = times(length)
    return edges(.8 * noise(length, 900, 9000) * np.exp(-t / .06) + .5 * np.sin(2 * np.pi * tone * t) * np.exp(-t / .05), .001, .02)


def hat(length=.05):
    t = times(length)
    return edges(noise(length, 7000, 15000) * np.exp(-t / (length * .4)), .001, .01)


def cymbal(length=.5):
    """A ride cymbal: a ping and a long soft wash."""
    t = times(length)
    ping = sum(np.sin(2 * np.pi * f * t + i) for i, f in enumerate((3170, 4390, 5230, 6870)))
    return edges(.12 * ping * np.exp(-t / .05) + .8 * noise(length, 5000, 13000) * np.exp(-t / (length * .3)), .001, .05)


def brush(length=.3):
    """A wire brush swept over the snare drum."""
    t = times(length)
    return edges(noise(length, 1500, 7000) * np.sin(np.pi * np.minimum(1, t / length)) ** 2, .01, .02)


def blown(f, dur, partials, scoop, depth):
    """A wind instrument: slides up into the note from `scoop` cents below, and its vibrato comes in late."""
    t = times(dur)
    slide = 2 ** (-scoop / 1200 * np.exp(-t / .045))
    phase = 2 * np.pi * f * np.cumsum(slide * (1 + depth * np.clip((t - .16) / .3, 0, 1) * np.sin(2 * np.pi * 5.3 * t))) / SR
    return sum(level * np.sin(phase * k) for k, level in partials if f * k < SR * .45)


def clarinet(f, dur):
    tone = blown(f, dur, [(k, (1.0 if k % 2 else .16) / k ** 1.25) for k in range(1, 14)], 35, .004)
    return edges(tone + .012 * noise(dur, 2000, 8000)[:len(tone)], .022, .05)


def horn(f, dur):
    """A trumpet under a hat: strongest around 750 Hz, with little left above 3 kHz."""
    level = [(k, np.exp(-(np.log2(f * k / 750) / 1.1) ** 2)) for k in range(1, 12)]
    return edges(blown(f, dur, level, 80, .006) * .6, .025, .07)


class Song:
    def __init__(self, seconds):
        self.buses = {name: np.zeros(int((seconds + 3) * SR)) for name in ('main', 'wet', 'pump')}
        self.length = seconds

    def put(self, at, sig, gain=1.0, wet=.25, pump=False):
        i = int(at * SR)
        if i >= len(self.buses['main']):
            return
        for bus, g in (('pump' if pump else 'main', gain), ('wet', gain * wet)):
            room = self.buses[bus][i:i + len(sig)]
            room += sig[:len(room)] * g

    def finish(self, kicks=(), room=1.3):
        if len(kicks):
            duck = np.ones(len(self.buses['pump']))
            dip = 1 - .65 * np.exp(-times(.35) / .11)
            for k in kicks:
                i = int(k * SR)
                part = duck[i:i + len(dip)]
                np.minimum(part, dip[:len(part)], out=part)
            self.buses['pump'] *= duck
        tail = times(room)
        impulse = np.random.default_rng(7).standard_normal(len(tail)) * np.exp(-tail / (room * .28))
        impulse /= np.sqrt((impulse ** 2).sum())
        wet = fftconvolve(self.buses['wet'], impulse)[:len(self.buses['wet'])]
        out = (self.buses['main'] + self.buses['pump'] + .8 * wet)[:int(self.length * SR)]
        # A small speaker in a wooden box: no deep bass, soft top.
        out = sosfilt(butter(2, [95, 9000], 'band', fs=SR, output='sos'), out)
        out *= .16 / np.sqrt((out ** 2).mean())
        out = np.tanh(out * 1.25) / 1.25
        return edges(out, .4, 2.2) * min(1.0, .92 / np.abs(out).max())


def shchedryk():
    beat = .37
    bar = beat * 3
    song = Song(bar * 62 + 2.5)
    low = ['G3', 'F3', 'Eb3', 'D3']
    chords = [('G3', 'Bb3', 'D4'), ('F3', 'Bb3', 'D4'), ('Eb3', 'G3', 'Bb3'), ('D3', 'G3', 'Bb3')]
    figure = [(0, 1), (1, .5), (1.5, .5), (2, 1)]
    tune, third, high = ['Bb4', 'A4', 'Bb4', 'G4'], ['D5', 'C5', 'D5', 'Bb4'], ['Bb5', 'A5', 'Bb5', 'G5']
    # A slow answer above the ostinato, one or two chord tones a bar.
    answer = [[('D5', 3)], [('D5', 2), ('F5', 1)], [('Eb5', 2), ('D5', 1)], [('D5', 3)],
              [('G5', 2), ('F5', 1)], [('F5', 2), ('D5', 1)], [('Eb5', 1), ('D5', 1), ('C5', 1)], [('D5', 3)]]
    for b in range(62):
        at = b * bar
        k = b % 4
        for (pos, size), a, c, h in zip(figure, tune, third, high):
            accent = 1.0 if pos == 0 else .75
            song.put(at + pos * beat, bell(hz(a), size * beat * 1.08), .42 * accent, .22)  # Damped, or A and B flat blur together.
            if 20 <= b < 56:
                song.put(at + pos * beat, bell(hz(c), size * beat * 1.08), .20 * accent, .22)
            if 36 <= b < 52:
                song.put(at + pos * beat, struck(hz(h), size * beat * 1.05, .4, 1.1), .16 * accent, .2)
        if b >= 4 and b < 60:
            song.put(at, reeds(hz(low[k]), bar * .98, .4), .20, .3)
        if b >= 12 and b < 58:
            for i, n in enumerate(chords[k]):
                song.put(at + i * beat, struck(hz(n), 1.0, .7, .8), .26, .3)
                if b >= 28:
                    song.put(at + (i + .5) * beat, struck(hz(n) * 2, .7, .5, .8), .13, .35)
        if 28 <= b < 60:
            song.put(at, bass(hz(low[k]) / 2, bar * .9, 400), .42, .05)
        if 20 <= b < 28 or 36 <= b < 52:
            pos = 0
            for n, size in answer[(b - 20) % 8]:
                song.put(at + pos * beat, reeds(hz(n), size * beat * .97, .8), .17, .4)
                pos += size
        if 36 <= b < 56:
            song.put(at, kick(60), .30, .1)
            for p in (1, 2):
                song.put(at + p * beat, hat(.07), .035, .2)
    song.put(62 * bar, bell(hz('G4'), 2.4), .4, .5)
    song.put(62 * bar, struck(hz('G2'), 2.4, 1.6), .4, .4)
    return song.finish()


def kolomyika():
    lines = {
        'a': 'E5 E5 D#5 E5 F#5 E5 D#5 C5 B4 C5 D#5 C5 B4- A4-',
        'b': 'A4 C5 E5 E5 G5 F#5 E5 D#5 C5 B4 C5 B4 A4- A4-',
        'c': 'A5 A5 G5 A5 G5 F#5 E5 E5 F#5 E5 D#5 C5 B4- E5-',
        'd': 'A5 G5 F#5 E5 D#5 E5 F#5 D#5 C5 B4 A4 B4 A4- A4-',
    }
    order = 'abab' + 'cdcd' + 'abab' + 'cdcd' + 'ab'
    beats, at = [], 1.0
    for i in range(len(order)):
        beats.append((at, .455 - .0035 * i))  # A dance that gathers speed.
        at += 8 * beats[-1][1]
    song = Song(at + 1.8)
    for i, (start, beat) in enumerate(beats):
        pos = 0.0
        for word in lines[order[i]].split():
            long = word.endswith('-')
            n = word.rstrip('-')
            size = 1.0 if long else .5
            length = size * beat
            song.put(start + pos * beat, reeds(hz(n), length * .93, 1.0), .27 * (1.15 if pos % 1 == 0 else .95), .2)
            if i >= 4 and i % 4 >= 2 or i >= 12:
                song.put(start + pos * beat, struck(hz(n), .5, .35, 1.2), .20, .25)
                if not long:  # Hammered-dulcimer tremolo.
                    song.put(start + (pos + .25) * beat, struck(hz(n), .4, .25, 1.0), .11, .25)
            pos += size
        for b in range(8):
            t = start + b * beat
            root = ('E2', 'B2') if b == 6 else ('A2', 'E3')
            song.put(t, bass(hz(root[b % 2 if b != 6 else 0]), beat * .8, 700), .46, .05)
            for n in (('G#3', 'B3', 'E4') if b == 6 else ('A3', 'C4', 'E4')):
                song.put(t + beat * .5, struck(hz(n), .35, .22, .9), .17, .2)
            if i >= 2:
                song.put(t, kick(70), .34, .05)
                song.put(t + beat * .5, snare(260, .1), .10, .1)
                song.put(t + beat * .5, hat(.09), .06, .1)
                if i >= 8:
                    song.put(t + beat * .75, hat(.05), .035, .1)
    for n in ('A2', 'E3', 'A3', 'C4', 'E4', 'A4'):
        song.put(at, struck(hz(n), 1.6, .8, 1.0), .28, .3)
    return song.finish(room=.8)


def night_run():
    beat = 60 / 76
    song = Song(beat * 80 + 2)
    chords = [('D3', ['F3', 'A3', 'C4', 'E4']), ('G2', ['F3', 'B3', 'E4', 'A4']),
              ('C3', ['E3', 'G3', 'B3', 'D4']), ('A2', ['G3', 'C4', 'E4', 'B4'])]
    phrases = [[(0, 'A4', 1.5), (1.5, 'C5', .5), (2, 'D5', 1.5)], [(.5, 'E5', 1), (1.5, 'D5', .5), (2, 'B4', 1.5)],
               [(0, 'G4', 1), (1, 'B4', .5), (1.5, 'D5', 2)], [(.5, 'C5', 1), (2, 'A4', 1.5)],
               [(0, 'F5', 1), (1.5, 'E5', .5), (2, 'C5', 1.5)], [(0, 'D5', 1.5), (2, 'A4', 1), (3, 'B4', .7)],
               [(.5, 'G5', 1), (1.5, 'E5', .5), (2, 'D5', 1.5)], [(0, 'E5', 1), (1.5, 'C5', 2)]]
    swing = .09
    for bar in range(20):
        at = bar * 4 * beat
        root, notes = chords[bar % 4]
        for start, gain in ((0, 1), (2.5, .6)):
            for i, n in enumerate(notes):
                song.put(at + start * beat + i * .014, tine(hz(n), beat * 2.6), .17 * gain, .35)
        if bar >= 2:
            for p, m, size in ((0, 1, 1.4), (1.75, 1, .5), (2.5, 1.5, 1.2)):
                song.put(at + p * beat, bass(hz(root) * m / (2 if root[-1] == '3' else 1), size * beat, 380), .5, .03)
        if bar >= 4 and bar < 19:
            for p in (0, 2.5):
                song.put(at + p * beat, kick(52), .5, .03)
            for p in (1, 3):
                song.put(at + p * beat + .012, snare(170, .18), .17, .2)
            for p in range(8):
                song.put(at + (p * .5 + (swing if p % 2 else 0)) * beat, hat(.045), .045 if p % 2 else .07, .05)
        if bar >= 4 and (bar // 4) != 3:
            for p, n, size in phrases[bar % 8]:
                song.put(at + p * beat, tine(hz(n), size * beat + .5, .9), .21, .45)
    crackle = np.zeros(int(song.length * SR))
    crackle[RNG.integers(0, len(crackle), 700)] = RNG.uniform(-1, 1, 700)
    song.put(0, sosfilt(butter(2, [700, 6000], 'band', fs=SR, output='sos'), crackle), .28, 0)
    for n in ('C3', 'G3', 'B3', 'D4', 'E4'):
        song.put(80 * beat - .02, tine(hz(n), 2), .15, .4)
    return song.finish(room=1.6)


def rain_on_glass():
    beat = 60 / 72
    song = Song(beat * 72 + 3)
    chords = [['F2', 'C3', 'A3', 'E4', 'G4'], ['A2', 'E3', 'C4', 'E4', 'B4'], ['G2', 'D3', 'B3', 'D4', 'A4'], ['E2', 'B2', 'G3', 'D4', 'G4'],
              ['F2', 'C3', 'A3', 'C4', 'G4'], ['C3', 'G3', 'E4', 'G4', 'D5'], ['D3', 'A3', 'F4', 'A4', 'C5'], ['G2', 'D3', 'C4', 'D4', 'G4']]
    melody = [[(0, 'C5', 2), (2, 'E5', 2)], [(1, 'B4', 1), (2, 'C5', 2)], [(0, 'D5', 2), (2.5, 'B4', 1.5)], [(0, 'G4', 3)],
              [(0, 'A4', 1), (1, 'C5', 1), (2, 'G5', 2)], [(0, 'E5', 3)], [(0, 'F5', 1.5), (1.5, 'E5', .5), (2, 'C5', 2)], [(0, 'D5', 3)]]
    for bar in range(18):
        at = bar * 4 * beat
        notes = chords[bar % 8] if bar < 16 else ['F2', 'C3', 'A3', 'E4', 'G4'] if bar == 16 else ['C2', 'G2', 'E3', 'G3', 'C4']
        for i, step in enumerate([0, 1, 2, 3, 4, 3, 2, 1] if bar < 17 else [0, 1, 2, 3, 4]):
            soft = .8 + .2 * np.cos(i)
            song.put(at + i * beat * .5, struck(hz(notes[step]), 2.6, 1.3, .55), .24 * soft, .4)
        for n in notes[1:4]:
            song.put(at, saws(hz(n), beat * 4.3, 650, 11, 1.1, 1.2), .10, .5)
        if 2 <= bar < 16:
            for p, n, size in melody[bar % 8]:
                song.put(at + p * beat, struck(hz(n), size * beat + 1.4, 1.6, .75), .34, .5)
                if bar >= 8:
                    song.put(at + p * beat, struck(hz(n) * 2, size * beat + .8, .9, .5), .09, .6)
    song.put(0, noise(song.length, 2500, 8000) * (1 + .3 * np.sin(times(song.length)[:int(song.length * SR)] * .9)), .012, 0)
    return song.finish(room=2.2)


def last_tram():
    beat = 60 / 112
    song = Song(beat * 128 + 2)
    chords = [('A2', ['A3', 'C4', 'E4']), ('F2', ['A3', 'C4', 'F4']), ('C3', ['G3', 'C4', 'E4']), ('G2', ['G3', 'B3', 'D4'])]
    lead = [[(0, 'E5', 1.5), (1.5, 'D5', .5), (2, 'C5', 1), (3, 'B4', 1)], [(0, 'C5', 2), (2, 'A4', 1), (3, 'C5', 1)],
            [(0, 'G5', 1.5), (1.5, 'E5', .5), (2, 'D5', 1), (3, 'C5', 1)], [(0, 'D5', 3), (3, 'B4', 1)],
            [(0, 'A5', 1.5), (1.5, 'G5', .5), (2, 'E5', 2)], [(0, 'F5', 1), (1, 'E5', 1), (2, 'C5', 2)],
            [(0, 'E5', 1.5), (1.5, 'D5', .5), (2, 'E5', 1), (3, 'G5', 1)], [(0, 'D5', 4)]]
    kicks = []
    for bar in range(32):
        at = bar * 4 * beat
        root, notes = chords[bar % 4]
        for n in notes:
            song.put(at, saws(hz(n), beat * 4, 1100, 12, .08, .2), .13, .35, True)
        if bar >= 2 and bar < 31:
            for i in range(8):
                song.put(at + i * beat * .5, bass(hz(root) / (2 if root == 'C3' else 1), beat * .42, 900), .40, .02, True)
        if bar >= 4 and bar < 31:
            for i in range(16):
                n = notes[[0, 1, 2, 1][i % 4]]
                song.put(at + i * beat * .25, struck(hz(n) * 2, .3, .16, 1.3), .15, .4)
        if 4 <= bar < 31 and not 20 <= bar < 22:
            for p in (0, 1, 2, 3) if bar >= 8 else (0, 2):
                kicks.append(at + p * beat)
                song.put(at + p * beat, kick(50), .55, .02)
            for p in (1, 3):
                song.put(at + p * beat, snare(200, .28), .26, .5)
            for p in range(8):
                song.put(at + p * beat * .5, hat(.05), .05 if p % 2 else .03, .1)
        if 8 <= bar < 20 or 22 <= bar < 30:
            for p, n, size in lead[bar % 8]:
                song.put(at + p * beat, saws(hz(n), size * beat * .95, 2600, 7, .02, .08), .18, .5)
    for n in ('A2', 'A3', 'C4', 'E4'):
        song.put(128 * beat, saws(hz(n), 1.9, 900, 10, .01, 1.5), .16, .4)
    return song.finish(kicks, 1.5)


def square_dance():
    beat = 60 / 122
    song = Song(beat * 128 + 1.5)
    chords = [('F2', ['Ab3', 'C4', 'Eb4', 'F4']), ('Db2', ['Ab3', 'C4', 'Db4', 'F4']),
              ('Ab2', ['Ab3', 'C4', 'Eb4', 'G4']), ('Eb2', ['G3', 'Bb3', 'Eb4', 'G4'])]
    hook = [[(0, 'C5', .5), (.75, 'Eb5', .5), (1.5, 'F5', 1), (3, 'Eb5', .5)], [(0, 'C5', .5), (.75, 'Ab4', .5), (1.5, 'C5', 1.5)],
            [(0, 'Eb5', .5), (.75, 'G5', .5), (1.5, 'Ab5', 1), (3, 'G5', .5)], [(0, 'Eb5', .5), (.75, 'Bb4', .5), (1.5, 'C5', 1.5)]]
    kicks = []
    for bar in range(32):
        at = bar * 4 * beat
        root, notes = chords[bar % 4]
        calm = 16 <= bar < 20
        if not calm:
            for p in range(4):
                kicks.append(at + p * beat)
                song.put(at + p * beat, kick(47), .6, .01)
                if bar >= 2:
                    song.put(at + (p + .5) * beat, hat(.1), .10, .1)
        if bar >= 4 and not calm:
            for p in (1, 3):
                song.put(at + p * beat, noise(.12, 900, 7000) * np.exp(-times(.12) / .035), .13, .4)
            for p in range(16):
                song.put(at + p * beat * .25, hat(.03), .025, .05)
        if bar >= 4:
            for p in (.75, 1.5, 2.75, 3.5) if not calm else (0,):
                for n in notes:
                    song.put(at + p * beat, struck(hz(n), .5 if not calm else 2, .3 if not calm else 1.4, 1.0), .15, .35, True)
        if bar >= 2 and not calm:
            for p, m in ((.5, 1), (1.25, 1), (1.5, 2), (2.5, 1), (3.25, 1.5), (3.5, 2)):
                song.put(at + p * beat, bass(hz(root) * m, beat * .4, 700), .42, .01, True)
        for n in notes[:3]:
            song.put(at, saws(hz(n) * 2, beat * 4, 900 + 60 * (bar % 8), 14, .3, .3), .055, .5, True)
        if 8 <= bar < 16 or bar >= 20 and bar < 31 or calm:
            for p, n, size in hook[bar % 4]:
                song.put(at + p * beat, struck(hz(n), size * beat + .3, .5, 1.2), .25, .5)
                if bar >= 20:
                    song.put(at + p * beat, saws(hz(n), size * beat, 2200, 8, .01, .08), .10, .5)
    song.put(128 * beat, kick(45), .6, .3)
    return song.finish(kicks, 1.2)


def swung(beat):
    """Where a beat falls in time: the second eighth note of each pair comes late, on the last third."""
    whole = int(beat)
    return whole + (2 / 3 if beat - whole == .5 else beat - whole)


def coffee_swing():
    """A café band: clarinet, vibraphone, accordion, guitar, bass and drums. Intro, AABA, a two-bar ending."""
    beat = 60 / 136
    voicings = {'F6': 'A3 D4 G4', 'F7': 'A3 Eb4 G4', 'D7': 'F#3 C4 E4', 'Gm7': 'F3 Bb3 D4', 'C7': 'E3 Bb3 D4', 'Bb6': 'Bb3 D4 G4',
                'Bo7': 'B3 D4 Ab4', 'A7': 'G3 C#4 E4', 'G7': 'F3 B3 E4'}
    # One bar each: chords (the second one enters on beat 3) and the walking bass.
    head = ['F6|F2 A2 C3 C#3', 'D7|D3 C3 A2 F#2', 'Gm7|G2 A2 Bb2 B2', 'C7|C3 Bb2 G2 E2',
            'F6 F7|F2 A2 C3 Eb3', 'Bb6 Bo7|Bb2 D3 B2 D3']
    turn = ['F6 D7|C3 A2 D3 F#2', 'Gm7 C7|G2 Bb2 C3 E2']
    close = ['Gm7 C7|G2 Bb2 C3 E2', 'F6|F2 C3 D3 G#2']
    bridge = ['A7|A2 C#3 E3 C#3', 'A7|A2 B2 C#3 Eb3', 'D7|D3 F#2 A2 C3', 'D7|D3 C3 A2 Ab2', 'G7|G2 B2 D3 B2', 'G7|G2 B2 D3 F#2',
              'Gm7|G2 Bb2 D3 Db3', 'C7|C3 Bb2 G2 E2']
    bars = ['Gm7|G2 A2 Bb2 B2', 'C7|C3 Bb2 A2 G2'] + head + turn + head + close + bridge + head + close + ['Gm7 C7|G2 Bb2 C3 E2']
    song = Song(beat * 4 * (len(bars) + 1) + .8)
    tune = [[(.5, 'C5', .5), (1, 'D5', .5), (1.5, 'F5', 1), (2.5, 'A5', .5), (3, 'G5', .5), (3.5, 'F#5', 1.5)],
            [(1.5, 'A5', .5), (2, 'F#5', .5), (2.5, 'D5', 1)],
            [(.5, 'Bb4', .5), (1, 'D5', .5), (1.5, 'F5', 1), (2.5, 'A5', .5), (3, 'G5', .5), (3.5, 'E5', 1.5)],
            [(1.5, 'G5', .5), (2, 'E5', .5), (2.5, 'C5', 1)],
            [(0, 'A5', 1), (1, 'A5', .5), (1.5, 'F5', .5), (2, 'G5', .5), (2.5, 'F5', .5), (3, 'Eb5', 1)],
            [(0, 'D5', .5), (.5, 'F5', .5), (1, 'Bb5', 1), (2, 'Ab5', .5), (2.5, 'F5', .5), (3, 'D5', 1)]]
    asking = [[(0, 'C5', .5), (.5, 'F5', .5), (1, 'A5', 1), (2, 'C6', .5), (2.5, 'A5', .5), (3, 'F#5', 1)],
              [(0, 'G5', .5), (.5, 'Bb5', .5), (1, 'D5', .5), (1.5, 'G5', .5), (2, 'E5', 1.5)]]
    answering = [[(0, 'Bb5', .5), (.5, 'A5', .5), (1, 'G5', .5), (1.5, 'D5', .5), (2, 'E5', .5), (2.5, 'G5', .5), (3, 'Bb5', .5),
                  (3.5, 'A5', .5)],
                 [(0, 'F5', 2.5)]]
    middle = [[(0, 'G5', 1.5), (1.5, 'E5', .5), (2, 'C#5', 1), (3, 'E5', 1)], [(0, 'G5', .5), (.5, 'A5', .5), (1, 'G5', .5), (1.5, 'E5', 2)],
              [(0, 'F#5', 1.5), (1.5, 'D5', .5), (2, 'C5', 1), (3, 'D5', 1)], [(0, 'F#5', .5), (.5, 'G5', .5), (1, 'F#5', .5), (1.5, 'D5', 2)],
              [(0, 'F5', 1.5), (1.5, 'D5', .5), (2, 'B4', 1), (3, 'D5', 1)], [(0, 'F5', .5), (.5, 'G5', .5), (1, 'F5', .5), (1.5, 'D5', 2)],
              [(0, 'F5', .5), (.5, 'G5', .5), (1, 'Bb5', 1), (2, 'A5', .5), (2.5, 'G5', .5), (3, 'F5', 1)],
              [(0, 'E5', .5), (.5, 'G5', .5), (1, 'Bb5', 1), (2, 'A5', .5), (2.5, 'G5', .5), (3, 'E5', .5), (3.5, 'D5', .5)]]
    lead = [[], []] + tune + asking + tune + answering + middle + tune + answering + [
        [(.5, 'C5', .5), (1, 'D5', .5), (1.5, 'F5', .5), (2, 'E5', .5), (2.5, 'G5', .5), (3, 'Bb5', .5), (3.5, 'E5', .5)]]
    for bar, line in enumerate(bars):
        at = bar * 4 * beat
        chords, walk = line.split('|')
        chords = chords.split()
        for p, n in enumerate(walk.split()):
            song.put(at + p * beat, bass(hz(n), beat * .92, 420), .48, .04)
            chord = voicings[chords[p * len(chords) // 4]]
            for i, c in enumerate(chord.split()):  # Rhythm guitar: a short chop on every beat, stronger on two and four.
                song.put(at + p * beat + i * .006, struck(hz(c), .30, .13 if p % 2 else .09, .9), .17 if p % 2 else .12, .15)
            song.put(at + p * beat, kick(55), .10, .02)
            song.put(at + p * beat, cymbal(.55), .060 if p % 2 else .048, .1)
            if p % 2:
                song.put(at + swung(p + .5) * beat, cymbal(.4), .034, .1)
                song.put(at + p * beat, hat(.06), .045, .05)
                song.put(at + p * beat, brush(.16), .05, .1)
        chorus = (bar - 2) // 8
        for p, n, size in lead[bar]:
            start = at + swung(p) * beat
            length = (swung(p + size) - swung(p)) * beat
            if chorus == 2:
                song.put(start, bell(hz(n), length + .35), .20, .4)
                song.put(start, struck(hz(n) / 2, length + .2, .5, .7), .13, .3)
                continue
            song.put(start, clarinet(hz(n), length * .94), .25, .3)
            if chorus == 1:
                song.put(start, bell(hz(n), length + .2), .07, .4)
            elif chorus >= 3:
                song.put(start, reeds(hz(n) / 2, length * .92, .8), .12, .3)
    at = len(bars) * 4 * beat
    song.put(at, bass(hz('F2'), 1.6, 420), .5, .1)
    song.put(at, cymbal(1.8), .07, .2)
    song.put(at, kick(55), .3, .1)
    for i, n in enumerate(('A3', 'D4', 'G4', 'C5', 'F5')):
        song.put(at + i * .025, struck(hz(n), 1.9, .8, .9), .16, .4)
    song.put(at, clarinet(hz('A5'), 1.5), .14, .4)
    return song.finish(room=.9)


def empty_tram_blues():
    """A slow twelve-bar blues in G for trumpet and electric piano, three to the beat. Four bars of intro, one chorus, a last chord."""
    beat = 60 / 64
    voicings = {'G7': 'F3 B3 E4', 'C7': 'E3 Bb3 D4', 'C#o7': 'E3 Bb3 C#4 G4', 'E7': 'D3 G#3 C#4', 'Am7': 'G3 C4 E4', 'D7': 'F#3 C4 E4'}
    turn = ['Am7|A2 C3 E3 Eb3', 'D7|D3 C3 A2 F#2', 'G7 C7|G2 B2 C3 C#3', 'G7 D7|D3 B2 A2 F#2']
    bars = turn + ['G7|G2 B2 D3 B2', 'C7|C3 Bb2 G2 E2', 'G7|G2 B2 D3 E3', 'G7|F3 D3 B2 G2', 'C7|C3 E3 G3 E3', 'C#o7|C#3 E3 G3 E3',
                   'G7|D3 B2 G2 F2', 'E7|E2 G#2 B2 G#2'] + turn
    song = Song(beat * 4 * len(bars) + 5.2)
    a, b = 1 / 3, 2 / 3
    trumpet = {3: [(3 + a, 'D4', a), (3 + b, 'F4', a)],
               4: [(0, 'G4', 1 + b), (1 + b, 'Bb4', a), (2, 'D5', 1.6)],
               5: [(b, 'D5', a), (1, 'C5', b), (1 + b, 'Bb4', a), (2, 'G4', 1.6)],
               7: [(1, 'D5', b), (1 + b, 'F5', a), (2, 'G5', 1), (3, 'F5', b), (3 + b, 'D5', a)],
               8: [(0, 'C5', 1 + b), (1 + b, 'Bb4', a), (2, 'G4', b), (2 + b, 'Bb4', a), (3, 'C5', 1)],
               9: [(0, 'C#5', 1), (1, 'Bb4', b), (1 + b, 'G4', 2)],
               10: [(b, 'B4', a), (1, 'D5', b), (1 + b, 'G5', 1.9)],
               11: [(0, 'E5', b), (b, 'D5', a), (1, 'B4', b), (1 + b, 'G#4', a), (2, 'B4', 1.5)],
               12: [(0, 'C5', b), (b, 'D5', a), (1, 'E5', 1), (2, 'C5', b), (2 + b, 'A4', a), (3, 'C5', .9)],
               13: [(0, 'D5', b), (b, 'C5', a), (1, 'A4', b), (1 + b, 'F#4', a), (2, 'A4', b), (2 + b, 'C5', a), (3, 'D5', .8)],
               14: [(0, 'G4', b), (b, 'Bb4', a), (1, 'G4', 1.6)],
               15: [(2, 'D4', b), (2 + b, 'F4', a), (3, 'F#4', b), (3 + b, 'D4', a)]}
    piano = {0: [(1, 'E5', b), (1 + b, 'D5', a), (2, 'C5', 1.5)], 1: [(1, 'C5', b), (1 + b, 'A4', a), (2, 'F#4', 1.5)],
             2: [(b, 'D5', a), (1, 'Bb4', b), (1 + b, 'G4', a), (2, 'E4', 1.5)],
             6: [(b, 'D5', a), (1, 'F5', a), (1 + a, 'D5', a), (1 + b, 'Bb4', a), (2, 'G4', b), (2 + b, 'Bb4', a), (3, 'G4', 1)],
             14: [(2 + b, 'E5', a), (3, 'C5', b), (3 + b, 'Bb4', a)], 15: [(0, 'B4', b), (b, 'G4', a), (1, 'D4', 1)]}
    for bar, line in enumerate(bars):
        at = bar * 4 * beat
        chords, walk = line.split('|')
        chords = chords.split()
        for p, n in enumerate(walk.split()):
            song.put(at + p * beat, bass(hz(n), beat * .95, 300), .5, .05)
            song.put(at + p * beat, brush(beat * .62), .035, .15)
            if p % 2:
                song.put(at + p * beat, snare(170, .16), .055, .2)
                song.put(at + p * beat, hat(.06), .035, .1)
            else:
                song.put(at + p * beat, kick(50), .20, .05)
            song.put(at + p * beat, cymbal(.6), .030, .15)
            song.put(at + (p + b) * beat, cymbal(.5), .020, .15)
            if p * len(chords) % 4 == 0:
                for i, c in enumerate(voicings[chords[p * len(chords) // 4]].split()):
                    song.put(at + p * beat + i * .02, tine(hz(c), beat * 4 / len(chords), 1.3), .15, .35)
            elif p % 2 and bar >= 4:
                for i, c in enumerate(voicings[chords[p * len(chords) // 4]].split()):
                    song.put(at + (p + b) * beat + i * .01, tine(hz(c), beat * .5, .5), .08, .3)
        for p, n, size in trumpet.get(bar, []):
            song.put(at + p * beat, horn(hz(n), size * beat * .97), .30, .5)
        for p, n, size in piano.get(bar, []):
            song.put(at + p * beat, tine(hz(n), size * beat + .5, .9), .19, .45)
    at = len(bars) * 4 * beat
    for n in ('G2', 'D3'):
        song.put(at, bass(hz(n), 2.6, 300), .4, .1)
    for i, n in enumerate(('F3', 'B3', 'E4', 'A4')):
        song.put(at + i * .07, tine(hz(n), 4.4, 2.2), .15, .5)
    song.put(at, horn(hz('G4'), 2.6), .26, .6)
    song.put(at, cymbal(2.5), .05, .3)
    return song.finish(room=1.8)


def tuning():
    """The dial passing between stations: a short breath of noise with a sliding whistle."""
    t = times(.55)
    whistle = np.sin(2 * np.pi * np.cumsum(500 + 1900 * (t / .55) ** 2) / SR) * .12
    out = noise(.55, 500, 6500)
    out = out / np.abs(out).max() * .5 * (.55 + .45 * np.sin(2 * np.pi * 7 * t)) + whistle * np.sin(np.pi * t / .55)
    return edges(out * .6, .02, .12)


TRACKS = {'shchedryk': shchedryk, 'kolomyika': kolomyika, 'night_run': night_run,
          'rain_on_glass': rain_on_glass, 'last_tram': last_tram, 'square_dance': square_dance, 'coffee_swing': coffee_swing,
          'empty_tram_blues': empty_tram_blues, 'tuning': tuning}


def render(name):
    sig = TRACKS[name]()
    wav = OUT / (name + '.tmp.wav')
    wavfile.write(wav, SR, (np.clip(sig, -1, 1) * 32767).astype(np.int16))
    mp3 = OUT / (name + '.mp3')
    subprocess.run(['ffmpeg', '-v', 'error', '-y', '-i', str(wav), '-b:a', '72k', str(mp3)], check=True)
    wav.unlink()
    rms = 20 * np.log10(np.sqrt((sig ** 2).mean()))
    return '%-14s %5.1f s  peak %.2f  rms %.1f dB  %4d KB' % (name, len(sig) / SR, np.abs(sig).max(), rms, mp3.stat().st_size // 1024)


if __name__ == '__main__':
    OUT.mkdir(parents=True, exist_ok=True)
    wanted = sys.argv[2:] or list(TRACKS)
    with ProcessPoolExecutor(min(4, len(wanted))) as pool:
        for line in pool.map(render, wanted):
            print(line, flush=True)
