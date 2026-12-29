"""Mouth shapes over time for the spoken taunts: writes src/shared/Eldoria/MouthTracks.luau.

    python tools/audio/mouth_tracks.py <folder with <people>_<de|en>_<line>.wav> <races.py with the texts> [--check]

Needs numpy, soundfile and the library of espeak-ng (Debian/Ubuntu: apt install espeak-ng). Nothing of it runs in the game.
espeak-ng speaks the text of a line and reports when each sound starts. Dynamic time warping over spectral features maps these times onto
the recording, so the acted voice keeps its own pace. Every sound becomes one of the mouth shapes of tools/gen/characters/robelior_head.py
(TALK): closed for m b p, round for o u, wide for a, mid for e, small for the rest; a pause closes the mouth.
The times are estimates, not marks set by hand. --check prints how well they fit the loudness of the recordings and writes nothing.
The texts come from the list L of races.py: L[people][line - 1] = (German, English, ...). The file is read as data, never run.
Existing ids in CLIPS of the output are kept.
"""
import argparse
import ast
import ctypes as C
import re
import sys
from pathlib import Path

import numpy as np
import soundfile as sf

OUT = Path(__file__).resolve().parents[2] / "src/shared/Eldoria/MouthTracks.luau"
VOICES = {"de": b"de", "en": b"gmw/en"}
SHAPES = [("closed", "mbp"), ("round", "oɔuʊyøœʃw"), ("wide", "aɑɒ"), ("mid", "ɛeæʌɐ")]
LEAD = .03       # the mouth is ahead of the sound
SHORTEST = .08   # a shape that matters is shown at least this long, two frames or more at 30 fps
PAUSE = .12      # silence that closes the mouth
HOP = .01


# ---------------------------------------------------------------- espeak-ng: sound and phoneme times of a text
class _Id(C.Union):
    _fields_ = [("number", C.c_int), ("name", C.c_char_p), ("string", C.c_char * 8)]


class _Event(C.Structure):
    _fields_ = [("type", C.c_int), ("uid", C.c_uint), ("text_position", C.c_int), ("length", C.c_int), ("audio_position", C.c_int),
                ("sample", C.c_int), ("user", C.c_void_p), ("id", _Id)]


class Speaker:
    PHONEME = 7

    def __init__(self):
        self.lib = C.CDLL("libespeak-ng.so.1")
        self.rate = self.lib.espeak_Initialize(1, 0, None, 1 | 2)  # synchronous; phoneme events in IPA
        assert self.rate > 0, "espeak-ng did not start"
        self.wav, self.events = [], []
        self.callback = C.CFUNCTYPE(C.c_int, C.POINTER(C.c_short), C.c_int, C.POINTER(_Event))(self._collect)
        self.lib.espeak_SetSynthCallback(self.callback)

    def _collect(self, samples, count, events):
        if samples and count:
            self.wav.append(np.ctypeslib.as_array(samples, (count,)).copy())
        i = 0
        while events[i].type != 0:
            if events[i].type == self.PHONEME:
                self.events.append((events[i].audio_position / 1000, events[i].id.string.decode("utf8", "ignore")))
            i += 1
        return 0

    def say(self, text, language):
        self.wav, self.events = [], []
        assert self.lib.espeak_SetVoiceByName(VOICES[language]) == 0, language
        data = text.encode()
        self.lib.espeak_Synth(data, len(data) + 1, 0, 1, 0, 1, None, None)
        self.lib.espeak_Synchronize()
        return np.concatenate(self.wav) / 32768, list(self.events)


