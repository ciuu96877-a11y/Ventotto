"""Synthesise the bells sold in the shop. Everything is generated here from sine partials.

Run from the repository root (needs numpy and scipy), then let Godot import the files:
    python art/shop_sounds.py outputs/Ventotto/assets/scenery

«Мелодія» rings the four notes of «Щедрик» as Leontovych (d. 1921) set them; the rest is original.
Each bell is made as loud as bell.wav, the one the tram comes with.
"""
import sys
from pathlib import Path

import numpy as np
from scipy.io import wavfile

SR = 22050
OUT = Path(sys.argv[1])


def ring(seconds, strikes):
    """Strikes are (time, pitch, gain, partials); a partial is (ratio to the pitch, gain, decay in seconds)."""
    out = np.zeros(int(seconds * SR))
    for at, pitch, gain, partials in strikes:
        room = out[int(at * SR):]
        t = np.arange(len(room)) / SR
        for ratio, level, decay in partials:
            room += gain * level * np.exp(-t / decay) * np.sin(2 * np.pi * pitch * ratio * t) * np.minimum(1, t / .0012)
    fade = int(.12 * SR)
    out[-fade:] *= .5 + .5 * np.cos(np.linspace(0, np.pi, fade))
    return out


def loudness(sig):
    """The loudest 0.4 s in dB, weighted the way the ear hears it (curve A)."""
    f = np.fft.rfftfreq(len(sig), 1 / SR) ** 2
    weight = 1.2589 * 12194 ** 2 * f ** 2 / ((f + 20.6 ** 2) * np.sqrt((f + 107.7 ** 2) * (f + 737.9 ** 2)) * (f + 12194 ** 2))
    heard = np.fft.irfft(np.fft.rfft(sig) * weight, len(sig))
    window = int(.4 * SR)
    return 10 * np.log10(np.convolve(heard ** 2, np.ones(window) / window, 'valid').max())


# The tram's own gong a little brighter; the close pairs of partials make it shimmer.
GONG = [(1, 1, .24), (1.006, .35, .30), (1.58, .8, .20), (2.36, .5, .15), (3.31, .28, .09), (4.6, .12, .05)]
# A cast bell: hum note, prime, minor third, fifth, nominal and the partials above it.
TOWER = [(.5, .45, 1.6), (1, .6, 1.1), (1.003, .3, 1.3), (1.19, .7, .95), (1.5, .25, .6), (2, 1, .75), (2.52, .3, .35),
         (3.01, .45, .35), (4.2, .25, .2), (5.4, .12, .1)]


def chime(decay):
    return [(1, 1, decay), (2, .4, decay * .7), (2.76, .25, decay * .45), (5.4, .12, .05)]


SOUNDS = {
    'bell_double': lambda: ring(1.35, [(0, 784, .85, GONG), (.21, 784, 1, GONG)]),
    'bell_town_hall': lambda: ring(3.0, [(0, 277.2, 1, TOWER)]),
    # The first three notes are damped, or A and B flat blur together.
    'bell_melody': lambda: ring(1.7, [(0, 932.3, 1, chime(.17)), (.30, 880, .85, chime(.10)), (.45, 932.3, .85, chime(.10)),
                                      (.60, 784, 1, chime(.42))]),
}

if __name__ == '__main__':
    rate, own = wavfile.read(OUT / 'bell.wav')
    assert rate == SR
    target = loudness(own / 32768)
    for name, make in SOUNDS.items():
        sig = make()
        sig *= 10 ** ((target - loudness(sig)) / 20)
        sig *= min(1, .85 / np.abs(sig).max())
        wavfile.write(OUT / (name + '.wav'), SR, np.round(sig * 32767).astype(np.int16))
        print('%-15s %.2f s  peak %.2f  loudness %.1f dB (bell.wav %.1f)' % (name, len(sig) / SR, np.abs(sig).max(), loudness(sig), target))
