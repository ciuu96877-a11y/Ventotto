"""Synthesise the small sounds of the ride for feel.gd: a wheel on a rail joint and coins changing hands.

Run from the repository root (needs numpy and scipy), then let Godot import the files:
    python art/ride_sounds.py outputs/Ventotto/assets/scenery
"""
import sys
from pathlib import Path

import numpy as np
from scipy.io import wavfile
from scipy.signal import butter, sosfilt

OUT = Path(sys.argv[1])
RNG = np.random.default_rng(1565)


def times(seconds, sr):
    return np.arange(int(seconds * sr)) / sr


def edges(sig, attack, release, sr):
    a, r = int(attack * sr), int(release * sr)
    sig = sig.copy()
    sig[:a] *= .5 - .5 * np.cos(np.pi * np.arange(a) / a)
    sig[-r:] *= .5 + .5 * np.cos(np.pi * np.arange(1, r + 1) / r)
    return sig


def ring(t, modes):
    """Struck metal or wood: a sum of (frequency, level, decay time) partials."""
    return sum(a * np.exp(-t / d) * np.sin(2 * np.pi * f * t + i) for i, (f, a, d) in enumerate(modes))


def joint():
    """One wheel over a gap between rails, as it comes through the floor of an old wooden tram:
    a dull knock around 150-400 Hz, where the rolling sound is empty, and a little iron on top."""
    sr = 22050
    t = times(.13, sr)
    out = ring(t, [(96, .55, .030), (168, .80, .024), (287, .62, .017), (431, .40, .013),
                   (742, .26, .010), (1180, .17, .008), (1730, .09, .006)])
    out += .10 * RNG.standard_normal(len(t)) * np.exp(-t / .004)
    out = sosfilt(butter(2, 2600, fs=sr, output='sos'), out)
    return sr, edges(out, .0015, .05, sr)


def coins(note, hits):
    """Two coins dropped into a hand: a few light touches, each a bright ring that dies at once.
    The partials follow the bending modes of a free disc, split in two as on any real, uneven coin.
    `hits` are (time, level, size): the second coin is a third or a fourth away, closer ones sound rough."""
    sr = 32000
    out = np.zeros(int(.46 * sr))
    for at, gain, size in hits:
        t = times(.46 - at, sr)
        f = note * size
        touch = ring(t, [(f, 1.0, .070), (f * 1.006, .35, .062), (f * 1.68, .55, .042),
                         (f * 1.69, .20, .038), (f * 2.32, .28, .024), (f * .31, .20, .012)])
        touch += .25 * RNG.standard_normal(len(t)) * np.exp(-t / .0012)
        out[-len(t):] += gain * edges(touch, .0008, .05, sr)
    return sr, edges(sosfilt(butter(1, 7000, fs=sr, output='sos'), out), .0008, .08, sr)


SOUNDS = {
    'joint': joint,
    'coins_1': lambda: coins(3150, [(0, 1.0, 1.0), (.062, .62, 1.26), (.107, .34, 1.0)]),
    'coins_2': lambda: coins(2790, [(0, .8, 1.34), (.048, 1.0, 1.0), (.118, .42, 1.34), (.151, .22, 1.0)]),
    'coins_3': lambda: coins(3390, [(0, 1.0, 1.0), (.081, .55, .80)]),
}

if __name__ == '__main__':
    for name, make in SOUNDS.items():
        sr, sig = make()
        sig *= .6 / np.abs(sig).max()
        wavfile.write(OUT / (name + '.wav'), sr, np.round(sig * 32767).astype(np.int16))
        print('%-8s %.2f s  %d Hz  rms %.1f dB' % (name, len(sig) / sr, sr, 20 * np.log10(np.sqrt((sig ** 2).mean()))))