# ---------------------------------------------------------------- recording <-> synthetic voice
def features(a, rate):
    win = np.hanning(int(.025 * rate))
    mel = np.linspace(0, 2595 * np.log10(1 + 7000 / 700), 28)
    hz, fq = 700 * (10 ** (mel / 2595) - 1), np.fft.rfftfreq(2048, 1 / rate)
    bank = np.array([np.clip(np.minimum((fq - hz[i]) / (hz[i + 1] - hz[i]), (hz[i + 2] - fq) / (hz[i + 2] - hz[i + 1])), 0, None) for i in range(26)])
    padded = np.pad(a, (len(win) // 2, len(win)))
    starts = [int(k * HOP * rate) for k in range(int(len(a) / rate / HOP))]
    logs = np.array([np.log(bank @ np.abs(np.fft.rfft(padded[s:s + len(win)] * win, 2048)) ** 2 + 1e-5) for s in starts])
    dct = np.cos(np.pi * np.outer(np.arange(1, 13), (np.arange(26) + .5) / 26))
    cep = logs @ dct.T
    cep = (cep - cep.mean(0)) / (cep.std(0) + 1e-6)
    loud = logs.mean(1, keepdims=True)
    return np.hstack([cep, (loud - loud.mean()) / loud.std() * 1.5, np.gradient(cep, axis=0)])


def spoken(a):
    """First and last sample above the noise."""
    k = np.where(np.abs(a) > .02 * np.abs(a).max())[0]
    return k[0], k[-1]


def warp(rec, rec_rate, ref, ref_rate):
    """Function: time in ref -> time in rec."""
    x, y = features(ref, ref_rate), features(rec, rec_rate)
    cost = np.linalg.norm(x[:, None] - y[None], axis=2)
    n, m = cost.shape
    total, back = np.full((n + 1, m + 1), 1e9), np.zeros((n, m), int)
    total[0, 0] = 0
    for i in range(n):
        for j in range(m):
            ways = (total[i, j] + cost[i, j], total[i, j + 1] + cost[i, j] * 1.25, total[i + 1, j] + cost[i, j] * 1.25)
            back[i, j] = k = int(np.argmin(ways))
            total[i + 1, j + 1] = ways[k]
    i, j, pairs = n - 1, m - 1, {}
    while i >= 0 and j >= 0:
        pairs.setdefault(i, []).append(j)
        k = back[i, j]
        i, j = i - (k != 2), j - (k != 1)
    keys = sorted(pairs)
    return lambda t: float(np.interp(t, [q * HOP for q in keys], [np.median(pairs[q]) * HOP for q in keys]))


# ---------------------------------------------------------------- sounds -> mouth shapes
def shape_of(phoneme):
    letter = phoneme.lstrip("ˈˌ")[:1]
    return next((name for name, letters in SHAPES if letter and letter in letters), "small")


def silences(a, rate):
    """[(start, end)] of every pause inside the line."""
    n = int(HOP * rate)
    rms = np.sqrt(np.array([np.mean(a[i:i + n] ** 2) for i in range(0, len(a) - n, n)]))
    quiet, out, start = rms < .05 * np.percentile(rms, 95), [], None
    for i, q in enumerate([*quiet, False]):
        if q and start is None:
            start = i
        elif not q and start is not None:
            if (i - start) * HOP >= PAUSE:
                out.append((start * HOP, i * HOP))
            start = None
    return out


def track(wav, text, language, speaker):
    a, rate = sf.read(wav)
    a = a if a.ndim == 1 else a.mean(1)
    first, last = spoken(a)
    ref, events = speaker.say(text, language)
    r0, r1 = spoken(ref)
    to_rec = warp(a[first:last], rate, ref[r0:r1], speaker.rate)
    begin, end = first / rate, last / rate
    sounds = [(begin + to_rec(max(0, t - r0 / speaker.rate)), p) for t, p in events if p.strip("_: |ˈˌ")]
    rows = []
    for i, (t, p) in enumerate(sounds):
        until = sounds[i + 1][0] if i + 1 < len(sounds) else end
        # h has no mouth of its own
        s = shape_of(sounds[i + 1][1]) if p.lstrip("ˈˌ")[:1] == "h" and i + 1 < len(sounds) else shape_of(p)
        rows.append([t - LEAD, until - LEAD, s])
    rows[-1][1] = end
    rows = merge(rows)
    for i, row in enumerate(rows):  # what matters borrows time from the consonants beside it
        need = 0 if row[2] == "small" else SHORTEST - (row[1] - row[0])
        for k in (i + 1, i - 1):
            if need > 0 and 0 <= k < len(rows) and rows[k][2] == "small":
                take = min(need if k < i else need * .6, rows[k][1] - rows[k][0])
                need -= take
                if k > i:
                    row[1] += take
                    rows[k][0] += take
                else:
                    row[0] -= take
                    rows[k][1] -= take
    rows = merge([r for r in rows if r[1] - r[0] > .001 and not (r[2] == "small" and r[1] - r[0] < .04)])
    steps = [(max(0, r[0]), r[2]) for r in rows] + [(end + .03, "rest")]
    for a0, a1 in silences(a, rate):
        if begin < a0 and a1 < end:
            after = [s for t, s in steps if t <= a1 - LEAD][-1]
            steps = [q for q in steps if not a0 <= q[0] <= a1 - LEAD] + [(a0, "closed"), (a1 - LEAD, after)]
    out = []
    for t, s in sorted(steps):
        t = round(t, 2)
        if out and out[-1][0] == t:
            out.pop()
        if not out or out[-1][1] != s:
            out.append((t, s))
    return out, a, rate, sounds


def merge(rows):
    out = []
    for a, b, s in rows:
        if out and out[-1][2] == s:
            out[-1][1] = b
        else:
            if out:
                out[-1][1] = a
            out.append([a, b, s])
    return out


def fit(steps, a, rate):
    """(share of the loud time with an open mouth, share of the pauses with a closed one or None)."""
    n = int(HOP * rate)
    rms = np.sqrt(np.array([np.mean(a[i:i + n] ** 2) for i in range(0, len(a) - n, n)]))
    now = np.array([[s for t, s in steps if t <= i * HOP + LEAD][-1:] or ["rest"] for i in range(len(rms))])[:, 0]
    loud, still = rms > .5 * np.percentile(rms, 95), np.isin(now, ["closed", "rest"])
    quiet = np.zeros(len(rms), bool)
    for a0, a1 in silences(a, rate):
        quiet[int(a0 / HOP) + 2:int(a1 / HOP) - 4] = True
    return float((~still[loud]).mean()), float(still[quiet].mean()) if quiet.any() else None


# ---------------------------------------------------------------- output
def texts_of(path):
    for node in ast.parse(path.read_text(encoding="utf-8")).body:
        if isinstance(node, ast.Assign) and getattr(node.targets[0], "id", "") == "L":
            return {k.arg: ast.literal_eval(k.value) for k in node.value.keywords}
    sys.exit(f"{path}: no table L")


def write(tracks):
    clips = []
    if OUT.exists():
        block = re.search(r"MouthTracks\.CLIPS = \{(.*?)\n?\}", OUT.read_text(encoding="utf-8"), re.S)
        clips = re.findall(r'\["(rbxassetid://\d+)"\] = "(\w+)"', block[1]) if block else []
    lines = [
        "--!strict",
        "-- Generated by tools/audio/mouth_tracks.py, only CLIPS is kept by hand. Mouth shapes of the spoken taunts over time: { seconds",
        "-- from the start of the clip, shape }, each valid until the next one. Shapes are those of MouthManifest. See docs/MOUTH-MOVEMENT.md.",
        "local MouthTracks = {}",
        "",
        "export type Track = { { any } }",
        "",
        "-- Uploaded clip -> line below. A clip that is missing here moves the mouth by its loudness.",
    ]
    if clips:
        lines += ["MouthTracks.CLIPS = {", *(f'\t["{i}"] = "{n}",' for i, n in clips), "} :: { [string]: string }"]
    else:
        lines += ["MouthTracks.CLIPS = {} :: { [string]: string }"]
    lines += ["", "MouthTracks.LINES = {"]
    for name, (text, steps) in tracks.items():
        lines += [f"\t-- {text}", f"\t{name} = {{", *(f'\t\t{{ {t:g}, "{s}" }},' for t, s in steps), "\t},"]
    lines += ["} :: { [string]: Track }", "", "function MouthTracks.of(assetId: string): Track?", "\tlocal line = MouthTracks.CLIPS[assetId]",
              "\treturn if line ~= nil then MouthTracks.LINES[line] else nil", "end", "", "return MouthTracks", ""]
    OUT.write_text("\n".join(lines), encoding="utf-8", newline="\n")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("folder", type=Path)
    ap.add_argument("texts", type=Path)
    ap.add_argument("--check", action="store_true")
    q = ap.parse_args()
    texts, speaker, tracks = texts_of(q.texts), Speaker(), {}
    for wav in sorted(q.folder.glob("[a-z]*_??_?.wav")):
        people, language, number = wav.stem.split("_")
        text = texts[people][int(number) - 1][0 if language == "de" else 1]
        steps, a, rate, sounds = track(wav, text, language, speaker)
        open_share, still_share = fit(steps, a, rate)
        tracks[wav.stem] = (text, steps)
        print(f"{wav.stem:13} {len(a) / rate:4.1f} s  open while loud {open_share:4.0%}  closed in pauses {'  -' if still_share is None else f'{still_share:4.0%}'}  {text}")
    assert tracks, "no recordings found"
    if not q.check:
        write(tracks)


if __name__ == "__main__":
    main()
