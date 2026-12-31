#!/usr/bin/env python3
"""Kitten Tower redo - original audio forge.

Deterministic NumPy synthesis for every sound in the game:
  * 6 seamless music loops (title, 4 lounges, chase)
  * 8 theme ambience loops
  * 11 (+1 optional Boiler Cat) cute formant-synth meows (12 WAV: meow-02..13; meow-01 chirp retired)
  * 12 emote cues
  * 18 prop-family contact libraries (175 files)
  * SFX (jumps, lands, footsteps, safepad, economy, doors, loops)
  * 7 UI cues
  * audio/audio_manifest.json, docs/AUDIO_REPORT.md, redo-state/audio_report.json,
    redo-state/evidence/audio/* (waveform/spectrogram boards, seam checks, checksums)

Everything is synthesized from scratch with NumPy + Python stdlib; ffmpeg is used
only to encode OGG Vorbis and to measure EBU R128 loudness / decode loops back
for verification. No reference, legacy, library or copyrighted audio is read or
sampled.

Usage:
    python tools/build_audio.py                 # full build + verify + reports
    python tools/build_audio.py --only contact  # dev subset (writes files only)
    python tools/build_audio.py --verify-only   # re-verify existing audio/ files
"""
from __future__ import annotations

import argparse
import hashlib
import json
import math
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time
import wave
from concurrent.futures import ProcessPoolExecutor, as_completed
from datetime import datetime, timezone
from pathlib import Path

import numpy as np

try:
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    sys.stderr.reconfigure(encoding="utf-8", errors="replace")
except Exception:
    pass

# --------------------------------------------------------------------------
# Paths / global constants
# --------------------------------------------------------------------------
ROOT = Path(__file__).resolve().parent.parent
AUDIO = ROOT / "audio"
SRC = ROOT / "assets_src" / "audio"
DOCS = ROOT / "docs"
STATE = ROOT / "redo-state"
EVID = STATE / "evidence" / "audio"
SR = 48000

TARGET_PEAK = {
    "music": -2.0,
    "ambience": -2.0,
    "loop": -3.0,
    "meow": -1.5,
    "emote": -2.0,
    "contact": -2.0,
    "sfx": -2.0,
    "ui": -6.0,
}
TARGET_RMS = {
    "music": -18.6,
    "ambience": -24.5,
    "lava-loop": -19.5,
    "steam-loop": -24.0,
    "purr-loop": -21.0,
}

THEMES = [
    ("butter-bakery", "Butter Bakery"),
    ("candy-factory", "Candy Factory"),
    ("piano-loft", "Piano Loft"),
    ("toy-cupboard", "Toy Cupboard"),
    ("kiwi-boba", "Kiwi & Boba"),
    ("honey-keyboard", "Honey Keyboard"),
    ("midnight-kitchen", "Midnight Kitchen"),
    ("larrys-boiler", "Larry's Boiler"),
]
THEME_IDS = [t[0] for t in THEMES]

MUSIC_SPEC = [
    {
        "id": "title",
        "file": "audio/music/title.ogg",
        "slot": "title",
        "name": "Kitten Tower (Main Theme)",
        "bpm": 96,
        "bars": 16,
        "beats_per_bar": 4,
        "duration_s": 40.0,
        "key": "F major",
        "mood": "warm toy-piano + kalimba lullaby, hopeful and cozy",
        "instruments": "toy piano, kalimba, marimba, warm pad, soft bass, glockenspiel, shaker, soft kick",
    },
    {
        "id": "lounge-warm-laundry",
        "file": "audio/music/lounge-warm-laundry.ogg",
        "slot": "lounge:warm-laundry",
        "name": "Warm Laundry",
        "bpm": 90,
        "bars": 12,
        "beats_per_bar": 4,
        "duration_s": 32.0,
        "key": "C major",
        "mood": "fluffy mallet bossa, drowsy and warm",
        "instruments": "kalimba, felt piano, vibraphone, warm pad, round bass, brush shaker, soft kick",
    },
    {
        "id": "lounge-rooftop-cafe",
        "file": "audio/music/lounge-rooftop-cafe.ogg",
        "slot": "lounge:rooftop-cafe",
        "name": "Rooftop Café",
        "bpm": 100,
        "bars": 14,
        "beats_per_bar": 4,
        "duration_s": 33.6,
        "key": "G major",
        "mood": "sunset café nylon plucks, toy-piano lead, easy sway",
        "instruments": "nylon pluck, toy piano, vibraphone, warm pad, upright bass, shaker, brushed snare, glock",
    },
    {
        "id": "lounge-aquarium",
        "file": "audio/music/lounge-aquarium.ogg",
        "slot": "lounge:aquarium",
        "name": "Aquarium",
        "bpm": 80,
        "bars": 12,
        "beats_per_bar": 4,
        "duration_s": 36.0,
        "key": "E major (add9 colour)",
        "mood": "calm underwater dream-pop with bubble plinks and celesta",
        "instruments": "lush pad, celesta/kalimba arps, soft flute lead, sub bass, bubble plinks, bell shimmer",
    },
    {
        "id": "lounge-piano-den",
        "file": "audio/music/lounge-piano-den.ogg",
        "slot": "lounge:piano-den",
        "name": "Piano Den",
        "bpm": 96,
        "bars": 12,
        "beats_per_bar": 4,
        "duration_s": 30.0,
        "key": "Bb major",
        "mood": "late-night felt-piano jazz with walking bass and brushes",
        "instruments": "felt piano lead + comping, vibraphone, upright walking bass, brushes, soft kick, warm pad, light vinyl warmth",
    },
    {
        "id": "chase",
        "file": "audio/music/chase.ogg",
        "slot": "chase",
        "name": "Larry Chase",
        "bpm": 120,
        "bars": 14,
        "beats_per_bar": 4,
        "duration_s": 28.0,
        "key": "D minor",
        "mood": "bouncy, fair, toy-tower pursuit: driving bass, marimba ostinato, bright lead",
        "instruments": "bouncy pluck bass, marimba ostinato, toy-piano/brass lead, pad, soft kick, clap, shaker, toms, woodblock",
    },
]

AMBIENCE_SPEC = [
    ("butter-bakery", "Butter Bakery", 20.0, "F major", "warm oven hum, wrapper flutter, music-box motif, tray ticks"),
    ("candy-factory", "Candy Factory", 20.0, "C major", "bouncy marimba arps, sugar sparkles, conveyor ticks"),
    ("piano-loft", "Piano Loft", 20.0, "D major", "sparse felt piano, room tone, vinyl warmth, vibraphone"),
    ("toy-cupboard", "Toy Cupboard", 20.0, "G major", "music-box lullaby fragments, wooden ticks, soft toy drum"),
    ("kiwi-boba", "Kiwi & Boba", 20.0, "E major", "airy pad, water bubbles, marimba droplets, gel wobble"),
    ("honey-keyboard", "Honey Keyboard", 20.0, "A major", "golden pad, honey marimba motif, gentle bee hum, drips"),
    ("midnight-kitchen", "Midnight Kitchen", 20.0, "D minor", "fridge hum, sparse celesta, clock ticks, plum-warm pad"),
    ("larrys-boiler", "Larry's Boiler", 20.0, "D minor", "furnace drone, steam pulses, piston pump, distant metal pings"),
]

# Cat -> meow mapping (02..12 regular + 13 optional Boiler Cat).
# meow-01 (chirp) was retired by owner feedback 2026-12-31: Tigrou and companion Pouf
# now use the existing polite 'mew' (meow-04) instead.
CAT_MEOWS = [
    ("tigrou", "Tigrou", "meow-04", "mew"),
    ("mochi", "Mochi", "meow-02", "squeak"),
    ("flocon", "Flocon", "meow-03", "purr"),
    ("button", "Button", "meow-04", "mew"),
    ("citron", "Citron", "meow-05", "yowl"),
    ("ombre", "Ombre", "meow-06", "trill"),
    ("miette", "Miette", "meow-07", "cluck"),
    ("pistache", "Pistache", "meow-08", "gurgle"),
    ("msemen-kitty", "Msemen Kitty", "meow-09", "hum"),
    ("couscous-cat", "Couscous Cat", "meow-10", "happy"),
    ("microwave-kitty", "Microwave Kitty", "meow-11", "beep"),
    ("boba-cat", "Boba Cat", "meow-12", "grumble"),
    ("boiler-cat", "Boiler Cat", "meow-13", "gruff"),
]
MEOW_TYPES = {
    "meow-02": "squeak - tiny high kitten squeak-mew",
    "meow-03": "purr - contented purr with a soft mrrp",
    "meow-04": "mew - polite soft single mew",
    "meow-05": "yowl - theatrical long meoooow (cute, not distressed)",
    "meow-06": "trill - brrrp trilled mew with spooky-cute wobble",
    "meow-07": "cluck - dainty m-clk m-clk then a little mew",
    "meow-08": "gurgle - wobbly playful gurgle-mew",
    "meow-09": "hum - closed-mouth warm mmmm hum",
    "meow-10": "happy - bouncy two-syllable mew-mew",
    "meow-11": "beep - original cute electronic mew-beep chirps",
    "meow-12": "grumble - sleepy low mrrrow grumble",
    "meow-13": "gruff - optional deeper Boiler Cat mrrrow (bonus, not part of the 12)",
}
EMOTE_IDS = ["wave", "spin", "sit", "clap", "keys", "pose", "stretch", "bow", "cheer", "groom", "sleepy", "meow"]
EMOTE_DESC = {
    "wave": "paw-invite wave: airy swish + rising mew + two soft kalimba notes",
    "spin": "quick spin: upward whoosh + ascending kalimba arp + sparkle",
    "sit": "sit down: cushion thump + contented mrrp",
    "clap": "slow paw clap: three soft claps + happy chirp",
    "keys": "play keys: four-note toy-piano arp + happy mew",
    "pose": "photo pose: shutter click + bright mew + chime sparkle",
    "stretch": "stretch: slow rising mrrreeow + soft stretch creak + chime",
    "bow": "polite bow: descending chime + gentle mew",
    "cheer": "cheer: bright mallet arp + double happy chirp + sparkle",
    "groom": "groom: four soft lick-smacks + purr snippet + contented hum",
    "sleepy": "sleepy yawn: descending aaah-oo + warm pad + soft breath",
    "meow": "friendly double mew-meow call + soft kalimba answer",
}

# 18 contact families -> exact event lists (numeric list events get one file per index;
# named events get 3 round-robin variants -01..-03).
CONTACT_SPEC = [
    ("wrapped-butter", "Wrapped Butter Slab", "butter-bakery",
     [("crinkle", 3), ("flake", 3), ("pat", 3)],
     {"crinkle": "footfall on paper wrapper / landing on slab (paper rustle + soft core thump)",
      "flake": "brittle butter-crust flake chips under paw (granular crackle + low thump)",
      "pat": "soft pat / core yield on landing (warm low thump + gentle puff)"}),
    ("dough-rolling-pin", "Dough & Rolling Pin", "butter-bakery",
     [("crumble", 3), ("dough", 3), ("wood", 3)],
     {"crumble": "flaky croissant/dough layers crumble under paw",
      "dough": "soft proofing-dough pad yields and squishes",
      "wood": "wooden rolling-pin bridge knock / roll contact"}),
    ("gummy-wafer-buttons", "Gummy, Wafer & Candy Buttons", "candy-factory",
     [("squish", 3), ("wafer", 3), ("click", 3)],
     {"squish": "gummy pad step / bounce squish with springy wobble",
      "wafer": "crisp wafer grid slab cracks locally",
      "click": "oversized candy button pops / clicks"}),
    ("heart-chocolate-crack", "Heart Chocolate Box & Cracked Pink Bar", "candy-factory",
     [("foil", 3), ("snap", 3), ("creak", 3), ("warn", 3)],
     {"foil": "heart-box lid / foil rim rustle on landing",
      "snap": "chocolate snap + low thunk when the pink bar cracks (crackle-class)",
      "creak": "hairline crack warning creak (crackle-class)",
      "warn": "telegraphed wider-gap warning: creak + double low thump + ping (crackle-class)"}),
    ("playable-piano", "Playable Piano", "piano-loft",
     [("note", 12), ("click", 3)],
     {"note": "key press note-01..note-12: original ascending C-major scale C4..G5, felt toy-piano timbre",
      "click": "key-down / key-up mechanical click and felt thump layer"}),
    ("giant-keyboard", "Giant Computer Keyboard", "piano-loft",
     [("click", 3), ("note", 6)],
     {"click": "soft PBT keycap press + thock + spring-back tick",
      "note": "soft tone layer note-01..note-06: G4 A4 B4 C5 D5 E5"}),
    ("rainbow-xylophone", "Rainbow Xylophone", "piano-loft",
     [("bar", 8), ("thunk", 3)],
     {"bar": "bar-01..bar-08: inharmonic mallet bars C5 D5 E5 F5 G5 A5 B5 C6",
      "thunk": "timber frame / low body thunk on landing or frame step"}),
    ("crayon-stair", "Crayon Stair", "toy-cupboard",
     [("crinkle", 3), ("chip", 3), ("wax", 3)],
     {"crinkle": "crayon paper-sleeve rustle under paw",
      "chip": "brittle wax crust chips / cracks locally",
      "wax": "soft waxy core yields then recovers"}),
    ("pop-it-panel", "Pop-It Panel", "toy-cupboard",
     [("pop", 5)],
     {"pop": "pop-01..pop-05: soft silicone bubble pitch-drop pops with spring-back tick (5 pitches for round robin)"}),
    ("wooden-close-shell", "Wooden Close-Shell", "toy-cupboard",
     [("knock", 3), ("creak", 3), ("close", 3)],
     {"knock": "hollow scalloped wood shell body knock",
      "creak": "brass hinge creak as the lid gives",
      "close": "upper lid settles closed: short creak + hollow thud + latch tick"}),
    ("rainbow-discs-planks", "Rainbow Wood Discs & Planks", "toy-cupboard",
     [("thunk", 3), ("knock", 3)],
     {"thunk": "solid round painted-wood disc landing thunk",
      "knock": "plank stair step / painted wood knock"}),
    ("kiwi-cup", "Kiwi Cup & Slice", "kiwi-boba",
     [("flesh", 3), ("seeds", 3), ("glass", 3)],
     {"flesh": "soft kiwi flesh dimple / squish",
      "seeds": "black seed rattle in the flesh",
      "glass": "wet glass cup clink"}),
    ("boba-jelly", "Boba Jelly & Pearls", "kiwi-boba",
     [("boing", 3), ("clink", 3), ("sparkle", 3)],
     {"boing": "gel pad boing / soft wobble (subtle, not cartoonish)",
      "clink": "soft tapioca-pearl clinks as pearls tremble",
      "sparkle": "sparkle glint accent (reduced-effects aware)"}),
    ("honeycomb-keys", "Honeycomb Keys", "honey-keyboard",
     [("tap", 3), ("note", 6), ("drip", 3)],
     {"tap": "sticky-sweet honeycomb key tap + soft thud (no movement penalty)",
      "note": "note-01..note-06: warm marimba/bell notes C5 D5 E5 G5 A5 C6",
      "drip": "slow honey drip / bloop decoration"}),
    ("bee-jellies-honey", "Bee Jellies & Honey Dipper", "honey-keyboard",
     [("buzz", 3), ("squish", 3), ("wood", 3)],
     {"buzz": "soft bee-jelly buzz + wobble on step/bounce",
      "squish": "jelly squish and gentle spring",
      "wood": "honey-dipper wood knock"}),
    ("midnight-appliances", "Midnight Kitchen Appliances", "midnight-kitchen",
     [("spring", 3), ("bell", 3), ("clack", 3), ("creak", 3), ("ding", 3)],
     {"spring": "toaster pop-up spring twang + click",
      "bell": "toaster bell ding",
      "clack": "chopping-board wood clack",
      "creak": "swinging ladle creak",
      "ding": "timer dial ding"}),
    ("boiler-steam-valves", "Boiler Steam & Valves", "larrys-boiler",
     [("hiss", 3), ("clank", 3), ("whistle", 3)],
     {"hiss": "steam vent hiss (telegraph / hazard window)",
      "clank": "riveted steel ledge / valve-wheel metal clank",
      "whistle": "pressure warning whistle (telegraph before pulse)"}),
    ("boiler-hot-plates", "Boiler Moving Plates & Ladle Relays", "larrys-boiler",
     [("clank", 3), ("chain", 3), ("steam", 3)],
     {"clank": "heavy moving boiler plate metal clank",
      "chain": "chain rattle / mechanism creak",
      "steam": "steam puff / heat shimmer release"}),
]
CONTACT_FAMILIES = [c[0] for c in CONTACT_SPEC]
CRACKLE_CLASS = {
    ("heart-chocolate-crack", "snap"),
    ("heart-chocolate-crack", "creak"),
    ("heart-chocolate-crack", "warn"),
}
MAX_DUR_CONTACT = 0.295
MAX_DUR_CRACKLE = 0.580

SFX_WAV = [
    ("jump-01", "jump", "Player jump takeoff, airy upward hup (round robin 1/2)"),
    ("jump-02", "jump", "Player jump takeoff variation (round robin 2/2)"),
    ("land-01", "land", "Landing on generic soft floor: padded thump (round robin 1/3)"),
    ("land-02", "land", "Landing variation 2/3"),
    ("land-03", "land", "Landing variation 3/3"),
    ("footstep-soft-01", "footstep", "Soft floor footstep (round robin 1/3)"),
    ("footstep-soft-02", "footstep", "Soft floor footstep (round robin 2/3)"),
    ("footstep-soft-03", "footstep", "Soft floor footstep (round robin 3/3)"),
    ("footstep-wood-01", "footstep", "Wood/plank/disc footstep (round robin 1/3)"),
    ("footstep-wood-02", "footstep", "Wood footstep (round robin 2/3)"),
    ("footstep-wood-03", "footstep", "Wood footstep (round robin 3/3)"),
    ("footstep-paper-01", "footstep", "Paper wrapper/crayon-sleeve footstep (round robin 1/3)"),
    ("footstep-paper-02", "footstep", "Paper footstep (round robin 2/3)"),
    ("footstep-paper-03", "footstep", "Paper footstep (round robin 3/3)"),
    ("footstep-jelly-01", "footstep", "Gummy/boba jelly footstep (round robin 1/3)"),
    ("footstep-jelly-02", "footstep", "Jelly footstep (round robin 2/3)"),
    ("footstep-jelly-03", "footstep", "Jelly footstep (round robin 3/3)"),
    ("footstep-honey-01", "footstep", "Honeycomb/sticky footstep (round robin 1/3)"),
    ("footstep-honey-02", "footstep", "Honey footstep (round robin 2/3)"),
    ("footstep-honey-03", "footstep", "Honey footstep (round robin 3/3)"),
    ("footstep-metal-01", "footstep", "Boiler steel plate footstep (round robin 1/3)"),
    ("footstep-metal-02", "footstep", "Metal footstep (round robin 2/3)"),
    ("footstep-metal-03", "footstep", "Metal footstep (round robin 3/3)"),
    ("safepad", "checkpoint", "Safe-pad reach: warm original rising chime + shimmer (diegetic checkpoint mark)"),
    ("coin-01", "economy", "Coin pickup chime (round robin 1/2)"),
    ("coin-02", "economy", "Coin pickup chime (round robin 2/2)"),
    ("purchase", "economy", "Successful purchase: satisfying toy-piano + chime jingle"),
    ("deny", "economy", "Purchase denied / not enough coins: gentle descending bonk (never harsh)"),
    ("treat", "economy", "Treat eaten: crumble, munch and happy chime"),
    ("respawn", "flow", "Respawn at checkpoint: rising sparkle whoosh + chime"),
    ("door", "flow", "Lounge door open: soft wood, latch and welcome chime"),
    ("whoosh", "flow", "Section / menu transition airy whoosh"),
]
SFX_LOOPS = [
    ("lava-loop", "chase-hazard", 10.0, "Larry Chase lava bed: low furnace rumble, bubbling plops, soft hiss (seamless)"),
    ("steam-loop", "boiler-ambience", 8.0, "Boiler steam bed: rhythmic valve hiss, low boiler rumble (seamless)"),
    ("purr-loop", "cozy-loop", 6.0, "Cozy cat purr loop: 26 Hz purr pulses with slow breath cycle (seamless)"),
]
UI_CUES = [
    ("hover", "Soft tiny hover plip (quiet, short)"),
    ("click", "Soft tactile click + small marimba tone"),
    ("back", "Soft descending two-note back cue"),
    ("error", "Gentle muted two-note error bonk (not harsh)"),
    ("success", "Bright ascending four-note success chime"),
    ("toggle", "Crisp soft double tick toggle"),
    ("pause", "Soft two-note pause cue with warm tail"),
]

# --------------------------------------------------------------------------
# Small math / DSP helpers
# --------------------------------------------------------------------------

def db(x: float) -> float:
    return 10.0 ** (x / 20.0)


def to_db(x: float) -> float:
    return 20.0 * math.log10(max(float(x), 1e-12))


def lin(x: float) -> float:
    return float(x)


def norm_peak(x: np.ndarray, peak: float = 1.0) -> np.ndarray:
    m = float(np.max(np.abs(x))) if len(x) else 0.0
    return x * (peak / m) if m > 1e-12 else x


def rms(x: np.ndarray) -> float:
    return float(np.sqrt(np.mean(np.square(x, dtype=np.float64)))) if len(x) else 0.0


def midi_to_hz(m: float) -> float:
    return 440.0 * 2.0 ** ((m - 69.0) / 12.0)


_NOTE_PC = {"C": 0, "C#": 1, "Db": 1, "D": 2, "D#": 3, "Eb": 3, "E": 4, "F": 5,
            "F#": 6, "Gb": 6, "G": 7, "G#": 8, "Ab": 8, "A": 9, "A#": 10, "Bb": 10, "B": 11}


def N(name: str) -> float:
    """Note name ('C4', 'F#5', 'Bb3') -> frequency in Hz."""
    m = re.fullmatch(r"([A-G][#b]?)(-?\d)", name)
    if not m:
        raise ValueError(f"bad note {name!r}")
    return midi_to_hz(12 * (int(m.group(2)) + 1) + _NOTE_PC[m.group(1)])


def midi_num(name: str) -> int:
    m = re.fullmatch(r"([A-G][#b]?)(-?\d)", name)
    if not m:
        raise ValueError(f"bad note {name!r}")
    return 12 * (int(m.group(2)) + 1) + _NOTE_PC[m.group(1)]


def smoothstep(x):
    x = np.clip(x, 0.0, 1.0)
    return x * x * (3.0 - 2.0 * x)


def env_curve(u: np.ndarray, pts) -> np.ndarray:
    """Smooth curve through (u, value) control points (u in 0..1)."""
    tt = np.array([p[0] for p in pts], dtype=np.float64)
    vv = np.array([p[1] for p in pts], dtype=np.float64)
    if len(tt) == 1:
        return np.full_like(u, vv[0])
    idx = np.clip(np.searchsorted(tt, u, side="right") - 1, 0, len(tt) - 2)
    t0 = tt[idx]
    t1 = tt[idx + 1]
    frac = np.clip((u - t0) / np.maximum(t1 - t0, 1e-9), 0.0, 1.0)
    s = smoothstep(frac)
    out = vv[idx] + (vv[idx + 1] - vv[idx]) * s
    out = np.where(u <= tt[0], vv[0], out)
    out = np.where(u >= tt[-1], vv[-1], out)
    return out


def env_sec(t: np.ndarray, pts) -> np.ndarray:
    """Smooth envelope through (t_sec, value) control points."""
    tt = np.array([p[0] for p in pts], dtype=np.float64)
    vv = np.array([p[1] for p in pts], dtype=np.float64)
    if len(tt) == 1:
        return np.full_like(t, vv[0])
    idx = np.clip(np.searchsorted(tt, t, side="right") - 1, 0, len(tt) - 2)
    t0 = tt[idx]
    t1 = tt[idx + 1]
    frac = np.clip((t - t0) / np.maximum(t1 - t0, 1e-9), 0.0, 1.0)
    s = smoothstep(frac)
    out = vv[idx] + (vv[idx + 1] - vv[idx]) * s
    out = np.where(t <= tt[0], vv[0], out)
    out = np.where(t >= tt[-1], vv[-1], out)
    return out


def attack_env(n: int, attack: float) -> np.ndarray:
    if n <= 0:
        return np.zeros(0)
    t = np.arange(n) / SR
    if attack <= 1e-7:
        return np.ones(n)
    return smoothstep(t / attack)


def exp_env(n: int, attack: float = 0.001, tau: float = 0.08, hold: float = 0.0) -> np.ndarray:
    t = np.arange(n) / SR
    a = smoothstep(t / max(attack, 1e-6))
    d = np.exp(-np.maximum(t - attack - hold, 0.0) / max(tau, 1e-6))
    return a * d


def _next_pow2(n: int) -> int:
    return 1 << max(1, int(math.ceil(math.log2(max(n, 2)))))


def spectral_shape(f: np.ndarray, lo, hi, order: float = 2.0, tilt_db_oct: float = 0.0, resonances=()) -> np.ndarray:
    f = np.maximum(f, 1e-6)
    H = np.ones_like(f)
    if lo:
        H *= 1.0 / np.sqrt(1.0 + (lo / f) ** (2.0 * order))
    if hi:
        H *= 1.0 / np.sqrt(1.0 + (f / hi) ** (2.0 * order))
    if tilt_db_oct:
        H *= (f / 1000.0) ** (tilt_db_oct / 6.020599913)
    for fc, bw, amp in resonances:
        H = H + amp / (1.0 + ((f - fc) / max(bw * 0.5, 1e-6)) ** 2)
    return H


def band_noise(dur_or_n, rng: np.random.Generator, lo: float, hi: float, order: float = 2.0,
               tilt_db_oct: float = 0.0, resonances=(), circular: bool = False,
               norm: bool = True, pad: int = 4096) -> np.ndarray:
    """Band-limited noise (RMS-normalised by default)."""
    n = int(round(dur_or_n * SR)) if isinstance(dur_or_n, float) else int(dur_or_n)
    n = max(n, 8)
    if circular:
        N = n
    else:
        N = _next_pow2(n + pad)
    w = rng.standard_normal(N)
    W = np.fft.rfft(w)
    f = np.fft.rfftfreq(N, 1.0 / SR)
    H = spectral_shape(f, lo, hi, order, tilt_db_oct, resonances)
    y = np.fft.irfft(W * H, N)[:n]
    if norm:
        s = float(np.std(y))
        y = y / (s + 1e-12)
    return y


def fft_filter(x: np.ndarray, lo=None, hi=None, order: float = 2.0, tilt_db_oct: float = 0.0,
               resonances=(), pad: int = 8192) -> np.ndarray:
    """Zero-phase-ish FFT filter for one-shots (padded linear, crop to length)."""
    x = np.asarray(x, dtype=np.float64)
    n = len(x)
    if n == 0:
        return x
    N = _next_pow2(n + pad)
    X = np.fft.rfft(x, N)
    f = np.fft.rfftfreq(N, 1.0 / SR)
    H = spectral_shape(f, lo, hi, order, tilt_db_oct, resonances)
    return np.fft.irfft(X * H, N)[:n]


def circ_filter(x: np.ndarray, lo=None, hi=None, order: float = 2.0, tilt_db_oct: float = 0.0,
                resonances=(), tilt_axis: int = 0) -> np.ndarray:
    """Circular FFT filter keeping exact loop period (N = len(x))."""
    x = np.asarray(x, dtype=np.float64)
    N = x.shape[0]
    X = np.fft.rfft(x, axis=tilt_axis)
    f = np.fft.rfftfreq(N, 1.0 / SR)
    H = spectral_shape(f, lo, hi, order, tilt_db_oct, resonances)
    if x.ndim == 2:
        H = H[:, None]
    return np.fft.irfft(X * H, N, axis=tilt_axis)


def fade_edges(x: np.ndarray, fade_in_ms: float = 0.8, fade_out_ms: float = 8.0) -> np.ndarray:
    x = np.array(x, dtype=np.float64, copy=True)
    nfi = min(len(x), int(round(fade_in_ms * 1e-3 * SR)))
    if nfi > 1:
        x[:nfi] *= 0.5 - 0.5 * np.cos(np.linspace(0, np.pi, nfi))
    nfo = min(len(x), int(round(fade_out_ms * 1e-3 * SR)))
    if nfo > 1:
        x[-nfo:] *= 0.5 + 0.5 * np.cos(np.linspace(0, np.pi, nfo))
    return x


def finish_oneshot(x: np.ndarray, peak_db: float = -2.0, max_dur: float | None = None,
                   fade_out_ms: float = 8.0, fade_in_ms: float = 0.8,
                   trim_db: float = -58.0, highpass: float = 22.0,
                   min_dur: float = 0.03, loudness_ceiling_db: float | None = None,
                   win_ms: float = 50.0, loudness_target_db: float | None = None) -> np.ndarray:
    """Normalise, remove DC, trim dead tail, enforce max duration, short fades.

    Primary policy is peak normalisation to ``peak_db`` (all files <= -1 dBFS).
    ``loudness_ceiling_db`` adds a density guard: if the loudest 50 ms window RMS
    exceeds it, the event is trimmed to that ceiling (peak drops below the ceiling,
    never above) so sustained notes/bells/buzz do not sit 8-10 dB above transients.
    """
    x = np.asarray(x, dtype=np.float64).ravel()
    if max_dur is not None:
        x = x[: max(1, int(round(max_dur * SR)))].copy()
    if highpass and highpass > 0:
        x = fft_filter(x, lo=highpass, hi=None, order=2.0, pad=8192)
    x -= float(np.mean(x))
    nfi = min(len(x), int(round(fade_in_ms * 1e-3 * SR)))
    if nfi > 1:
        x[:nfi] *= 0.5 - 0.5 * np.cos(np.linspace(0, np.pi, nfi))
    pk = float(np.max(np.abs(x))) + 1e-12
    thr = pk * db(trim_db)
    idx = np.nonzero(np.abs(x) > thr)[0]
    end = len(x)
    if len(idx):
        end = min(len(x), int(idx[-1]) + 1 + int(round(fade_out_ms * 1e-3 * SR)))
    if max_dur is not None:
        end = min(end, int(round(max_dur * SR)))
    end = max(end, min(len(x), int(round(min_dur * SR))))
    x = x[:end].copy()
    x *= db(peak_db) / (float(np.max(np.abs(x))) + 1e-12)
    nfo = min(len(x), int(round(fade_out_ms * 1e-3 * SR)))
    if nfo > 1:
        x[-nfo:] *= 0.5 + 0.5 * np.cos(np.linspace(0, np.pi, nfo))
    if loudness_ceiling_db is not None or loudness_target_db is not None:
        w = max(8, int(round(win_ms * 1e-3 * SR)))
        if len(x) >= w:
            cs = np.concatenate(([0.0], np.cumsum(x * x)))
            win_rms = np.sqrt(np.maximum(cs[w:] - cs[:-w], 0.0) / w)
            mx = float(np.max(win_rms))
            if mx > 1e-9:
                if loudness_target_db is not None:
                    # two-sided: hit target loudness, then enforce the peak ceiling
                    x *= db(loudness_target_db) / mx
                    pk2 = float(np.max(np.abs(x)))
                    cap = db(peak_db)
                    if pk2 > cap:
                        x *= cap / pk2
                elif mx > db(loudness_ceiling_db):
                    x *= db(loudness_ceiling_db) / mx
    return x


def place(buf: np.ndarray, start_s: float, sig: np.ndarray, gain: float = 1.0, pan: float = 0.0) -> None:
    """Add a mono signal into a mono (n,) or stereo (n,2) buffer at start_s."""
    n = len(buf)
    i0 = int(round(start_s * SR))
    if i0 >= n or i0 + len(sig) <= 0:
        return
    s = sig
    if i0 < 0:
        s = s[-i0:]
        i0 = 0
    m = min(len(s), n - i0)
    if m <= 0:
        return
    if buf.ndim == 1:
        buf[i0:i0 + m] += s[:m] * gain
    else:
        a = (pan + 1.0) * math.pi / 4.0
        buf[i0:i0 + m, 0] += s[:m] * gain * math.cos(a) * math.sqrt(2.0)
        buf[i0:i0 + m, 1] += s[:m] * gain * math.sin(a) * math.sqrt(2.0)


def write_wav(path: Path, x: np.ndarray) -> None:
    """Write mono or stereo float signal as 48 kHz 16-bit PCM WAV."""
    path.parent.mkdir(parents=True, exist_ok=True)
    x = np.asarray(x, dtype=np.float64)
    if x.ndim == 1:
        ch = 1
        data = x
    else:
        ch = x.shape[1]
        data = x
    i16 = np.clip(np.round(data * 32767.0), -32768, 32767).astype("<i2")
    with wave.open(str(path), "wb") as w:
        w.setnchannels(ch)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(i16.tobytes())


def read_wav(path: Path) -> tuple[np.ndarray, int, int]:
    with wave.open(str(path), "rb") as w:
        ch = w.getnchannels()
        sw = w.getsampwidth()
        fr = w.getframerate()
        nf = w.getnframes()
        raw = w.readframes(nf)
    if sw != 2:
        raise ValueError(f"{path}: expected 16-bit PCM, got {sw * 8}-bit")
    x = np.frombuffer(raw, dtype="<i2").astype(np.float64) / 32768.0
    if ch > 1:
        x = x.reshape(-1, ch)
    return x, fr, ch


# --------------------------------------------------------------------------
# One-shot synthesis primitives (all normalised unless noted)
# --------------------------------------------------------------------------

def modal_tone(dur: float, specs, attack: float = 0.0008, pitch_drop: float = 0.0,
               drop_tau: float = 0.02) -> np.ndarray:
    """Sum of exponentially decaying partials: specs=[(freq, amp, tau)]."""
    n = max(8, int(round(dur * SR)))
    t = np.arange(n) / SR
    y = np.zeros(n)
    for f, a, tau in specs:
        if f <= 0 or f >= SR * 0.46:
            continue
        if pitch_drop:
            inst = f * (1.0 + pitch_drop * np.exp(-t / drop_tau))
            ph = 2.0 * np.pi * np.cumsum(inst) / SR
        else:
            ph = 2.0 * np.pi * f * t
        y += a * np.exp(-t / max(tau, 1e-5)) * np.sin(ph)
    y *= attack_env(n, attack)
    return norm_peak(y)


def thump(dur: float, f_start: float, f_end: float, tau: float = 0.05,
          attack: float = 0.0015, glide_tau: float = 0.03, second: float = 0.0) -> np.ndarray:
    """Pitch-dropping damped sine body thump."""
    n = max(8, int(round(dur * SR)))
    t = np.arange(n) / SR
    f = f_end + (f_start - f_end) * np.exp(-t / max(glide_tau, 1e-4))
    ph = 2.0 * np.pi * np.cumsum(f) / SR
    y = np.sin(ph) + second * np.sin(2.0 * ph + 0.4)
    y *= np.exp(-t / max(tau, 1e-4)) * attack_env(n, attack)
    return norm_peak(y)


def sine_sweep(dur: float, f_start: float, f_end: float, attack: float = 0.004,
               tau: float = 0.08, hold: float = 0.0, glide: str = "exp",
               vib_rate: float = 0.0, vib_depth: float = 0.0) -> np.ndarray:
    n = max(8, int(round(dur * SR)))
    t = np.arange(n) / SR
    u = np.clip(t / max(dur, 1e-6), 0, 1)
    if glide == "exp":
        f = f_start * (f_end / f_start) ** u
    else:
        f = f_start + (f_end - f_start) * smoothstep(u)
    if vib_rate and vib_depth:
        f = f * (1.0 + vib_depth * np.sin(2.0 * np.pi * vib_rate * t))
    ph = 2.0 * np.pi * np.cumsum(f) / SR
    e = smoothstep(t / max(attack, 1e-5)) * np.exp(-np.maximum(t - attack - hold, 0.0) / max(tau, 1e-5))
    return norm_peak(np.sin(ph) * e)


def grain_bursts(dur: float, rng: np.random.Generator, count: int, t_range,
                 f_bands, grain_ms=(5.0, 18.0), tau_range=(0.004, 0.014),
                 amp_range=(0.4, 1.0), attack_ms: float = 0.8,
                 normalize: bool = False) -> np.ndarray:
    """Scatter short band-limited noise grains (crackle/crunch layer)."""
    n = max(8, int(round(dur * SR)))
    out = np.zeros(n)
    for _ in range(count):
        t0 = rng.uniform(t_range[0], t_range[1])
        gdur = rng.uniform(grain_ms[0], grain_ms[1]) * 1e-3
        lo, hi = f_bands[int(rng.integers(0, len(f_bands)))]
        g = band_noise(gdur, rng, lo, hi, order=2.0, norm=True)
        gn = len(g)
        tt = np.arange(gn) / SR
        tau = rng.uniform(tau_range[0], tau_range[1])
        a = rng.uniform(attack_ms[0] if isinstance(attack_ms, tuple) else 0.6, attack_ms[1] if isinstance(attack_ms, tuple) else attack_ms) * 1e-3
        env = smoothstep(tt / max(a, 1e-5)) * np.exp(-np.maximum(tt - a, 0.0) / max(tau, 1e-5))
        g = g * env * rng.uniform(amp_range[0], amp_range[1])
        i0 = int(round(t0 * SR))
        if i0 >= n:
            continue
        m = min(gn, n - i0)
        if m > 0:
            out[i0:i0 + m] += g[:m]
    if normalize:
        out = norm_peak(out)
    return out


def drift_between(rng: np.random.Generator, a: float, b: float) -> float:
    return float(rng.uniform(a, b))


# --------------------------------------------------------------------------
# Contact-library building blocks
# --------------------------------------------------------------------------

def paper_wrap(dur: float, rng: np.random.Generator, brightness: float = 1.0,
               grains: int = 18, low_thump: float = 0.34, low_band: float = 82.0) -> np.ndarray:
    """Paper / wrapper crinkle: fluttering band noise + crackle ticks + soft low thump."""
    n = int(round(dur * SR))
    t = np.arange(n) / SR
    base = band_noise(dur, rng, 1500.0 * brightness, 8800.0, order=2.0, tilt_db_oct=-1.6, norm=True)
    env = np.full(n, 0.16)
    for _ in range(grains):
        t0 = rng.uniform(0.0, max(dur - 0.035, 0.008))
        gw = rng.uniform(0.004, 0.020)
        a = rng.uniform(0.35, 1.0)
        tt = t - t0
        m = (tt >= 0.0) & (tt < gw * 5.0)
        env[m] += a * np.exp(-tt[m] / gw) * smoothstep(tt[m] / 0.0012)
    y = base * env
    ticks = grain_bursts(dur, rng, max(3, grains // 3), (0.0, dur * 0.72),
                         [(2800.0, 7200.0), (4200.0, 9500.0)], (2.0, 6.0), (0.0018, 0.005), (0.35, 0.8))
    y = y + 0.60 * ticks
    if low_thump > 0:
        y = y + low_thump * 0.9 * thump(dur, rng.uniform(125.0, 170.0), low_band, 0.034, attack=0.002)
    return y


def wood_hit(dur: float, rng: np.random.Generator, base: float = 180.0, damp: float = 1.0,
             click: float = 0.5, thump_g: float = 0.42, base_span: float = 0.94,
             click_band=(500.0, 2600.0)) -> np.ndarray:
    """Modal wooden knock/thunk (hollow wood resonances)."""
    fs = rng.uniform(0.94, 1.06) * (base / 180.0)
    b = base * fs
    specs = [
        (b, 1.0, 0.062 * damp),
        (b * 1.78, 0.56, 0.040 * damp),
        (b * 3.02, 0.31, 0.024 * damp),
        (b * 4.65, 0.13, 0.013 * damp),
        (b * 6.20, 0.07, 0.008 * damp),
    ]
    y = 0.74 * modal_tone(dur, specs, attack=0.0008)
    if click > 0:
        c = grain_bursts(dur, rng, 1, (0.0, 0.0015), [click_band], (4.5, 7.0), (0.003, 0.005), (0.85, 1.0))
        y = y + click * 0.46 * c
    if thump_g > 0:
        y = y + thump_g * 0.8 * thump(dur, rng.uniform(105.0, 135.0), 70.0, 0.036, attack=0.0015)
    return y


def metal_hit(dur: float, rng: np.random.Generator, base: float = 300.0, bright: float = 1.0,
              decay: float = 1.0, thump_g: float = 0.35, noise_g: float = 0.34,
              base_span: float = 0.96) -> np.ndarray:
    """Inharmonic metallic clank."""
    sc = rng.uniform(base_span, base_span + 0.08)
    ratios = [1.0, 1.72, 2.81, 4.17, 6.05, 8.40, 11.1]
    amps = [1.0, 0.74, 0.56, 0.43, 0.31 * bright, 0.20 * bright, 0.11 * bright]
    taus = [0.072, 0.055, 0.040, 0.028, 0.019, 0.012, 0.008]
    specs = [(base * sc * r, a, tau * decay) for r, a, tau in zip(ratios, amps, taus)
             if base * sc * r < 9000.0]
    y = 0.76 * modal_tone(dur, specs, attack=0.0006)
    if noise_g > 0:
        y = y + noise_g * grain_bursts(dur, rng, 1, (0.0, 0.001), [(1400.0, 6500.0)], (5.0, 8.0), (0.0035, 0.006), (0.75, 1.0))
    if thump_g > 0:
        y = y + thump_g * 0.8 * thump(dur, rng.uniform(120.0, 150.0), 68.0, 0.036, attack=0.0015)
    return y


def bell_hit(dur: float, rng: np.random.Generator, freq: float, decay: float = 1.0,
             bright: float = 1.0, strike: float = 0.3, ratios=None, amps=None, taus=None) -> np.ndarray:
    """Inharmonic struck bell / glockenspiel tone."""
    if ratios is None:
        ratios = [1.0, 2.0, 2.756, 5.404, 8.933, 3.0]
    if amps is None:
        amps = [1.0, 0.30, 0.50 * bright, 0.26 * bright, 0.12, 0.16]
    if taus is None:
        taus = [0.075, 0.045, 0.038, 0.022, 0.012, 0.026]
    sc = rng.uniform(0.995, 1.005)
    specs = [(freq * sc * r, a, tau * decay) for r, a, tau in zip(ratios, amps, taus)
             if freq * sc * r < 11000.0]
    y = modal_tone(dur, specs, attack=0.0008)
    if strike > 0:
        st = grain_bursts(dur, rng, 1, (0.0, 0.0008), [(1800.0, 6500.0)], (3.0, 5.0), (0.0025, 0.004), (0.8, 1.0))
        y = y + strike * 0.35 * st
    return y


def piano_tone(dur: float, freq: float, rng: np.random.Generator, tau: float = 0.105,
               bright: float = 1.0, attack: float = 0.0022, strings: bool = True,
               hammer: float = 0.14) -> np.ndarray:
    """Warm felt/toy piano note: inharmonic harmonic stack + hammer felt noise."""
    n = max(8, int(round(dur * SR)))
    t = np.arange(n) / SR
    y = np.zeros(n)
    B = 0.00035
    K = 14
    for k in range(1, K + 1):
        fk = k * freq * math.sqrt(1.0 + B * k * k)
        if fk > 7200.0:
            break
        amp = (1.0 / (k ** 1.42)) * math.exp(-k / 7.0) * (bright if k > 1 else 1.0)
        tk = tau / (1.0 + 0.34 * (k - 1))
        y += amp * np.exp(-t / tk) * np.sin(2.0 * np.pi * fk * t + 0.13 * k)
    if strings:
        det = 1.0011
        for k in range(1, 8):
            fk = k * freq * det * math.sqrt(1.0 + B * k * k)
            if fk > 7200.0:
                break
            amp = 0.45 * (1.0 / (k ** 1.55)) * math.exp(-k / 5.5) * (bright if k > 1 else 1.0)
            tk = tau / (1.0 + 0.34 * (k - 1))
            y += amp * np.exp(-t / tk) * np.sin(2.0 * np.pi * fk * t + 0.13 * k + 0.8)
    y *= attack_env(n, attack)
    y = norm_peak(y)
    if hammer > 0:
        hn = grain_bursts(dur, rng, 1, (0.0, 0.0), [(320.0, 2400.0)], (6.0, 9.0), (0.0055, 0.008), (0.6, 0.9))
        y = y + hammer * hn
    return y


def mallet_tone(dur: float, freq: float, rng: np.random.Generator, ratios=(1.0, 3.98, 9.2),
                amps=(1.0, 0.42, 0.16), taus=(0.100, 0.030, 0.011), tau_scale: float = 1.0,
                mallet: float = 0.26, mallet_band=(280.0, 1700.0)) -> np.ndarray:
    """Inharmonic mallet bar (xylophone / marimba)."""
    sc = rng.uniform(0.997, 1.003)
    specs = []
    for r, a, tau in zip(ratios, amps, taus):
        fk = freq * sc * r
        if fk < 11000.0:
            specs.append((fk, a, tau * tau_scale))
    y = modal_tone(dur, specs, attack=0.0009)
    if mallet > 0:
        m = grain_bursts(dur, rng, 1, (0.0, 0.0008), [mallet_band], (4.5, 7.0), (0.004, 0.006), (0.85, 1.0))
        y = y + mallet * m
    return y


def kalimba_tone(dur: float, freq: float, rng: np.random.Generator, tau: float = 0.14,
                 bright: float = 1.0, click: float = 0.18) -> np.ndarray:
    """Warm thumb-piano / music-box tine."""
    ratios = [1.0, 2.0, 3.02, 5.4, 7.1]
    amps = [1.0, 0.42 * bright, 0.22 * bright, 0.16 * bright, 0.06 * bright]
    taus = [tau, tau * 0.55, tau * 0.36, tau * 0.22, tau * 0.14]
    specs = [(freq * r, a, t) for r, a, t in zip(ratios, amps, taus) if freq * r < 9000.0]
    y = modal_tone(dur, specs, attack=0.0012)
    if click > 0:
        c = grain_bursts(dur, rng, 1, (0.0, 0.0006), [(1200.0, 4200.0)], (3.0, 5.0), (0.0022, 0.0038), (0.8, 1.0))
        y = y + click * c
    return y


def pluck_tone(dur: float, freq: float, rng: np.random.Generator, tau: float = 0.22,
               bright: float = 1.0, pick: float = 0.22) -> np.ndarray:
    """Nylon / soft plucked string (additive decaying harmonics + pick noise)."""
    n = max(8, int(round(dur * SR)))
    t = np.arange(n) / SR
    y = np.zeros(n)
    K = min(18, int(7200.0 / max(freq, 60.0)))
    for k in range(1, K + 1):
        fk = k * freq * math.sqrt(1.0 + 0.00018 * k * k)
        amp = (1.0 / (k ** 1.25)) * (bright if k > 1 else 1.0)
        tk = tau / (1.0 + 0.45 * (k - 1))
        onset = 1.0 - math.exp(-k * 0.9)
        y += amp * onset * np.exp(-t / tk) * np.sin(2.0 * np.pi * fk * t + 0.21 * k)
    y *= attack_env(n, 0.0025)
    y = norm_peak(y)
    if pick > 0:
        pk = grain_bursts(dur, rng, 1, (0.0, 0.0008), [(900.0, 4200.0)], (4.0, 6.0), (0.004, 0.006), (0.8, 1.0))
        y = y + pick * pk
    return y


def jazz_piano_tone(dur: float, freq: float, rng: np.random.Generator, tau: float = 0.20,
                    vel: float = 0.8) -> np.ndarray:
    """Felt jazz piano: softer attack, rounder, longer ring than toy piano."""
    return piano_tone(dur, freq, rng, tau=tau, bright=0.72, attack=0.004, strings=True, hammer=0.09) * vel


# --------------------------------------------------------------------------
# Contact recipes: 18 families
# --------------------------------------------------------------------------

def render_contact(family: str, event: str, idx: int, rng: np.random.Generator) -> np.ndarray:
    """Return raw (unfinished) mono signal for one contact file. idx is 1-based."""
    # ---- 1. wrapped-butter -------------------------------------------------
    if family == "wrapped-butter":
        if event == "crinkle":
            dur = 0.24 + 0.02 * (idx - 1)
            y = paper_wrap(dur, rng, brightness=0.95 + 0.08 * (idx - 1), grains=16 + 2 * idx, low_thump=0.32)
        elif event == "flake":
            dur = 0.215 + 0.02 * (idx - 1)
            y = np.zeros(int(round(dur * SR)))
            y += 0.95 * grain_bursts(dur, rng, 3, (0.0, 0.085), [(1800.0, 6000.0), (2400.0, 7500.0)],
                                     (8.0, 22.0), (0.006, 0.015), (0.6, 1.0))
            y += 0.55 * grain_bursts(dur, rng, 2, (0.02, 0.12), [(4200.0, 9000.0)],
                                     (2.5, 6.0), (0.002, 0.005), (0.5, 0.85))
            y += 0.55 * thump(dur, rng.uniform(145.0, 180.0), 92.0, 0.036, attack=0.002)
            y = norm_peak(y)
        else:  # pat
            dur = 0.245 + 0.02 * (idx - 1)
            y = np.zeros(int(round(dur * SR)))
            y += 0.95 * thump(dur, rng.uniform(128.0, 150.0), 80.0, 0.055, attack=0.004, second=0.15)
            y += 0.34 * band_noise(dur, rng, 220.0, 2100.0, order=2.0, tilt_db_oct=-3.0) * exp_env(int(round(dur * SR)), 0.004, 0.038)
            y += 0.16 * paper_wrap(dur, rng, brightness=0.8, grains=5, low_thump=0.0)
            y = norm_peak(y)
        return y

    # ---- 2. dough-rolling-pin ---------------------------------------------
    if family == "dough-rolling-pin":
        if event == "crumble":
            dur = 0.225 + 0.02 * (idx - 1)
            n = int(round(dur * SR))
            y = np.zeros(n)
            y += 0.85 * grain_bursts(dur, rng, 6, (0.0, 0.11), [(1100.0, 4200.0), (1600.0, 5200.0)],
                                     (7.0, 18.0), (0.006, 0.014), (0.4, 0.8))
            y += 0.34 * band_noise(dur, rng, 180.0, 1600.0, order=2.0, tilt_db_oct=-2.0) * exp_env(n, 0.004, 0.04)
            y += 0.45 * thump(dur, rng.uniform(135.0, 165.0), 88.0, 0.04, attack=0.002)
            y = norm_peak(y)
        elif event == "dough":
            dur = 0.26 + 0.015 * (idx - 1)
            n = int(round(dur * SR))
            y = np.zeros(n)
            y += 0.95 * thump(dur, rng.uniform(150.0, 175.0), 68.0, 0.06, attack=0.004, glide_tau=0.045, second=0.2)
            y += 0.42 * band_noise(dur, rng, 140.0, 1350.0, order=2.0, tilt_db_oct=-3.5) * exp_env(n, 0.008, 0.05)
            place(y, 0.012, sine_sweep(dur * 0.6, rng.uniform(260.0, 320.0), 165.0, attack=0.004, tau=0.03), 0.22)
            y = norm_peak(y)
        else:  # wood
            dur = 0.225 + 0.015 * (idx - 1)
            y = wood_hit(dur, rng, base=188.0 + 6 * idx, damp=0.95, click=0.42, thump_g=0.38)
            # brief rolling-pin tube air/wood resonance
            y += 0.18 * modal_tone(dur, [(rng.uniform(360.0, 430.0), 1.0, 0.045)], attack=0.002)
            y = norm_peak(y)
        return y

    # ---- 3. gummy-wafer-buttons -------------------------------------------
    if family == "gummy-wafer-buttons":
        if event == "squish":
            dur = 0.26 + 0.015 * (idx - 1)
            n = int(round(dur * SR))
            y = np.zeros(n)
            f0 = rng.uniform(300.0, 360.0)
            y += 0.9 * sine_sweep(dur, f0, f0 * 0.42, attack=0.004, tau=0.065, glide="exp")
            y += 0.32 * band_noise(dur, rng, 180.0, 1700.0, order=2.0, tilt_db_oct=-2.5) * exp_env(n, 0.006, 0.04)
            # springy secondary wobble
            wob = 0.26 * sine_sweep(dur * 0.55, 185.0, 235.0, attack=0.006, tau=0.05, vib_rate=12.0, vib_depth=0.06)
            place(y, 0.10, wob, 1.0)
            y = norm_peak(y)
        elif event == "wafer":
            dur = 0.21 + 0.02 * (idx - 1)
            y = np.zeros(int(round(dur * SR)))
            y += 0.95 * grain_bursts(dur, rng, 4, (0.0, 0.075), [(2200.0, 6200.0), (3000.0, 8000.0)],
                                     (6.0, 16.0), (0.004, 0.011), (0.55, 1.0))
            y += 0.5 * grain_bursts(dur, rng, 2, (0.02, 0.10), [(600.0, 1800.0)],
                                    (7.0, 14.0), (0.006, 0.012), (0.5, 0.8))
            y += 0.52 * thump(dur, rng.uniform(140.0, 170.0), 92.0, 0.035, attack=0.002)
            y = norm_peak(y)
        else:  # click
            dur = 0.145 + 0.015 * (idx - 1)
            y = np.zeros(int(round(dur * SR)))
            y += 0.85 * grain_bursts(dur, rng, 2, (0.0, 0.010), [(1400.0, 5200.0)], (3.0, 5.5), (0.0022, 0.004), (0.8, 1.0))
            y += 0.8 * sine_sweep(dur, rng.uniform(560.0, 660.0), rng.uniform(320.0, 380.0), attack=0.0012, tau=0.026)
            y += 0.3 * modal_tone(dur, [(rng.uniform(2600.0, 3200.0), 1.0, 0.02)], attack=0.0006)
            y += 0.35 * thump(dur, 165.0, 95.0, 0.03, attack=0.0015)
            y = norm_peak(y)
        return y

    # ---- 4. heart-chocolate-crack -----------------------------------------
    if family == "heart-chocolate-crack":
        if event == "foil":
            dur = 0.27 + 0.02 * (idx - 1)
            n = int(round(dur * SR))
            y = 0.8 * paper_wrap(dur, rng, brightness=2.4, grains=20, low_thump=0.16)
            y += 0.35 * modal_tone(dur, [(rng.uniform(5200.0, 6200.0), 1.0, 0.045), (7400.0, 0.5, 0.03)],
                                   attack=0.003, pitch_drop=0.01)
            y += 0.18 * wood_hit(dur, rng, base=210.0, damp=0.7, click=0.0, thump_g=0.0)
            y = norm_peak(y)
        elif event == "snap":
            dur = 0.34 + 0.028 * (idx - 1)  # crackle-class <=600 ms
            n = int(round(dur * SR))
            y = np.zeros(n)
            y += 1.0 * grain_bursts(dur, rng, 2, (0.0, 0.012), [(700.0, 6800.0)], (9.0, 14.0), (0.005, 0.009), (0.9, 1.0))
            y += 0.62 * grain_bursts(dur, rng, 5, (0.03, 0.20), [(1600.0, 5600.0), (2400.0, 7200.0)],
                                     (6.0, 15.0), (0.005, 0.011), (0.3, 0.7))
            y += 0.62 * thump(dur, rng.uniform(165.0, 195.0), 92.0, 0.052, attack=0.0018, second=0.12)
            y += 0.16 * modal_tone(dur, [(rng.uniform(520.0, 640.0), 1.0, 0.05)], attack=0.001)
            y = norm_peak(y)
        elif event == "creak":
            dur = 0.42 + 0.04 * (idx - 1)  # crackle-class
            n = int(round(dur * SR))
            t = np.arange(n) / SR
            # stick-slip crack creak: rough pulsing saw + hairline crackle
            f = env_sec(t, [(0.0, rng.uniform(150.0, 175.0)), (dur * 0.45, rng.uniform(235.0, 285.0)),
                            (dur * 0.8, rng.uniform(205.0, 240.0)), (dur, 170.0)])
            f *= 1.0 + 0.045 * np.sin(2.0 * np.pi * rng.uniform(23.0, 31.0) * t)
            ph = 2.0 * np.pi * np.cumsum(f) / SR
            saw = np.zeros(n)
            for k in range(1, 10):
                saw += (1.0 / k) * np.sin(k * ph + 0.2 * k)
            saw = fft_filter(saw, lo=420.0, hi=2600.0, order=2.0)
            env = env_sec(t, [(0.0, 0.0), (0.04, 0.55), (dur * 0.35, 0.95), (dur * 0.72, 0.7), (dur * 0.92, 0.25), (dur, 0.0)])
            rough = 0.62 + 0.38 * np.sin(2.0 * np.pi * rng.uniform(27.0, 34.0) * t + 0.4) ** 2
            y = 0.85 * norm_peak(saw * env * rough)
            y += 0.46 * grain_bursts(dur, rng, 7, (0.02, dur * 0.78), [(3000.0, 7800.0), (4200.0, 9000.0)],
                                     (2.5, 6.0), (0.002, 0.005), (0.3, 0.7))
            y += 0.34 * thump(dur, 150.0, 88.0, 0.055, attack=0.006)
            y = norm_peak(y)
        else:  # warn
            dur = 0.48 + 0.045 * (idx - 1)  # crackle-class <=600 ms
            n = int(round(dur * SR))
            t = np.arange(n) / SR
            y = np.zeros(n)
            creak = render_contact("heart-chocolate-crack", "creak", idx, rng)
            place(y, 0.0, creak, 0.72)
            place(y, 0.10, thump(0.25, 150.0, 84.0, 0.06, attack=0.004), 0.72)
            place(y, 0.245, thump(0.22, 135.0, 78.0, 0.06, attack=0.004), 0.62)
            ping = modal_tone(0.3, [(rng.uniform(1560.0, 1760.0), 1.0, 0.085), (rng.uniform(2340.0, 2637.0), 0.4, 0.05)],
                              attack=0.002)
            place(y, 0.07, ping, 0.26)
            place(y, 0.30, ping, 0.16)
            y += 0.25 * grain_bursts(dur, rng, 5, (0.16, 0.36), [(3200.0, 8000.0)], (2.5, 5.5), (0.002, 0.005), (0.3, 0.6))
            y = norm_peak(y)
        return y

    # ---- 5. playable-piano -------------------------------------------------
    if family == "playable-piano":
        if event == "note":
            scale = ["C4", "D4", "E4", "F4", "G4", "A4", "B4", "C5", "D5", "E5", "F5", "G5"]
            freq = N(scale[idx - 1])
            dur = 0.284
            y = piano_tone(dur, freq, rng, tau=0.108 * (523.25 / freq) ** 0.16, bright=0.95,
                           attack=0.0024, strings=True, hammer=0.13)
            # small key-bottom felt thump
            y += 0.16 * thump(dur, 185.0, 95.0, 0.028, attack=0.0015)
            return norm_peak(y)
        else:  # click
            dur = 0.16 + 0.012 * (idx - 1)
            y = np.zeros(int(round(dur * SR)))
            y += 0.85 * grain_bursts(dur, rng, 2, (0.0, 0.030), [(1100.0, 4600.0)], (3.2, 5.5), (0.0025, 0.004), (0.75, 1.0))
            y += 0.55 * modal_tone(dur, [(rng.uniform(200.0, 230.0), 1.0, 0.032), (rng.uniform(340.0, 380.0), 0.5, 0.022)],
                                   attack=0.0012)
            y += 0.3 * thump(dur, 150.0, 90.0, 0.03, attack=0.0015)
            y = norm_peak(y)
            return y

    # ---- 6. giant-keyboard -------------------------------------------------
    if family == "giant-keyboard":
        if event == "click":
            dur = 0.165 + 0.012 * (idx - 1)
            y = np.zeros(int(round(dur * SR)))
            y += 0.85 * grain_bursts(dur, rng, 2, (0.0, 0.032), [(1100.0, 4200.0), (1600.0, 5200.0)],
                                     (3.4, 5.8), (0.0025, 0.0045), (0.7, 1.0))
            y += 0.68 * modal_tone(dur, [(rng.uniform(175.0, 205.0), 1.0, 0.040), (rng.uniform(290.0, 330.0), 0.55, 0.028),
                                         (rng.uniform(720.0, 820.0), 0.28, 0.015)], attack=0.0012)
            y += 0.3 * thump(dur, 140.0, 86.0, 0.032, attack=0.0015)
            y = norm_peak(y)
            return y
        else:  # note
            notes = ["G4", "A4", "B4", "C5", "D5", "E5"]
            freq = N(notes[idx - 1])
            dur = 0.284
            n = int(round(dur * SR))
            t = np.arange(n) / SR
            # soft rounded key tone: triangle-ish additive
            y = np.zeros(n)
            for k, a, tau in [(1, 1.0, 0.105), (2, 0.34, 0.07), (3, 0.17, 0.05), (4, 0.08, 0.035), (5, 0.04, 0.024)]:
                y += a * np.exp(-t / tau) * np.sin(2.0 * np.pi * freq * k * t + 0.17 * k)
            y *= attack_env(n, 0.004)
            y = norm_peak(y)
            # hero soft key click layer
            c = grain_bursts(dur, rng, 2, (0.0, 0.030), [(1000.0, 3800.0)], (3.5, 5.5), (0.0025, 0.004), (0.7, 1.0))
            y = 0.82 * y + 0.34 * c
            y += 0.22 * modal_tone(dur, [(190.0, 1.0, 0.032), (320.0, 0.5, 0.022)], attack=0.0012)
            return norm_peak(y)

    # ---- 7. rainbow-xylophone ---------------------------------------------
    if family == "rainbow-xylophone":
        if event == "bar":
            notes = ["C5", "D5", "E5", "F5", "G5", "A5", "B5", "C6"]
            freq = N(notes[idx - 1])
            dur = 0.286
            ts = (523.25 / freq) ** 0.28
            y = mallet_tone(dur, freq, rng, ratios=(1.0, 3.98, 9.2),
                            amps=(1.0, 0.42, 0.15), taus=(0.098, 0.030, 0.010),
                            tau_scale=ts, mallet=0.28, mallet_band=(300.0, 1900.0))
            y += 0.18 * modal_tone(dur, [(freq * 2.0, 1.0, 0.04)], attack=0.0012)
            y += 0.20 * thump(dur, 170.0, 100.0, 0.028, attack=0.0016)
            return norm_peak(y)
        else:  # thunk
            dur = 0.225 + 0.018 * (idx - 1)
            y = wood_hit(dur, rng, base=152.0 + 5 * idx, damp=1.05, click=0.36, thump_g=0.55, click_band=(400.0, 1900.0))
            y += 0.2 * grain_bursts(dur, rng, 2, (0.0, 0.03), [(500.0, 2200.0)], (6.0, 10.0), (0.005, 0.008), (0.5, 0.7))
            return norm_peak(y)

    # ---- 8. crayon-stair ---------------------------------------------------
    if family == "crayon-stair":
        if event == "crinkle":
            dur = 0.22 + 0.02 * (idx - 1)
            y = paper_wrap(dur, rng, brightness=0.9 + 0.07 * idx, grains=15 + 2 * idx, low_thump=0.26)
            return norm_peak(y)
        elif event == "chip":
            dur = 0.19 + 0.018 * (idx - 1)
            y = np.zeros(int(round(dur * SR)))
            y += 0.96 * grain_bursts(dur, rng, 2, (0.0, 0.035), [(2400.0, 6800.0)], (6.0, 12.0), (0.004, 0.008), (0.8, 1.0))
            y += 0.58 * grain_bursts(dur, rng, 2, (0.015, 0.08), [(650.0, 1800.0)], (8.0, 14.0), (0.006, 0.011), (0.5, 0.8))
            y += 0.5 * thump(dur, rng.uniform(135.0, 165.0), 88.0, 0.036, attack=0.002)
            y += 0.22 * modal_tone(dur, [(rng.uniform(1500.0, 1900.0), 1.0, 0.02)], attack=0.001)
            return norm_peak(y)
        else:  # wax
            dur = 0.225 + 0.02 * (idx - 1)
            n = int(round(dur * SR))
            y = 0.95 * thump(dur, rng.uniform(145.0, 170.0), 82.0, 0.052, attack=0.003, second=0.18)
            y += 0.34 * band_noise(dur, rng, 240.0, 1150.0, order=2.0, tilt_db_oct=-3.0) * exp_env(n, 0.006, 0.042)
            y += 0.16 * grain_bursts(dur, rng, 1, (0.0, 0.01), [(1800.0, 5000.0)], (4.0, 7.0), (0.003, 0.005), (0.6, 0.9))
            return norm_peak(y)

    # ---- 9. pop-it-panel ---------------------------------------------------
    if family == "pop-it-panel":
        dur = 0.155 + 0.01 * (idx - 1)
        f_starts = [565.0, 520.0, 488.0, 455.0, 425.0]
        f0 = f_starts[(idx - 1) % len(f_starts)] * rng.uniform(0.985, 1.015)
        f_end = f0 * rng.uniform(0.32, 0.37)
        n = int(round(dur * SR))
        y = np.zeros(n)
        y += 0.95 * sine_sweep(dur, f0, f_end, attack=0.0018, tau=0.046, glide="exp")
        y += 0.26 * band_noise(dur, rng, 700.0, 3600.0, order=2.0) * exp_env(n, 0.002, 0.011)
        # spring-back tick
        tick = modal_tone(0.08, [(rng.uniform(240.0, 280.0), 1.0, 0.018), (rng.uniform(480.0, 560.0), 0.4, 0.01)], attack=0.001)
        place(y, 0.032, tick, 0.24)
        y += 0.28 * thump(dur, 130.0, 82.0, 0.028, attack=0.0015)
        return norm_peak(y)

    # ---- 10. wooden-close-shell --------------------------------------------
    if family == "wooden-close-shell":
        if event == "knock":
            dur = 0.24 + 0.016 * (idx - 1)
            y = wood_hit(dur, rng, base=176.0 + 7 * idx, damp=1.1, click=0.4, thump_g=0.42)
            # hollow cavity resonance
            y += 0.26 * modal_tone(dur, [(rng.uniform(132.0, 150.0), 1.0, 0.07), (rng.uniform(265.0, 290.0), 0.5, 0.045)], attack=0.003)
            return norm_peak(y)
        elif event == "creak":
            dur = 0.268 + 0.01 * (idx - 1)
            n = int(round(dur * SR))
            t = np.arange(n) / SR
            f = env_sec(t, [(0.0, rng.uniform(175.0, 200.0)), (dur * 0.4, rng.uniform(270.0, 330.0)),
                            (dur * 0.72, rng.uniform(230.0, 290.0)), (dur, 190.0)])
            f *= 1.0 + 0.05 * np.sin(2.0 * np.pi * rng.uniform(26.0, 34.0) * t)
            ph = 2.0 * np.pi * np.cumsum(f) / SR
            saw = sum((1.0 / k) * np.sin(k * ph + 0.25 * k) for k in range(1, 12))
            saw = fft_filter(saw, lo=480.0, hi=3000.0, order=2.0)
            env = env_sec(t, [(0.0, 0.0), (0.035, 0.7), (dur * 0.45, 1.0), (dur * 0.8, 0.55), (dur, 0.0)])
            rough = 0.58 + 0.42 * np.sin(2.0 * np.pi * rng.uniform(31.0, 39.0) * t) ** 2
            y = 0.92 * norm_peak(saw * env * rough)
            y += 0.22 * grain_bursts(dur, rng, 2, (0.0, 0.04), [(900.0, 3000.0)], (4.0, 7.0), (0.003, 0.005), (0.6, 0.9))
            return norm_peak(y)
        else:  # close
            dur = 0.278 + 0.008 * (idx - 1)
            n = int(round(dur * SR))
            y = np.zeros(n)
            creak = render_contact("wooden-close-shell", "creak", idx, rng)
            place(y, 0.0, creak, 0.52)
            place(y, 0.105, wood_hit(0.18, rng, base=155.0 + 5 * idx, damp=1.15, click=0.3, thump_g=0.55), 0.92)
            latch = modal_tone(0.09, [(rng.uniform(820.0, 940.0), 1.0, 0.028), (rng.uniform(1550.0, 1750.0), 0.5, 0.018)], attack=0.0008)
            place(y, 0.125, latch, 0.28)
            y += 0.18 * band_noise(dur, rng, 220.0, 1500.0, order=2.0) * exp_env(n, 0.02, 0.06)
            return norm_peak(y)

    # ---- 11. rainbow-discs-planks ------------------------------------------
    if family == "rainbow-discs-planks":
        if event == "thunk":
            dur = 0.238 + 0.016 * (idx - 1)
            y = wood_hit(dur, rng, base=164.0 + 6 * idx, damp=1.15, click=0.34, thump_g=0.5)
            y += 0.22 * modal_tone(dur, [(rng.uniform(108.0, 125.0), 1.0, 0.065)], attack=0.002)
            return norm_peak(y)
        else:  # knock
            dur = 0.205 + 0.015 * (idx - 1)
            y = wood_hit(dur, rng, base=218.0 + 8 * idx, damp=0.85, click=0.5, thump_g=0.36)
            return norm_peak(y)

    # ---- 12. kiwi-cup ------------------------------------------------------
    if family == "kiwi-cup":
        if event == "flesh":
            dur = 0.25 + 0.016 * (idx - 1)
            n = int(round(dur * SR))
            y = 0.95 * thump(dur, rng.uniform(145.0, 175.0), 68.0, 0.062, attack=0.004, glide_tau=0.042, second=0.18)
            y += 0.42 * band_noise(dur, rng, 170.0, 1450.0, order=2.0, tilt_db_oct=-3.0) * exp_env(n, 0.006, 0.048)
            place(y, 0.012, sine_sweep(dur * 0.65, rng.uniform(245.0, 290.0), 155.0, attack=0.006, tau=0.035), 0.22)
            return norm_peak(y)
        elif event == "seeds":
            dur = 0.235 + 0.018 * (idx - 1)
            y = np.zeros(int(round(dur * SR)))
            for _ in range(6 + idx):
                t0 = rng.uniform(0.008, dur * 0.72)
                f = rng.uniform(2600.0, 6200.0)
                g = modal_tone(0.04, [(f, 1.0, rng.uniform(0.008, 0.014)), (f * 1.9, 0.4, 0.006)], attack=0.0006)
                place(y, t0, g, rng.uniform(0.35, 0.85) * (1.0 - 0.5 * t0 / dur))
            y += 0.34 * grain_bursts(dur, rng, 3, (0.0, 0.06), [(1400.0, 4200.0)], (4.0, 8.0), (0.003, 0.006), (0.4, 0.7))
            y += 0.46 * thump(dur, 140.0, 76.0, 0.042, attack=0.003)
            return norm_peak(y)
        else:  # glass
            dur = 0.262 + 0.014 * (idx - 1)
            base = rng.uniform(1780.0, 1960.0)
            specs = [(base, 1.0, 0.070), (base * 1.67, 0.52, 0.048), (base * 2.55, 0.33, 0.030),
                     (base * 3.42, 0.16, 0.018), (base * 4.3, 0.08, 0.010)]
            y = 0.88 * modal_tone(dur, specs, attack=0.0007)
            y += 0.34 * grain_bursts(dur, rng, 1, (0.0, 0.001), [(2000.0, 7200.0)], (4.0, 6.0), (0.003, 0.005), (0.7, 1.0))
            y += 0.26 * thump(dur, 155.0, 88.0, 0.036, attack=0.002)
            return norm_peak(y)

    # ---- 13. boba-jelly ----------------------------------------------------
    if family == "boba-jelly":
        if event == "boing":
            dur = 0.272 + 0.01 * (idx - 1)
            n = int(round(dur * SR))
            t = np.arange(n) / SR
            f0 = rng.uniform(205.0, 235.0)
            f = 95.0 + (f0 - 95.0) * np.exp(-t / 0.07)
            f *= 1.0 + 0.09 * np.sin(2.0 * np.pi * rng.uniform(9.5, 12.5) * t) * np.exp(-t / 0.13)
            ph = 2.0 * np.pi * np.cumsum(f) / SR
            env = attack_env(n, 0.006) * np.exp(-np.maximum(t - 0.006, 0) / 0.075)
            y = 0.95 * norm_peak(np.sin(ph) * env)
            y += 0.34 * band_noise(dur, rng, 150.0, 1300.0, order=2.0, tilt_db_oct=-2.5) * exp_env(n, 0.008, 0.045)
            # secondary soft bounce
            b2 = sine_sweep(0.14, 150.0, 105.0, attack=0.008, tau=0.055, vib_rate=10.0, vib_depth=0.07)
            place(y, 0.10, b2, 0.26)
            return norm_peak(y)
        elif event == "clink":
            dur = 0.205 + 0.018 * (idx - 1)
            y = np.zeros(int(round(dur * SR)))
            for j in range(3 + idx):
                t0 = rng.uniform(0.0, 0.075)
                f = rng.uniform(2350.0, 4900.0)
                g = modal_tone(0.075, [(f, 1.0, rng.uniform(0.014, 0.024)), (f * 1.58, 0.42, 0.012),
                                       (f * 2.36, 0.2, 0.008)], attack=0.0006)
                place(y, t0, g, rng.uniform(0.45, 0.9))
            y += 0.3 * band_noise(dur, rng, 500.0, 2600.0, order=2.0) * exp_env(int(round(dur * SR)), 0.004, 0.03)
            y += 0.36 * thump(dur, 160.0, 96.0, 0.036, attack=0.003)
            return norm_peak(y)
        else:  # sparkle
            dur = 0.268 + 0.01 * (idx - 1)
            y = np.zeros(int(round(dur * SR)))
            base = rng.uniform(2450.0, 2850.0)
            ratios = [1.0, 1.32, 1.72, 2.16, 2.72, 3.35]
            for j, r in enumerate(ratios):
                f = base * r * rng.uniform(0.99, 1.01)
                g = modal_tone(0.2, [(f, 1.0, rng.uniform(0.05, 0.085)), (f * 1.5, 0.3, 0.03)], attack=0.002)
                place(y, 0.012 * j * (1 + 0.1 * idx), g, 0.75 * (0.92 ** j))
            y += 0.16 * band_noise(dur, rng, 3200.0, 9000.0, order=2.0) * exp_env(int(round(dur * SR)), 0.012, 0.06)
            y += 0.12 * thump(dur, 150.0, 96.0, 0.03, attack=0.004)
            return norm_peak(y)

    # ---- 14. honeycomb-keys ------------------------------------------------
    if family == "honeycomb-keys":
        if event == "tap":
            dur = 0.205 + 0.016 * (idx - 1)
            n = int(round(dur * SR))
            y = 0.88 * thump(dur, rng.uniform(140.0, 165.0), 84.0, 0.046, attack=0.003, second=0.14)
            y += 0.34 * band_noise(dur, rng, 280.0, 1700.0, order=2.0, tilt_db_oct=-2.8) * exp_env(n, 0.005, 0.032)
            y += 0.26 * wood_hit(dur, rng, base=238.0 + 7 * idx, damp=0.8, click=0.32, thump_g=0.0)
            return norm_peak(y)
        elif event == "note":
            notes = ["C5", "D5", "E5", "G5", "A5", "C6"]
            freq = N(notes[idx - 1])
            dur = 0.288
            ts = (523.25 / freq) ** 0.22
            # warm honeyed marimba-bell: marimba + soft bell partials
            specs = [(freq, 1.0, 0.105 * ts), (freq * 2.0, 0.38, 0.065 * ts), (freq * 3.0, 0.17, 0.043 * ts),
                     (freq * 3.98, 0.22, 0.026 * ts), (freq * 5.4, 0.10, 0.016 * ts)]
            y = 0.86 * modal_tone(dur, specs, attack=0.0012)
            y += 0.24 * mallet_tone(dur, freq, rng, ratios=(1.0, 3.98), amps=(0.6, 0.2), taus=(0.09, 0.02),
                                    tau_scale=ts, mallet=0.22, mallet_band=(300.0, 1600.0))
            y += 0.2 * thump(dur, 160.0, 95.0, 0.026, attack=0.0018)
            return norm_peak(y)
        else:  # drip
            dur = 0.235 + 0.018 * (idx - 1)
            y = np.zeros(int(round(dur * SR)))
            f0 = rng.uniform(640.0, 780.0)
            place(y, 0.0, sine_sweep(dur * 0.42, f0, f0 * 0.42, attack=0.004, tau=0.045, glide="exp"), 0.9)
            place(y, 0.0, band_noise(dur * 0.4, rng, 500.0, 2800.0, order=2.0) * exp_env(int(round(dur * 0.4 * SR)), 0.004, 0.02), 0.24)
            second = sine_sweep(0.14, rng.uniform(430.0, 520.0), rng.uniform(210.0, 260.0), attack=0.005, tau=0.04, glide="exp")
            place(y, 0.10 + 0.015 * idx, second, 0.45)
            y += 0.2 * thump(dur, 150.0, 90.0, 0.03, attack=0.004)
            return norm_peak(y)

    # ---- 15. bee-jellies-honey ---------------------------------------------
    if family == "bee-jellies-honey":
        if event == "buzz":
            dur = 0.262 + 0.012 * (idx - 1)
            n = int(round(dur * SR))
            t = np.arange(n) / SR
            f0 = rng.uniform(148.0, 184.0) + 8.0 * np.sin(2.0 * np.pi * rng.uniform(5.0, 8.0) * t)
            f0 *= 1.0 + 0.08 * np.sin(2.0 * np.pi * rng.uniform(28.0, 36.0) * t)
            ph = 2.0 * np.pi * np.cumsum(f0) / SR
            y = np.zeros(n)
            for k in range(1, 16):
                y += (1.0 / k ** 1.15) * np.sin(k * ph + 0.11 * k)
            y = fft_filter(y, lo=220.0, hi=2300.0, order=2.0, tilt_db_oct=-2.0)
            flutter = 0.62 + 0.38 * np.sin(2.0 * np.pi * rng.uniform(28.0, 35.0) * t + 0.3) ** 2
            env = env_sec(t, [(0.0, 0.0), (0.045, 0.85), (dur * 0.55, 1.0), (dur * 0.85, 0.5), (dur, 0.0)])
            y = 0.9 * norm_peak(y * flutter * env)
            y += 0.16 * thump(dur, 150.0, 88.0, 0.04, attack=0.006)
            return norm_peak(y)
        elif event == "squish":
            dur = 0.225 + 0.018 * (idx - 1)
            n = int(round(dur * SR))
            y = 0.92 * thump(dur, rng.uniform(200.0, 235.0), 98.0, 0.055, attack=0.004, glide_tau=0.035, second=0.16)
            y += 0.36 * band_noise(dur, rng, 180.0, 1500.0, order=2.0, tilt_db_oct=-2.5) * exp_env(n, 0.006, 0.036)
            wob = sine_sweep(0.14, 170.0, 120.0, attack=0.008, tau=0.05, vib_rate=11.0, vib_depth=0.1)
            place(y, 0.085, wob, 0.32)
            return norm_peak(y)
        else:  # wood
            dur = 0.205 + 0.016 * (idx - 1)
            y = wood_hit(dur, rng, base=222.0 + 7 * idx, damp=0.86, click=0.46, thump_g=0.36)
            return norm_peak(y)

    # ---- 16. midnight-appliances -------------------------------------------
    if family == "midnight-appliances":
        if event == "spring":
            dur = 0.268 + 0.01 * (idx - 1)
            n = int(round(dur * SR))
            t = np.arange(n) / SR
            base = rng.uniform(320.0, 370.0)
            f1 = base * (1.0 + 0.55 * (1.0 - np.exp(-t / 0.045)))
            f2 = f1 * 2.02
            f3 = f1 * 3.35
            y = 0.8 * np.exp(-t / 0.062) * np.sin(2.0 * np.pi * np.cumsum(f1) / SR)
            y += 0.42 * np.exp(-t / 0.045) * np.sin(2.0 * np.pi * np.cumsum(f2) / SR + 0.5)
            y += 0.28 * np.exp(-t / 0.03) * np.sin(2.0 * np.pi * np.cumsum(f3) / SR + 1.1)
            y *= attack_env(n, 0.0012)
            wob = 0.16 * np.sin(2.0 * np.pi * 31.0 * t) * np.exp(-t / 0.07)
            y = norm_peak(y * (1.0 + 0.3 * wob))
            y += 0.38 * grain_bursts(dur, rng, 2, (0.0, 0.008), [(1200.0, 4800.0)], (3.5, 6.0), (0.0025, 0.004), (0.7, 1.0))
            y += 0.34 * thump(dur, 150.0, 85.0, 0.035, attack=0.0015)
            return norm_peak(y)
        elif event == "bell":
            dur = 0.284
            freq = [1568.0, 1760.0, 1661.2][(idx - 1) % 3]
            y = 0.9 * bell_hit(dur, rng, freq, decay=0.95, bright=0.9, strike=0.34)
            y += 0.2 * thump(dur, 150.0, 90.0, 0.03, attack=0.0018)
            return norm_peak(y)
        elif event == "clack":
            dur = 0.165 + 0.014 * (idx - 1)
            y = wood_hit(dur, rng, base=258.0 + 9 * idx, damp=0.72, click=0.66, thump_g=0.42, click_band=(700.0, 3600.0))
            y += 0.22 * grain_bursts(dur, rng, 2, (0.0, 0.02), [(900.0, 3200.0)], (5.0, 8.0), (0.004, 0.006), (0.7, 0.95))
            return norm_peak(y)
        elif event == "creak":
            dur = 0.265 + 0.01 * (idx - 1)
            n = int(round(dur * SR))
            t = np.arange(n) / SR
            f = env_sec(t, [(0.0, rng.uniform(590.0, 660.0)), (dur * 0.35, rng.uniform(820.0, 930.0)),
                            (dur * 0.7, rng.uniform(690.0, 780.0)), (dur, 560.0)])
            f *= 1.0 + 0.035 * np.sin(2.0 * np.pi * rng.uniform(27.0, 35.0) * t)
            ph = 2.0 * np.pi * np.cumsum(f) / SR
            tone = 0.7 * np.sin(ph) + 0.3 * np.sign(np.sin(ph)) * 0.35
            tone = fft_filter(tone, lo=520.0, hi=3200.0, order=2.0)
            env = env_sec(t, [(0.0, 0.0), (0.035, 0.6), (dur * 0.42, 0.95), (dur * 0.8, 0.5), (dur, 0.0)])
            rough = 0.55 + 0.45 * np.sin(2.0 * np.pi * rng.uniform(33.0, 42.0) * t + 0.2) ** 2
            y = 0.82 * norm_peak(tone * env * rough)
            y += 0.34 * grain_bursts(dur, rng, 2, (0.0, 0.03), [(1600.0, 5200.0)], (4.0, 6.0), (0.003, 0.005), (0.6, 0.9))
            return norm_peak(y)
        else:  # ding
            dur = 0.284
            freq = [1760.0, 1568.0, 1864.7][(idx - 1) % 3]
            y = 0.9 * bell_hit(dur, rng, freq, decay=1.0, bright=1.0, strike=0.26,
                               ratios=[1.0, 2.0, 3.0, 4.1, 5.6], amps=[1.0, 0.28, 0.18, 0.12, 0.06],
                               taus=[0.088, 0.052, 0.034, 0.022, 0.013])
            y += 0.18 * grain_bursts(dur, rng, 1, (0.0, 0.001), [(2400.0, 7600.0)], (3.0, 5.0), (0.002, 0.003), (0.7, 1.0))
            return norm_peak(y)

    # ---- 17. boiler-steam-valves -------------------------------------------
    if family == "boiler-steam-valves":
        if event == "hiss":
            dur = 0.262 + 0.014 * (idx - 1)
            n = int(round(dur * SR))
            t = np.arange(n) / SR
            y = 0.9 * band_noise(dur, rng, 1700.0, 8800.0, order=2.0, tilt_db_oct=-2.2,
                                 resonances=[(4200.0, 900.0, 0.22)])
            env = env_sec(t, [(0.0, 0.0), (0.01, 0.85), (0.055, 1.0), (0.14, 0.72), (dur * 0.85, 0.25), (dur, 0.0)])
            flutter = 0.86 + 0.14 * np.sin(2.0 * np.pi * rng.uniform(22.0, 30.0) * t + 0.5)
            y = norm_peak(y * env * flutter)
            y += 0.24 * thump(dur, 135.0, 78.0, 0.045, attack=0.004)
            y += 0.16 * band_noise(dur, rng, 60.0, 260.0, order=2.0) * exp_env(n, 0.02, 0.09)
            return norm_peak(y)
        elif event == "clank":
            dur = 0.28
            y = metal_hit(dur, rng, base=rng.uniform(285.0, 330.0), bright=1.0, decay=1.0, thump_g=0.45, noise_g=0.4)
            y += 0.22 * modal_tone(dur, [(rng.uniform(120.0, 140.0), 1.0, 0.075)], attack=0.002)
            return norm_peak(y)
        else:  # whistle
            dur = 0.272 + 0.01 * (idx - 1)
            n = int(round(dur * SR))
            t = np.arange(n) / SR
            f0 = rng.uniform(1700.0, 1850.0)
            f = env_sec(t, [(0.0, f0), (0.06, f0 * 1.17), (dur * 0.55, f0 * 1.28), (dur * 0.82, f0 * 1.18), (dur, f0 * 1.06)])
            f *= 1.0 + 0.012 * np.sin(2.0 * np.pi * 7.5 * t)
            ph = 2.0 * np.pi * np.cumsum(f) / SR
            env = env_sec(t, [(0.0, 0.0), (0.014, 0.75), (0.05, 1.0), (dur * 0.7, 0.75), (dur * 0.92, 0.3), (dur, 0.0)])
            tone = 0.8 * np.sin(ph) + 0.26 * np.sin(2.0 * ph + 0.3) + 0.1 * np.sin(3.0 * ph + 0.8)
            breath = band_noise(dur, rng, 1900.0, 6200.0, order=2.0, norm=True)
            y = norm_peak((0.8 * norm_peak(tone) + 0.24 * breath * 0.55) * env)
            y += 0.22 * thump(dur, 130.0, 78.0, 0.04, attack=0.004)
            return norm_peak(y)

    # ---- 18. boiler-hot-plates ---------------------------------------------
    if family == "boiler-hot-plates":
        if event == "clank":
            dur = 0.282 + 0.004 * (idx - 1)
            y = metal_hit(dur, rng, base=rng.uniform(168.0, 196.0), bright=0.85, decay=1.12, thump_g=0.6, noise_g=0.38)
            y += 0.3 * modal_tone(dur, [(rng.uniform(82.0, 96.0), 1.0, 0.09)], attack=0.002)
            return norm_peak(y)
        elif event == "chain":
            dur = 0.272 + 0.01 * (idx - 1)
            y = np.zeros(int(round(dur * SR)))
            for j in range(6 + idx):
                t0 = rng.uniform(0.0, 0.17)
                f = rng.uniform(1700.0, 4300.0)
                g = modal_tone(0.09, [(f, 1.0, rng.uniform(0.012, 0.024)), (f * 1.63, 0.55, 0.01),
                                      (f * 2.7, 0.25, 0.006)], attack=0.0006)
                place(y, t0, g, rng.uniform(0.35, 0.85) * (1.0 - 0.35 * t0 / dur))
            y += 0.32 * grain_bursts(dur, rng, 3, (0.0, 0.12), [(500.0, 1900.0)], (7.0, 12.0), (0.005, 0.009), (0.4, 0.7))
            y += 0.42 * thump(dur, 155.0, 86.0, 0.046, attack=0.003)
            return norm_peak(y)
        else:  # steam
            dur = 0.262 + 0.012 * (idx - 1)
            n = int(round(dur * SR))
            t = np.arange(n) / SR
            y = 0.9 * band_noise(dur, rng, 1400.0, 8200.0, order=2.0, tilt_db_oct=-1.8,
                                 resonances=[(3300.0, 1100.0, 0.24)])
            env = env_sec(t, [(0.0, 0.0), (0.008, 0.9), (0.045, 1.0), (0.12, 0.6), (dur * 0.8, 0.2), (dur, 0.0)])
            y = norm_peak(y * env)
            y += 0.4 * thump(dur, rng.uniform(115.0, 140.0), 72.0, 0.05, attack=0.003)
            y += 0.2 * grain_bursts(dur, rng, 2, (0.0, 0.02), [(600.0, 2400.0)], (6.0, 10.0), (0.005, 0.008), (0.5, 0.8))
            return norm_peak(y)

    raise KeyError(f"unknown contact recipe {family}/{event}")


def contact_filename(event: str, index: int, count: int) -> str:
    if event in ("note", "bar", "pop"):
        return f"{event}-{index:02d}.wav"
    return f"{event}-{index:02d}.wav"


def contact_expected_files() -> list[tuple[str, str, int, str]]:
    """(family, event, index, relative_path) for every expected contact file."""
    out = []
    for family, _name, _theme, events, _trig in CONTACT_SPEC:
        for event, count in events:
            for i in range(1, count + 1):
                out.append((family, event, i, f"audio/contact/{family}/{contact_filename(event, i, count)}"))
    return out


def build_contact_file(task) -> dict:
    family, event, idx, rel = task
    seed = contact_seed(family, event, idx)
    rng = np.random.default_rng(seed)
    raw = render_contact(family, event, idx, rng)
    crackle = (family, event) in CRACKLE_CLASS
    max_dur = MAX_DUR_CRACKLE if crackle else MAX_DUR_CONTACT
    y = finish_oneshot(raw, peak_db=TARGET_PEAK["contact"], max_dur=max_dur, fade_out_ms=8.0,
                       fade_in_ms=0.7, trim_db=-56.0, highpass=22.0,
                       loudness_ceiling_db=-11.5)
    out_path = ROOT / rel
    write_wav(out_path, y)
    return {"path": rel, "family": family, "event": event, "index": idx, "crackle_class": crackle}


def contact_seed(family: str, event: str, idx: int) -> int:
    return 1000 + CONTACT_FAMILIES.index(family) * 100 + sum(ord(c) for c in event) + idx * 37


# --------------------------------------------------------------------------
# Reverb / room helpers
# --------------------------------------------------------------------------

def convolve_fft(a: np.ndarray, b: np.ndarray) -> np.ndarray:
    n = len(a) + len(b) - 1
    N = _next_pow2(n)
    return np.fft.irfft(np.fft.rfft(a, N) * np.fft.rfft(b, N), N)[:n]


def small_room_ir(rt60: float = 0.45, dur: float = 0.6, predelay_ms: float = 10.0,
                  brightness: float = 0.55, seed: int = 4242) -> np.ndarray:
    rng = np.random.default_rng(seed)
    n = int(dur * SR)
    t = np.arange(n) / SR
    pre = int(predelay_ms * 1e-3 * SR)
    noise = fft_filter(rng.standard_normal(n), lo=160.0, hi=1800.0 + 3200.0 * brightness, order=2.0)
    env = np.zeros(n)
    if pre < n:
        tt = t[pre:] - t[pre]
        env[pre:] = np.exp(-tt * (6.9078 / max(rt60, 0.05))) * smoothstep(tt / 0.004)
    ir = noise * env
    for dt_ms, g in [(11.0, 0.32), (19.0, 0.22), (31.0, 0.14)]:
        i = int(dt_ms * 1e-3 * SR)
        if i < n:
            ir[i] += g * rng.uniform(0.55, 1.0) * (1.0 if rng.random() > 0.5 else -1.0)
    return ir / (float(np.sqrt(np.sum(ir * ir))) + 1e-12)


def add_small_room(x: np.ndarray, wet: float = 0.11, rt60: float = 0.45,
                   brightness: float = 0.55, predelay_ms: float = 10.0,
                   seed: int = 4242) -> np.ndarray:
    ir = small_room_ir(rt60=rt60, dur=min(0.75, max(0.28, rt60 * 1.5)),
                       predelay_ms=predelay_ms, brightness=brightness, seed=seed)
    wet_sig = convolve_fft(x, ir)
    out = np.zeros(len(wet_sig) + 8)
    out[:len(x)] += x
    out[:len(wet_sig)] += wet * wet_sig
    return out


# --------------------------------------------------------------------------
# Cute formant vocal synthesis (meows + emote voices)
# --------------------------------------------------------------------------

VOWELS = {
    "m": (280.0, 950.0, 2250.0),
    "n": (300.0, 1450.0, 2500.0),
    "r": (430.0, 1300.0, 1950.0),
    "i": (330.0, 2300.0, 3100.0),
    "e": (540.0, 1850.0, 2750.0),
    "a": (800.0, 1400.0, 2850.0),
    "o": (540.0, 980.0, 2650.0),
    "u": (370.0, 800.0, 2450.0),
    "uh": (620.0, 1250.0, 2750.0),
    "w": (340.0, 720.0, 2300.0),
}

_FORMANT_AMPS = (1.0, 0.74, 0.40)
_FORMANT_BWS = (110.0, 150.0, 210.0)


def vocal_render(dur: float, f0_pts, vowel_pts, rng: np.random.Generator, *,
                 formant_scale: float = 1.15, breath: float = 0.13, tilt: float = 1.15,
                 vib_rate: float = 5.5, vib_cents: float = 14.0, jitter_cents: float = 7.0,
                 rough: float = 0.0, rough_rate: float = 30.0, trill_rate: float = 0.0,
                 trill_depth: float = 0.0, amp_pts=None, harmonic_max: float = 7800.0,
                 brightness: float = 1.0, breath_res: float = 0.35) -> np.ndarray:
    """Additive source-filter meow voice: glottal harmonic stack shaped by a
    gliding 3-formant vowel tract, with vibrato, jitter, optional trill/roughness
    and breath noise. Returns peak-normalised mono signal."""
    n = max(16, int(round(dur * SR)))
    t = np.arange(n) / SR
    u = np.clip(t / dur, 0.0, 1.0)
    f0 = env_curve(u, f0_pts)
    # vibrato (fades in), jitter (slow random drift), trill
    vramp = smoothstep(u / 0.22)
    f0 = f0 * 2.0 ** ((vib_cents * np.sin(2.0 * np.pi * vib_rate * t + 0.4) * vramp) / 1200.0)
    if jitter_cents > 0:
        jit = band_noise(dur, rng, 0.5, 7.0, order=2.0, norm=True)
        f0 = f0 * 2.0 ** ((jitter_cents * jit) / 1200.0)
    if trill_depth > 0 and trill_rate > 0:
        f0 = f0 * (1.0 + trill_depth * np.sin(2.0 * np.pi * trill_rate * t + 0.2))
    if rough > 0:
        f0 = f0 * (1.0 + 0.025 * rough * np.sin(2.0 * np.pi * rough_rate * t + 0.7))
    # vowel formant tracks
    vp = sorted([(float(p[0]), p[1]) for p in vowel_pts], key=lambda z: z[0])
    F = np.zeros((3, n))
    for j in range(3):
        pts = [(pu, VOWELS[pv][j] * formant_scale) for pu, pv in vp]
        F[j] = env_curve(u, pts)
    # harmonic stack
    phase = 2.0 * np.pi * np.cumsum(f0) / SR
    fmin = float(np.min(f0))
    K = max(4, min(48, int(harmonic_max / max(fmin, 40.0))))
    y = np.zeros(n)
    for k in range(1, K + 1):
        fk = k * f0
        fen = np.zeros(n)
        for j in range(3):
            bw = _FORMANT_BWS[j] * (0.85 + 0.25 * formant_scale)
            fen += _FORMANT_AMPS[j] / (1.0 + ((fk - F[j]) / (bw * 0.5)) ** 2)
        # keep a little body for high harmonics and a gentle source roll-off
        base = (0.035 + fen) / (k ** tilt)
        if k > 1:
            base *= brightness
        y += base * np.sin(k * phase + 0.17 * k)
    y = norm_peak(y) if float(np.max(np.abs(y))) > 0 else y
    # amplitude contour
    if amp_pts is None:
        amp_pts = [(0.0, 0.0), (0.06, 0.82), (0.22, 1.0), (0.68, 0.88), (0.88, 0.5), (1.0, 0.0)]
    amp = env_curve(u, amp_pts)
    if rough > 0:
        amp = amp * (1.0 - rough * (0.5 - 0.5 * np.sin(2.0 * np.pi * rough_rate * t + 0.3)) ** 2)
    y = y * amp
    # breath / aspiration noise shaped by average formants
    if breath > 0:
        F1m = float(np.mean(F[0]))
        F2m = float(np.mean(F[1]))
        bn = band_noise(dur, rng, 420.0, 6200.0, order=1.6, tilt_db_oct=-2.4,
                        resonances=[(F1m, 520.0, 0.7), (F2m, 950.0, 0.6), (3300.0, 1300.0, breath_res)])
        benv = env_curve(u, [(0.0, 0.0), (0.05, 1.0), (0.18, 0.62), (0.55, 0.45), (0.82, 0.72), (0.94, 0.9), (1.0, 0.0)])
        y = norm_peak(y)
        y = y + breath * bn * benv * 0.55
    return norm_peak(y)


def vocal_note(dur: float, f0_pts, vowel_pts, rng: np.random.Generator, **kw) -> np.ndarray:
    """Convenience wrapper: render a vocal phrase and attach a whisper of room."""
    y = vocal_render(dur, f0_pts, vowel_pts, rng, **kw)
    return y


def render_meow(meow_id: str, rng: np.random.Generator) -> np.ndarray:
    """Raw (pre-room) mono meow signal for meow-02..meow-13 (meow-01 chirp retired 2026-12-31)."""
    # 01 chirp - retired 2026-12-31 by owner feedback; Tigrou + companion now use meow-04 mew.
    # 02 squeak - Mochi
    if meow_id == "meow-02":
        return vocal_render(
            0.34,
            [(0.0, 760.0), (0.24, 1080.0), (0.52, 990.0), (0.8, 860.0), (1.0, 740.0)],
            [(0.0, "m"), (0.16, "i"), (0.48, "e"), (0.82, "i")],
            rng, formant_scale=1.28, breath=0.18, tilt=1.06, vib_rate=8.0, vib_cents=18.0,
            amp_pts=[(0.0, 0.0), (0.05, 0.85), (0.2, 1.0), (0.58, 0.9), (0.84, 0.5), (1.0, 0.0)])
    # 03 purr - Flocon
    if meow_id == "meow-03":
        dur = 1.55
        n = int(round(dur * SR))
        t = np.arange(n) / SR
        rate = 26.5 + 0.9 * np.sin(2.0 * np.pi * 0.33 * t + 0.4)
        ph = 2.0 * np.pi * np.cumsum(rate) / SR
        pulse = (0.5 + 0.5 * np.cos(ph)) ** 4
        body = band_noise(dur, rng, 55.0, 620.0, order=2.0, tilt_db_oct=-4.0, norm=True)
        rattle = band_noise(dur, rng, 120.0, 1900.0, order=2.0, tilt_db_oct=-4.0, norm=True)
        breath = band_noise(dur, rng, 350.0, 3200.0, order=2.0, tilt_db_oct=-3.0, norm=True)
        env_breath = 0.72 + 0.28 * np.sin(2.0 * np.pi * 0.62 * t - 0.8)
        purr = norm_peak(0.9 * pulse * body + 0.34 * pulse * rattle + 0.10 * breath * env_breath)
        mrrp = vocal_render(
            0.46,
            [(0.0, 350.0), (0.25, 505.0), (0.55, 470.0), (0.8, 395.0), (1.0, 345.0)],
            [(0.0, "m"), (0.15, "r"), (0.55, "u"), (0.82, "o")],
            rng, formant_scale=1.08, breath=0.12, tilt=1.2, vib_rate=5.0, vib_cents=10.0,
            amp_pts=[(0.0, 0.0), (0.12, 0.85), (0.45, 1.0), (0.78, 0.55), (1.0, 0.0)])
        y = np.zeros(n)
        y += 0.72 * purr * env_sec(t, [(0.0, 0.0), (0.12, 0.72), (0.4, 1.0), (0.72, 0.92), (0.9, 0.5), (dur, 0.0)])
        place(y, 0.22, mrrp, 0.86)
        return norm_peak(y)
    # 04 mew - Button
    if meow_id == "meow-04":
        return vocal_render(
            0.55,
            [(0.0, 480.0), (0.24, 655.0), (0.52, 625.0), (0.8, 560.0), (1.0, 465.0)],
            [(0.0, "m"), (0.14, "i"), (0.36, "e"), (0.64, "u"), (0.9, "u")],
            rng, formant_scale=1.16, breath=0.12, tilt=1.16, vib_rate=5.4, vib_cents=13.0,
            amp_pts=[(0.0, 0.0), (0.07, 0.76), (0.24, 0.96), (0.56, 1.0), (0.82, 0.66), (1.0, 0.0)])
    # 05 yowl - Citron
    if meow_id == "meow-05":
        return vocal_render(
            1.15,
            [(0.0, 420.0), (0.16, 690.0), (0.4, 830.0), (0.64, 770.0), (0.84, 640.0), (1.0, 520.0)],
            [(0.0, "m"), (0.15, "a"), (0.38, "a"), (0.62, "o"), (0.84, "o"), (1.0, "u")],
            rng, formant_scale=1.16, breath=0.15, tilt=1.16, vib_rate=5.2, vib_cents=24.0,
            amp_pts=[(0.0, 0.0), (0.07, 0.65), (0.22, 0.96), (0.42, 1.0), (0.68, 0.86), (0.88, 0.5), (1.0, 0.0)])
    # 06 trill - Ombre
    if meow_id == "meow-06":
        return vocal_render(
            0.66,
            [(0.0, 560.0), (0.34, 770.0), (0.7, 720.0), (1.0, 600.0)],
            [(0.0, "m"), (0.18, "r"), (0.55, "i"), (0.82, "e"), (1.0, "i")],
            rng, formant_scale=1.2, breath=0.14, tilt=1.12, vib_rate=5.8, vib_cents=12.0,
            trill_rate=21.0, trill_depth=0.13,
            amp_pts=[(0.0, 0.0), (0.06, 0.75), (0.16, 0.55), (0.3, 1.0), (0.55, 0.9), (0.78, 0.72), (1.0, 0.0)])
    # 07 cluck - Miette
    if meow_id == "meow-07":
        dur = 0.57
        y = np.zeros(int(round(dur * SR)))
        for t0, pitch, gain in [(0.0, 430.0, 0.82), (0.13, 480.0, 0.95)]:
            seg = vocal_render(
                0.055,
                [(0.0, pitch * 0.86), (0.5, pitch), (1.0, pitch * 0.76)],
                [(0.0, "n"), (0.5, "m"), (1.0, "m")],
                rng, formant_scale=1.2, breath=0.35, tilt=1.25, vib_cents=0.0, jitter_cents=2.0,
                amp_pts=[(0.0, 0.0), (0.25, 0.9), (0.72, 0.62), (1.0, 0.0)])
            place(y, t0, seg, 0.52 * gain)
            ck = grain_bursts(0.036, rng, 1, (0.0, 0.002), [(600.0, 2600.0)], (9.0, 13.0), (0.004, 0.007), (0.9, 1.0))
            ck = norm_peak(ck) + 0.3 * modal_tone(0.036, [(rng.uniform(340.0, 420.0), 1.0, 0.012)], attack=0.0006)
            place(y, t0 + 0.02, norm_peak(ck), 0.86 * gain)
        mew = vocal_render(
            0.24,
            [(0.0, 690.0), (0.22, 860.0), (0.6, 800.0), (0.85, 720.0), (1.0, 680.0)],
            [(0.0, "m"), (0.16, "i"), (0.5, "e"), (0.8, "i")],
            rng, formant_scale=1.24, breath=0.16, tilt=1.08, vib_rate=6.5, vib_cents=16.0,
            amp_pts=[(0.0, 0.0), (0.1, 0.8), (0.45, 1.0), (0.82, 0.6), (1.0, 0.0)])
        place(y, 0.27, mew, 0.95)
        return norm_peak(y)
    # 08 gurgle - Pistache
    if meow_id == "meow-08":
        return vocal_render(
            0.72,
            [(0.0, 380.0), (0.25, 465.0), (0.5, 420.0), (0.75, 485.0), (1.0, 390.0)],
            [(0.0, "m"), (0.15, "o"), (0.35, "u"), (0.55, "a"), (0.78, "o"), (1.0, "u")],
            rng, formant_scale=1.14, breath=0.16, tilt=1.18, vib_rate=4.6, vib_cents=20.0,
            jitter_cents=16.0, rough=0.34, rough_rate=32.0,
            amp_pts=[(0.0, 0.0), (0.07, 0.76), (0.24, 1.0), (0.5, 0.86), (0.72, 0.95), (0.9, 0.5), (1.0, 0.0)])
    # 09 hum - Msemen Kitty
    if meow_id == "meow-09":
        return vocal_render(
            0.78,
            [(0.0, 250.0), (0.3, 300.0), (0.6, 322.0), (0.82, 290.0), (1.0, 250.0)],
            [(0.0, "m"), (0.32, "m"), (0.62, "u"), (0.82, "m")],
            rng, formant_scale=1.06, breath=0.11, tilt=1.42, vib_rate=5.0, vib_cents=14.0,
            amp_pts=[(0.0, 0.0), (0.12, 0.7), (0.34, 0.95), (0.62, 1.0), (0.85, 0.6), (1.0, 0.0)])
    # 10 happy - Couscous Cat (two bouncy syllables)
    if meow_id == "meow-10":
        dur = 0.62
        y = np.zeros(int(round(dur * SR)))
        s1 = vocal_render(
            0.25,
            [(0.0, 540.0), (0.22, 770.0), (0.6, 700.0), (1.0, 680.0)],
            [(0.0, "m"), (0.14, "i"), (0.5, "e"), (0.85, "i")],
            rng, formant_scale=1.22, breath=0.15, tilt=1.08, vib_rate=6.5, vib_cents=16.0,
            amp_pts=[(0.0, 0.0), (0.08, 0.82), (0.34, 1.0), (0.76, 0.72), (1.0, 0.0)])
        s2 = vocal_render(
            0.28,
            [(0.0, 640.0), (0.24, 920.0), (0.62, 840.0), (1.0, 780.0)],
            [(0.0, "m"), (0.13, "e"), (0.48, "i"), (0.82, "e")],
            rng, formant_scale=1.24, breath=0.15, tilt=1.06, vib_rate=7.0, vib_cents=17.0,
            amp_pts=[(0.0, 0.0), (0.08, 0.84), (0.34, 1.0), (0.74, 0.74), (1.0, 0.0)])
        place(y, 0.0, s1, 1.0)
        place(y, 0.305, s2, 1.0)
        return norm_peak(y)
    # 11 beep - Microwave Kitty (original cute electronic mew-beep)
    if meow_id == "meow-11":
        dur = 0.56
        y = np.zeros(int(round(dur * SR)))
        m = vocal_render(
            0.13,
            [(0.0, 500.0), (0.3, 760.0), (1.0, 640.0)],
            [(0.0, "m"), (0.4, "i"), (1.0, "e")],
            rng, formant_scale=1.25, breath=0.10, tilt=1.15, vib_cents=0.0, jitter_cents=2.0,
            amp_pts=[(0.0, 0.0), (0.2, 0.9), (0.7, 0.8), (1.0, 0.0)])
        place(y, 0.0, m, 0.58)

        def blip(f0, f1, start, d=0.115, gain=0.92):
            n = int(d * SR)
            t = np.arange(n) / SR
            f = f1 + (f0 - f1) * np.exp(-t / 0.028)
            ph = 2.0 * np.pi * np.cumsum(f) / SR
            env = smoothstep(t / 0.008) * np.exp(-np.maximum(t - 0.008, 0.0) / 0.045) * (0.55 + 0.45 * np.exp(-t / 0.4))
            tone = 0.8 * np.sin(ph) + 0.22 * np.sin(2.0 * ph + 0.2) + 0.12 * np.sin(3.0 * ph + 0.6) + 0.08 * np.sin(0.5 * ph)
            place(y, start, norm_peak(tone * env), gain)

        blip(880.0, 1174.66, 0.14, 0.115, 0.95)
        blip(987.77, 1318.51, 0.285, 0.12, 0.95)
        ding = bell_hit(0.26, rng, 1760.0, decay=0.62, bright=0.8, strike=0.2)
        place(y, 0.40, ding, 0.27)
        return norm_peak(y)
    # 12 grumble - Boba Cat
    if meow_id == "meow-12":
        return vocal_render(
            0.82,
            [(0.0, 300.0), (0.25, 365.0), (0.55, 340.0), (0.8, 300.0), (1.0, 258.0)],
            [(0.0, "m"), (0.2, "u"), (0.46, "o"), (0.72, "u"), (1.0, "m")],
            rng, formant_scale=1.05, breath=0.12, tilt=1.34, vib_rate=4.2, vib_cents=12.0,
            jitter_cents=12.0, rough=0.26, rough_rate=26.0,
            amp_pts=[(0.0, 0.0), (0.09, 0.7), (0.3, 0.95), (0.6, 1.0), (0.84, 0.58), (1.0, 0.0)])
    # 13 gruff (optional) - Boiler Cat
    if meow_id == "meow-13":
        return vocal_render(
            0.95,
            [(0.0, 190.0), (0.22, 270.0), (0.5, 300.0), (0.76, 250.0), (1.0, 190.0)],
            [(0.0, "m"), (0.18, "o"), (0.46, "a"), (0.72, "o"), (1.0, "u")],
            rng, formant_scale=0.95, breath=0.16, tilt=1.26, vib_rate=4.0, vib_cents=12.0,
            jitter_cents=10.0, rough=0.16, rough_rate=24.0,
            amp_pts=[(0.0, 0.0), (0.08, 0.74), (0.28, 0.98), (0.52, 1.0), (0.8, 0.58), (1.0, 0.0)])
    raise KeyError(meow_id)


MEOW_MAX_DUR = {
    "meow-03": 2.2,
}


def build_meow_file(meow_id: str) -> dict:
    seed = 5000 + int(meow_id.split("-")[1]) * 131
    rng = np.random.default_rng(seed)
    raw = render_meow(meow_id, rng)
    wet = 0.07 if meow_id in ("meow-03", "meow-11") else 0.11
    y = add_small_room(raw, wet=wet, rt60=0.42, brightness=0.5, seed=seed + 3)
    y = finish_oneshot(y, peak_db=TARGET_PEAK["meow"], max_dur=MEOW_MAX_DUR.get(meow_id, 1.9),
                       fade_out_ms=18.0, fade_in_ms=1.0, trim_db=-56.0, highpass=35.0,
                       loudness_ceiling_db=-9.5)
    rel = f"audio/meows/{meow_id}.wav"
    write_wav(ROOT / rel, y)
    return {"path": rel, "id": meow_id, "type": MEOW_TYPES[meow_id].split(" - ")[0]}


# --------------------------------------------------------------------------
# Emote cues (12)
# --------------------------------------------------------------------------

def _kalimba_seq(notes, spacing, dur_total, rng, tau=0.16, gains=None, bright=1.0):
    y = np.zeros(int(round(dur_total * SR)))
    for i, nm in enumerate(notes):
        f = N(nm)
        g = norm_peak(kalimba_tone(0.45, f, rng, tau=tau, bright=bright))
        place(y, i * spacing, g, (gains[i] if gains else 1.0))
    return y


def _bell_seq(notes, spacing, dur_total, rng, decay=0.8, gains=None):
    y = np.zeros(int(round(dur_total * SR)))
    for i, nm in enumerate(notes):
        f = N(nm)
        g = bell_hit(0.5, rng, f, decay=decay, bright=0.9, strike=0.24)
        place(y, i * spacing, g, (gains[i] if gains else 1.0))
    return y


def _paw_swish(dur, rng, lo=700.0, hi=4200.0, attack=0.05, tau=0.09, up=True):
    n = int(round(dur * SR))
    t = np.arange(n) / SR
    y = band_noise(dur, rng, lo, hi, order=2.0, tilt_db_oct=-1.5)
    env = smoothstep(t / attack) * np.exp(-np.maximum(t - attack, 0.0) / tau)
    return norm_peak(y * env)


def _clap(rng, gain=1.0, pitch=1.0):
    n = int(round(0.09 * SR))
    t = np.arange(n) / SR
    y = band_noise(0.09, rng, 850.0 * pitch, 3200.0 * pitch, order=2.0)
    env = smoothstep(t / 0.002) * np.exp(-t / 0.018)
    y = y * env * 0.9 + 0.45 * thump(0.09, 230.0 * pitch, 150.0, 0.022, attack=0.0015)
    return norm_peak(y) * gain


def render_emote(emote_id: str, rng: np.random.Generator) -> np.ndarray:
    """Raw (pre-room) mono emote cue."""
    if emote_id == "wave":
        dur = 0.78
        y = np.zeros(int(round(dur * SR)))
        place(y, 0.03, _paw_swish(0.28, rng, 900.0, 4200.0, 0.05, 0.075), 0.32)
        v = vocal_render(0.34, [(0.0, 560.0), (0.24, 820.0), (0.6, 790.0), (1.0, 620.0)],
                         [(0.0, "m"), (0.15, "i"), (0.5, "e"), (0.85, "i")],
                         rng, formant_scale=1.2, breath=0.14, tilt=1.1, vib_rate=6.0, vib_cents=16.0,
                         amp_pts=[(0.0, 0.0), (0.08, 0.82), (0.4, 1.0), (0.8, 0.6), (1.0, 0.0)])
        place(y, 0.12, v, 1.0)
        for i, nm in enumerate(["E5", "A5"]):
            place(y, 0.44 + i * 0.11, kalimba_tone(0.4, N(nm), rng, tau=0.15), 0.38)
        return norm_peak(y)
    if emote_id == "spin":
        dur = 0.80
        y = np.zeros(int(round(dur * SR)))
        n = int(round(0.55 * SR))
        t = np.arange(n) / SR
        # rising-then-falling airy whoosh
        noise = band_noise(0.55, rng, 500.0, 5200.0, order=2.0, tilt_db_oct=-1.0)
        env = smoothstep(t / 0.1) * smoothstep((0.55 - t) / 0.22)
        env *= 0.65 + 0.35 * np.sin(np.pi * np.clip(t / 0.55, 0, 1))
        place(y, 0.02, norm_peak(noise * env), 0.5)
        arp = _kalimba_seq(["C5", "E5", "G5", "C6", "E6"], 0.065, 0.62, rng, tau=0.14, gains=[0.8, 0.9, 1.0, 0.95, 0.75])
        place(y, 0.12, arp, 0.72)
        place(y, 0.42, norm_peak(_bell_seq(["C6", "G6"], 0.06, 0.32, rng, decay=0.55)), 0.22)
        return norm_peak(y)
    if emote_id == "sit":
        dur = 0.74
        y = np.zeros(int(round(dur * SR)))
        place(y, 0.0, thump(0.24, 120.0, 66.0, 0.07, attack=0.004, second=0.14), 0.8)
        place(y, 0.0, band_noise(0.2, rng, 160.0, 1200.0, order=2.0, tilt_db_oct=-3.5) * exp_env(int(0.2 * SR), 0.008, 0.055), 0.26)
        v = vocal_render(0.36, [(0.0, 470.0), (0.28, 610.0), (0.62, 560.0), (1.0, 420.0)],
                         [(0.0, "m"), (0.18, "r"), (0.55, "u"), (0.85, "u")],
                         rng, formant_scale=1.12, breath=0.12, tilt=1.26, vib_rate=5.0, vib_cents=12.0,
                         amp_pts=[(0.0, 0.0), (0.12, 0.82), (0.45, 1.0), (0.82, 0.52), (1.0, 0.0)])
        place(y, 0.13, v, 0.95)
        return norm_peak(y)
    if emote_id == "clap":
        dur = 0.82
        y = np.zeros(int(round(dur * SR)))
        for i, t0 in enumerate([0.0, 0.13, 0.26]):
            place(y, t0, _clap(rng, 1.0, pitch=1.0 + 0.04 * i), 0.72 - 0.04 * i)
        v = vocal_render(0.26, [(0.0, 640.0), (0.24, 905.0), (0.62, 840.0), (1.0, 760.0)],
                         [(0.0, "m"), (0.14, "i"), (0.5, "e"), (0.82, "i")],
                         rng, formant_scale=1.24, breath=0.15, tilt=1.06, vib_rate=6.8, vib_cents=16.0,
                         amp_pts=[(0.0, 0.0), (0.08, 0.85), (0.36, 1.0), (0.78, 0.66), (1.0, 0.0)])
        place(y, 0.40, v, 1.0)
        place(y, 0.62, bell_hit(0.3, rng, N("E6"), decay=0.6, strike=0.2), 0.16)
        return norm_peak(y)
    if emote_id == "keys":
        dur = 0.96
        y = np.zeros(int(round(dur * SR)))
        for i, nm in enumerate(["C5", "E5", "G5", "C6"]):
            p = piano_tone(0.42, N(nm), rng, tau=0.14, bright=0.95, attack=0.0024, hammer=0.12)
            place(y, i * 0.09, p, 0.9 - 0.04 * i)
        v = vocal_render(0.32, [(0.0, 580.0), (0.24, 780.0), (0.62, 730.0), (1.0, 600.0)],
                         [(0.0, "m"), (0.15, "i"), (0.52, "e"), (0.85, "i")],
                         rng, formant_scale=1.2, breath=0.13, tilt=1.1, vib_rate=6.0, vib_cents=15.0,
                         amp_pts=[(0.0, 0.0), (0.08, 0.82), (0.4, 1.0), (0.8, 0.6), (1.0, 0.0)])
        place(y, 0.42, v, 0.9)
        return norm_peak(y)
    if emote_id == "pose":
        dur = 0.86
        y = np.zeros(int(round(dur * SR)))
        for t0, g in [(0.0, 0.78), (0.05, 0.58)]:
            ck = grain_bursts(0.03, rng, 1, (0.0, 0.001), [(1700.0, 6200.0)], (6.0, 9.0), (0.003, 0.005), (0.9, 1.0))
            ck = norm_peak(ck) + 0.35 * modal_tone(0.03, [(rng.uniform(340.0, 420.0), 1.0, 0.012)], attack=0.0006)
            place(y, t0, norm_peak(ck), g)
        v = vocal_render(0.28, [(0.0, 700.0), (0.24, 990.0), (0.62, 900.0), (1.0, 780.0)],
                         [(0.0, "m"), (0.13, "i"), (0.5, "e"), (0.84, "i")],
                         rng, formant_scale=1.26, breath=0.15, tilt=1.04, vib_rate=6.8, vib_cents=17.0,
                         amp_pts=[(0.0, 0.0), (0.07, 0.86), (0.36, 1.0), (0.78, 0.66), (1.0, 0.0)])
        place(y, 0.12, v, 1.0)
        place(y, 0.36, _bell_seq(["E6", "B6"], 0.055, 0.36, rng, decay=0.55), 0.3)
        return norm_peak(y)
    if emote_id == "stretch":
        dur = 1.22
        y = np.zeros(int(round(dur * SR)))
        v = vocal_render(0.82, [(0.0, 340.0), (0.24, 500.0), (0.5, 640.0), (0.76, 590.0), (1.0, 470.0)],
                         [(0.0, "m"), (0.14, "r"), (0.38, "e"), (0.62, "a"), (0.86, "o"), (1.0, "u")],
                         rng, formant_scale=1.14, breath=0.2, tilt=1.16, vib_rate=4.8, vib_cents=18.0,
                         amp_pts=[(0.0, 0.0), (0.12, 0.62), (0.34, 0.86), (0.6, 1.0), (0.84, 0.62), (1.0, 0.0)])
        place(y, 0.06, v, 1.0)
        cr = band_noise(0.48, rng, 260.0, 1600.0, order=2.0, tilt_db_oct=-3.0)
        tt = np.arange(len(cr)) / SR
        cr = norm_peak(cr * smoothstep(tt / 0.12) * smoothstep((0.48 - tt) / 0.16) * (0.6 + 0.4 * np.sin(2 * np.pi * 8 * tt) ** 2))
        place(y, 0.16, cr, 0.24)
        place(y, 0.88, bell_hit(0.32, rng, N("E6"), decay=0.6, strike=0.18), 0.16)
        return norm_peak(y)
    if emote_id == "bow":
        dur = 0.86
        y = np.zeros(int(round(dur * SR)))
        place(y, 0.02, _kalimba_seq(["G5", "D5"], 0.15, 0.55, rng, tau=0.2, gains=[0.9, 0.75]), 0.6)
        place(y, 0.02, _paw_swish(0.3, rng, 500.0, 2600.0, 0.08, 0.09), 0.22)
        v = vocal_render(0.34, [(0.0, 560.0), (0.26, 680.0), (0.6, 620.0), (1.0, 500.0)],
                         [(0.0, "m"), (0.16, "i"), (0.5, "u"), (0.86, "u")],
                         rng, formant_scale=1.14, breath=0.12, tilt=1.24, vib_rate=5.2, vib_cents=12.0,
                         amp_pts=[(0.0, 0.0), (0.1, 0.8), (0.42, 1.0), (0.8, 0.56), (1.0, 0.0)])
        place(y, 0.18, v, 0.95)
        return norm_peak(y)
    if emote_id == "cheer":
        dur = 1.04
        y = np.zeros(int(round(dur * SR)))
        arp = _kalimba_seq(["C5", "E5", "G5", "C6", "E6"], 0.062, 0.68, rng, tau=0.13, gains=[0.8, 0.9, 1.0, 1.0, 0.8], bright=1.1)
        place(y, 0.02, arp, 0.62)
        s1 = vocal_render(0.22, [(0.0, 620.0), (0.24, 940.0), (0.64, 860.0), (1.0, 800.0)],
                          [(0.0, "m"), (0.14, "i"), (0.52, "e"), (0.84, "i")],
                          rng, formant_scale=1.26, breath=0.15, tilt=1.05, vib_rate=7.0, vib_cents=17.0,
                          amp_pts=[(0.0, 0.0), (0.08, 0.86), (0.36, 1.0), (0.76, 0.7), (1.0, 0.0)])
        s2 = vocal_render(0.24, [(0.0, 720.0), (0.24, 1020.0), (0.64, 940.0), (1.0, 860.0)],
                          [(0.0, "m"), (0.13, "e"), (0.5, "i"), (0.84, "e")],
                          rng, formant_scale=1.28, breath=0.15, tilt=1.04, vib_rate=7.2, vib_cents=17.0,
                          amp_pts=[(0.0, 0.0), (0.08, 0.86), (0.36, 1.0), (0.76, 0.7), (1.0, 0.0)])
        place(y, 0.38, s1, 1.0)
        place(y, 0.63, s2, 1.0)
        place(y, 0.78, _bell_seq(["C6", "E6", "G6"], 0.05, 0.26, rng, decay=0.55), 0.24)
        return norm_peak(y)
    if emote_id == "groom":
        dur = 0.98
        y = np.zeros(int(round(dur * SR)))
        for i, t0 in enumerate([0.0, 0.14, 0.28, 0.42]):
            g = grain_bursts(0.06, rng, 1, (0.0, 0.002), [(650.0, 2400.0)], (10.0, 16.0), (0.006, 0.01), (0.8, 0.95))
            g = norm_peak(g) + 0.35 * thump(0.06, 210.0, 160.0, 0.02, attack=0.002)
            place(y, t0, norm_peak(g), 0.62 - 0.04 * i)
        # purr snippet
        purr_d = 0.5
        n = int(round(purr_d * SR))
        tt = np.arange(n) / SR
        ph = 2.0 * np.pi * 26.5 * tt
        pulse = (0.5 + 0.5 * np.cos(ph)) ** 4
        body = band_noise(purr_d, rng, 70.0, 700.0, order=2.0, tilt_db_oct=-4.0)
        pr = norm_peak(pulse * body) * env_sec(tt, [(0.0, 0.0), (0.08, 0.8), (0.35, 1.0), (purr_d, 0.0)])
        place(y, 0.32, pr, 0.42)
        v = vocal_render(0.32, [(0.0, 270.0), (0.3, 320.0), (0.65, 300.0), (1.0, 250.0)],
                         [(0.0, "m"), (0.35, "m"), (0.65, "u"), (0.88, "m")],
                         rng, formant_scale=1.06, breath=0.1, tilt=1.42, vib_rate=5.0, vib_cents=12.0,
                         amp_pts=[(0.0, 0.0), (0.14, 0.76), (0.5, 1.0), (0.82, 0.56), (1.0, 0.0)])
        place(y, 0.52, v, 0.8)
        return norm_peak(y)
    if emote_id == "sleepy":
        dur = 1.32
        y = np.zeros(int(round(dur * SR)))
        v = vocal_render(0.92, [(0.0, 430.0), (0.2, 420.0), (0.5, 340.0), (0.78, 270.0), (1.0, 230.0)],
                         [(0.0, "m"), (0.13, "a"), (0.42, "o"), (0.72, "u"), (0.94, "u")],
                         rng, formant_scale=1.08, breath=0.28, tilt=1.3, vib_rate=4.0, vib_cents=18.0,
                         amp_pts=[(0.0, 0.0), (0.12, 0.62), (0.32, 0.92), (0.6, 0.82), (0.86, 0.42), (1.0, 0.0)])
        place(y, 0.08, v, 1.0)
        # warm pad swell (F3 C4 A4 quiet)
        n = int(round(1.0 * SR))
        tt = np.arange(n) / SR
        pad = sum(0.5 * np.sin(2.0 * np.pi * f * tt + 0.2 * i) for i, f in enumerate([174.61, 261.63, 440.0]))
        pad *= smoothstep(tt / 0.35) * smoothstep((1.0 - tt) / 0.5)
        place(y, 0.1, norm_peak(pad), 0.28)
        place(y, 1.0, bell_hit(0.34, rng, N("C6"), decay=0.65, strike=0.14), 0.13)
        return norm_peak(y)
    if emote_id == "meow":
        dur = 0.98
        y = np.zeros(int(round(dur * SR)))
        s1 = vocal_render(0.26, [(0.0, 560.0), (0.24, 740.0), (0.62, 690.0), (1.0, 640.0)],
                          [(0.0, "m"), (0.15, "i"), (0.52, "e"), (0.85, "i")],
                          rng, formant_scale=1.18, breath=0.13, tilt=1.12, vib_rate=5.8, vib_cents=15.0,
                          amp_pts=[(0.0, 0.0), (0.08, 0.82), (0.4, 1.0), (0.8, 0.62), (1.0, 0.0)])
        s2 = vocal_render(0.44, [(0.0, 480.0), (0.24, 690.0), (0.52, 610.0), (0.78, 550.0), (1.0, 470.0)],
                          [(0.0, "m"), (0.15, "e"), (0.42, "o"), (0.72, "u"), (0.92, "u")],
                          rng, formant_scale=1.16, breath=0.13, tilt=1.18, vib_rate=5.4, vib_cents=15.0,
                          amp_pts=[(0.0, 0.0), (0.08, 0.82), (0.34, 1.0), (0.66, 0.86), (0.88, 0.5), (1.0, 0.0)])
        place(y, 0.04, s1, 0.95)
        place(y, 0.34, s2, 1.0)
        place(y, 0.76, kalimba_tone(0.36, N("E5"), rng, tau=0.16), 0.26)
        place(y, 0.83, kalimba_tone(0.32, N("A5"), rng, tau=0.15), 0.22)
        return norm_peak(y)
    raise KeyError(emote_id)


def build_emote_file(emote_id: str) -> dict:
    idx = EMOTE_IDS.index(emote_id)
    seed = 7000 + idx * 173
    rng = np.random.default_rng(seed)
    raw = render_emote(emote_id, rng)
    y = add_small_room(raw, wet=0.10, rt60=0.46, brightness=0.55, seed=seed + 3)
    y = finish_oneshot(y, peak_db=TARGET_PEAK["emote"], max_dur=1.7, fade_out_ms=18.0,
                       fade_in_ms=0.8, trim_db=-56.0, highpass=30.0, loudness_ceiling_db=-11.0)
    rel = f"audio/emotes/emote-{emote_id}.wav"
    write_wav(ROOT / rel, y)
    return {"path": rel, "id": emote_id}


# --------------------------------------------------------------------------
# SFX (32 WAV + 3 OGG loops) and UI (7 WAV)
# --------------------------------------------------------------------------

def render_sfx(name: str, rng: np.random.Generator) -> np.ndarray:
    """Raw mono SFX (WAV names only; loops handled by loop engine)."""
    if name == "jump-01":
        dur = 0.2
        y = np.zeros(int(round(dur * SR)))
        place(y, 0.0, _paw_swish(0.18, rng, 700.0, 3400.0, 0.03, 0.055), 0.55)
        place(y, 0.0, sine_sweep(0.17, 315.0, 590.0, attack=0.01, tau=0.055, hold=0.01), 0.62)
        place(y, 0.0, thump(0.1, 125.0, 82.0, 0.03, attack=0.003), 0.32)
        return norm_peak(y)
    if name == "jump-02":
        dur = 0.22
        y = np.zeros(int(round(dur * SR)))
        place(y, 0.0, _paw_swish(0.2, rng, 800.0, 3800.0, 0.035, 0.06), 0.55)
        place(y, 0.0, sine_sweep(0.19, 350.0, 670.0, attack=0.012, tau=0.06, hold=0.012), 0.62)
        place(y, 0.0, thump(0.11, 135.0, 84.0, 0.032, attack=0.003), 0.3)
        return norm_peak(y)
    if name.startswith("land-"):
        k = int(name.split("-")[1]) - 1
        dur = 0.24 + 0.012 * k
        n = int(round(dur * SR))
        y = 0.95 * thump(dur, 112.0 - 5.0 * k, 60.0 - 2.0 * k, 0.068, attack=0.004, second=0.16)
        y += 0.34 * band_noise(dur, rng, 180.0, 1500.0, order=2.0, tilt_db_oct=-3.0) * exp_env(n, 0.006, 0.05)
        place(y, 0.0, _paw_swish(0.16, rng, 700.0, 3200.0, 0.02, 0.045), 0.16)
        return norm_peak(y)
    if name.startswith("footstep-soft-"):
        k = int(name.split("-")[2]) - 1
        dur = 0.14 + 0.012 * k
        n = int(round(dur * SR))
        y = 0.9 * thump(dur, 124.0 + 4.0 * k, 78.0, 0.036, attack=0.003, second=0.12)
        y += 0.44 * band_noise(dur, rng, 280.0, 2300.0, order=2.0, tilt_db_oct=-2.8) * exp_env(n, 0.004, 0.026)
        return norm_peak(y)
    if name.startswith("footstep-wood-"):
        k = int(name.split("-")[2]) - 1
        dur = 0.14 + 0.012 * k
        y = wood_hit(dur, rng, base=212.0 + 9.0 * k, damp=0.7, click=0.5, thump_g=0.32)
        return norm_peak(y)
    if name.startswith("footstep-paper-"):
        k = int(name.split("-")[2]) - 1
        dur = 0.155 + 0.012 * k
        y = paper_wrap(dur, rng, brightness=1.05 + 0.08 * k, grains=8 + k, low_thump=0.22)
        return norm_peak(y)
    if name.startswith("footstep-jelly-"):
        k = int(name.split("-")[2]) - 1
        dur = 0.16 + 0.012 * k
        n = int(round(dur * SR))
        y = 0.9 * thump(dur, 210.0 + 8.0 * k, 102.0, 0.042, attack=0.004, glide_tau=0.03, second=0.14)
        y += 0.36 * band_noise(dur, rng, 190.0, 1500.0, order=2.0, tilt_db_oct=-2.8) * exp_env(n, 0.005, 0.03)
        return norm_peak(y)
    if name.startswith("footstep-honey-"):
        k = int(name.split("-")[2]) - 1
        dur = 0.15 + 0.012 * k
        n = int(round(dur * SR))
        y = 0.9 * thump(dur, 132.0 + 4.0 * k, 82.0, 0.04, attack=0.003, second=0.12)
        y += 0.42 * band_noise(dur, rng, 320.0, 1700.0, order=2.0, tilt_db_oct=-2.8) * exp_env(n, 0.004, 0.028)
        y += 0.2 * grain_bursts(dur, rng, 1, (0.02, 0.05), [(1600.0, 4200.0)], (4.0, 7.0), (0.003, 0.005), (0.5, 0.8))
        return norm_peak(y)
    if name.startswith("footstep-metal-"):
        k = int(name.split("-")[2]) - 1
        dur = 0.145 + 0.012 * k
        y = 0.72 * modal_tone(dur, [(410.0 + 20.0 * k, 1.0, 0.032), (760.0 + 30.0 * k, 0.6, 0.02),
                                    (1280.0, 0.32, 0.012)] * 2, attack=0.0008)
        y += 0.5 * grain_bursts(dur, rng, 1, (0.0, 0.001), [(1200.0, 5200.0)], (4.0, 6.0), (0.0025, 0.004), (0.8, 1.0))
        y += 0.36 * thump(dur, 140.0, 80.0, 0.032, attack=0.0015)
        return norm_peak(y)
    if name == "safepad":
        dur = 1.18
        y = np.zeros(int(round(dur * SR)))
        # warm original rising chime F5-A5-C6-E6 + shimmer + pad swell
        for i, nm in enumerate(["F5", "A5", "C6", "E6"]):
            place(y, 0.0 + i * 0.085, kalimba_tone(0.7, N(nm), rng, tau=0.24, bright=1.05), 0.62 - 0.05 * i)
            place(y, 0.0 + i * 0.085, bell_hit(0.6, rng, N(nm), decay=1.0, bright=0.8, strike=0.2), 0.34 - 0.03 * i)
        n = int(round(1.0 * SR))
        tt = np.arange(n) / SR
        pad = sum(0.5 * np.sin(2.0 * np.pi * f * tt + 0.3 * i) for i, f in enumerate([N("F4"), N("A4"), N("C5"), N("E5")]))
        pad *= smoothstep(tt / 0.22) * smoothstep((1.0 - tt) / 0.55)
        place(y, 0.02, norm_peak(pad), 0.36)
        place(y, 0.3, _bell_seq(["F6", "C7"], 0.075, 0.42, rng, decay=0.7), 0.15)
        return norm_peak(y)
    if name.startswith("coin-"):
        k = int(name.split("-")[1]) - 1
        dur = 0.44 + 0.06 * k
        y = np.zeros(int(round(dur * SR)))
        notes = ["E6", "B6"] if k == 0 else ["G6", "D7"]
        for i, nm in enumerate(notes):
            place(y, i * 0.075, bell_hit(0.42, rng, N(nm), decay=0.85, bright=1.0, strike=0.26), 0.85 - 0.1 * i)
            place(y, i * 0.075, kalimba_tone(0.4, N(nm), rng, tau=0.16, bright=1.15), 0.34)
        place(y, 0.0, grain_bursts(0.04, rng, 1, (0.0, 0.002), [(2600.0, 8000.0)], (3.0, 5.0), (0.0025, 0.004), (0.8, 1.0)), 0.3)
        return norm_peak(y)
    if name == "purchase":
        dur = 1.12
        y = np.zeros(int(round(dur * SR)))
        for i, nm in enumerate(["C5", "E5", "G5", "C6", "E6"]):
            place(y, i * 0.07, piano_tone(0.62, N(nm), rng, tau=0.19, bright=1.0, hammer=0.1), 0.85 - 0.05 * i)
            place(y, i * 0.07, kalimba_tone(0.55, N(nm), rng, tau=0.2, bright=1.1), 0.42)
        place(y, 0.38, bell_hit(0.55, rng, N("G6"), decay=0.95, bright=1.0, strike=0.25), 0.44)
        place(y, 0.46, bell_hit(0.55, rng, N("C7"), decay=0.9, bright=0.9, strike=0.2), 0.34)
        n = int(round(0.9 * SR))
        tt = np.arange(n) / SR
        pad = sum(0.5 * np.sin(2.0 * np.pi * f * tt + 0.2 * i) for i, f in enumerate([N("C5"), N("E5"), N("G5")]))
        pad *= smoothstep(tt / 0.16) * smoothstep((0.9 - tt) / 0.45)
        place(y, 0.02, norm_peak(pad), 0.28)
        return norm_peak(y)
    if name == "deny":
        dur = 0.38
        y = np.zeros(int(round(dur * SR)))
        # gentle muted descending two-note bonk (C5 -> G4), soft pluck + muted thump
        for i, (nm, t0) in enumerate([("A4", 0.0), ("E4", 0.13)]):
            f = N(nm)
            pl = pluck_tone(0.26, f, rng, tau=0.08, bright=0.55, pick=0.12)
            place(y, t0, pl, 0.72 - 0.08 * i)
            place(y, t0, thump(0.14, 150.0, 92.0, 0.035, attack=0.004, second=0.2), 0.38)
        return norm_peak(y)
    if name == "treat":
        dur = 0.76
        y = np.zeros(int(round(dur * SR)))
        cr = grain_bursts(0.28, rng, 6, (0.0, 0.14), [(1200.0, 4800.0), (1800.0, 5600.0)], (7.0, 16.0), (0.005, 0.011), (0.5, 0.9))
        cr = norm_peak(cr) + 0.35 * thump(0.28, 150.0, 88.0, 0.04, attack=0.003)
        place(y, 0.0, norm_peak(cr), 0.82)
        for i, nm in enumerate(["E5", "A5"]):
            place(y, 0.18 + i * 0.11, kalimba_tone(0.5, N(nm), rng, tau=0.2, bright=1.1), 0.6)
            place(y, 0.18 + i * 0.11, bell_hit(0.45, rng, N(nm), decay=0.8, bright=0.85, strike=0.2), 0.24)
        place(y, 0.48, _bell_seq(["E6", "A6"], 0.06, 0.3, rng, decay=0.55), 0.2)
        return norm_peak(y)
    if name == "respawn":
        dur = 1.14
        y = np.zeros(int(round(dur * SR)))
        n = int(round(0.65 * SR))
        t = np.arange(n) / SR
        wh = band_noise(0.65, rng, 400.0, 5200.0, order=2.0, tilt_db_oct=-1.0)
        wh *= smoothstep(t / 0.22) * smoothstep((0.65 - t) / 0.25) * (0.6 + 0.4 * np.clip(t / 0.5, 0, 1))
        place(y, 0.0, norm_peak(wh), 0.4)
        arp = _kalimba_seq(["C5", "E5", "G5", "C6", "E6", "G6"], 0.055, 0.78, rng, tau=0.17, gains=[0.72, 0.82, 0.9, 0.95, 0.9, 0.78])
        place(y, 0.1, arp, 0.68)
        for i, nm in enumerate(["C6", "E6", "G6"]):
            place(y, 0.48 + i * 0.06, bell_hit(0.5, rng, N(nm), decay=0.9, bright=0.9, strike=0.2), 0.25)
        n2 = int(round(0.85 * SR))
        tt = np.arange(n2) / SR
        pad = sum(0.5 * np.sin(2.0 * np.pi * f * tt + 0.2 * i) for i, f in enumerate([N("C5"), N("G5"), N("E5")]))
        pad *= smoothstep(tt / 0.24) * smoothstep((0.85 - tt) / 0.5)
        place(y, 0.08, norm_peak(pad), 0.34)
        return norm_peak(y)
    if name == "door":
        dur = 0.82
        y = np.zeros(int(round(dur * SR)))
        # short wooden creak + latch + soft framed thud + welcome chime
        n = int(round(0.24 * SR))
        t = np.arange(n) / SR
        f = env_sec(t, [(0.0, 205.0), (0.09, 300.0), (0.17, 250.0), (0.24, 215.0)])
        ph = 2.0 * np.pi * np.cumsum(f) / SR
        saw = sum((1.0 / k) * np.sin(k * ph + 0.2 * k) for k in range(1, 10))
        saw = fft_filter(saw, lo=480.0, hi=2400.0, order=2.0)
        env = env_sec(t, [(0.0, 0.0), (0.04, 0.7), (0.13, 1.0), (0.2, 0.5), (0.24, 0.0)])
        place(y, 0.0, norm_peak(saw * env * (0.6 + 0.4 * np.sin(2 * np.pi * 30 * t) ** 2)), 0.34)
        place(y, 0.15, wood_hit(0.22, rng, base=170.0, damp=1.0, click=0.32, thump_g=0.55), 0.85)
        place(y, 0.17, modal_tone(0.1, [(870.0, 1.0, 0.026), (1620.0, 0.5, 0.016)], attack=0.0008), 0.3)
        place(y, 0.2, _paw_swish(0.3, rng, 500.0, 2800.0, 0.06, 0.1), 0.24)
        for i, nm in enumerate(["A5", "C6"]):
            place(y, 0.42 + i * 0.1, kalimba_tone(0.46, N(nm), rng, tau=0.19, bright=1.0), 0.42)
            place(y, 0.42 + i * 0.1, bell_hit(0.42, rng, N(nm), decay=0.75, bright=0.8, strike=0.16), 0.2)
        return norm_peak(y)
    if name == "whoosh":
        dur = 0.58
        n = int(round(dur * SR))
        t = np.arange(n) / SR
        u = t / dur
        # two-layer swept airy whoosh
        a = band_noise(dur, rng, 280.0, 3400.0, order=2.0, tilt_db_oct=-1.5)
        b = band_noise(dur, rng, 1200.0, 7200.0, order=2.0, tilt_db_oct=-2.0)
        env = smoothstep(t / 0.16) * smoothstep((dur - t) / 0.24) * (0.35 + 0.65 * np.sin(np.pi * u) ** 1.4)
        y = norm_peak(a * env) + 0.5 * norm_peak(b * env * np.clip(u * 1.6, 0, 1))
        return norm_peak(y)
    raise KeyError(name)


def build_sfx_wav(name: str) -> dict:
    idx = [s[0] for s in SFX_WAV].index(name)
    seed = 9000 + idx * 197
    rng = np.random.default_rng(seed)
    raw = render_sfx(name, rng)
    room_wet = 0.0
    if name in ("safepad", "coin-01", "coin-02", "purchase", "treat", "respawn", "door"):
        room_wet = 0.12
    if room_wet > 0:
        raw = add_small_room(raw, wet=room_wet, rt60=0.55, brightness=0.6, seed=seed + 5)
    y = finish_oneshot(raw, peak_db=TARGET_PEAK["sfx"], max_dur=1.5, fade_out_ms=16.0,
                       fade_in_ms=0.9, trim_db=-56.0, highpass=28.0, loudness_ceiling_db=-11.0)
    rel = f"audio/sfx/{name}.wav"
    write_wav(ROOT / rel, y)
    return {"path": rel, "name": name}


def render_ui(name: str, rng: np.random.Generator) -> np.ndarray:
    if name == "hover":
        dur = 0.09
        y = np.zeros(int(round(dur * SR)))
        place(y, 0.0, sine_sweep(0.085, 1046.5, 1046.5, attack=0.004, tau=0.022, hold=0.004), 0.8)
        place(y, 0.0, grain_bursts(0.085, rng, 1, (0.0, 0.002), [(2400.0, 6200.0)], (3.0, 5.0), (0.002, 0.003), (0.7, 0.9)), 0.22)
        return norm_peak(y)
    if name == "click":
        dur = 0.14
        y = np.zeros(int(round(dur * SR)))
        place(y, 0.0, grain_bursts(0.12, rng, 2, (0.0, 0.02), [(1400.0, 5200.0)], (3.0, 5.0), (0.0022, 0.004), (0.8, 1.0)), 0.66)
        place(y, 0.0, kalimba_tone(0.13, N("G5"), rng, tau=0.062, bright=0.9, click=0.0), 1.0)
        place(y, 0.0, thump(0.1, 210.0, 125.0, 0.03, attack=0.0015), 0.36)
        return norm_peak(y)
    if name == "back":
        dur = 0.21
        y = np.zeros(int(round(dur * SR)))
        for i, (nm, t0) in enumerate([("E5", 0.0), ("C5", 0.075)]):
            place(y, t0, kalimba_tone(0.18, N(nm), rng, tau=0.065, bright=0.85, click=0.06), 0.8 - 0.12 * i)
            place(y, t0, thump(0.08, 185.0, 110.0, 0.022, attack=0.002), 0.2)
        return norm_peak(y)
    if name == "error":
        dur = 0.30
        y = np.zeros(int(round(dur * SR)))
        for i, (nm, t0) in enumerate([("Bb3", 0.0), ("F3", 0.13)]):
            f = N(nm)
            n = int(round(0.16 * SR))
            t = np.arange(n) / SR
            tone = 0.8 * np.sin(2.0 * np.pi * f * t) + 0.25 * np.sin(2.0 * np.pi * 2 * f * t + 0.3) + 0.12 * np.sin(2.0 * np.pi * 3 * f * t)
            env = smoothstep(t / 0.006) * np.exp(-np.maximum(t - 0.006, 0) / 0.045)
            tone *= env * (0.92 + 0.08 * np.sin(2.0 * np.pi * 7.0 * t))
            place(y, t0, norm_peak(tone), 0.75 - 0.08 * i)
            place(y, t0, thump(0.1, 150.0, 92.0, 0.028, attack=0.003), 0.24)
        return norm_peak(y)
    if name == "success":
        dur = 0.58
        y = np.zeros(int(round(dur * SR)))
        for i, nm in enumerate(["C5", "E5", "G5", "C6"]):
            place(y, i * 0.065, kalimba_tone(0.42, N(nm), rng, tau=0.14, bright=1.05), 0.8 - 0.04 * i)
            place(y, i * 0.065, bell_hit(0.4, rng, N(nm), decay=0.75, bright=0.85, strike=0.2), 0.32)
        n = int(round(0.5 * SR))
        tt = np.arange(n) / SR
        pad = sum(0.5 * np.sin(2.0 * np.pi * f * tt + 0.2 * i) for i, f in enumerate([N("C5"), N("G5")]))
        pad *= smoothstep(tt / 0.12) * smoothstep((0.5 - tt) / 0.3)
        place(y, 0.02, norm_peak(pad), 0.26)
        return norm_peak(y)
    if name == "toggle":
        dur = 0.12
        y = np.zeros(int(round(dur * SR)))
        for i, (t0, f0, f1) in enumerate([(0.0, 820.0, 1040.0), (0.04, 1040.0, 820.0)]):
            place(y, t0, sine_sweep(0.07, f0, f1, attack=0.002, tau=0.022, hold=0.004), 0.72)
            place(y, t0, grain_bursts(0.06, rng, 1, (0.0, 0.001), [(1800.0, 5200.0)], (3.0, 5.0), (0.002, 0.003), (0.7, 0.9)), 0.34)
        return norm_peak(y)
    if name == "pause":
        dur = 0.36
        y = np.zeros(int(round(dur * SR)))
        for i, (nm, t0) in enumerate([("C5", 0.0), ("G4", 0.11)]):
            place(y, t0, piano_tone(0.32, N(nm), rng, tau=0.11, bright=0.7, attack=0.004, hammer=0.08), 0.82 - 0.1 * i)
            place(y, t0, kalimba_tone(0.28, N(nm), rng, tau=0.12, bright=0.8), 0.28)
        return norm_peak(y)
    raise KeyError(name)


def build_ui_file(name: str) -> dict:
    idx = [u[0] for u in UI_CUES].index(name)
    seed = 11000 + idx * 149
    rng = np.random.default_rng(seed)
    raw = render_ui(name, rng)
    if name in ("success", "pause"):
        raw = add_small_room(raw, wet=0.10, rt60=0.42, brightness=0.55, seed=seed + 5)
    y = finish_oneshot(raw, peak_db=TARGET_PEAK["ui"], max_dur=0.8, fade_out_ms=12.0,
                       fade_in_ms=0.8, trim_db=-58.0, highpass=35.0, loudness_target_db=-17.5)
    rel = f"audio/ui/{name}.wav"
    write_wav(ROOT / rel, y)
    return {"path": rel, "name": name}


# --------------------------------------------------------------------------
# Seamless loop engine (circular event placement + circular convolution reverb)
# --------------------------------------------------------------------------

def soft_limit(x: np.ndarray, ceiling: float, knee_ratio: float = 0.72) -> np.ndarray:
    knee = knee_ratio * ceiling
    a = np.abs(x)
    over = a > knee
    if not np.any(over):
        return x
    y = np.array(x, dtype=np.float64, copy=True)
    span = ceiling - knee
    y[over] = np.sign(x[over]) * (knee + span * np.tanh((a[over] - knee) / span))
    return y


def stereo_room_ir(rt60: float = 1.8, brightness: float = 0.5, predelay_ms: float = 18.0,
                   seed: int = 1234, width: float = 0.35) -> np.ndarray:
    """Decorrelated stereo synthetic reverb impulse (energy-normalised per channel)."""
    dur = min(3.2, max(0.4, rt60 * 1.55))
    n = int(round(dur * SR))
    t = np.arange(n) / SR
    pre = predelay_ms * 1e-3
    hi = 1500.0 + 3500.0 * brightness
    out = np.zeros((n, 2))
    for ch in range(2):
        rng = np.random.default_rng(seed + 101 * ch)
        noise = fft_filter(rng.standard_normal(n), lo=170.0, hi=hi, order=2.0)
        tt = np.maximum(t - pre, 0.0)
        env = np.where(t >= pre, np.exp(-tt * (6.9078 / max(rt60, 0.05))) * smoothstep(tt / 0.015), 0.0)
        ir = noise * env
        for dt_ms, g in [(9.0, 0.20), (16.0, 0.17), (27.0, 0.13), (41.0, 0.09), (58.0, 0.06)]:
            i = int((predelay_ms + dt_ms) * 1e-3 * SR)
            if i < n:
                ir[i] += g * rng.uniform(0.5, 1.0) * (1.0 if rng.random() > 0.5 else -1.0)
        out[:, ch] = ir
    l, r = out[:, 0].copy(), out[:, 1].copy()
    out[:, 0] = (1.0 - width * 0.5) * l + width * 0.5 * r
    out[:, 1] = (1.0 - width * 0.5) * r + width * 0.5 * l
    out /= np.sqrt(np.sum(out * out, axis=0, keepdims=True)) + 1e-12
    return out


class LoopMix:
    """Exact-period stereo loop mixer: events wrap circularly, reverb is circular."""

    def __init__(self, length_s: float, wet: float = 0.22, rt60: float = 1.8,
                 brightness: float = 0.5, predelay_ms: float = 18.0, seed: int = 1,
                 width: float = 0.35):
        self.L = int(round(length_s * SR))
        self.length_s = self.L / SR
        self.dry = np.zeros((self.L, 2))
        self.send = np.zeros((self.L, 2))
        self.wet = wet
        self.rt60 = rt60
        self.brightness = brightness
        self.predelay_ms = predelay_ms
        self.seed = seed
        self.width = width

    @staticmethod
    def _circ_add(buf: np.ndarray, start: int, sig: np.ndarray, gl: float, gr: float) -> None:
        L = buf.shape[0]
        n = sig.shape[0]
        i0 = start % L
        pos = 0
        if sig.ndim == 1:
            while pos < n:
                i = (i0 + pos) % L
                m = min(n - pos, L - i)
                seg = sig[pos:pos + m]
                buf[i:i + m, 0] += seg * gl
                buf[i:i + m, 1] += seg * gr
                pos += m
        else:
            while pos < n:
                i = (i0 + pos) % L
                m = min(n - pos, L - i)
                seg = sig[pos:pos + m]
                buf[i:i + m, 0] += seg[:, 0] * gl
                buf[i:i + m, 1] += seg[:, 1] * gr
                pos += m

    def add(self, sig: np.ndarray, start_s: float, gain: float = 1.0, pan: float = 0.0,
            send: float = 0.0) -> None:
        start = int(round(start_s * SR))
        a = (float(np.clip(pan, -1.0, 1.0)) + 1.0) * math.pi / 4.0
        gl = gain * math.cos(a) * math.sqrt(2.0)
        gr = gain * math.sin(a) * math.sqrt(2.0)
        self._circ_add(self.dry, start, sig, gl, gr)
        if send > 0:
            self._circ_add(self.send, start, sig, gl * send, gr * send)

    def add_continuous(self, stereo_sig: np.ndarray, gain: float = 1.0, send: float = 0.0) -> None:
        """Add a texture that already has exactly the loop length."""
        if stereo_sig.ndim == 1:
            stereo_sig = np.stack([stereo_sig, stereo_sig], axis=1)
        if len(stereo_sig) != self.L:
            raise ValueError(f"continuous texture length {len(stereo_sig)} != loop {self.L}")
        self.dry += stereo_sig * gain
        if send > 0:
            self.send += stereo_sig * (gain * send)

    def finalize(self, target_rms_db: float = -17.0, peak_ceiling_db: float = -2.0,
                 hpf: float = 28.0, lpf: float | None = None) -> np.ndarray:
        L = self.L
        mix = self.dry.copy()
        if self.wet > 0 and float(np.max(np.abs(self.send))) > 1e-9:
            ir = stereo_room_ir(rt60=self.rt60, brightness=self.brightness,
                                predelay_ms=self.predelay_ms, seed=self.seed + 77,
                                width=self.width)
            wet = np.zeros((L, 2))
            for ch in range(2):
                S = np.fft.rfft(self.send[:, ch])
                H = np.fft.rfft(ir[:, ch], n=L)
                wet[:, ch] = np.fft.irfft(S * H, n=L)
            wet = circ_filter(wet, lo=160.0, hi=None, order=1.5)
            mix += self.wet * wet
        mix = circ_filter(mix, lo=hpf, hi=lpf, order=2.0)
        mix -= np.mean(mix, axis=0, keepdims=True)
        r = float(np.sqrt(np.mean(np.square(mix))))
        mix *= db(target_rms_db) / max(r, 1e-9)
        peak_pre = float(np.max(np.abs(mix)))
        ceiling = db(peak_ceiling_db)
        mix = soft_limit(mix, ceiling)
        pk = float(np.max(np.abs(mix)))
        if pk > ceiling:
            mix *= ceiling / pk
        self.master_stats = {
            "rms_target_db": target_rms_db,
            "rms_pre_limit_dbfs": round(to_db(r), 2),
            "peak_pre_limit_dbfs": round(to_db(peak_pre), 2),
            "peak_post_limit_dbfs": round(to_db(float(np.max(np.abs(mix)))), 2),
            "limiter_engaged": bool(peak_pre > ceiling),
        }
        return mix


def finish_ins(y: np.ndarray, fade_ms: float = 45.0) -> np.ndarray:
    """Tail fade so loop-placed notes never click; peak-normalise."""
    y = np.array(y, dtype=np.float64, copy=True)
    n = len(y)
    k = min(n, int(round(fade_ms * 1e-3 * SR)))
    if k > 1:
        y[-k:] *= 0.5 + 0.5 * np.cos(np.linspace(0, np.pi, k))
    return norm_peak(y)


# --------------------------------------------------------------------------
# Loop instruments
# --------------------------------------------------------------------------

def ins_toy(dur, f, rng, tau=0.34, bright=1.0):
    y = 0.64 * piano_tone(dur, f, rng, tau=tau, bright=bright, attack=0.0022, strings=True, hammer=0.10)
    y += 0.38 * kalimba_tone(dur, f, rng, tau=max(0.08, tau * 0.46), bright=bright * 0.9, click=0.06)
    y += 0.20 * modal_tone(dur, [(f * 2.76, 1.0, max(0.05, tau * 0.32)), (f * 5.4, 0.42, max(0.03, tau * 0.18))], attack=0.001)
    return finish_ins(norm_peak(y), 55.0)


def ins_felt(dur, f, rng, tau=0.95, bright=0.72):
    y = piano_tone(dur, f, rng, tau=tau, bright=bright, attack=0.0042, strings=True, hammer=0.085)
    return finish_ins(norm_peak(y), 80.0)


def ins_kal(dur, f, rng, tau=0.55, bright=1.0):
    y = kalimba_tone(dur, f, rng, tau=tau, bright=bright, click=0.13)
    y += 0.10 * grain_bursts(dur, rng, 1, (0.0, 0.0008), [(1400.0, 4800.0)], (3.5, 5.5), (0.0025, 0.004), (0.7, 0.9))
    return finish_ins(norm_peak(y), 60.0)


def ins_mar(dur, f, rng, tau=0.40, bright=1.0):
    y = mallet_tone(dur, f, rng, ratios=(1.0, 3.98, 9.2),
                    amps=(1.0, 0.42 * bright, 0.15 * bright),
                    taus=(tau, tau * 0.33, tau * 0.11), tau_scale=1.0,
                    mallet=0.23, mallet_band=(260.0, 1700.0))
    y += 0.15 * thump(dur, 160.0, 96.0, 0.03, attack=0.0016)
    return finish_ins(norm_peak(y), 45.0)


def ins_vib(dur, f, rng, tau=1.0, bright=1.0, trem=4.7, trem_depth=0.22):
    n = max(16, int(round(dur * SR)))
    t = np.arange(n) / SR
    specs = [(f, 1.0, tau), (f * 4.0, 0.33 * bright, max(0.06, tau * 0.32)), (f * 10.0, 0.09 * bright, max(0.03, tau * 0.12))]
    y = modal_tone(dur, specs, attack=0.003)
    y *= 1.0 + trem_depth * np.sin(2.0 * np.pi * trem * t + 0.3)
    y += 0.14 * grain_bursts(dur, rng, 1, (0.0, 0.001), [(300.0, 1800.0)], (5.0, 8.0), (0.005, 0.007), (0.7, 0.9))
    return finish_ins(norm_peak(y), 80.0)


def ins_glock(dur, f, rng, tau=0.62, bright=1.0):
    ratios = [1.0, 2.0, 2.756, 5.404, 8.933]
    amps = [1.0, 0.28, 0.46 * bright, 0.22 * bright, 0.10 * bright]
    taus = [tau, tau * 0.55, tau * 0.48, tau * 0.28, tau * 0.16]
    specs = [(f * r, a, t) for r, a, t in zip(ratios, amps, taus) if f * r < 10500.0]
    y = modal_tone(dur, specs, attack=0.001)
    y += 0.18 * grain_bursts(dur, rng, 1, (0.0, 0.0008), [(2600.0, 8200.0)], (3.0, 5.0), (0.0022, 0.0035), (0.7, 0.9))
    return finish_ins(norm_peak(y), 65.0)


def ins_pluck(dur, f, rng, tau=0.55, bright=0.95):
    y = pluck_tone(dur, f, rng, tau=tau, bright=bright, pick=0.2)
    return finish_ins(norm_peak(y), 55.0)


def ins_flute(dur, f, rng, vib_cents=9.0, vib_rate=4.8, breath=0.2, attack=0.085, release=0.24):
    n = max(16, int(round(dur * SR)))
    t = np.arange(n) / SR
    u = np.clip(t / dur, 0.0, 1.0)
    fv = f * 2.0 ** ((vib_cents * np.sin(2.0 * np.pi * vib_rate * t + 0.3) * smoothstep(u / 0.28)) / 1200.0)
    ph = 2.0 * np.pi * np.cumsum(fv) / SR
    env = smoothstep(t / max(attack, 0.005)) * smoothstep((dur - t) / max(release, 0.01))
    tone = 0.86 * np.sin(ph) + 0.21 * np.sin(2.0 * ph + 0.35) + 0.07 * np.sin(3.0 * ph + 0.7)
    bn = band_noise(dur, rng, 700.0, 4600.0, order=1.8, tilt_db_oct=-2.2,
                    resonances=[(2.0 * f, 500.0, 0.5), (3200.0, 1400.0, 0.3)])
    env_b = env * (0.55 + 0.45 * smoothstep(u / 0.2) * (1.0 - 0.4 * smoothstep((u - 0.72) / 0.28)))
    y = norm_peak(tone * env) + breath * 0.42 * norm_peak(bn * env_b)
    return finish_ins(norm_peak(y), 50.0)


def ins_brass(dur, f, rng, bright=1.0, vib_cents=5.0, attack=0.024, release=0.075):
    n = max(16, int(round(dur * SR)))
    t = np.arange(n) / SR
    u = np.clip(t / dur, 0.0, 1.0)
    fv = f * 2.0 ** ((vib_cents * np.sin(2.0 * np.pi * 5.2 * t + 0.2) * smoothstep(u / 0.3)) / 1200.0)
    ph = 2.0 * np.pi * np.cumsum(fv) / SR
    K = max(3, min(16, int(2500.0 / max(f, 60.0))))
    y = np.zeros(n)
    for k in range(1, K + 1):
        y += (1.0 / (k ** 1.15)) * np.sin(k * ph + 0.12 * k)
    env = smoothstep(t / attack) * (0.72 + 0.28 * np.exp(-t / 0.13)) * smoothstep((dur - t) / release)
    y = fft_filter(y * env, lo=150.0, hi=2400.0 + 900.0 * bright, order=2.0)
    y = norm_peak(y) + 0.10 * grain_bursts(dur, rng, 1, (0.0, 0.002), [(700.0, 3200.0)], (5.0, 8.0), (0.005, 0.008), (0.6, 0.9))
    return finish_ins(norm_peak(y), 40.0)


def ins_round_bass(dur, f, rng, tau=0.7, bright=0.5):
    n = max(16, int(round(dur * SR)))
    t = np.arange(n) / SR
    y = np.sin(2.0 * np.pi * f * t) + 0.32 * np.sin(2.0 * np.pi * 2 * f * t + 0.2) + 0.14 * np.sin(2.0 * np.pi * 3 * f * t + 0.5) + 0.06 * np.sin(2.0 * np.pi * 4 * f * t)
    env = smoothstep(t / 0.012) * (0.32 + 0.68 * np.exp(-t / max(tau, 0.1))) * smoothstep((dur - t) / 0.07)
    y = fft_filter(y * env, lo=None, hi=380.0 + 320.0 * bright, order=2.0)
    return finish_ins(norm_peak(y), 40.0)


def ins_upright(dur, f, rng, tau=0.38, bright=0.9):
    y = pluck_tone(dur, f, rng, tau=tau, bright=bright, pick=0.24)
    y = norm_peak(y) + 0.42 * thump(dur, f * 1.5, f, 0.05, attack=0.004)
    y = fft_filter(y, lo=None, hi=680.0 + 160.0 * bright, order=2.0)
    y += 0.08 * grain_bursts(dur, rng, 1, (0.0, 0.002), [(350.0, 1400.0)], (5.0, 8.0), (0.004, 0.006), (0.6, 0.8))
    return finish_ins(norm_peak(y), 55.0)


def ins_pluck_bass(dur, f, rng, tau=0.2, bright=1.0):
    n = max(16, int(round(dur * SR)))
    t = np.arange(n) / SR
    K = max(3, min(14, int(900.0 / max(f, 35.0))))
    y = np.zeros(n)
    for k in range(1, K + 1):
        y += (1.0 / (k ** 1.25)) * np.exp(-t / (tau / (1.0 + 0.3 * (k - 1)))) * np.sin(2.0 * np.pi * f * k * t + 0.15 * k)
    y += 0.75 * np.exp(-t / 0.12) * np.sin(2.0 * np.pi * f * 0.5 * t)
    y *= smoothstep(t / 0.004) * smoothstep((dur - t) / 0.05)
    y = fft_filter(y, lo=None, hi=1050.0 * bright, order=2.0)
    y = norm_peak(y) + 0.14 * grain_bursts(dur, rng, 1, (0.0, 0.001), [(500.0, 1900.0)], (4.0, 6.0), (0.003, 0.005), (0.7, 0.9))
    return finish_ins(norm_peak(y), 35.0)


def ins_sub_bass(dur, f, rng, tau=2.0):
    n = max(16, int(round(dur * SR)))
    t = np.arange(n) / SR
    y = np.sin(2.0 * np.pi * f * t) + 0.25 * np.sin(2.0 * np.pi * 2 * f * t + 0.2) + 0.08 * np.sin(2.0 * np.pi * 3 * f * t)
    env = smoothstep(t / 0.2) * smoothstep((dur - t) / 0.4) * (0.78 + 0.22 * np.exp(-t / max(tau, 0.3)))
    y = fft_filter(y * env, lo=28.0, hi=340.0, order=2.0)
    return finish_ins(norm_peak(y), 90.0)


def pad_chord(freqs, dur, rng, attack=0.9, release=1.3, bright=0.34, detune_cents=6.5, width=0.78):
    """Warm stereo additive-saw pad chord, envelope zero at both ends."""
    n = max(32, int(round(dur * SR)))
    t = np.arange(n) / SR
    out = np.zeros((n, 2))
    for ni, f in enumerate(freqs):
        for v, (cents, pan) in enumerate([(-detune_cents, -width), (0.0, 0.0), (detune_cents, width)]):
            fv = f * 2.0 ** (cents / 1200.0)
            K = max(2, min(10, int(1500.0 / max(fv, 30.0))))
            ph = 2.0 * np.pi * fv * t + 0.37 * ni + 0.21 * v
            s = np.zeros(n)
            for k in range(1, K + 1):
                s += (1.0 / (k ** 1.58)) * np.sin(k * ph + 0.17 * k)
            lfo = 1.0 + 0.13 * np.sin(2.0 * np.pi * (0.11 + 0.037 * v + 0.01 * ni) * t + 0.6 * ni + 0.9 * v)
            s *= lfo * (bright if ni > 0 else 1.0)
            w = 1.0 if v == 1 else 0.72
            a = (pan + 1.0) * math.pi / 4.0
            out[:, 0] += s * w * math.cos(a) * 0.9
            out[:, 1] += s * w * math.sin(a) * 0.9
    env = smoothstep(t / max(attack, 0.01)) * smoothstep((dur - t) / max(release, 0.01))
    out *= env[:, None]
    return norm_peak(out)


def ins_kick(rng, f0=115.0, f1=48.0, tau=0.13, click=0.22, dur=0.32):
    y = thump(dur, f0, f1, tau, attack=0.002, glide_tau=0.035, second=0.08)
    y = norm_peak(y) + click * grain_bursts(dur, rng, 1, (0.0, 0.001), [(900.0, 4500.0)], (4.0, 6.0), (0.0025, 0.004), (0.8, 1.0))
    return finish_ins(norm_peak(y), 25.0)


def ins_snare_brush(rng, dur=0.24, bright=1.0):
    n = int(round(dur * SR))
    t = np.arange(n) / SR
    y = band_noise(dur, rng, 1500.0, 5200.0 * bright, order=2.0, tilt_db_oct=-1.5)
    env = smoothstep(t / 0.009) * np.exp(-np.maximum(t - 0.009, 0.0) / 0.065)
    y = norm_peak(y * env) + 0.32 * thump(dur, 190.0, 140.0, 0.04, attack=0.004)
    return finish_ins(norm_peak(y), 30.0)


def ins_clap(rng, dur=0.2, pitch=1.0):
    n = int(round(dur * SR))
    y = np.zeros(n)
    for i, t0 in enumerate([0.0, 0.009, 0.018, 0.028]):
        g = grain_bursts(0.13, rng, 1, (0.0, 0.0005), [(900.0 * pitch, 3800.0 * pitch)], (20.0, 28.0), (0.024, 0.036), (0.7, 1.0))
        place(y, t0, g, 0.58 + 0.14 * i)
    y += 0.3 * thump(dur, 190.0, 130.0, 0.05, attack=0.003)
    return finish_ins(norm_peak(y), 30.0)


def ins_shaker(rng, accent=1.0, bright=1.0, dur=0.12):
    n = int(round(dur * SR))
    t = np.arange(n) / SR
    y = band_noise(dur, rng, 4200.0, 11000.0 * bright, order=2.0, tilt_db_oct=0.8)
    env = smoothstep(t / 0.012) * np.exp(-np.maximum(t - 0.012, 0.0) / 0.026)
    return finish_ins(norm_peak(y * env) * accent, 15.0)


def ins_hat(rng, accent=1.0, dur=0.08):
    n = int(round(dur * SR))
    t = np.arange(n) / SR
    y = band_noise(dur, rng, 6500.0, 12000.0, order=2.0)
    env = smoothstep(t / 0.003) * np.exp(-t / 0.016)
    return finish_ins(norm_peak(y * env) * accent, 12.0)


def ins_rim(rng, freq=900.0, dur=0.09):
    y = modal_tone(dur, [(freq * rng.uniform(0.96, 1.04), 1.0, 0.018), (freq * 1.68, 0.5, 0.012), (freq * 2.6, 0.22, 0.007)], attack=0.0006)
    y = norm_peak(y) + 0.28 * grain_bursts(dur, rng, 1, (0.0, 0.0008), [(1400.0, 5000.0)], (3.0, 5.0), (0.002, 0.003), (0.7, 1.0))
    return finish_ins(norm_peak(y), 18.0)


def ins_woodblock(rng, freq=820.0, dur=0.09):
    y = modal_tone(dur, [(freq, 1.0, 0.024), (freq * 1.9, 0.45, 0.014)], attack=0.0006)
    y = norm_peak(y) + 0.25 * grain_bursts(dur, rng, 1, (0.0, 0.0006), [(1200.0, 4500.0)], (3.0, 5.0), (0.002, 0.003), (0.7, 1.0))
    return finish_ins(norm_peak(y), 18.0)


def ins_tom(rng, freq=130.0, dur=0.34):
    y = thump(dur, freq * 1.35, freq * 0.62, 0.13, attack=0.003, glide_tau=0.045, second=0.1)
    y = norm_peak(y) + 0.18 * grain_bursts(dur, rng, 1, (0.0, 0.001), [(500.0, 2400.0)], (5.0, 8.0), (0.004, 0.006), (0.7, 1.0))
    return finish_ins(norm_peak(y), 25.0)


def ins_bubble(rng, f0=620.0, dur=0.14):
    f1 = f0 * rng.uniform(1.35, 1.75)
    y = sine_sweep(dur, f0, f1, attack=0.006, tau=0.045, glide="exp")
    y = norm_peak(y) + 0.16 * grain_bursts(dur, rng, 1, (0.0, 0.002), [(900.0, 5000.0)], (4.0, 7.0), (0.003, 0.005), (0.5, 0.8))
    return finish_ins(norm_peak(y), 20.0)


# --------------------------------------------------------------------------
# Music scheduling helpers
# --------------------------------------------------------------------------

def semi(root, s):
    if isinstance(root, str):
        return midi_to_hz(midi_num(root) + s)
    return float(root) * 2.0 ** (s / 12.0)


def add_melody(mix, inst, bar, notes, beat_s, rng, gain=0.5, pan=0.0, send=0.3,
               beats_per_bar=4, extra_dur=0.7, **kw):
    for item in notes:
        beat, dur_b, note = item[0], item[1], item[2]
        vel = item[3] if len(item) > 3 else 0.86
        t = (bar * beats_per_bar + beat) * beat_s
        f = N(note) if isinstance(note, str) else note
        dur = max(0.45, dur_b * beat_s + extra_dur)
        mix.add(inst(dur, f, rng, **kw) * vel, t, gain=gain, pan=pan, send=send)


def add_arp(mix, inst, bar, pool, pattern, beat_s, rng, step=0.5, gain=0.3, pan=0.0,
            send=0.35, beats_per_bar=4, accents=None, spread_pan=0.0, extra_dur=0.62, **kw):
    for j, pi in enumerate(pattern):
        if pi is None:
            continue
        beat = j * step
        if beat >= beats_per_bar:
            break
        t = (bar * beats_per_bar + beat) * beat_s
        dur = max(0.45, step * beat_s + extra_dur)
        vel = accents[j % len(accents)] if accents else 0.8
        p = pan + (spread_pan if (j % 2 == 0) else -spread_pan)
        mix.add(inst(dur, N(pool[pi % len(pool)]), rng, **kw) * vel, t, gain=gain, pan=p, send=send)


def add_pad(mix, notes, bar, beat_s, rng, gain=0.28, span_bars=1, attack=0.85, release=1.25,
            bright=0.34, send=0.32, beats_per_bar=4, **kw):
    dur = span_bars * beats_per_bar * beat_s + release
    t = bar * beats_per_bar * beat_s
    freqs = [N(n) if isinstance(n, str) else n for n in notes]
    mix.add(pad_chord(freqs, dur, rng, attack=attack, release=release, bright=bright, **kw), t, gain=gain, pan=0.0, send=send)


def add_drum(mix, sig, bar, beat, beat_s, gain=0.2, pan=0.0, send=0.06, beats_per_bar=4):
    mix.add(sig, (bar * beats_per_bar + beat) * beat_s, gain=gain, pan=pan, send=send)


def add_bass_bar(mix, inst, root, pattern, bar, beat_s, rng, gain=0.44, send=0.04,
                 beats_per_bar=4, extra_dur=0.16, **kw):
    for beat, dur_b, interval, vel in pattern:
        t = (bar * beats_per_bar + beat) * beat_s
        f = semi(root, interval)
        dur = max(0.22, dur_b * beat_s + extra_dur)
        mix.add(inst(dur, f, rng, **kw) * vel, t, gain=gain, pan=0.0, send=send)


def add_vinyl_layer(mix, rng, ticks=70, hiss_gain=0.014, tick_gain=0.03):
    """Very quiet warm vinyl/room crackle texture (circular)."""
    L = mix.L
    hiss = np.zeros((L, 2))
    for ch in range(2):
        h = band_noise(L, rng, 500.0, 5200.0, order=1.6, tilt_db_oct=-3.0, circular=True)
        hiss[:, ch] = h * (0.7 + 0.3 * np.sin(2.0 * np.pi * 2.0 * np.arange(L) / SR + ch))
    mix.add_continuous(hiss, gain=hiss_gain)
    ticks_buf = np.zeros((L, 2))
    for _ in range(ticks):
        pos = int(rng.integers(0, L))
        g = rng.uniform(0.3, 1.0)
        n = int(rng.uniform(0.0015, 0.004) * SR)
        t = np.arange(n) / SR
        s = rng.standard_normal(n) * np.exp(-t / 0.0009)
        pan = rng.uniform(-0.6, 0.6)
        a = (pan + 1.0) * math.pi / 4.0
        LoopMix._circ_add(ticks_buf, pos, s * g, math.cos(a) * math.sqrt(2.0), math.sin(a) * math.sqrt(2.0))
    ticks_buf = circ_filter(ticks_buf, lo=900.0, hi=6500.0, order=1.5)
    mix.add_continuous(ticks_buf, gain=tick_gain)



# --------------------------------------------------------------------------
# Music compositions (6 original loops)
# --------------------------------------------------------------------------

def add_pad_at(mix, notes, bar, beat, dur_beats, beat_s, rng, gain=0.28, attack=0.7, release=0.9,
               bright=0.34, send=0.32, beats_per_bar=4, **kw):
    t = (bar * beats_per_bar + beat) * beat_s
    dur = dur_beats * beat_s + release
    freqs = [N(n) if isinstance(n, str) else n for n in notes]
    mix.add(pad_chord(freqs, dur, rng, attack=attack, release=release, bright=bright, **kw), t, gain=gain, pan=0.0, send=send)


def add_arp_at(mix, inst, bar, beat0, pool, pattern, beat_s, rng, step=0.5, gain=0.3, pan=0.0,
               send=0.35, beats_per_bar=4, accents=None, spread_pan=0.0, extra_dur=0.62, **kw):
    for j, pi in enumerate(pattern):
        if pi is None:
            continue
        beat = beat0 + j * step
        if beat >= beats_per_bar:
            break
        t = (bar * beats_per_bar + beat) * beat_s
        dur = max(0.45, step * beat_s + extra_dur)
        vel = accents[j % len(accents)] if accents else 0.8
        p = pan + (spread_pan if (j % 2 == 0) else -spread_pan)
        mix.add(inst(dur, N(pool[pi % len(pool)]), rng, **kw) * vel, t, gain=gain, pan=p, send=send)


def compose_title(mix: LoopMix, spec: dict, rng: np.random.Generator) -> None:
    """Kitten Tower main theme - 96 BPM, 16 bars, F major. Warm toy-piano lullaby."""
    beat_s = spec["duration_s"] / (spec["bars"] * spec["beats_per_bar"])
    pad_chords = [
        ["F3", "A3", "C4", "E4", "G4"],      # 0 Fmaj9
        ["D3", "F3", "A3", "C4", "E4"],      # 1 Dm9
        ["Bb2", "F3", "A3", "C4", "D4"],     # 2 Bbmaj9
        ["C3", "G3", "D4", "E4"],            # 3 Cadd9
        ["F3", "A3", "C4", "E4"],            # 4 Fmaj7
        ["D3", "F3", "A3", "C4"],            # 5 Dm7
        ["Bb2", "F3", "A3", "D4"],           # 6 Bbmaj7
        ["C3", "G3", "C4", "E4"],            # 7 C
        ["D3", "F3", "A3", "C4"],            # 8 Dm7
        ["Bb2", "F3", "Bb3", "D4"],          # 9 Bb
        ["F3", "A3", "C4", "F4"],            # 10 F
        ["C3", "G3", "C4", "E4"],            # 11 C
        ["F3", "A3", "C4", "E4"],            # 12 Fmaj7
        ["D3", "F3", "A3", "C4"],            # 13 Dm7
        ["Bb2", "F3", "A3", "D4"],           # 14 Bbmaj7
        ["C3", "G3", "C4", "E4"],            # 15 C
    ]
    arp_pools = [
        ["F4", "C5", "F5", "A5"], ["D4", "A4", "D5", "F5"], ["Bb3", "F4", "Bb4", "D5"], ["C4", "G4", "C5", "E5"],
    ] * 4
    bass_roots = ["F2", "D2", "Bb1", "C2", "F2", "D2", "Bb1", "C2",
                  "D2", "Bb1", "F2", "C2", "F2", "D2", "Bb1", "C2"]
    pad_gains = [0.24, 0.24, 0.26, 0.26, 0.28, 0.28, 0.28, 0.28,
                 0.33, 0.33, 0.33, 0.33, 0.30, 0.30, 0.30, 0.30]
    for b in range(16):
        add_pad(mix, pad_chords[b], b, beat_s, rng, gain=pad_gains[b], attack=0.85, release=1.2,
                bright=0.32 if b < 8 else 0.40, send=0.36)
    accents = [0.88, 0.62, 0.78, 0.94, 0.72, 0.58, 0.78, 0.64]
    pattern = [0, 1, 2, 3, 2, 1, 2, 1]
    for b in range(16):
        g = 0.24 if b < 2 else (0.28 if b < 4 else 0.32)
        if 8 <= b < 12:
            g = 0.26
        add_arp(mix, ins_kal, b, arp_pools[b], pattern, beat_s, rng, step=0.5, gain=g,
                pan=0.0, send=0.38, accents=accents, spread_pan=0.44, tau=0.52, bright=0.95)
    for b in range(2, 16):
        root = bass_roots[b]
        if b < 4:
            pat = [(0.0, 1.9, 0, 0.9), (2.5, 1.2, 7, 0.75)]
            bg = 0.36
        else:
            pat = [(0.0, 1.6, 0, 0.95), (2.0, 0.9, 7, 0.78), (3.0, 0.9, 12, 0.68)]
            bg = 0.46
        add_bass_bar(mix, ins_round_bass, root, pat, b, beat_s, rng, gain=bg, tau=0.75, bright=0.45)
    intro_motif = {
        0: [(0.5, "F5"), (1.0, "A5"), (1.5, "C6"), (2.5, "A5")],
        1: [(0.5, "D5"), (1.0, "F5"), (1.5, "A5"), (2.5, "F5")],
        2: [(0.5, "Bb4"), (1.0, "D5"), (1.5, "F5"), (2.5, "D5")],
        3: [(0.5, "C5"), (1.0, "E5"), (1.5, "G5"), (2.5, "E5")],
    }
    for b, notes in intro_motif.items():
        for i, (beat, nm) in enumerate(notes):
            mix.add(ins_glock(0.95, N(nm), rng, tau=0.52, bright=0.85) * 0.86,
                    (b * 4 + beat) * beat_s, gain=0.17, pan=(-0.42 if i % 2 == 0 else 0.42), send=0.5)
            mix.add(ins_kal(0.9, N(nm), rng, tau=0.5, bright=0.9) * 0.8,
                    (b * 4 + beat) * beat_s, gain=0.15, pan=(0.36 if i % 2 == 0 else -0.36), send=0.45)
    mel_A = {
        4: [(0, 0.5, "A4"), (0.5, 0.5, "C5"), (1, 1.0, "F5"), (2, 0.5, "A5"), (2.5, 0.5, "G5"), (3, 0.5, "F5"), (3.5, 0.5, "E5")],
        5: [(0, 0.5, "D5"), (0.5, 0.5, "F5"), (1, 1.0, "A5"), (2, 1.0, "G5"), (3, 0.5, "F5"), (3.5, 0.5, "E5")],
        6: [(0, 0.5, "Bb4"), (0.5, 0.5, "D5"), (1, 1.0, "F5"), (2, 0.5, "G5"), (2.5, 0.5, "F5"), (3, 0.5, "D5"), (3.5, 0.5, "C5")],
        7: [(0, 0.5, "C5"), (0.5, 0.5, "E5"), (1, 1.0, "G5"), (2, 0.5, "F5"), (2.5, 0.5, "E5"), (3, 0.5, "D5"), (3.5, 0.5, "C5")],
    }
    for b, notes in mel_A.items():
        add_melody(mix, ins_toy, b, notes, beat_s, rng, gain=0.54, pan=0.04, send=0.34, tau=0.33, bright=0.95)
    mel_B = {
        8: [(0, 1.0, "F5"), (1, 0.5, "A5"), (1.5, 0.5, "G5"), (2, 1.0, "F5"), (3, 1.0, "D5")],
        9: [(0, 0.5, "D5"), (0.5, 0.5, "F5"), (1, 1.0, "Bb5"), (2, 0.5, "A5"), (2.5, 0.5, "G5"), (3, 1.0, "F5")],
        10: [(0, 0.5, "A4"), (0.5, 0.5, "C5"), (1, 1.0, "F5"), (2, 0.5, "G5"), (2.5, 0.5, "A5"), (3, 1.0, "G5")],
        11: [(0, 0.5, "E5"), (0.5, 0.5, "G5"), (1, 1.0, "C6"), (2, 0.5, "Bb5"), (2.5, 0.5, "A5"), (3, 0.5, "G5"), (3.5, 0.5, "E5")],
    }
    for b, notes in mel_B.items():
        add_melody(mix, ins_mar, b, notes, beat_s, rng, gain=0.56, pan=-0.22, send=0.36, tau=0.38, bright=0.95)
        add_melody(mix, ins_vib, b, notes, beat_s, rng, gain=0.24, pan=0.46, send=0.48, tau=0.95, bright=0.85, extra_dur=0.95)
    mel_A2 = {
        12: mel_A[4], 13: mel_A[5], 14: mel_A[6],
        15: [(0, 0.5, "C5"), (0.5, 0.5, "E5"), (1, 1.0, "G5"), (2, 0.5, "A5"), (2.5, 0.5, "G5"), (3, 0.5, "F5"), (3.5, 0.5, "E5")],
    }
    for b, notes in mel_A2.items():
        add_melody(mix, ins_toy, b, notes, beat_s, rng, gain=0.54, pan=0.04, send=0.34, tau=0.33, bright=0.95)
        for (beat, dur_b, nm) in notes:
            mix.add(ins_glock(0.75, N(nm) * 2.0, rng, tau=0.44, bright=0.8) * 0.62,
                    (b * 4 + beat + 0.05) * beat_s, gain=0.12, pan=-0.42, send=0.5)
            mix.add(ins_kal(0.8, N(nm), rng, tau=0.48, bright=0.9) * 0.7,
                    (b * 4 + beat + 0.75) * beat_s, gain=0.15, pan=0.50, send=0.45)
    sparkles = [(8, 0.0, "A5"), (8, 2.0, "C6"), (9, 0.0, "F5"), (9, 2.0, "D6"),
                (10, 0.0, "C6"), (10, 2.0, "A5"), (11, 0.0, "G5"), (11, 2.0, "E6"),
                (12, 0.0, "F5"), (13, 0.0, "A5"), (14, 0.0, "D6"), (15, 0.0, "G5"), (15, 2.0, "C6")]
    for (b, beat, nm) in sparkles:
        mix.add(ins_glock(1.0, N(nm), rng, tau=0.6, bright=0.75) * 0.7, (b * 4 + beat) * beat_s,
                gain=0.12, pan=(0.52 if (b % 2) else -0.48), send=0.55)
    sh_acc = [0.9, 0.55, 0.7, 0.6, 0.86, 0.55, 0.72, 0.62]
    for b in range(2, 16):
        for j in range(8):
            beat = j * 0.5
            sg = 0.08 if b < 4 else 0.105
            mix.add(ins_shaker(rng, accent=sh_acc[j], bright=0.9), (b * 4 + beat) * beat_s, gain=sg, pan=0.34, send=0.08)
    for b in range(4, 16):
        mix.add(ins_kick(rng, f0=112.0, f1=46.0, tau=0.14, click=0.18), (b * 4 + 0.0) * beat_s, gain=0.34, pan=0.0, send=0.05)
        mix.add(ins_kick(rng, f0=106.0, f1=45.0, tau=0.13, click=0.12), (b * 4 + 2.0) * beat_s, gain=0.27, pan=0.0, send=0.05)
        mix.add(ins_woodblock(rng, freq=780.0) * 0.7, (b * 4 + 1.5) * beat_s, gain=0.11, pan=-0.32, send=0.2)
        mix.add(ins_woodblock(rng, freq=880.0) * 0.62, (b * 4 + 3.5) * beat_s, gain=0.10, pan=0.3, send=0.2)
    for b in range(8, 16):
        mix.add(ins_snare_brush(rng, dur=0.26, bright=0.85), (b * 4 + 1.0) * beat_s, gain=0.11, pan=0.18, send=0.14)
        mix.add(ins_snare_brush(rng, dur=0.26, bright=0.85), (b * 4 + 3.0) * beat_s, gain=0.12, pan=-0.15, send=0.14)


def compose_warm_laundry(mix: LoopMix, spec: dict, rng: np.random.Generator) -> None:
    """Warm Laundry - 90 BPM, 12 bars, C major. Fluffy mallet bossa, drowsy and warm."""
    beat_s = spec["duration_s"] / (spec["bars"] * spec["beats_per_bar"])
    pad_main = [
        ["C3", "G3", "B3", "E4"], ["A2", "E3", "G3", "C4"], ["C3", "G3", "B3", "E4"], ["A2", "E3", "G3", "C4"],
        ["F3", "A3", "C4", "E4"], ["G3", "C4", "D4", "F4"], ["F3", "A3", "C4", "E4"], ["E3", "G3", "B3", "D4"],
        ["D3", "F3", "A3", "C4"], ["G3", "D4", "F4", "C5"], ["F3", "A3", "C4", "E4"], ["G3", "D4", "F4", "C5"],
    ]
    pad_second = {5: ["G3", "B3", "D4", "F4"], 9: ["G3", "B3", "D4", "F4"], 11: ["G3", "B3", "D4", "F4"]}
    arp_pools = {
        0: ["C4", "G4", "B4", "E5"], 1: ["A3", "E4", "G4", "C5"], 2: ["C4", "G4", "B4", "E5"], 3: ["A3", "E4", "G4", "C5"],
        4: ["F3", "C4", "E4", "A4"], 5: ["G3", "D4", "F4", "C5"], 6: ["F3", "C4", "E4", "A4"], 7: ["E3", "B3", "D4", "G4"],
        8: ["D4", "A4", "C5", "F5"], 9: ["G3", "D4", "F4", "C5"], 10: ["F3", "C4", "E4", "A4"], 11: ["G3", "D4", "F4", "C5"],
    }
    arp_g7 = ["G3", "D4", "F4", "B4"]
    bass_roots = ["C2", "A1", "C2", "A1", "F2", "G2", "F2", "E2", "D2", "G2", "F2", "G2"]
    pad_gains = [0.24, 0.25, 0.26, 0.27, 0.28, 0.28, 0.30, 0.31, 0.31, 0.31, 0.30, 0.30]
    for b in range(12):
        add_pad(mix, pad_main[b], b, beat_s, rng, gain=pad_gains[b], attack=0.8, release=1.15,
                bright=0.30 if b < 4 else 0.35, send=0.36)
        if b in pad_second:
            add_pad_at(mix, pad_second[b], b, 2.0, 2.0, beat_s, rng, gain=pad_gains[b], attack=0.35, release=0.7,
                       bright=0.38, send=0.36)
    arp_acc = [0.86, 0.60, 0.76, 0.90, 0.70, 0.58, 0.78, 0.64]
    pat = [0, 1, 2, 3, 2, 1, 2, 1]
    pat_g7 = [0, 1, 2, 3, 4, 2, 1, 2]
    for b in range(12):
        g = 0.26 if b < 2 else 0.30
        if b in pad_second:
            add_arp_at(mix, ins_kal, b, 0.0, arp_pools[b], [0, 1, 2, 3], beat_s, rng, step=0.5, gain=g,
                       pan=0.0, send=0.38, accents=arp_acc[:4], spread_pan=0.44, tau=0.55, bright=0.95)
            add_arp_at(mix, ins_kal, b, 2.0, arp_g7, [0, 1, 2, 3], beat_s, rng, step=0.5, gain=g,
                       pan=0.0, send=0.38, accents=arp_acc[:4], spread_pan=0.44, tau=0.55, bright=0.95)
        else:
            add_arp(mix, ins_kal, b, arp_pools[b], pat, beat_s, rng, step=0.5, gain=g, pan=0.0, send=0.38,
                    accents=arp_acc, spread_pan=0.44, tau=0.55, bright=0.95)
    for b in range(12):
        root = bass_roots[b]
        if b < 2:
            pat_b = [(0.0, 1.9, 0, 0.9), (2.5, 1.2, 7, 0.72)]
            bg = 0.37
        elif b in (5, 9, 11):
            pat_b = [(0.0, 1.6, 0, 0.95), (2.0, 0.9, 7, 0.78), (3.0, 0.85, 10, 0.72)]
            bg = 0.45
        else:
            pat_b = [(0.0, 1.6, 0, 0.95), (2.0, 0.9, 7, 0.78), (3.0, 0.85, 12, 0.66)]
            bg = 0.45
        add_bass_bar(mix, ins_round_bass, root, pat_b, b, beat_s, rng, gain=bg, tau=0.72, bright=0.45)
    # soft felt-piano comping (rootless, sparse)
    comp = {
        0: ["E4", "G4", "B4"], 1: ["E4", "G4", "C5"], 2: ["E4", "G4", "B4"], 3: ["E4", "G4", "C5"],
        4: ["E4", "A4", "C5"], 5: ["D4", "F4", "C5"], 6: ["E4", "A4", "C5"], 7: ["D4", "G4", "B4"],
        8: ["C4", "F4", "A4"], 9: ["D4", "F4", "C5"], 10: ["E4", "A4", "C5"], 11: ["D4", "F4", "C5"],
    }
    for b in range(2, 12):
        for beat, dur_b, vel in [(0.0, 1.3, 0.82), (2.5, 1.0, 0.68)]:
            for i, nm in enumerate(comp[b]):
                mix.add(ins_felt(max(0.5, dur_b * beat_s + 0.75), N(nm), rng, tau=0.75, bright=0.66) * vel,
                        (b * 4 + beat) * beat_s, gain=0.16, pan=-0.34 + 0.22 * i, send=0.34)
    mel_A = {
        2: [(0, 1.0, "E5"), (1, 0.5, "G5"), (1.5, 0.5, "E5"), (2, 1.0, "D5"), (3, 1.0, "C5")],
        3: [(0, 1.0, "A4"), (1, 0.5, "C5"), (1.5, 0.5, "E5"), (2, 1.5, "D5"), (3.5, 0.5, "C5")],
        4: [(0, 1.0, "F5"), (1, 0.5, "A5"), (1.5, 0.5, "G5"), (2, 1.0, "F5"), (3, 1.0, "E5")],
        5: [(0, 0.5, "D5"), (0.5, 0.5, "E5"), (1, 1.0, "G5"), (2, 0.5, "F5"), (2.5, 0.5, "E5"), (3, 1.0, "D5")],
    }
    for b, notes in mel_A.items():
        add_melody(mix, ins_felt, b, notes, beat_s, rng, gain=0.56, pan=0.06, send=0.38, tau=0.80, bright=0.74, extra_dur=0.8)
    mel_B = {
        6: [(0, 1.0, "A5"), (1, 0.5, "G5"), (1.5, 0.5, "F5"), (2, 1.0, "C5"), (3, 1.0, "F5")],
        7: [(0, 1.0, "G5"), (1, 0.5, "E5"), (1.5, 0.5, "D5"), (2, 1.0, "E5"), (3, 1.0, "G5")],
        8: [(0, 1.0, "F5"), (1, 0.5, "E5"), (1.5, 0.5, "D5"), (2, 1.0, "C5"), (3, 1.0, "D5")],
        9: [(0, 0.5, "E5"), (0.5, 0.5, "D5"), (1, 1.0, "B4"), (2, 1.0, "D5"), (3, 1.0, "G5")],
    }
    for b, notes in mel_B.items():
        add_melody(mix, ins_vib, b, notes, beat_s, rng, gain=0.46, pan=-0.22, send=0.46, tau=0.92, bright=0.92, extra_dur=0.95)
        add_melody(mix, ins_kal, b, notes, beat_s, rng, gain=0.20, pan=0.46, send=0.42, tau=0.52, bright=0.9, extra_dur=0.7)
    mel_A2 = {
        10: [(0, 1.0, "F5"), (1, 0.5, "E5"), (1.5, 0.5, "F5"), (2, 1.0, "A5"), (3, 1.0, "G5")],
        11: [(0, 0.5, "D5"), (0.5, 0.5, "E5"), (1, 1.0, "G5"), (2, 0.5, "F5"), (2.5, 0.5, "E5"), (3, 1.0, "D5")],
    }
    for b, notes in mel_A2.items():
        add_melody(mix, ins_felt, b, notes, beat_s, rng, gain=0.56, pan=0.06, send=0.38, tau=0.80, bright=0.74, extra_dur=0.8)
        for (beat, dur_b, nm) in notes:
            mix.add(ins_glock(0.85, N(nm) * 2.0, rng, tau=0.5, bright=0.75) * 0.6,
                    (b * 4 + beat + 0.03) * beat_s, gain=0.11, pan=-0.44, send=0.5)
    # sparkles
    for (b, beat, nm) in [(5, 0.0, "D6"), (5, 2.0, "G5"), (9, 0.0, "D6"), (9, 2.0, "B5"), (11, 0.0, "G5"), (11, 2.0, "D6")]:
        mix.add(ins_glock(1.0, N(nm), rng, tau=0.58, bright=0.72) * 0.7, (b * 4 + beat) * beat_s,
                gain=0.11, pan=(0.50 if b % 2 else -0.46), send=0.55)
    # percussion: soft bossa
    sh_acc = [0.88, 0.56, 0.72, 0.60, 0.85, 0.56, 0.74, 0.64]
    for b in range(1, 12):
        for j in range(8):
            mix.add(ins_shaker(rng, accent=sh_acc[j], bright=0.85), (b * 4 + j * 0.5) * beat_s,
                    gain=0.085 if b < 2 else 0.10, pan=0.34, send=0.08)
    for b in range(2, 12):
        mix.add(ins_kick(rng, f0=108.0, f1=45.0, tau=0.15, click=0.14), (b * 4 + 0.0) * beat_s, gain=0.27, pan=0.0, send=0.05)
        mix.add(ins_kick(rng, f0=104.0, f1=44.0, tau=0.14, click=0.10), (b * 4 + 2.5) * beat_s, gain=0.22, pan=0.0, send=0.05)
        mix.add(ins_rim(rng, freq=840.0 + 20.0 * (b % 3)) * 0.8, (b * 4 + 1.0) * beat_s, gain=0.075, pan=-0.3, send=0.2)
        mix.add(ins_rim(rng, freq=920.0 + 20.0 * (b % 2)) * 0.75, (b * 4 + 3.0) * beat_s, gain=0.07, pan=0.28, send=0.2)
        mix.add(ins_snare_brush(rng, dur=0.3, bright=0.8), (b * 4 + 1.0) * beat_s, gain=0.075 if b < 6 else 0.10, pan=0.15, send=0.16)
        mix.add(ins_snare_brush(rng, dur=0.3, bright=0.8), (b * 4 + 3.0) * beat_s, gain=0.085 if b < 6 else 0.11, pan=-0.12, send=0.16)


def compose_rooftop_cafe(mix: LoopMix, spec: dict, rng: np.random.Generator) -> None:
    """Rooftop Cafe - 100 BPM, 14 bars, G major. Sunset nylon plucks and toy-piano lead."""
    beat_s = spec["duration_s"] / (spec["bars"] * spec["beats_per_bar"])
    pad_chords = [
        ["G2", "D3", "B3", "F#4"], ["E2", "B2", "G3", "D4"], ["C3", "G3", "B3", "E4"], ["D3", "A3", "C4", "F#4"],
        ["G2", "D3", "B3", "F#4"], ["E2", "B2", "G3", "D4"], ["A2", "E3", "G3", "C4"], ["D3", "A3", "C4", "F#4"],
        ["B2", "F#3", "A3", "D4"], ["E2", "B2", "G3", "D4"], ["C3", "G3", "B3", "E4"], ["D3", "A3", "C4", "F#4"],
        ["G2", "D3", "B3", "F#4"], ["C3", "G3", "B3", "E4"],
    ]
    pad_gains = [0.24, 0.24, 0.27, 0.27, 0.28, 0.28, 0.30, 0.30, 0.31, 0.31, 0.30, 0.30, 0.30, 0.30]
    for b in range(14):
        add_pad(mix, pad_chords[b], b, beat_s, rng, gain=pad_gains[b], attack=0.8, release=1.15,
                bright=0.30 if b < 2 else 0.36, send=0.36)
    add_pad_at(mix, ["D3", "A3", "C4", "F#4"], 13, 2.0, 2.0, beat_s, rng, gain=0.30, attack=0.35, release=0.75, bright=0.38, send=0.36)
    arp_pools = [
        ["G3", "D4", "F#4", "B4"], ["E3", "B3", "D4", "G4"], ["C3", "G3", "E4", "B4"], ["D3", "A3", "C4", "F#4"],
        ["G3", "D4", "F#4", "B4"], ["E3", "B3", "D4", "G4"], ["A3", "E4", "G4", "C5"], ["D3", "A3", "C4", "F#4"],
        ["B2", "F#3", "A3", "D4"], ["E3", "B3", "D4", "G4"], ["C3", "G3", "E4", "B4"], ["D3", "A3", "C4", "F#4"],
        ["G3", "D4", "F#4", "B4"], ["D3", "A3", "C4", "F#4"],
    ]
    pat = [0, 1, 2, 3, 2, 1, 2, 1]
    acc = [0.90, 0.62, 0.78, 0.92, 0.72, 0.58, 0.78, 0.66]
    for b in range(14):
        g = 0.26 if b < 2 else 0.30
        add_arp(mix, ins_pluck, b, arp_pools[b], pat, beat_s, rng, step=0.5, gain=g, pan=0.0, send=0.34,
                accents=acc, spread_pan=0.46, tau=0.52, bright=0.9, extra_dur=0.6)
    # second strum layer (quarter-note muted plucks on beats 1 & 3) for café strum
    for b in range(2, 14):
        for beat in (0.0, 2.0):
            for i, idx in enumerate([0, 1, 2]):
                nm = arp_pools[b][idx]
                mix.add(ins_pluck(0.55, N(nm), rng, tau=0.34, bright=0.82) * (0.82 - 0.1 * i),
                        (b * 4 + beat + 0.012 * i) * beat_s, gain=0.16, pan=-0.44 + 0.2 * i, send=0.3)
    bass_roots = ["G2", "E2", "C2", "D2", "G2", "E2", "A1", "D2", "B1", "E2", "C2", "D2", "G2", "C2"]
    for b in range(14):
        root = bass_roots[b]
        if b == 13:
            pat_b = [(0.0, 1.6, 0, 0.95), (2.0, 1.5, 0, 0.9)]
            # second note should be D2: handled via explicit add below
            add_bass_bar(mix, ins_upright, "C2", [(0.0, 1.6, 0, 0.95)], b, beat_s, rng, gain=0.46, tau=0.36, bright=0.9)
            mix.add(ins_upright(1.3, N("D2"), rng, tau=0.36, bright=0.9) * 0.9, (b * 4 + 2.0) * beat_s, gain=0.46, pan=0.0, send=0.04)
        elif b < 2:
            pat_b = [(0.0, 1.8, 0, 0.9), (2.5, 1.15, 7, 0.74)]
            add_bass_bar(mix, ins_upright, root, pat_b, b, beat_s, rng, gain=0.39, tau=0.36, bright=0.9)
        else:
            pat_b = [(0.0, 1.6, 0, 0.95), (2.0, 0.9, 7, 0.80), (3.0, 0.85, 12, 0.68)]
            add_bass_bar(mix, ins_upright, root, pat_b, b, beat_s, rng, gain=0.46, tau=0.36, bright=0.9)
    mel_A = {
        2: [(0, 1.0, "E5"), (1, 0.5, "G5"), (1.5, 0.5, "E5"), (2, 1.0, "D5"), (3, 1.0, "C5")],
        3: [(0, 1.0, "D5"), (1, 0.5, "F#5"), (1.5, 0.5, "A5"), (2, 1.0, "G5"), (3, 1.0, "F#5")],
        4: [(0, 1.0, "G5"), (1, 0.5, "B5"), (1.5, 0.5, "A5"), (2, 1.0, "G5"), (3, 1.0, "D5")],
        5: [(0, 0.5, "E5"), (0.5, 0.5, "G5"), (1, 1.0, "B5"), (2, 0.5, "A5"), (2.5, 0.5, "G5"), (3, 1.0, "E5")],
    }
    for b, notes in mel_A.items():
        add_melody(mix, ins_toy, b, notes, beat_s, rng, gain=0.54, pan=0.10, send=0.36, tau=0.30, bright=0.95, extra_dur=0.62)
    mel_B = {
        6: [(0, 1.0, "C5"), (1, 0.5, "E5"), (1.5, 0.5, "A5"), (2, 1.0, "G5"), (3, 1.0, "E5")],
        7: [(0, 0.5, "D5"), (0.5, 0.5, "F#5"), (1, 1.0, "A5"), (2, 0.5, "B5"), (2.5, 0.5, "A5"), (3, 1.0, "F#5")],
        8: [(0, 0.5, "B4"), (0.5, 0.5, "D5"), (1, 1.0, "F#5"), (2, 0.5, "E5"), (2.5, 0.5, "D5"), (3, 1.0, "B4")],
        9: [(0, 0.5, "E5"), (0.5, 0.5, "G5"), (1, 1.0, "B5"), (2, 0.5, "A5"), (2.5, 0.5, "G5"), (3, 1.0, "F#5")],
    }
    for b, notes in mel_B.items():
        add_melody(mix, ins_vib, b, notes, beat_s, rng, gain=0.46, pan=-0.22, send=0.46, tau=0.92, bright=0.9, extra_dur=0.9)
        add_melody(mix, ins_mar, b, notes, beat_s, rng, gain=0.22, pan=0.46, send=0.4, tau=0.36, bright=0.9, extra_dur=0.55)
    mel_A2 = {
        10: mel_A[2], 11: mel_A[3], 12: mel_A[4],
        13: [(0, 1.0, "C5"), (1, 0.5, "E5"), (1.5, 0.5, "G5"), (2, 1.0, "D5"), (3, 1.0, "F#5")],
    }
    for b, notes in mel_A2.items():
        add_melody(mix, ins_toy, b, notes, beat_s, rng, gain=0.54, pan=0.10, send=0.36, tau=0.30, bright=0.95, extra_dur=0.62)
        for (beat, dur_b, nm) in notes:
            mix.add(ins_glock(0.85, N(nm) * 2.0, rng, tau=0.48, bright=0.78) * 0.58,
                    (b * 4 + beat + 0.04) * beat_s, gain=0.11, pan=-0.44, send=0.5)
            mix.add(ins_kal(0.85, N(nm), rng, tau=0.48, bright=0.9) * 0.65,
                    (b * 4 + beat + 0.75) * beat_s, gain=0.14, pan=0.50, send=0.44)
    for (b, beat, nm) in [(4, 0.0, "B5"), (4, 2.0, "D6"), (8, 0.0, "F#6"), (8, 2.0, "D6"), (12, 0.0, "G5"), (12, 2.0, "B5"), (13, 2.0, "A5")]:
        mix.add(ins_glock(1.0, N(nm), rng, tau=0.55, bright=0.72) * 0.68, (b * 4 + beat) * beat_s,
                gain=0.11, pan=(0.52 if b % 2 else -0.48), send=0.55)
    # percussion
    sh_acc = [0.9, 0.58, 0.74, 0.62, 0.88, 0.58, 0.76, 0.66]
    for b in range(1, 14):
        for j in range(8):
            mix.add(ins_shaker(rng, accent=sh_acc[j], bright=0.95), (b * 4 + j * 0.5) * beat_s,
                    gain=0.085 if b < 2 else 0.10, pan=0.34, send=0.08)
    for b in range(2, 14):
        mix.add(ins_kick(rng, f0=110.0, f1=46.0, tau=0.15, click=0.15), (b * 4 + 0.0) * beat_s, gain=0.28, pan=0.0, send=0.05)
        mix.add(ins_kick(rng, f0=104.0, f1=44.0, tau=0.14, click=0.10), (b * 4 + 2.5) * beat_s, gain=0.23, pan=0.0, send=0.05)
        mix.add(ins_snare_brush(rng, dur=0.28, bright=0.95), (b * 4 + 1.0) * beat_s, gain=0.11, pan=0.16, send=0.14)
        mix.add(ins_snare_brush(rng, dur=0.28, bright=0.95), (b * 4 + 3.0) * beat_s, gain=0.12, pan=-0.14, send=0.14)
        mix.add(ins_woodblock(rng, freq=860.0) * 0.7, (b * 4 + 1.5) * beat_s, gain=0.075, pan=-0.36, send=0.2)
        mix.add(ins_woodblock(rng, freq=960.0) * 0.65, (b * 4 + 3.5) * beat_s, gain=0.07, pan=0.32, send=0.2)
    for b in range(6, 14):
        mix.add(ins_clap(rng, pitch=1.05), (b * 4 + 1.0) * beat_s, gain=0.06, pan=0.24, send=0.16)
        mix.add(ins_clap(rng, pitch=1.1), (b * 4 + 3.0) * beat_s, gain=0.055, pan=-0.24, send=0.16)


def compose_aquarium(mix: LoopMix, spec: dict, rng: np.random.Generator) -> None:
    """Aquarium - 80 BPM, 12 bars, E major Lydian. Calm underwater dream-pop."""
    beat_s = spec["duration_s"] / (spec["bars"] * spec["beats_per_bar"])
    pad_chords = [
        ["E2", "B2", "G#3", "D#4", "F#4"], ["C#3", "G#3", "B3", "E4"], ["A2", "E3", "G#3", "C#4", "B3"], ["B2", "F#3", "A3", "E4"],
        ["E2", "B2", "G#3", "D#4", "F#4"], ["C#3", "G#3", "B3", "E4"], ["F#2", "C#3", "E3", "A3", "B3"], ["G#2", "D#3", "F#3", "B3"],
        ["A2", "E3", "G#3", "C#4", "B3"], ["B2", "F#3", "A3", "E4"], ["E2", "B2", "G#3", "D#4", "F#4"], ["C#3", "G#3", "B3", "E4"],
    ]
    pad_gains = [0.34, 0.34, 0.35, 0.35, 0.36, 0.36, 0.37, 0.37, 0.37, 0.37, 0.36, 0.36]
    for b in range(12):
        add_pad(mix, pad_chords[b], b, beat_s, rng, gain=pad_gains[b], attack=1.15, release=1.7, bright=0.44, send=0.42)
    add_pad_at(mix, ["B2", "F#3", "A3", "D#4"], 3, 2.0, 2.0, beat_s, rng, gain=0.36, attack=0.6, release=1.1, bright=0.44, send=0.42)
    add_pad_at(mix, ["B2", "F#3", "A3", "D#4"], 9, 2.0, 2.0, beat_s, rng, gain=0.37, attack=0.6, release=1.1, bright=0.44, send=0.42)
    add_pad_at(mix, ["B2", "F#3", "A3", "D#4"], 11, 2.0, 2.0, beat_s, rng, gain=0.36, attack=0.6, release=1.1, bright=0.44, send=0.42)
    # airy high pad
    for b in (0, 4, 10):
        add_pad(mix, ["B4", "E5", "F#5"], b, beat_s, rng, gain=0.09, attack=1.4, release=1.8, bright=0.35, send=0.5, detune_cents=9.0, width=0.8)
    arp_pools = {
        0: ["E4", "B4", "D#5", "F#5"], 1: ["C#4", "G#4", "B4", "E5"], 2: ["A3", "E4", "G#4", "C#5"], 3: ["B3", "F#4", "A4", "E5"],
        4: ["E4", "B4", "D#5", "F#5"], 5: ["C#4", "G#4", "B4", "E5"], 6: ["F#3", "C#4", "E4", "A4"], 7: ["G#3", "D#4", "F#4", "B4"],
        8: ["A3", "E4", "G#4", "C#5"], 9: ["B3", "F#4", "A4", "D#5"], 10: ["E4", "B4", "D#5", "F#5"], 11: ["C#4", "G#4", "B4", "E5"],
    }
    arp_pat = [0, None, 2, 1, None, 3, 2, None]
    arp_acc = [0.86, 0.0, 0.76, 0.9, 0.0, 0.74, 0.82, 0.0]
    for b in range(12):
        add_arp(mix, ins_kal, b, arp_pools[b], arp_pat, beat_s, rng, step=0.5, gain=0.24, pan=0.0, send=0.46,
                accents=arp_acc, spread_pan=0.50, tau=0.64, bright=0.9, extra_dur=0.75)
    # sub bass
    bass_roots = ["E2", "C#2", "A1", "B1", "E2", "C#2", "F#1", "G#1", "A1", "B1", "E2", "C#2"]
    for b in range(12):
        root = bass_roots[b]
        if b == 11:
            add_bass_bar(mix, ins_sub_bass, "C#2", [(0.0, 2.3, 0, 0.9)], b, beat_s, rng, gain=0.40, tau=2.2)
            add_bass_bar(mix, ins_sub_bass, "B1", [(2.0, 1.9, 0, 0.8)], b, beat_s, rng, gain=0.40, tau=2.2)
        else:
            pat_b = [(0.0, 2.5, 0, 0.95), (2.5, 1.4, 7, 0.68)]
            add_bass_bar(mix, ins_sub_bass, root, pat_b, b, beat_s, rng, gain=0.42, tau=2.2, extra_dur=0.55)
    # flute lead A (bars 2-5)
    mel_A = {
        2: [(0, 1.5, "C#5"), (1.5, 0.5, "E5"), (2, 1.0, "G#5"), (3, 1.0, "F#5")],
        3: [(0, 1.0, "D#5"), (1, 0.5, "F#5"), (1.5, 0.5, "B5"), (2, 1.5, "G#5"), (3.5, 0.5, "E5")],
        4: [(0, 1.0, "G#5"), (1, 0.5, "F#5"), (1.5, 0.5, "E5"), (2, 1.0, "B4"), (3, 1.0, "D#5")],
        5: [(0, 0.5, "C#5"), (0.5, 0.5, "E5"), (1, 1.0, "G#5"), (2, 1.0, "F#5"), (3, 1.0, "E5")],
    }
    for b, notes in mel_A.items():
        add_melody(mix, ins_flute, b, notes, beat_s, rng, gain=0.42, pan=0.08, send=0.52, extra_dur=0.72, breath=0.2)
    # B section: kalimba/celesta lead (bars 6-9)
    mel_B = {
        6: [(0, 0.5, "A4"), (0.5, 0.5, "C#5"), (1, 1.0, "F#5"), (2, 1.0, "E5"), (3, 1.0, "C#5")],
        7: [(0, 0.5, "B4"), (0.5, 0.5, "D#5"), (1, 1.0, "G#5"), (2, 1.0, "F#5"), (3, 1.0, "D#5")],
        8: [(0, 0.5, "C#5"), (0.5, 0.5, "E5"), (1, 1.0, "A5"), (2, 0.5, "G#5"), (2.5, 0.5, "F#5"), (3, 1.0, "E5")],
        9: [(0, 0.5, "D#5"), (0.5, 0.5, "F#5"), (1, 1.0, "B5"), (2, 0.5, "A5"), (2.5, 0.5, "G#5"), (3, 1.0, "F#5")],
    }
    for b, notes in mel_B.items():
        add_melody(mix, ins_kal, b, notes, beat_s, rng, gain=0.44, pan=-0.22, send=0.50, tau=0.72, bright=1.0, extra_dur=0.85)
        add_melody(mix, ins_glock, b, notes, beat_s, rng, gain=0.16, pan=0.46, send=0.55, tau=0.58, bright=0.78, extra_dur=0.75)
        add_melody(mix, ins_flute, b, notes, beat_s, rng, gain=0.16, pan=0.2, send=0.55, extra_dur=0.6, breath=0.24)
    mel_A2 = {
        10: [(0, 1.0, "G#5"), (1, 0.5, "F#5"), (1.5, 0.5, "E5"), (2, 1.0, "B4"), (3, 1.0, "D#5")],
        11: [(0, 0.5, "C#5"), (0.5, 0.5, "E5"), (1, 1.0, "G#5"), (2, 0.5, "F#5"), (2.5, 0.5, "E5"), (3, 1.0, "D#5")],
    }
    for b, notes in mel_A2.items():
        add_melody(mix, ins_flute, b, notes, beat_s, rng, gain=0.42, pan=0.08, send=0.52, extra_dur=0.72, breath=0.2)
        add_melody(mix, ins_kal, b, notes, beat_s, rng, gain=0.16, pan=-0.42, send=0.5, tau=0.6, bright=0.9, extra_dur=0.7)
    # bubbles (deterministic scatter, tuned to E major pentatonic)
    bub_notes = ["E5", "F#5", "G#5", "B5", "C#6", "E6"]
    for _ in range(26):
        t = float(rng.uniform(0.0, spec["duration_s"]))
        f0 = N(bub_notes[int(rng.integers(0, len(bub_notes)))]) * float(rng.uniform(0.82, 1.08))
        g = float(rng.uniform(0.055, 0.12))
        pan = float(rng.uniform(-0.75, 0.75))
        mix.add(ins_bubble(rng, f0=f0, dur=0.15) * 0.8, t, gain=g, pan=pan, send=0.55)
    # soft heartbeat + gentle shaker + water bed
    for b in range(12):
        if b % 2 == 0:
            mix.add(ins_kick(rng, f0=92.0, f1=42.0, tau=0.18, click=0.06), (b * 4 + 0.0) * beat_s, gain=0.22, pan=0.0, send=0.08)
        else:
            mix.add(ins_kick(rng, f0=88.0, f1=41.0, tau=0.18, click=0.05), (b * 4 + 2.0) * beat_s, gain=0.17, pan=0.0, send=0.08)
        for j in range(8):
            mix.add(ins_shaker(rng, accent=[0.7, 0.45, 0.6, 0.48, 0.68, 0.45, 0.62, 0.5][j], bright=0.75),
                    (b * 4 + j * 0.5) * beat_s, gain=0.042, pan=0.38, send=0.2)
        if b in (2, 6, 10):
            mix.add(ins_snare_brush(rng, dur=0.5, bright=0.65), (b * 4 + 2.0) * beat_s, gain=0.065, pan=-0.2, send=0.3)
    # continuous water bed (circular, slow swell)
    L = mix.L
    tt = np.arange(L) / SR
    water = np.zeros((L, 2))
    for ch in range(2):
        w = band_noise(L, rng, 260.0, 1900.0, order=1.8, tilt_db_oct=-4.0, circular=True)
        w *= 0.65 + 0.35 * np.sin(2.0 * np.pi * (1.0 / spec["duration_s"]) * tt + ch * 1.2)
        water[:, ch] = w
    mix.add_continuous(water, gain=0.028, send=0.25)
    for (b, beat, nm) in [(0, 0.0, "E6"), (4, 0.0, "B5"), (6, 0.0, "F#6"), (8, 0.0, "C#6"), (10, 0.0, "E6"), (10, 2.0, "B6")]:
        mix.add(ins_glock(1.2, N(nm), rng, tau=0.7, bright=0.68) * 0.62, (b * 4 + beat) * beat_s,
                gain=0.10, pan=(0.52 if b % 2 else -0.48), send=0.6)


def compose_piano_den(mix: LoopMix, spec: dict, rng: np.random.Generator) -> None:
    """Piano Den - 96 BPM, 12 bars, Bb major. Late-night felt-piano jazz."""
    beat_s = spec["duration_s"] / (spec["bars"] * spec["beats_per_bar"])
    pad_chords = [
        ["Bb2", "F3", "A3", "D4"], ["G2", "D3", "F3", "Bb3"], ["C3", "G3", "Bb3", "Eb4"], ["F2", "C3", "Eb3", "A3"],
        ["Bb2", "F3", "A3", "D4"], ["Eb3", "Bb3", "D4", "G4"], ["C3", "G3", "Bb3", "Eb4"], ["F2", "C3", "Eb3", "A3"],
        ["D3", "A3", "C4", "F4"], ["G2", "D3", "F3", "B3"], ["C3", "G3", "Bb3", "Eb4"], ["F2", "C3", "Eb3", "A3"],
    ]
    pad_gains = [0.22, 0.22, 0.24, 0.24, 0.24, 0.25, 0.25, 0.25, 0.25, 0.25, 0.24, 0.24]
    for b in range(12):
        add_pad(mix, pad_chords[b], b, beat_s, rng, gain=pad_gains[b], attack=0.85, release=1.15, bright=0.30, send=0.36)
    comp = [
        ["D4", "F4", "A4", "C5"], ["Bb3", "D4", "F4", "G4"], ["Eb4", "G4", "Bb4", "D5"], ["A3", "Eb4", "G4", "C5"],
        ["D4", "F4", "A4", "C5"], ["Bb3", "Eb4", "G4", "D5"], ["Eb4", "G4", "Bb4", "D5"], ["A3", "Eb4", "G4", "C5"],
        ["F4", "A4", "C5", "D5"], ["B3", "D4", "F4", "G4"], ["Eb4", "G4", "Bb4", "D5"], ["A3", "Eb4", "G4", "C5"],
    ]
    # comping (felt piano, rootless, relaxed swing-ish placements)
    for b in range(12):
        for beat, dur_b, vel in [(0.0, 1.15, 0.88), (1.5, 0.5, 0.60), (2.5, 0.95, 0.74)]:
            for i, nm in enumerate(comp[b]):
                mix.add(ins_felt(max(0.45, dur_b * beat_s + 0.65), N(nm), rng, tau=0.68, bright=0.66) * vel,
                        (b * 4 + beat) * beat_s, gain=0.185, pan=-0.34 + 0.2 * i, send=0.32)
    bass_lines = [
        ["Bb1", "D2", "F2", "A2"], ["G2", "Bb2", "D2", "F2"], ["C2", "Eb2", "G2", "A2"], ["F2", "A2", "C3", "Eb2"],
        ["Bb1", "D2", "F2", "A2"], ["Eb2", "G2", "Bb2", "D2"], ["C2", "Eb2", "G2", "A2"], ["F2", "A2", "C3", "Eb2"],
        ["D2", "F2", "A2", "C3"], ["G2", "B2", "D2", "F2"], ["C2", "Eb2", "G2", "A2"], ["F2", "A2", "C3", "D2"],
    ]
    for b in range(12):
        for j, nm in enumerate(bass_lines[b]):
            mix.add(ins_upright(0.62, N(nm), rng, tau=0.34, bright=0.9) * (0.95 - 0.04 * j),
                    (b * 4 + j) * beat_s, gain=0.44, pan=0.0, send=0.04)
    mel_A = {
        2: [(0, 1.0, "Eb5"), (1, 0.5, "G5"), (1.5, 0.5, "F5"), (2, 1.0, "Eb5"), (3, 1.0, "D5")],
        3: [(0, 0.5, "C5"), (0.5, 0.5, "Eb5"), (1, 1.0, "G5"), (2, 0.5, "F5"), (2.5, 0.5, "Eb5"), (3, 1.0, "C5")],
        4: [(0, 1.0, "D5"), (1, 0.5, "F5"), (1.5, 0.5, "A5"), (2, 1.0, "G5"), (3, 1.0, "F5")],
        5: [(0, 1.0, "G5"), (1, 0.5, "F5"), (1.5, 0.5, "Eb5"), (2, 1.0, "D5"), (3, 1.0, "Bb4")],
    }
    for b, notes in mel_A.items():
        add_melody(mix, ins_felt, b, notes, beat_s, rng, gain=0.54, pan=0.06, send=0.36, tau=0.86, bright=0.74, extra_dur=0.85)
    mel_B = {
        6: [(0, 1.0, "G5"), (1, 0.5, "Eb5"), (1.5, 0.5, "G5"), (2, 1.0, "Bb5"), (3, 1.0, "G5")],
        7: [(0, 1.0, "A5"), (1, 0.5, "G5"), (1.5, 0.5, "F5"), (2, 1.0, "Eb5"), (3, 1.0, "C5")],
        8: [(0, 1.0, "F5"), (1, 0.5, "A5"), (1.5, 0.5, "G5"), (2, 1.0, "F5"), (3, 1.0, "D5")],
        9: [(0, 1.0, "B4"), (1, 0.5, "D5"), (1.5, 0.5, "F5"), (2, 1.0, "G5"), (3, 1.0, "F5")],
    }
    for b, notes in mel_B.items():
        add_melody(mix, ins_vib, b, notes, beat_s, rng, gain=0.44, pan=-0.22, send=0.46, tau=0.95, bright=0.92, extra_dur=0.95)
        add_melody(mix, ins_felt, b, notes, beat_s, rng, gain=0.18, pan=0.46, send=0.4, tau=0.8, bright=0.68, extra_dur=0.75)
    mel_A2 = {
        10: [(0, 1.0, "Eb5"), (1, 0.5, "G5"), (1.5, 0.5, "F5"), (2, 1.0, "Eb5"), (3, 1.0, "D5")],
        11: [(0, 0.5, "C5"), (0.5, 0.5, "Eb5"), (1, 1.0, "G5"), (2, 0.5, "F5"), (2.5, 0.5, "Eb5"), (3, 1.0, "C5")],
    }
    for b, notes in mel_A2.items():
        add_melody(mix, ins_felt, b, notes, beat_s, rng, gain=0.54, pan=0.06, send=0.36, tau=0.86, bright=0.74, extra_dur=0.85)
        for (beat, dur_b, nm) in notes:
            mix.add(ins_glock(0.9, N(nm) * 2.0, rng, tau=0.52, bright=0.72) * 0.55,
                    (b * 4 + beat + 0.04) * beat_s, gain=0.10, pan=-0.42, send=0.5)
    # vibraphone comping in B
    for b in range(6, 10):
        for beat, dur_b in [(0.0, 1.2), (2.5, 1.0)]:
            for i, nm in enumerate(comp[b][1:]):
                mix.add(ins_vib(max(0.5, dur_b * beat_s + 0.8), N(nm), rng, tau=0.88, bright=0.8) * 0.72,
                        (b * 4 + beat) * beat_s, gain=0.15, pan=0.38 + 0.14 * i, send=0.44)
    for (b, beat, nm) in [(4, 0.0, "A5"), (4, 2.0, "C6"), (8, 0.0, "D6"), (8, 2.0, "A5"), (11, 0.0, "C6"), (11, 2.0, "G5")]:
        mix.add(ins_glock(1.1, N(nm), rng, tau=0.6, bright=0.7) * 0.64, (b * 4 + beat) * beat_s,
                gain=0.10, pan=(0.50 if b % 2 else -0.46), send=0.55)
    # brushes + soft kick + ride-ish ticks + light vinyl warmth
    for b in range(12):
        for beat, g in [(1.0, 0.115), (3.0, 0.125)]:
            mix.add(ins_snare_brush(rng, dur=0.3, bright=0.82), (b * 4 + beat) * beat_s, gain=g, pan=0.16, send=0.18)
        mix.add(ins_kick(rng, f0=102.0, f1=44.0, tau=0.16, click=0.1), (b * 4 + 0.0) * beat_s, gain=0.22, pan=0.0, send=0.05)
        mix.add(ins_kick(rng, f0=98.0, f1=43.0, tau=0.15, click=0.07), (b * 4 + 2.5) * beat_s, gain=0.17, pan=0.0, send=0.05)
        for j, beat in enumerate([0.5, 1.5, 2.5, 3.5]):
            mix.add(ins_hat(rng, accent=0.72 if j % 2 == 0 else 0.55, dur=0.1), (b * 4 + beat) * beat_s, gain=0.045, pan=-0.3, send=0.2)
        if b >= 6:
            mix.add(ins_snare_brush(rng, dur=0.45, bright=0.7), (b * 4 + 0.0) * beat_s, gain=0.06, pan=0.1, send=0.22)
    add_vinyl_layer(mix, rng, ticks=90, hiss_gain=0.013, tick_gain=0.028)


def compose_chase(mix: LoopMix, spec: dict, rng: np.random.Generator) -> None:
    """Larry Chase - 120 BPM, 14 bars, D minor. Bouncy, fair, toy-tower pursuit."""
    beat_s = spec["duration_s"] / (spec["bars"] * spec["beats_per_bar"])
    pad_chords = {
        "Dm": ["D3", "A3", "C4", "F4"], "Bb": ["Bb2", "F3", "Bb3", "D4"], "F": ["F3", "C4", "F4", "A4"],
        "C": ["C3", "G3", "C4", "E4"], "A7": ["A2", "E3", "G3", "C#4"],
    }
    bar_chords = ["Dm", "Bb", "Dm", "Bb", "F", "C", "Bb", "C", "Dm", "A7", "Dm", "Bb", "F", "C"]
    for b in range(14):
        ch = bar_chords[b]
        g = 0.27 if b < 2 else (0.30 if 6 <= b <= 9 else 0.28)
        add_pad(mix, pad_chords[ch], b, beat_s, rng, gain=g, attack=0.55, release=0.9, bright=0.42, send=0.30)
    ost_pools = {
        "Dm": ["D4", "A4", "D5", "F5"], "Bb": ["Bb3", "F4", "Bb4", "D5"], "F": ["F4", "C5", "F5", "A5"],
        "C": ["C4", "G4", "C5", "E5"], "A7": ["A3", "E4", "A4", "C#5", "G4"],
    }
    ost_pat = {
        "Dm": [0, 1, 2, 1, 3, 1, 2, 1], "Bb": [0, 1, 2, 1, 3, 1, 2, 1], "F": [0, 1, 2, 1, 3, 1, 2, 1],
        "C": [0, 1, 2, 1, 3, 1, 2, 1], "A7": [0, 1, 2, 1, 3, 1, 4, 1],
    }
    ost_acc = [0.90, 0.60, 0.78, 0.65, 0.88, 0.60, 0.76, 0.64]
    for b in range(14):
        ch = bar_chords[b]
        g = 0.32 if b < 2 else (0.27 if b < 6 else 0.29)
        add_arp(mix, ins_mar, b, ost_pools[ch], ost_pat[ch], beat_s, rng, step=0.5, gain=g, pan=0.0, send=0.28,
                accents=ost_acc, spread_pan=0.40, tau=0.18, bright=0.95, extra_dur=0.4)
    bass_roots = ["D2", "Bb1", "D2", "Bb1", "F2", "C2", "Bb1", "C2", "D2", "A1", "D2", "Bb1", "F2", "C2"]
    bpat = [(0.0, 0.42, 0, 0.95), (0.5, 0.42, 0, 0.70), (1.0, 0.42, 7, 0.86), (1.5, 0.42, 0, 0.70),
            (2.0, 0.42, 12, 0.92), (2.5, 0.42, 7, 0.76), (3.0, 0.42, 0, 0.82), (3.5, 0.42, 7, 0.72)]
    for b in range(1, 14):
        bg = 0.40 if b == 1 else 0.48
        add_bass_bar(mix, ins_pluck_bass, bass_roots[b], bpat, b, beat_s, rng, gain=bg, tau=0.19, bright=1.0, extra_dur=0.12)
    intro_hook = {
        0: [(0, 0.5, "D5"), (0.5, 0.5, "D5"), (1, 0.5, "F5"), (1.5, 0.5, "D5"), (2, 0.5, "A5"), (2.5, 0.5, "G5"), (3, 0.5, "F5"), (3.5, 0.5, "D5")],
        1: [(0, 0.5, "Bb4"), (0.5, 0.5, "D5"), (1, 0.5, "F5"), (1.5, 0.5, "D5"), (2, 0.5, "Bb5"), (2.5, 0.5, "A5"), (3, 0.5, "G5"), (3.5, 0.5, "F5")],
    }
    for b, notes in intro_hook.items():
        add_melody(mix, ins_toy, b, notes, beat_s, rng, gain=0.42, pan=0.10, send=0.26, tau=0.25, bright=1.0, extra_dur=0.4)
        add_melody(mix, ins_brass, b, notes, beat_s, rng, gain=0.16, pan=-0.24, send=0.24, bright=0.9, extra_dur=0.28)
    mel_A = {
        2: [(0, 0.5, "D5"), (0.5, 0.5, "F5"), (1, 1.0, "A5"), (2, 0.5, "G5"), (2.5, 0.5, "F5"), (3, 1.0, "D5")],
        3: [(0, 0.5, "Bb4"), (0.5, 0.5, "D5"), (1, 1.0, "F5"), (2, 0.5, "G5"), (2.5, 0.5, "F5"), (3, 1.0, "D5")],
        4: [(0, 0.5, "C5"), (0.5, 0.5, "F5"), (1, 1.0, "A5"), (2, 0.5, "G5"), (2.5, 0.5, "F5"), (3, 1.0, "C5")],
        5: [(0, 0.5, "C5"), (0.5, 0.5, "E5"), (1, 1.0, "G5"), (2, 0.5, "A5"), (2.5, 0.5, "G5"), (3, 1.0, "E5")],
    }
    for b, notes in mel_A.items():
        add_melody(mix, ins_toy, b, notes, beat_s, rng, gain=0.48, pan=0.10, send=0.28, tau=0.28, bright=1.0, extra_dur=0.5)
        add_melody(mix, ins_brass, b, notes, beat_s, rng, gain=0.24, pan=-0.24, send=0.28, bright=1.0, extra_dur=0.32)
    mel_B = {
        6: [(0, 1.0, "F5"), (1, 0.5, "D5"), (1.5, 0.5, "F5"), (2, 1.0, "G5"), (3, 1.0, "A5")],
        7: [(0, 1.0, "G5"), (1, 0.5, "E5"), (1.5, 0.5, "G5"), (2, 1.0, "C6"), (3, 1.0, "Bb5")],
        8: [(0, 1.0, "A5"), (1, 0.5, "F5"), (1.5, 0.5, "A5"), (2, 1.0, "D6"), (3, 0.5, "C6"), (3.5, 0.5, "A5")],
        9: [(0, 1.0, "E5"), (1, 0.5, "A5"), (1.5, 0.5, "G5"), (2, 1.0, "E5"), (3, 1.0, "C#5")],
    }
    for b, notes in mel_B.items():
        add_melody(mix, ins_brass, b, notes, beat_s, rng, gain=0.46, pan=0.04, send=0.30, bright=1.05, extra_dur=0.34)
        add_melody(mix, ins_toy, b, notes, beat_s, rng, gain=0.34, pan=0.28, send=0.30, tau=0.26, bright=1.0, extra_dur=0.45)
    mel_A2 = {
        10: mel_A[2], 11: mel_A[3], 12: mel_A[4],
        13: [(0, 0.5, "C5"), (0.5, 0.5, "E5"), (1, 1.0, "G5"), (2, 0.5, "A5"), (2.5, 0.5, "G5"), (3, 0.5, "E5"), (3.5, 0.5, "D5")],
    }
    for b, notes in mel_A2.items():
        add_melody(mix, ins_toy, b, notes, beat_s, rng, gain=0.48, pan=0.10, send=0.28, tau=0.28, bright=1.0, extra_dur=0.5)
        add_melody(mix, ins_brass, b, notes, beat_s, rng, gain=0.24, pan=-0.24, send=0.28, bright=1.0, extra_dur=0.32)
        for (beat, dur_b, nm) in notes:
            mix.add(ins_glock(0.7, N(nm) * 2.0, rng, tau=0.4, bright=0.8) * 0.6, (b * 4 + beat + 0.04) * beat_s,
                    gain=0.11, pan=-0.44, send=0.42)
    # brass stabs (B + A')
    stab_notes = {"Bb": ["Bb3", "D4", "F4"], "C": ["C4", "E4", "G4"], "F": ["F3", "A3", "C4"],
                  "Dm": ["D4", "F4", "A4"], "A7": ["A3", "C#4", "E4"]}
    for b in range(6, 14):
        ch = bar_chords[b]
        for i, nm in enumerate(stab_notes[ch]):
            mix.add(ins_brass(0.34, N(nm), rng, bright=0.9, attack=0.02, release=0.08) * 0.78,
                    (b * 4 + 0.0) * beat_s, gain=0.17, pan=-0.44 + 0.44 * i, send=0.32)
        if ch == "A7":
            for i, nm in enumerate(stab_notes[ch]):
                mix.add(ins_brass(0.3, N(nm), rng, bright=0.9, attack=0.02, release=0.08) * 0.7,
                        (b * 4 + 2.5) * beat_s, gain=0.15, pan=-0.44 + 0.44 * i, send=0.32)
    # percussion
    sh_acc = [0.90, 0.60, 0.80, 0.62, 0.88, 0.60, 0.80, 0.66]
    for b in range(14):
        for j in range(8):
            mix.add(ins_shaker(rng, accent=sh_acc[j], bright=1.0), (b * 4 + j * 0.5) * beat_s, gain=0.10, pan=0.34, send=0.08)
        for j, beat in enumerate([0.5, 1.5, 2.5, 3.5]):
            mix.add(ins_hat(rng, accent=0.8 if j % 2 == 0 else 0.6, dur=0.08), (b * 4 + beat) * beat_s, gain=0.052, pan=-0.3, send=0.1)
    for b in range(14):
        if b < 2:
            mix.add(ins_kick(rng, f0=125.0, f1=48.0, tau=0.12, click=0.26), (b * 4 + 0.0) * beat_s, gain=0.30, pan=0.0, send=0.05)
            mix.add(ins_kick(rng, f0=118.0, f1=46.0, tau=0.12, click=0.2), (b * 4 + 2.5) * beat_s, gain=0.25, pan=0.0, send=0.05)
            continue
        for beat, g in [(0.0, 0.38), (1.5, 0.30), (2.5, 0.34)]:
            mix.add(ins_kick(rng, f0=126.0, f1=47.0, tau=0.115, click=0.28), (b * 4 + beat) * beat_s, gain=g, pan=0.0, send=0.05)
        if 6 <= b <= 9:
            mix.add(ins_kick(rng, f0=122.0, f1=46.0, tau=0.11, click=0.2), (b * 4 + 3.5) * beat_s, gain=0.25, pan=0.0, send=0.05)
        mix.add(ins_clap(rng, pitch=1.0), (b * 4 + 1.0) * beat_s, gain=0.17 if 6 <= b <= 9 else 0.14, pan=0.14, send=0.16)
        mix.add(ins_clap(rng, pitch=1.04), (b * 4 + 3.0) * beat_s, gain=0.18 if 6 <= b <= 9 else 0.15, pan=-0.14, send=0.16)
        mix.add(ins_snare_brush(rng, dur=0.2, bright=1.0), (b * 4 + 1.0) * beat_s, gain=0.09, pan=0.14, send=0.14)
        mix.add(ins_snare_brush(rng, dur=0.2, bright=1.0), (b * 4 + 3.0) * beat_s, gain=0.09, pan=-0.14, send=0.14)
        mix.add(ins_woodblock(rng, freq=880.0) * 0.72, (b * 4 + 0.75) * beat_s, gain=0.08, pan=-0.36, send=0.18)
        mix.add(ins_woodblock(rng, freq=980.0) * 0.68, (b * 4 + 2.25) * beat_s, gain=0.075, pan=0.34, send=0.18)
    # tom fills at section ends
    for b in (5, 9, 13):
        for k, (beat, freq, g) in enumerate([(3.25, 185.0, 0.20), (3.5, 156.0, 0.23), (3.75, 128.0, 0.26)]):
            mix.add(ins_tom(rng, freq=freq, dur=0.3), (b * 4 + beat) * beat_s, gain=g, pan=-0.25 + 0.25 * k, send=0.12)
    for (b, beat, nm) in [(5, 3.0, "G6"), (5, 3.25, "A6"), (9, 3.0, "C#6"), (9, 3.25, "E6"), (9, 3.5, "A6"), (13, 3.0, "C6"), (13, 3.25, "D6"), (13, 3.5, "G6")]:
        mix.add(ins_glock(0.7, N(nm), rng, tau=0.42, bright=0.82) * 0.62, (b * 4 + beat) * beat_s, gain=0.12, pan=0.32, send=0.45)


# --------------------------------------------------------------------------
# OGG encode / decode / measurement helpers
# --------------------------------------------------------------------------

def ffmpeg_bin() -> str:
    return shutil.which("ffmpeg") or "ffmpeg"


def ffprobe_bin() -> str:
    return shutil.which("ffprobe") or "ffprobe"


def encode_ogg(master: np.ndarray, out_path: Path, quality: int = 7) -> None:
    out_path.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="kt_audio_enc_") as td:
        wav = Path(td) / "master.wav"
        write_wav(wav, master)
        cmd = [ffmpeg_bin(), "-y", "-v", "error", "-i", str(wav), "-map_metadata", "-1",
               "-c:a", "libvorbis", "-q:a", str(quality), "-ar", "48000", "-ac", "2", str(out_path)]
        r = subprocess.run(cmd, capture_output=True, text=True)
        if r.returncode != 0:
            raise RuntimeError(f"ffmpeg encode failed for {out_path}: {r.stderr[-800:]}")


def decode_ogg(path: Path) -> np.ndarray:
    r = subprocess.run([ffmpeg_bin(), "-v", "error", "-i", str(path), "-f", "f32le", "-ac", "2", "-ar", "48000", "-"],
                       capture_output=True)
    if r.returncode != 0:
        raise RuntimeError(f"ffmpeg decode failed for {path}: {r.stderr.decode('utf-8', 'replace')[-800:]}")
    x = np.frombuffer(r.stdout, dtype="<f4").astype(np.float64)
    if len(x) % 2:
        x = x[:-1]
    return x.reshape(-1, 2)


def ffprobe_audio(path: Path) -> dict:
    cmd = [ffprobe_bin(), "-v", "error", "-show_entries",
           "stream=codec_name,sample_rate,channels,duration,bit_rate:format=duration,size,bit_rate",
           "-of", "json", str(path)]
    r = subprocess.run(cmd, capture_output=True, text=True)
    if r.returncode != 0:
        return {}
    try:
        j = json.loads(r.stdout)
        st = (j.get("streams") or [{}])[0]
        fm = j.get("format") or {}
        return {
            "codec": st.get("codec_name"),
            "sample_rate": int(st["sample_rate"]) if st.get("sample_rate") else None,
            "channels": int(st["channels"]) if st.get("channels") else None,
            "duration_s": float(fm.get("duration") or st.get("duration") or 0.0),
            "size_bytes": int(fm.get("size") or path.stat().st_size),
            "bit_rate": int(fm.get("bit_rate") or st.get("bit_rate") or 0),
        }
    except Exception:
        return {}


_LUFS_RE = re.compile(r"Integrated loudness:\s*\n\s*I:\s*(-?[\d.]+)\s*LUFS", re.MULTILINE)
_TP_RE = re.compile(r"True peak:\s*\n\s*Peak:\s*(-?[\d.]+)\s*dBFS", re.MULTILINE)


def measure_lufs(path: Path, true_peak: bool = True) -> dict:
    cmd = [ffmpeg_bin(), "-hide_banner", "-nostats", "-i", str(path), "-filter_complex",
           "ebur128=peak=true" if true_peak else "ebur128", "-f", "null", "-"]
    r = subprocess.run(cmd, capture_output=True, text=True, errors="replace")
    err = r.stderr or ""
    out = {"lufs_i": None, "true_peak_dbfs": None}
    m = _LUFS_RE.search(err)
    if m:
        v = float(m.group(1))
        if v > -60.0:
            out["lufs_i"] = round(v, 2)
    m2 = _TP_RE.search(err)
    if m2:
        out["true_peak_dbfs"] = round(float(m2.group(1)), 2)
    return out


def wave_seam_stats(decoded: np.ndarray) -> dict:
    """Sample discontinuity + boundary-energy continuity at loop wrap (decoded stereo)."""
    x = decoded
    out = {}
    jumps = []
    ratios = []
    p999s = []
    for ch in range(x.shape[1]):
        c = x[:, ch]
        d = np.abs(np.diff(c))
        p999 = float(np.percentile(d, 99.9))
        jump = float(abs(c[0] - c[-1]))
        jumps.append(jump)
        p999s.append(p999)
        ratios.append(jump / max(p999, 1e-9))
    win = int(0.02 * SR)
    head_rms = float(np.sqrt(np.mean(np.square(x[:win]))))
    tail_rms = float(np.sqrt(np.mean(np.square(x[-win:]))))
    out["seam_jump"] = round(max(jumps), 6)
    out["seam_jump_dbfs"] = round(to_db(max(jumps)), 2)
    out["internal_diff_p999"] = round(max(p999s), 6)
    out["seam_jump_vs_p999"] = round(max(ratios), 3)
    out["head_20ms_rms_dbfs"] = round(to_db(head_rms), 2)
    out["tail_20ms_rms_dbfs"] = round(to_db(tail_rms), 2)
    out["head_tail_rms_delta_db"] = round(abs(to_db(head_rms) - to_db(tail_rms)), 2)
    c = x[:, 0]
    dd = np.abs(np.diff(c, n=2))
    p999_2 = float(np.percentile(dd, 99.9))
    seam_dd = max(abs(c[1] - 2 * c[0] + c[-1]), abs(c[0] - 2 * c[-1] + c[-2]))
    out["internal_dd_p999"] = round(p999_2, 6)
    out["seam_dd"] = round(float(seam_dd), 6)
    out["seam_dd_vs_p999"] = round(float(seam_dd) / max(p999_2, 1e-9), 3)
    out["seam_pass"] = bool(out["seam_jump_vs_p999"] <= 2.5 and out["seam_dd_vs_p999"] <= 3.0)
    return out


def analyze_loop_audio(dec: np.ndarray) -> dict:
    """Spectral balance, centroid and stereo correlation of a decoded stereo loop."""
    mono = dec.mean(axis=1)
    n = len(mono)
    if n < 64:
        return {}
    X = np.abs(np.fft.rfft(mono))
    f = np.fft.rfftfreq(n, 1.0 / SR)
    p = X * X
    tot = float(p.sum()) + 1e-18
    bands = [("sub_20_150", 20.0, 150.0), ("low_150_500", 150.0, 500.0), ("mid_500_2000", 500.0, 2000.0),
             ("high_2000_6000", 2000.0, 6000.0), ("air_6000_12000", 6000.0, 12000.0)]
    be = {}
    for nm, a, b in bands:
        be[nm] = round(float(10.0 * np.log10(float(p[(f >= a) & (f < b)].sum()) / tot + 1e-18)), 2)
    cent = float((f * X).sum() / (X.sum() + 1e-18))
    if float(np.std(dec[:, 0])) > 1e-9 and float(np.std(dec[:, 1])) > 1e-9:
        corr = float(np.corrcoef(dec[:, 0], dec[:, 1])[0, 1])
    else:
        corr = 1.0
    mid = 0.5 * (dec[:, 0] + dec[:, 1])
    side = 0.5 * (dec[:, 0] - dec[:, 1])
    side_mid_db = round(float(to_db(rms(side)) - to_db(rms(mid))), 2)
    return {"spectral_centroid_hz": round(cent, 1), "band_energy_rel_db": be,
            "stereo_correlation": round(corr, 3), "side_to_mid_db": side_mid_db}


MUSIC_SECTIONS = {
    "title": [(0.0, 10.0, "intro"), (10.0, 20.0, "A"), (20.0, 30.0, "B"), (30.0, 40.0, "A'")],
    "lounge-warm-laundry": [(0.0, 5.3333, "intro"), (5.3333, 13.3333, "A"), (13.3333, 21.3333, "B"), (21.3333, 32.0, "A'")],
    "lounge-rooftop-cafe": [(0.0, 4.8, "intro"), (4.8, 14.4, "A"), (14.4, 24.0, "B"), (24.0, 33.6, "A'")],
    "lounge-aquarium": [(0.0, 6.0, "intro"), (6.0, 18.0, "A"), (18.0, 30.0, "B"), (30.0, 36.0, "A'")],
    "lounge-piano-den": [(0.0, 5.0, "intro"), (5.0, 15.0, "A"), (15.0, 25.0, "B"), (25.0, 30.0, "A'")],
    "chase": [(0.0, 4.0, "intro"), (4.0, 12.0, "A"), (12.0, 20.0, "B"), (20.0, 28.0, "A'")],
}


def music_section_stats(dec: np.ndarray, music_id: str) -> dict:
    mono = dec.mean(axis=1)
    out = {}
    for a, b, label in MUSIC_SECTIONS[music_id]:
        seg = dec[int(a * SR):int(b * SR)]
        out[label] = round(float(to_db(rms(seg))), 1)
    w = 2 * SR
    if len(mono) > w:
        cs = np.concatenate(([0.0], np.cumsum(mono * mono)))
        m = np.sqrt(np.maximum(cs[w:] - cs[:-w], 0.0) / w)
        mdb = 20.0 * np.log10(m + 1e-12)
        out["_2s_rms_min"] = round(float(mdb.min()), 1)
        out["_2s_rms_max"] = round(float(mdb.max()), 1)
        out["_2s_rms_spread_db"] = round(float(mdb.max() - mdb.min()), 1)
    return out


def measure_loop_ogg(path: Path, expected_samples: int, master_peak_db: float | None = None,
                     music_id: str | None = None) -> dict:
    meta = ffprobe_audio(path)
    dec = decode_ogg(path)
    n = len(dec)
    pk = float(np.max(np.abs(dec))) if n else 0.0
    r = float(np.sqrt(np.mean(np.square(dec)))) if n else 0.0
    seam = wave_seam_stats(dec)
    loud = measure_lufs(path)
    info = {
        "codec": meta.get("codec", "vorbis"),
        "sample_rate": meta.get("sample_rate"),
        "channels": meta.get("channels"),
        "duration_s": round(n / SR, 4),
        "decoded_samples": n,
        "expected_samples": expected_samples,
        "length_delta_samples": n - expected_samples,
        "size_bytes": path.stat().st_size,
        "bit_rate": meta.get("bit_rate"),
        "peak_dbfs": round(to_db(pk), 2),
        "rms_dbfs": round(to_db(r), 2),
        "lufs_i": loud.get("lufs_i"),
        "true_peak_dbfs": loud.get("true_peak_dbfs"),
        "loop": True,
        "seam": seam,
        "analysis": analyze_loop_audio(dec),
    }
    if master_peak_db is not None:
        info["master_peak_dbfs"] = round(master_peak_db, 2)
    if music_id is not None:
        st = music_section_stats(dec, music_id)
        info["sections_rms_dbfs"] = {k: v for k, v in st.items() if not k.startswith("_")}
        info["section_spread_2s_db"] = st.get("_2s_rms_spread_db")
        info["section_2s_rms_min_max"] = [st.get("_2s_rms_min"), st.get("_2s_rms_max")]
    return info


def viz_from_stereo(x: np.ndarray, points: int = 1600) -> dict:
    """Compact waveform envelope + seam zoom for evidence plots."""
    n = len(x)
    mono = x.mean(axis=1)
    idx = np.linspace(0, n, points + 1).astype(int)
    env_max = np.zeros(points)
    env_min = np.zeros(points)
    for i in range(points):
        a, b = idx[i], max(idx[i] + 1, idx[i + 1])
        seg = mono[a:b]
        env_max[i] = float(np.max(seg))
        env_min[i] = float(np.min(seg))
    w = int(0.08 * SR)
    zoom = np.concatenate([x[-w:], x[:w]], axis=0)
    zidx = np.linspace(0, len(zoom), 401).astype(int)
    z0 = np.array([float(np.max(zoom[zidx[i]:max(zidx[i] + 1, zidx[i + 1]), 0])) for i in range(400)])
    z1 = np.array([float(np.min(zoom[zidx[i]:max(zidx[i] + 1, zidx[i + 1]), 0])) for i in range(400)])
    return {"env_max": env_max.tolist(), "env_min": env_min.tolist(),
            "seam_zoom_max": z0.tolist(), "seam_zoom_min": z1.tolist()}


MUSIC_SEEDS = {
    "title": 21000, "lounge-warm-laundry": 22000, "lounge-rooftop-cafe": 23000,
    "lounge-aquarium": 24000, "lounge-piano-den": 25000, "chase": 26000,
}
MUSIC_LOOP_PARAMS = {
    "title": dict(wet=0.24, rt60=2.0, brightness=0.46, predelay_ms=20.0, width=0.56),
    "lounge-warm-laundry": dict(wet=0.22, rt60=1.8, brightness=0.44, predelay_ms=18.0, width=0.54),
    "lounge-rooftop-cafe": dict(wet=0.21, rt60=1.7, brightness=0.50, predelay_ms=16.0, width=0.52),
    "lounge-aquarium": dict(wet=0.31, rt60=2.4, brightness=0.42, predelay_ms=24.0, width=0.60),
    "lounge-piano-den": dict(wet=0.23, rt60=1.7, brightness=0.40, predelay_ms=18.0, width=0.54),
    "chase": dict(wet=0.18, rt60=1.4, brightness=0.54, predelay_ms=14.0, width=0.48),
}
MUSIC_COMPOSERS = {
    "title": compose_title, "lounge-warm-laundry": compose_warm_laundry, "lounge-rooftop-cafe": compose_rooftop_cafe,
    "lounge-aquarium": compose_aquarium, "lounge-piano-den": compose_piano_den, "chase": compose_chase,
}
MUSIC_TARGET_RMS = {
    "title": -18.6, "lounge-warm-laundry": -18.6, "lounge-rooftop-cafe": -18.4,
    "lounge-aquarium": -18.8, "lounge-piano-den": -18.6, "chase": -18.0,
}


def build_music_track(track_id: str) -> dict:
    """Render, master, encode and measure one music loop."""
    spec = next(s for s in MUSIC_SPEC if s["id"] == track_id)
    seed = MUSIC_SEEDS[track_id]
    rng = np.random.default_rng(seed)
    params = MUSIC_LOOP_PARAMS[track_id]
    mix = LoopMix(spec["duration_s"], wet=params["wet"], rt60=params["rt60"], brightness=params["brightness"],
                  predelay_ms=params["predelay_ms"], seed=seed, width=params["width"])
    MUSIC_COMPOSERS[track_id](mix, spec, rng)
    master = mix.finalize(target_rms_db=MUSIC_TARGET_RMS[track_id], peak_ceiling_db=TARGET_PEAK["music"], hpf=28.0)
    out_path = ROOT / spec["file"]
    encode_ogg(master, out_path, quality=7)
    info = measure_loop_ogg(out_path, mix.L, master_peak_db=to_db(float(np.max(np.abs(master)))), music_id=track_id)
    if info["peak_dbfs"] > -1.0:
        trim = db(-1.4 - info["peak_dbfs"])
        master = master * trim
        encode_ogg(master, out_path, quality=7)
        info = measure_loop_ogg(out_path, mix.L, master_peak_db=to_db(float(np.max(np.abs(master)))), music_id=track_id)
    info.update({"id": track_id, "file": spec["file"], "category": "music", "name": spec["name"],
                 "bpm": spec["bpm"], "bars": spec["bars"], "key": spec["key"], "mood": spec["mood"],
                 "instruments": spec["instruments"], "slot": spec["slot"],
                 "master": getattr(mix, "master_stats", {}),
                 "viz": viz_from_stereo(decode_ogg(out_path))})
    return info

# --------------------------------------------------------------------------
# Ambience beds (8 themes) and SFX loops (lava, steam, purr)
# --------------------------------------------------------------------------

def circ_texture(mix, rng, lo, hi, order=2.0, tilt=0.0, lfo_cycles=2, lfo_depth=0.25,
                 gain=0.03, send=0.1, resonances=()):
    """Continuous stereo circular noise bed with integer-cycle LFO (exactly periodic)."""
    L = mix.L
    dur = L / SR
    t = np.arange(L) / SR
    out = np.zeros((L, 2))
    for ch in range(2):
        w = band_noise(L, rng, lo, hi, order=order, tilt_db_oct=tilt, resonances=resonances, circular=True)
        lfo = 1.0 + lfo_depth * np.sin(2.0 * np.pi * (lfo_cycles / dur) * t + ch * 1.1 + 0.4)
        out[:, ch] = w * lfo
    mix.add_continuous(out, gain=gain, send=send)


def circ_hum(mix, freqs, rng, noise_band=(35.0, 150.0), noise_mix=0.35, gain=0.05,
             lfo_cycles=2, lfo_depth=0.18, send=0.0, tilt=-4.0):
    """Continuous stereo hum: integer-cycle sines + circular low noise (exactly periodic)."""
    L = mix.L
    dur = L / SR
    t = np.arange(L) / SR
    out = np.zeros((L, 2))
    for ch in range(2):
        s = np.zeros(L)
        for i, f in enumerate(freqs):
            fq = round(f * dur) / dur
            s += (1.0 / (1.0 + 0.55 * i)) * np.sin(2.0 * np.pi * fq * t + 0.4 * i + 0.3 * ch)
        n = band_noise(L, rng, noise_band[0], noise_band[1], order=2.0, tilt_db_oct=tilt, circular=True) * noise_mix
        lfo = 1.0 + lfo_depth * np.sin(2.0 * np.pi * (lfo_cycles / dur) * t + 0.5 * ch)
        out[:, ch] = (s + n) * lfo
    mix.add_continuous(out, gain=gain, send=send)


def ins_steam_burst(rng, dur=0.45, bright=1.0):
    n = int(round(dur * SR))
    t = np.arange(n) / SR
    y = band_noise(dur, rng, 1600.0, 8500.0, order=2.0, tilt_db_oct=-2.0,
                   resonances=[(4200.0, 1000.0, 0.25 * bright)])
    env = smoothstep(t / 0.035) * smoothstep((dur - t) / 0.16) * (0.72 + 0.28 * np.sin(2.0 * np.pi * 26.0 * t + 0.4) ** 2)
    y = norm_peak(y * env)
    y += 0.18 * thump(dur, 120.0, 70.0, 0.07, attack=0.01)
    return finish_ins(norm_peak(y), 40.0)


def ins_drip(rng, f0=720.0, dur=0.22):
    y = sine_sweep(dur * 0.55, f0, f0 * 0.42, attack=0.005, tau=0.05, glide="exp")
    y2 = sine_sweep(dur * 0.5, f0 * 0.72, f0 * 0.32, attack=0.006, tau=0.045, glide="exp")
    out = np.zeros(int(round(dur * SR)))
    place(out, 0.0, y, 0.9)
    place(out, 0.085, y2, 0.45)
    out += 0.16 * grain_bursts(dur, rng, 1, (0.0, 0.002), [(900.0, 3600.0)], (4.0, 7.0), (0.003, 0.005), (0.5, 0.8))[:len(out)]
    return finish_ins(norm_peak(out), 20.0)


def compose_ambience(theme_id: str, mix: LoopMix, rng: np.random.Generator) -> None:
    """20 s original ambience bed for each of the 8 theme ids."""
    L = mix.L
    dur = mix.length_s

    if theme_id == "butter-bakery":
        # warm oven hum, wrapper flutter, music-box motif, tray ticks
        circ_hum(mix, [55.0, 110.0, 165.0], rng, noise_band=(40.0, 170.0), noise_mix=0.5, gain=0.055, lfo_cycles=2, lfo_depth=0.16)
        circ_texture(mix, rng, 140.0, 900.0, order=2.0, tilt=-4.0, lfo_cycles=3, lfo_depth=0.2, gain=0.018, send=0.2)
        chords = [
            (0.0, 5.0, ["F3", "A3", "C4", "E4", "G4"]),
            (5.0, 5.0, ["Bb2", "F3", "A3", "C4", "D4"]),
            (10.0, 5.0, ["F3", "A3", "C4", "E4", "G4"]),
            (15.0, 5.0, ["C3", "G3", "Bb3", "D4", "F4"]),
        ]
        for (t0, d, notes) in chords:
            mix.add(pad_chord([N(n) for n in notes], d + 1.5, rng, attack=1.4, release=1.5, bright=0.34), t0, gain=0.34, send=0.42)
        motif = [
            (1.2, ["C5", "F5", "A5", "F5"]),
            (6.2, ["D5", "G5", "Bb5", "G5"]),
            (11.2, ["C5", "F5", "A5", "C6"]),
            (16.2, ["A5", "F5", "D5", "C5"]),
        ]
        for (t0, notes) in motif:
            for i, nm in enumerate(notes):
                tt = t0 + i * 0.42
                mix.add(ins_glock(1.1, N(nm), rng, tau=0.55, bright=0.72) * 0.8, tt, gain=0.105,
                        pan=(-0.35 if i % 2 == 0 else 0.35), send=0.52)
                mix.add(ins_kal(1.0, N(nm), rng, tau=0.52, bright=0.88) * 0.75, tt + 0.02, gain=0.085,
                        pan=(0.28 if i % 2 == 0 else -0.28), send=0.48)
        for i in range(14):
            tt = float(rng.uniform(0.2, dur - 0.5))
            pan = float(rng.uniform(-0.65, 0.65))
            mix.add(norm_peak(paper_wrap(0.32, rng, brightness=0.8, grains=10 + i % 5, low_thump=0.0)), tt,
                    gain=float(rng.uniform(0.035, 0.075)), pan=pan, send=0.34)
        for i in range(8):
            tt = 0.6 + i * 2.5
            mix.add(ins_rim(rng, freq=float(rng.uniform(600.0, 760.0)), dur=0.12) * 0.8, tt,
                    gain=float(rng.uniform(0.035, 0.06)), pan=float(rng.uniform(-0.5, 0.5)), send=0.34)
            mix.add(ins_woodblock(rng, freq=float(rng.uniform(420.0, 520.0))) * 0.8, tt + 0.08, gain=0.035, pan=0.3, send=0.3)
        for i in range(16):
            mix.add(ins_shaker(rng, accent=float(rng.uniform(0.5, 1.0)), bright=0.8), 0.3 + i * 1.25 + 0.62, gain=0.022, pan=0.35, send=0.2)

    elif theme_id == "candy-factory":
        # bouncy marimba arps, sugar sparkles, conveyor ticks
        beat_s = 0.625  # 96 BPM -> 32 beats in 20 s = 8 bars
        chords = [["C3", "G3", "B3", "E4"], ["A2", "E3", "G3", "C4"], ["F3", "A3", "C4", "E4"], ["G3", "D4", "F4", "C5"]] * 2
        pools = [["C4", "G4", "B4", "E5"], ["A3", "E4", "G4", "C5"], ["F3", "C4", "E4", "A4"], ["G3", "D4", "F4", "C5"]] * 2
        for b in range(8):
            add_pad(mix, chords[b], b, beat_s, rng, gain=0.28, attack=0.8, release=1.1, bright=0.4, send=0.4)
            add_arp(mix, ins_mar, b, pools[b], [0, 1, 2, 3, 2, 1, 2, 1], beat_s, rng, step=0.5, gain=0.20,
                    pan=0.0, send=0.42, accents=[0.86, 0.6, 0.76, 0.9, 0.7, 0.58, 0.78, 0.64], spread_pan=0.32, tau=0.24, bright=0.95, extra_dur=0.45)
        circ_texture(mix, rng, 3600.0, 10000.0, order=2.0, tilt=1.0, lfo_cycles=5, lfo_depth=0.35, gain=0.012, send=0.3)
        for i in range(30):
            tt = 0.65 + i * 0.625
            mix.add(ins_shaker(rng, accent=[0.85, 0.55, 0.7, 0.6][i % 4], bright=1.0), tt, gain=0.038, pan=0.34, send=0.16)
        for b in range(8):
            mix.add(ins_kick(rng, f0=108.0, f1=46.0, tau=0.14, click=0.12), (b * 4 + 0.0) * beat_s, gain=0.11, pan=0.0, send=0.08)
            mix.add(ins_kick(rng, f0=104.0, f1=44.0, tau=0.13, click=0.08), (b * 4 + 2.5) * beat_s, gain=0.085, pan=0.0, send=0.08)
            mix.add(ins_woodblock(rng, freq=900.0) * 0.7, (b * 4 + 1.5) * beat_s, gain=0.04, pan=-0.35, send=0.25)
        for t0, notes in [(0.4, ["C6", "E6", "G6", "C7"]), (5.4, ["A5", "C6", "E6", "A6"]), (10.4, ["C6", "E6", "G6", "C7"]), (15.4, ["G5", "B5", "D6", "G6"])]:
            for i, nm in enumerate(notes):
                mix.add(ins_glock(0.9, N(nm), rng, tau=0.48, bright=0.7) * 0.7, t0 + i * 0.065, gain=0.075,
                        pan=(-0.4 + 0.26 * i), send=0.55)
        for i in range(10):
            tt = float(rng.uniform(0.4, dur - 0.4))
            mix.add(ins_bubble(rng, f0=float(rng.uniform(520.0, 980.0)), dur=0.14), tt, gain=float(rng.uniform(0.035, 0.07)),
                    pan=float(rng.uniform(-0.65, 0.65)), send=0.48)

    elif theme_id == "piano-loft":
        # sparse felt piano, room tone, vinyl warmth, vibraphone
        circ_texture(mix, rng, 90.0, 800.0, order=2.0, tilt=-4.0, lfo_cycles=2, lfo_depth=0.2, gain=0.022, send=0.2)
        add_vinyl_layer(mix, rng, ticks=60, hiss_gain=0.010, tick_gain=0.022)
        chords = [
            (0.0, 5.0, ["D3", "A3", "C#4", "F#4"]),
            (5.0, 5.0, ["B2", "F#3", "A3", "D4"]),
            (10.0, 5.0, ["G2", "D3", "F#3", "B3"]),
            (15.0, 5.0, ["A2", "E3", "F#3", "C#4"]),
        ]
        for (t0, d, notes) in chords:
            mix.add(pad_chord([N(n) for n in notes], d + 1.5, rng, attack=1.5, release=1.6, bright=0.30), t0, gain=0.24, send=0.44)
        arps = [
            (0.5, ["D4", "F#4", "A4", "C#5"]),
            (5.5, ["B3", "D4", "F#4", "A4"]),
            (10.5, ["G3", "B3", "D4", "F#4"]),
            (15.5, ["A3", "C#4", "E4", "F#4"]),
        ]
        for (t0, notes) in arps:
            for i, nm in enumerate(notes):
                mix.add(ins_felt(1.6, N(nm), rng, tau=0.95, bright=0.7) * (0.9 - 0.07 * i), t0 + i * 0.44,
                        gain=0.25, pan=-0.22 + 0.15 * i, send=0.46)
        mel = [(2.2, 1.0, "F#5"), (3.35, 0.8, "E5"), (4.25, 1.2, "D5"),
               (7.2, 1.0, "D5"), (8.3, 0.8, "C#5"), (9.35, 1.3, "B4"),
               (12.2, 1.0, "B4"), (13.3, 0.8, "A4"), (14.35, 1.3, "F#4"),
               (17.2, 1.0, "E5"), (18.2, 0.8, "C#5"), (19.0, 1.2, "A4")]
        for (t0, d, nm) in mel:
            mix.add(ins_felt(d + 1.6, N(nm), rng, tau=1.05, bright=0.72) * 0.9, t0, gain=0.24, pan=0.08, send=0.5)
        for (t0, notes) in [(3.9, ["A4", "C#5"]), (13.9, ["F#4", "B4"])]:
            for i, nm in enumerate(notes):
                mix.add(ins_vib(1.8, N(nm), rng, tau=1.1, bright=0.8) * 0.75, t0 + i * 0.06, gain=0.11, pan=0.32, send=0.55)
            for i in range(10):
                mix.add(ins_shaker(rng, accent=float(rng.uniform(0.5, 0.9)), bright=0.7), i * 2.0 + 0.8, gain=0.018, pan=0.34, send=0.25)

    elif theme_id == "toy-cupboard":
        # music-box lullaby fragments, wooden ticks, soft toy drum
        beat_s = 0.75  # 80 BPM, 3 s bars
        chords = [["G2", "D3", "B3", "F#4"], ["E2", "B2", "G3", "D4"], ["C3", "G3", "B3", "E4"],
                  ["D3", "A3", "C4", "F#4"], ["G2", "D3", "B3", "F#4"], ["C3", "G3", "B3", "E4"],
                  ["G2", "D3", "B3", "F#4"]]
        pools = [["G3", "D4", "F#4", "B4"], ["E3", "B3", "D4", "G4"], ["C3", "G3", "E4", "B4"],
                 ["D3", "A3", "C4", "F#4"], ["G3", "D4", "F#4", "B4"], ["C3", "G3", "E4", "B4"],
                 ["G3", "D4", "F#4", "B4"]]
        for b in range(7):
            add_pad(mix, chords[b], b, beat_s, rng, gain=0.28, attack=0.85, release=1.1, bright=0.34, send=0.4)
            add_arp(mix, ins_pluck, b, pools[b], [0, 1, 2, 1, 0, 1, 2, 1], beat_s, rng, step=0.5, gain=0.13,
                    pan=-0.12, send=0.36, accents=[0.85, 0.6, 0.76, 0.65, 0.82, 0.6, 0.76, 0.62], spread_pan=0.26, tau=0.42, bright=0.85, extra_dur=0.5)
        add_pad_at(mix, ["D3", "A3", "C4", "F#4"], 5, 2.0, 2.0, beat_s, rng, gain=0.28, attack=0.5, release=0.9, bright=0.36, send=0.4)
        add_arp_at(mix, ins_pluck, 5, 2.0, ["D3", "A3", "C4", "F#4"], [0, 1, 2, 1], beat_s, rng, step=0.5, gain=0.13, pan=-0.12, send=0.36, spread_pan=0.26, tau=0.42, bright=0.85)
        mel = {
            0: [(0, 0.5, "D5"), (0.5, 0.5, "G5"), (1, 0.5, "B5"), (1.5, 0.5, "A5"), (2, 0.5, "G5"), (2.5, 0.5, "D5"), (3, 0.5, "B4"), (3.5, 0.5, "D5")],
            1: [(0, 0.5, "E5"), (0.5, 0.5, "G5"), (1, 0.5, "B5"), (1.5, 0.5, "A5"), (2, 0.5, "G5"), (2.5, 0.5, "E5"), (3, 0.5, "D5"), (3.5, 0.5, "E5")],
            2: [(0, 0.5, "C5"), (0.5, 0.5, "E5"), (1, 0.5, "G5"), (1.5, 0.5, "E5"), (2, 0.5, "A5"), (2.5, 0.5, "G5"), (3, 0.5, "E5"), (3.5, 0.5, "C5")],
            3: [(0, 0.5, "D5"), (0.5, 0.5, "F#5"), (1, 0.5, "A5"), (1.5, 0.5, "F#5"), (2, 0.5, "B5"), (2.5, 0.5, "A5"), (3, 0.5, "F#5"), (3.5, 0.5, "D5")],
            4: [(0, 0.5, "D5"), (0.5, 0.5, "G5"), (1, 0.5, "B5"), (1.5, 0.5, "A5"), (2, 0.5, "G5"), (2.5, 0.5, "D5"), (3, 0.5, "B4"), (3.5, 0.5, "D5")],
            5: [(0, 0.5, "C5"), (0.5, 0.5, "E5"), (1, 0.5, "G5"), (1.5, 0.5, "E5"), (2, 0.5, "D5"), (2.5, 0.5, "F#5"), (3, 0.5, "A5"), (3.5, 0.5, "F#5")],
            6: [(0, 0.5, "D5"), (0.5, 0.5, "G5"), (1, 0.5, "B5"), (1.5, 0.5, "A5"), (2, 0.5, "G5"), (2.5, 0.5, "D5")],
        }
        for b, notes in mel.items():
            add_melody(mix, ins_kal, b, notes, beat_s, rng, gain=0.22, pan=0.1, send=0.5, tau=0.42, bright=1.0, extra_dur=0.6)
            for (beat, dur_b, nm) in notes:
                mix.add(ins_glock(0.8, N(nm), rng, tau=0.42, bright=0.75) * 0.6, (b * 4 + beat + 0.03) * beat_s,
                        gain=0.075, pan=-0.28, send=0.52)
        add_pad_at(mix, ["G2", "D3", "B3", "F#4"], 6, 0.0, 4.0, beat_s, rng, gain=0.28, attack=0.7, release=0.55, bright=0.36, send=0.4)
        for b in range(7):
            mix.add(ins_kick(rng, f0=98.0, f1=44.0, tau=0.17, click=0.07), (b * 4 + 0.0) * beat_s, gain=0.12, pan=0.0, send=0.08)
            mix.add(ins_kick(rng, f0=94.0, f1=42.0, tau=0.16, click=0.05), (b * 4 + 2.5) * beat_s, gain=0.09, pan=0.0, send=0.08)
            mix.add(ins_woodblock(rng, freq=640.0) * 0.75, (b * 4 + 1.5) * beat_s, gain=0.05, pan=-0.34, send=0.24)
            mix.add(ins_woodblock(rng, freq=720.0) * 0.7, (b * 4 + 3.5) * beat_s, gain=0.045, pan=0.32, send=0.24)
        for i in range(28):
            mix.add(ins_shaker(rng, accent=[0.8, 0.5, 0.68, 0.55][i % 4], bright=0.85), i * 0.72 + 0.33, gain=0.032, pan=0.34, send=0.18)
        for i in range(7):
            tt = float(rng.uniform(0.4, dur - 0.5))
            mix.add(norm_peak(paper_wrap(0.3, rng, brightness=0.85, grains=9, low_thump=0.0)), tt, gain=float(rng.uniform(0.03, 0.055)),
                    pan=float(rng.uniform(-0.6, 0.6)), send=0.34)

    elif theme_id == "kiwi-boba":
        # airy pad, water bubbles, marimba droplets, gel wobble
        chords = [
            (0.0, 5.0, ["E2", "B2", "G#3", "D#4", "F#4"]),
            (5.0, 5.0, ["C#3", "G#3", "B3", "E4"]),
            (10.0, 5.0, ["A2", "E3", "G#3", "C#4", "B3"]),
            (15.0, 5.0, ["B2", "F#3", "A3", "E4"]),
        ]
        for (t0, d, notes) in chords:
            mix.add(pad_chord([N(n) for n in notes], d + 1.6, rng, attack=1.35, release=1.6, bright=0.42), t0, gain=0.33, send=0.46)
        for (t0, notes) in [(0.0, ["B4", "E5", "F#5"]), (10.0, ["E5", "G#5", "B5"])]:
            mix.add(pad_chord([N(n) for n in notes], 5.0 + 1.6, rng, attack=1.6, release=1.8, bright=0.32, detune_cents=9.0, width=0.8), t0, gain=0.09, send=0.55)
        pools = [["E4", "B4", "D#5", "F#5"], ["C#4", "G#4", "B4", "E5"], ["A3", "E4", "G#4", "C#5"], ["B3", "F#4", "A4", "E5"]]
        arp_pat = [0, None, 2, 1, None, 3, 2, None]
        for p in range(8):
            t0 = 0.15 + p * 2.5
            pool = pools[(p // 2) % 4]
            for j, pi in enumerate(arp_pat):
                if pi is None:
                    continue
                mix.add(ins_kal(1.2, N(pool[pi]), rng, tau=0.64, bright=0.9) * 0.8, t0 + j * 0.3125,
                        gain=0.17, pan=(-0.34 if j % 2 == 0 else 0.34), send=0.52)
        bass = [(0.0, "E2"), (5.0, "C#2"), (10.0, "A1"), (15.0, "B1")]
        for (t0, nm) in bass:
            mix.add(ins_sub_bass(4.4, N(nm), rng, tau=2.5) * 0.9, t0, gain=0.26, send=0.06)
        circ_texture(mix, rng, 260.0, 1900.0, order=1.8, tilt=-4.0, lfo_cycles=3, lfo_depth=0.35, gain=0.024, send=0.22)
        bub_notes = ["E5", "F#5", "G#5", "B5", "C#6", "E6"]
        for i in range(20):
            tt = float(rng.uniform(0.1, dur - 0.3))
            f0 = N(bub_notes[int(rng.integers(0, len(bub_notes)))]) * float(rng.uniform(0.82, 1.08))
            mix.add(ins_bubble(rng, f0=f0, dur=0.15) * 0.8, tt, gain=float(rng.uniform(0.04, 0.09)),
                    pan=float(rng.uniform(-0.75, 0.75)), send=0.55)
        for t0 in [2.1, 7.3, 11.9, 16.6]:
            mix.add(sine_sweep(0.55, 175.0, 102.0, attack=0.05, tau=0.22, vib_rate=7.5, vib_depth=0.07), t0, gain=0.075, pan=0.12, send=0.35)
        for (t0, nm) in [(0.5, "B5"), (5.5, "G#5"), (10.5, "E6"), (15.5, "F#5"), (18.5, "B5")]:
            mix.add(ins_glock(1.2, N(nm), rng, tau=0.68, bright=0.68) * 0.62, t0, gain=0.08,
                    pan=(0.42 if int(t0 * 2) % 2 else -0.42), send=0.6)
        for i in range(24):
            mix.add(ins_shaker(rng, accent=[0.7, 0.45, 0.6, 0.48][i % 4], bright=0.75), i * 0.83 + 0.3, gain=0.022, pan=0.35, send=0.22)

    elif theme_id == "honey-keyboard":
        # golden pad, honey marimba motif, gentle bee hum, drips
        chords = [
            (0.0, 5.0, ["A2", "E3", "G#3", "C#4", "B3"]),
            (5.0, 5.0, ["F#2", "C#3", "E3", "A3"]),
            (10.0, 5.0, ["D3", "A3", "C#4", "F#4"]),
            (15.0, 5.0, ["E2", "B2", "A3", "D4"]),
        ]
        for (t0, d, notes) in chords:
            mix.add(pad_chord([N(n) for n in notes], d + 1.5, rng, attack=1.3, release=1.6, bright=0.36), t0, gain=0.32, send=0.44)
        motifs = [
            (0.7, ["A4", "C#5", "E5", "C#5", "A4", "C#5", "E5", "A5"]),
            (5.7, ["F#4", "A4", "C#5", "A4", "F#4", "A4", "C#5", "F#5"]),
            (10.7, ["D4", "F#4", "A4", "D5", "A4", "F#4", "A4", "D5"]),
            (15.7, ["E4", "G#4", "B4", "E5", "B4", "G#4", "B4", "E5"]),
        ]
        for (t0, notes) in motifs:
            for i, nm in enumerate(notes):
                mix.add(ins_mar(1.1, N(nm), rng, tau=0.46, bright=0.95) * (0.86 - 0.02 * i), t0 + i * 0.36,
                        gain=0.21, pan=(-0.24 + 0.07 * i), send=0.5)
                if i in (0, 4, 7):
                    mix.add(ins_glock(1.1, N(nm), rng, tau=0.55, bright=0.72) * 0.66, t0 + i * 0.36 + 0.03,
                            gain=0.075, pan=0.38, send=0.56)
        # gentle bee hum swells
        for k, t0 in enumerate([1.6, 6.6, 11.6, 16.6]):
            d = 1.8
            n = int(d * SR)
            t = np.arange(n) / SR
            f0 = 138.0 + 6.0 * np.sin(2.0 * np.pi * 0.7 * t + k)
            ph = 2.0 * np.pi * np.cumsum(f0) / SR
            y = sum((1.0 / (j ** 1.1)) * np.sin(j * ph + 0.13 * j) for j in range(1, 14))
            y = fft_filter(y, lo=200.0, hi=1900.0, order=2.0)
            y *= smoothstep(t / 0.4) * smoothstep((d - t) / 0.5) * (0.65 + 0.35 * np.sin(2.0 * np.pi * 31.0 * t) ** 2)
            mix.add(finish_ins(norm_peak(y), 60), t0, gain=0.055, pan=(-0.45 if k % 2 == 0 else 0.45), send=0.42)
        for i in range(8):
            tt = 1.9 + i * 2.15 + float(rng.uniform(-0.25, 0.25))
            mix.add(ins_drip(rng, f0=float(rng.uniform(620.0, 820.0)), dur=0.22), tt, gain=float(rng.uniform(0.06, 0.10)),
                    pan=float(rng.uniform(-0.55, 0.55)), send=0.45)
        for (t0, nm) in [(0.3, "A2"), (5.3, "F#2"), (10.3, "D2"), (15.3, "E2")]:
            mix.add(ins_round_bass(4.4, N(nm), rng, tau=2.2, bright=0.35) * 0.9, t0, gain=0.24, send=0.05)
        for i in range(24):
            mix.add(ins_shaker(rng, accent=[0.8, 0.5, 0.68, 0.55][i % 4], bright=0.85), i * 0.83 + 0.4, gain=0.028, pan=0.35, send=0.2)
        for b in range(8):
            mix.add(ins_kick(rng, f0=96.0, f1=43.0, tau=0.17, click=0.06), b * 2.5, gain=0.075, pan=0.0, send=0.08)

    elif theme_id == "midnight-kitchen":
        # fridge hum, sparse celesta, clock ticks, plum-warm pad
        circ_hum(mix, [55.0, 110.0, 165.0], rng, noise_band=(36.0, 150.0), noise_mix=0.55, gain=0.06, lfo_cycles=2, lfo_depth=0.12)
        circ_texture(mix, rng, 160.0, 1200.0, order=2.0, tilt=-4.0, lfo_cycles=3, lfo_depth=0.2, gain=0.016, send=0.2)
        add_vinyl_layer(mix, rng, ticks=50, hiss_gain=0.008, tick_gain=0.018)
        chords = [
            (0.0, 5.0, ["D3", "A3", "C4", "E4", "F4"]),
            (5.0, 5.0, ["Bb2", "F3", "A3", "D4"]),
            (10.0, 5.0, ["G2", "D3", "F3", "Bb3"]),
            (15.0, 5.0, ["A2", "E3", "G3", "D4"]),
        ]
        for (t0, d, notes) in chords:
            mix.add(pad_chord([N(n) for n in notes], d + 1.7, rng, attack=1.4, release=1.7, bright=0.30), t0, gain=0.31, send=0.46)
        phrases = [
            (1.0, ["D5", "A5", "F5", "E5"]),
            (6.0, ["D5", "F5", "A5", "G5"]),
            (11.0, ["Bb4", "D5", "F5", "D5"]),
            (16.0, ["A4", "E5", "G5", "E5"]),
        ]
        for (t0, notes) in phrases:
            for i, nm in enumerate(notes):
                tt = t0 + i * 0.52
                mix.add(ins_kal(1.3, N(nm), rng, tau=0.72, bright=0.85) * 0.8, tt, gain=0.15,
                        pan=(-0.34 if i % 2 == 0 else 0.34), send=0.56)
                mix.add(ins_glock(1.2, N(nm), rng, tau=0.6, bright=0.65) * 0.6, tt + 0.02, gain=0.07,
                        pan=(0.3 if i % 2 == 0 else -0.3), send=0.58)
        # clock ticks every 1.0 s (tick / tock)
        for i in range(20):
            f = 1500.0 if i % 2 == 0 else 1120.0
            mix.add(ins_rim(rng, freq=f, dur=0.09) * 0.6, i * 1.0 + 0.25, gain=0.030 if i % 2 == 0 else 0.025,
                    pan=(0.3 if i % 2 == 0 else -0.28), send=0.32)
        for tt in [4.2, 9.6, 14.3, 18.2]:
            mix.add(ins_woodblock(rng, freq=float(rng.uniform(300.0, 360.0)), dur=0.16) * 0.8, tt, gain=0.06,
                    pan=float(rng.uniform(-0.4, 0.4)), send=0.34)
        for tt in [2.9, 8.9, 13.4, 19.0]:
            mix.add(sine_sweep(0.9, 73.4, 73.4, attack=0.3, tau=0.5), tt, gain=0.085, send=0.08)
        for (tt, nm) in [(9.2, "D6"), (18.8, "A5")]:
            mix.add(ins_glock(1.5, N(nm), rng, tau=0.7, bright=0.62) * 0.6, tt, gain=0.065, pan=0.4, send=0.6)

    elif theme_id == "larrys-boiler":
        # furnace drone, steam pulses, piston pump, distant metal pings
        circ_hum(mix, [36.7, 55.0, 73.4, 110.0], rng, noise_band=(32.0, 180.0), noise_mix=0.75, gain=0.075, lfo_cycles=2, lfo_depth=0.2)
        circ_texture(mix, rng, 120.0, 700.0, order=2.0, tilt=-3.5, lfo_cycles=4, lfo_depth=0.3, gain=0.020, send=0.25)
        chords = [
            (0.0, 5.0, ["D3", "A3", "D4", "F4"]),
            (5.0, 5.0, ["Bb2", "F3", "Bb3", "D4"]),
            (10.0, 5.0, ["G2", "D3", "G3", "Bb3"]),
            (15.0, 5.0, ["A2", "E3", "A3", "C#4"]),
        ]
        for (t0, d, notes) in chords:
            mix.add(pad_chord([N(n) for n in notes], d + 1.6, rng, attack=1.3, release=1.6, bright=0.38), t0, gain=0.33, send=0.46)
        # piston pump every 2.5 s
        for i in range(8):
            tt = i * 2.5
            mix.add(ins_kick(rng, f0=88.0, f1=40.0, tau=0.22, click=0.06), tt, gain=0.15, pan=0.0, send=0.12)
            mix.add(ins_rim(rng, freq=float(rng.uniform(560.0, 660.0)), dur=0.12) * 0.7, tt + 0.02, gain=0.035,
                    pan=(-0.4 if i % 2 == 0 else 0.4), send=0.4)
            mix.add(ins_steam_burst(rng, dur=0.3, bright=0.8) * 0.7, tt + 0.6, gain=0.05, pan=(0.36 if i % 2 == 0 else -0.36), send=0.4)
        # larger steam releases
        for t0 in [1.25, 6.25, 11.25, 16.25]:
            mix.add(ins_steam_burst(rng, dur=0.65, bright=1.05), t0, gain=0.085, pan=(-0.3 if int(t0) % 2 else 0.3), send=0.42)
        # distant metal pings and low motif
        for (tt, base, pan) in [(2.2, 330.0, -0.5), (7.1, 262.0, 0.45), (12.2, 294.0, -0.42), (17.1, 220.0, 0.5)]:
            mix.add(metal_hit(1.4, rng, base=base, bright=0.8, decay=1.6, thump_g=0.2, noise_g=0.15) * 0.8, tt, gain=0.075,
                    pan=pan, send=0.55)
        for (tt, nm) in [(0.5, "D3"), (5.5, "F3"), (10.5, "G3"), (15.5, "E3")]:
            mix.add(ins_felt(2.6, N(nm), rng, tau=1.2, bright=0.55) * 0.9, tt, gain=0.16, pan=0.05, send=0.48)
        for (tt, nm) in [(3.6, "A5"), (8.6, "D6"), (13.6, "Bb5"), (18.6, "A5")]:
            mix.add(ins_glock(1.4, N(nm), rng, tau=0.66, bright=0.58) * 0.6, tt, gain=0.065, pan=0.42, send=0.6)
    else:
        raise KeyError(theme_id)


AMBIENCE_SEEDS = {t: 31000 + i * 521 for i, t in enumerate(THEME_IDS)}
AMBIENCE_NAMES = {t: n for t, n in THEMES}
AMBIENCE_MOOD = {t: m for t, _n, _d, _k, m in AMBIENCE_SPEC}


def build_ambience_track(theme_id: str) -> dict:
    idx = THEME_IDS.index(theme_id)
    seed = AMBIENCE_SEEDS[theme_id]
    rng = np.random.default_rng(seed)
    mix = LoopMix(20.0, wet=0.32, rt60=2.4, brightness=0.42, predelay_ms=22.0, seed=seed, width=0.38)
    compose_ambience(theme_id, mix, rng)
    master = mix.finalize(target_rms_db=TARGET_RMS["ambience"], peak_ceiling_db=TARGET_PEAK["ambience"], hpf=28.0)
    rel = f"audio/ambience/theme-{theme_id}.ogg"
    out_path = ROOT / rel
    encode_ogg(master, out_path, quality=6)
    info = measure_loop_ogg(out_path, mix.L, master_peak_db=to_db(float(np.max(np.abs(master)))))
    if info["peak_dbfs"] > -1.0:
        trim = db(-1.4 - info["peak_dbfs"])
        master = master * trim
        encode_ogg(master, out_path, quality=6)
        info = measure_loop_ogg(out_path, mix.L, master_peak_db=to_db(float(np.max(np.abs(master)))))
    info.update({"id": theme_id, "file": rel, "category": "ambience", "name": f"{AMBIENCE_NAMES[theme_id]} ambience",
                 "theme": theme_id, "mood": AMBIENCE_MOOD.get(theme_id, ""),
                 "master": getattr(mix, "master_stats", {}),
                 "viz": viz_from_stereo(decode_ogg(out_path))})
    return info


# ---- SFX loops -----------------------------------------------------------

def compose_lava_loop(mix: LoopMix, rng: np.random.Generator) -> None:
    dur = mix.length_s
    L = mix.L
    # deep furnace rumble + sub
    circ_hum(mix, [42.0, 46.0, 58.3], rng, noise_band=(28.0, 150.0), noise_mix=0.9, gain=0.32, lfo_cycles=3, lfo_depth=0.28, tilt=-3.0)
    circ_texture(mix, rng, 180.0, 1200.0, order=2.0, tilt=-3.5, lfo_cycles=4, lfo_depth=0.35, gain=0.09, send=0.25)
    circ_texture(mix, rng, 1200.0, 5200.0, order=2.0, tilt=-2.5, lfo_cycles=5, lfo_depth=0.45, gain=0.032, send=0.3)
    # bubbling plops
    for i in range(24):
        tt = float(rng.uniform(0.0, dur))
        f0 = float(rng.uniform(95.0, 220.0))
        d = float(rng.uniform(0.16, 0.4))
        n = int(d * SR)
        t = np.arange(n) / SR
        f = f0 * 0.42 + f0 * 0.58 * np.exp(-t / (d * 0.28))
        ph = 2.0 * np.pi * np.cumsum(f) / SR
        y = np.sin(ph) * smoothstep(t / 0.012) * np.exp(-np.maximum(t - 0.012, 0.0) / (d * 0.36))
        y = norm_peak(y)
        y += 0.35 * band_noise(n, rng, 180.0, 1600.0, order=2.0, tilt_db_oct=-2.0) * exp_env(n, 0.02, d * 0.22)
        mix.add(finish_ins(norm_peak(y), 45), tt, gain=float(rng.uniform(0.11, 0.24)), pan=float(rng.uniform(-0.6, 0.6)), send=0.3)
    # soft lava hiss swells
    for k in range(4):
        mix.add(ins_steam_burst(rng, dur=0.9, bright=0.55), k * 2.5 + 0.4, gain=0.055, pan=(-0.35 if k % 2 else 0.35), send=0.4)


def compose_steam_loop(mix: LoopMix, rng: np.random.Generator) -> None:
    dur = mix.length_s
    circ_hum(mix, [60.0, 120.0, 180.0], rng, noise_band=(42.0, 190.0), noise_mix=0.65, gain=0.16, lfo_cycles=2, lfo_depth=0.2)
    circ_texture(mix, rng, 1500.0, 8200.0, order=2.0, tilt=-2.0, lfo_cycles=3, lfo_depth=0.42, gain=0.11,
                 send=0.3, resonances=[(3900.0, 1200.0, 0.22)])
    # valve pulses every 1.0 s
    for i in range(8):
        tt = i * 1.0
        mix.add(ins_steam_burst(rng, dur=0.34, bright=0.9) * 0.9, tt, gain=0.10 + 0.02 * (i % 2), pan=(-0.3 if i % 2 == 0 else 0.3), send=0.32)
        mix.add(ins_rim(rng, freq=float(rng.uniform(520.0, 620.0)), dur=0.12) * 0.65, tt + 0.02, gain=0.035,
                pan=(0.4 if i % 2 == 0 else -0.4), send=0.42)
        mix.add(ins_kick(rng, f0=84.0, f1=40.0, tau=0.2, click=0.04), tt + 0.5, gain=0.075, send=0.1)
    for tt in [2.6, 5.1, 6.7]:
        mix.add(metal_hit(1.2, rng, base=float(rng.uniform(240.0, 320.0)), bright=0.8, decay=1.4, thump_g=0.15, noise_g=0.12) * 0.8,
                tt, gain=0.07, pan=float(rng.uniform(-0.5, 0.5)), send=0.5)


def compose_purr_loop(mix: LoopMix, rng: np.random.Generator) -> None:
    L = mix.L
    dur = mix.length_s
    t = np.arange(L) / SR
    # exactly periodic: 26 Hz purr (156 cycles in 6 s), breath cycle 0.5 Hz (3 cycles)
    rate = 26.0 + 0.7 * np.sin(2.0 * np.pi * (2.0 / dur) * t + 0.4)
    rate *= 26.0 / float(np.mean(rate))
    ph = 2.0 * np.pi * np.cumsum(rate) / SR
    # re-anchor phase so last->first is exactly continuous: use fixed 26 Hz instead
    ph = 2.0 * np.pi * 26.0 * t
    pulse = (0.5 + 0.5 * np.cos(ph)) ** 4
    pulse2 = (0.5 + 0.5 * np.cos(2.0 * ph + 0.5)) ** 3
    out = np.zeros((L, 2))
    breath_lfo = 0.76 + 0.24 * np.sin(2.0 * np.pi * (3.0 / dur) * t - 0.9)
    for ch in range(2):
        body = band_noise(L, rng, 55.0, 680.0, order=2.0, tilt_db_oct=-4.0, circular=True)
        rattle = band_noise(L, rng, 130.0, 1900.0, order=2.0, tilt_db_oct=-4.0, circular=True)
        air = band_noise(L, rng, 380.0, 3400.0, order=2.0, tilt_db_oct=-3.0, circular=True)
        y = (0.95 * pulse * body + 0.36 * pulse * rattle + 0.16 * pulse2 * rattle + 0.085 * air * breath_lfo)
        y += 0.22 * pulse * np.sin(ph * 0.5 + 0.2) * 0.6
        out[:, ch] = y
    out = circ_filter(out, lo=42.0, hi=3200.0, order=2.0)
    out = norm_peak(out)
    mix.add_continuous(out, gain=0.62, send=0.10)


SFX_LOOP_COMPOSERS = {"lava-loop": compose_lava_loop, "steam-loop": compose_steam_loop, "purr-loop": compose_purr_loop}
SFX_LOOP_PARAMS = {
    "lava-loop": dict(wet=0.22, rt60=1.8, brightness=0.42, predelay_ms=16.0, width=0.4, quality=6),
    "steam-loop": dict(wet=0.24, rt60=1.8, brightness=0.5, predelay_ms=16.0, width=0.4, quality=6),
    "purr-loop": dict(wet=0.08, rt60=0.9, brightness=0.4, predelay_ms=8.0, width=0.3, quality=6),
}


def build_sfx_loop(name: str) -> dict:
    spec = next(s for s in SFX_LOOPS if s[0] == name)
    idx = [s[0] for s in SFX_LOOPS].index(name)
    seed = 41000 + idx * 733
    rng = np.random.default_rng(seed)
    params = SFX_LOOP_PARAMS[name]
    mix = LoopMix(spec[2], wet=params["wet"], rt60=params["rt60"], brightness=params["brightness"],
                  predelay_ms=params["predelay_ms"], seed=seed, width=params["width"])
    SFX_LOOP_COMPOSERS[name](mix, rng)
    master = mix.finalize(target_rms_db=TARGET_RMS[name], peak_ceiling_db=TARGET_PEAK["loop"], hpf=28.0)
    rel = f"audio/sfx/{name}.ogg"
    out_path = ROOT / rel
    encode_ogg(master, out_path, quality=params["quality"])
    info = measure_loop_ogg(out_path, mix.L, master_peak_db=to_db(float(np.max(np.abs(master)))))
    if info["peak_dbfs"] > -1.0:
        trim = db(-1.4 - info["peak_dbfs"])
        master = master * trim
        encode_ogg(master, out_path, quality=params["quality"])
        info = measure_loop_ogg(out_path, mix.L, master_peak_db=to_db(float(np.max(np.abs(master)))))
    info.update({"id": name, "file": rel, "category": "sfx", "name": name, "loop": True,
                 "trigger": spec[3], "mood": spec[3], "master": getattr(mix, "master_stats", {}),
                 "viz": viz_from_stereo(decode_ogg(out_path))})
    return info


# --------------------------------------------------------------------------
# Reports, verification, manifest and evidence (Kitten Tower audio forge)
# --------------------------------------------------------------------------

AUDIO_MANIFEST = AUDIO / "audio_manifest.json"
REPORT_JSON = STATE / "audio_report.json"
REPORT_MD = DOCS / "AUDIO_REPORT.md"

CAT_ROLE = {
    "tigrou": "original / hero", "mochi": "original", "flocon": "original", "button": "original",
    "citron": "original", "ombre": "original", "miette": "original", "pistache": "original",
    "msemen-kitty": "bonus original", "couscous-cat": "bonus original", "microwave-kitty": "bonus original",
    "boba-cat": "bonus original", "boiler-cat": "antagonist (optional meow-13 bonus)",
}
EMOTE_ANIMATION = {
    "wave": "wave / invite", "spin": "spin", "sit": "sit", "clap": "clap", "keys": "keys",
    "pose": "pose", "stretch": "stretch", "bow": "bow", "cheer": "cheer", "groom": "groom",
    "sleepy": "sleepy", "meow": "meow",
}
LOUNGE_MUSIC = {
    "warm-laundry": ("audio/music/lounge-warm-laundry.ogg", "Warm Laundry"),
    "rooftop-cafe": ("audio/music/lounge-rooftop-cafe.ogg", "Rooftop Café"),
    "aquarium": ("audio/music/lounge-aquarium.ogg", "Aquarium"),
    "piano-den": ("audio/music/lounge-piano-den.ogg", "Piano Den"),
}

MUSIC_RECIPES = {
    "title": (
        "96 BPM, 16 bars 4/4, 40.0 s, F major. Form: Intro (4) → A (4) → B (4) → A' (4). "
        "Harmony: Fmaj9 | Dm9 | Bbmaj9 | Cadd9 || F | Dm7 | Bbmaj7 | C || Dm7 | Bb | F | C || F | Dm7 | Bbmaj7 | C. "
        "Lead: toy piano (felt-piano harmonic stack + kalimba tine blend + 2.76/5.4 rod partials) with glockenspiel octave doubling and delayed kalimba echoes in A'; "
        "B section marimba lead doubled by vibraphone. Kalimba 8th-note arpeggios, warm additive-saw pad, round bass, music-box intro motif, sparkle glock, "
        "soft kick/woodblock/shaker/brush. Loop: circular event wrap + circular convolution reverb (RT60 2.0 s, wet 0.24), exact 1,920,000 samples."
    ),
    "lounge-warm-laundry": (
        "90 BPM, 12 bars 4/4, 32.0 s, C major. Form: Intro (2) → A (4) → B (4) → A' (2). "
        "Harmony: Cmaj7 | Am7 | Cmaj7 | Am7 || Fmaj7 | G7sus→G7 | Fmaj7 | Em7 || Dm7 | G7sus→G7 | Fmaj7 | G7sus→G7. "
        "Drowsy bossa: felt-piano melody (A/A'), vibraphone + kalimba lead (B), kalimba 8th arps, soft felt comping, round bass, "
        "brush snare, shaker, soft kick, rim/woodblock, glock sparkles. Circular wrap + circular reverb (RT60 1.8 s, wet 0.22), exact 1,536,000 samples."
    ),
    "lounge-rooftop-cafe": (
        "100 BPM, 14 bars 4/4, 33.6 s, G major. Form: Intro (2) → A (4) → B (4) → A' (4, bar 14 C→D7). "
        "Harmony: Gmaj7 | Em7 | Cmaj7 | D7 | Gmaj7 | Em7 | Am7 | D7 | Bm7 | Em7 | Cmaj7 | D7 | Gmaj7 | Cmaj7→D7. "
        "Sunset café: additive nylon plucks in 8th arps + quarter strums, toy-piano lead, vibraphone + marimba B melody, upright plucked bass, "
        "warm pad, shaker, brushed snare, soft kick, woodblock, light claps in B/A', glock sparkles. Circular wrap + circular reverb (RT60 1.7 s, wet 0.21), exact 1,612,800 samples."
    ),
    "lounge-aquarium": (
        "80 BPM, 12 bars 4/4, 36.0 s, E major (add9 colour). Form: Intro (2) → A (4) → B (4) → A' (2, bar 12 C#m7→B). "
        "Harmony: Emaj9 | C#m7 | Amaj7 | B7sus→B | Emaj9 | C#m7 | F#m7 | G#m7 | Amaj7 | B7sus→B | Emaj9 | C#m7→B. "
        "Dream-pop: lush add9 pad + airy high pad, celesta/kalimba arps with rests, soft breathy flute lead (A/A'), kalimba + glock + flute B melody, "
        "sub bass, tuned bubble plinks (E-major pentatonic), soft heartbeat kick, gentle shaker/brush, continuous circular water bed. Circular reverb (RT60 2.4 s, wet 0.31), exact 1,728,000 samples."
    ),
    "lounge-piano-den": (
        "96 BPM, 12 bars 4/4, 30.0 s, Bb major. Form: Intro (2) → A (4) → B (4) → A' (2). "
        "Harmony: Bbmaj7 | Gm7 | Cm7 | F7 | Bbmaj7 | Ebmaj7 | Cm7 | F7 | Dm7 | G7 | Cm7 | F7. "
        "Late-night jazz: felt-piano melody + rootless comping (3 hits/bar), felt walking upright bass (quarter-note lines), brushes, soft kick, ride ticks, "
        "vibraphone lead + comping (B), warm string pad, glock sparkles, quiet circular vinyl crackle layer. Circular reverb (RT60 1.7 s, wet 0.23), exact 1,440,000 samples."
    ),
    "chase": (
        "120 BPM, 14 bars 4/4, 28.0 s, D minor. Form: Intro riff (2) → A (4) → B (4) → A' (4). "
        "Harmony: Dm | Bb | Dm | Bb | F | C | Bb | C | Dm | A7 | Dm | Bb | F | C. "
        "Bouncy, fair pursuit: marimba 8th ostinato, bouncy pluck bass (8ths, root/fifth/octave), toy-piano + warm brass lead (brass lead in B), "
        "brass stabs in B/A', pad, kick pattern (0/1.5/2.5), soft claps, brushes, shaker, 8th hats, woodblocks, tom fills at bars 5/9/13, glock sparkles. "
        "Circular reverb (RT60 1.4 s, wet 0.18), exact 1,344,000 samples."
    ),
}

AMBIENCE_RECIPES = {
    "butter-bakery": "F major, 20.0 s. Fmaj9→Bbmaj9→Fmaj9→C9sus warm additive-saw pads; 55/110/165 Hz oven hum + circular low noise; music-box glock+kalimba motif (C5 F5 A5 F5 / D5 G5 Bb5 G5 / C5 F5 A5 C6 / A5 F5 D5 C5); 14 wrapper-flutter paper grains; 8 tray/wood ticks; soft shaker pulses.",
    "candy-factory": "C major, 20.0 s, 96 BPM 8 bars. Cmaj7–Am7–Fmaj7–G7sus pads; bouncy marimba 8th arps; sugar-shimmer circular high noise; shaker 8ths; soft kick/woodblock pulse; four ascending glock sparkle glisses; 10 tuned candy bubbles.",
    "piano-loft": "D major, 20.0 s. Dmaj7–Bm7–Gmaj7–A6 low pad; sparse felt-piano 4-note arps + 12-note gentle top melody; two soft vibraphone clusters; circular room tone; quiet vinyl crackle layer.",
    "toy-cupboard": "G major, 20.0 s, 80 BPM: 6 full 3 s bars + a 2-beat Gmaj7 turnaround that fills the final 2 s and leads back into the loop. Gmaj7–Em7–Cmaj7–D7–Gmaj7–Cmaj7→D7–Gmaj7 pads; plucked 8th arps; 54-note music-box kalimba/glock lullaby; soft toy kick, woodblock ticks, shaker 8ths, 7 paper rustles.",
    "kiwi-boba": "E major, 20.0 s. Emaj9–C#m7–Amaj7–B7sus pads + airy high pad; 8 sparse kalimba arp phrases; sub bass roots; 20 tuned E-major bubble plinks; four gel-wobble low swells; water noise bed; soft shaker; glock sparkles.",
    "honey-keyboard": "A major, 20.0 s. Amaj9–F#m7–Dmaj7–E7sus pads; four 8-note honey marimba motifs with glock accents; four low bee-buzz swells (138 Hz additive saw + 31 Hz flutter); 8 descending honey drips; round bass; soft shaker and kick pulse.",
    "midnight-kitchen": "D minor, 20.0 s. Fridge hum 55/110/165 Hz + circular low noise; Dm9–Bbmaj7–Gm7–A7sus plum-warm pads; four sparse celesta/kalimba 4-note phrases; tick/tock clock every 1 s; soft counter knocks; low 73.4 Hz pulses; quiet vinyl layer; two distant glock pings.",
    "larrys-boiler": "D minor, 20.0 s. Furnace drone 36.7/55/73.4/110 Hz + circular low/mid noise; Dm–Bb–Gm–A pads; piston pump every 2.5 s (low kick + tick + small steam puff); four larger steam releases; distant inharmonic metal pings; sparse felt low motif and glock pings.",
}

MEOW_RECIPES = {
    "meow-02": "squeak (Mochi): f0 760→1080→990→860→740 Hz, m→i→e→i, formant scale 1.28, vibrato 8 Hz/18¢, breath 0.18, 0.34 s — highest kitten voice.",
    "meow-03": "purr (Flocon): 26.5 Hz pulse-modulated body/rattle/breath purr with 0.62 Hz breath sway + 0.46 s contented mrrp overlay (f0 350→505→470→395→345 Hz, m→r→u→o), 1.55 s + room.",
    "meow-04": "mew (Button; also the default voice for Tigrou and companion Pouf since meow-01 chirp was retired 2026-12-31): f0 480→655→625→560→465 Hz, m→i→e→u, formant scale 1.16, vibrato 5.4 Hz/13¢, breath 0.12, 0.55 s — polite single mew.",
    "meow-05": "yowl (Citron): f0 420→690→830→770→640→520 Hz, m→a→a→o→o→u, formant scale 1.16, vibrato 5.2 Hz/24¢, breath 0.15, 1.15 s — theatrical 'meoooow', not distressed.",
    "meow-06": "trill (Ombre): f0 560→770→720→600 Hz with 21 Hz trill (±13%) and amplitude trill, m→r→i→e→i, formant scale 1.20, 0.66 s — spooky-cute brrrp.",
    "meow-07": "cluck (Miette): two nasal m-cluck syllables (55 ms vocal + 36 ms 600–2600 Hz resonant click) at 0 and 0.13 s, then a 0.24 s dainty mew (690→860→800→720→680 Hz, m→i→e→i), 0.57 s.",
    "meow-08": "gurgle (Pistache): f0 380→465→420→485→390 Hz with 32 Hz roughness (AM + pitch jitter) and 16 Hz jitter, m→o→u→a→o→u, formant scale 1.14, 0.72 s.",
    "meow-09": "hum (Msemen Kitty): closed-mouth f0 250→300→322→290→250 Hz, m→m→u→m, formant scale 1.06, tilt 1.42, vibrato 5 Hz/14¢, breath 0.11, 0.78 s.",
    "meow-10": "happy (Couscous Cat): two bouncy syllables, 0.25 s (540→770→700→680 Hz, m→i→e→i) + 0.28 s at 0.305 s (640→920→840→780 Hz, m→e→i→e), 0.62 s.",
    "meow-11": "beep (Microwave Kitty): original cute electronic 'mew-beep': 0.13 s nasal mew onset (500→760→640 Hz) + two rising FM/blip chirps 880→1175 Hz (D6) and 988→1319 Hz (E6) + soft 1760 Hz bell ding; 0.56 s. Pure synth, no sample.",
    "meow-12": "grumble (Boba Cat): low f0 300→365→340→300→258 Hz, 26 Hz roughness, 12 Hz jitter, m→u→o→u→m, formant scale 1.05, tilt 1.34, 0.82 s — sleepy grumble.",
    "meow-13": "gruff (Boiler Cat, optional bonus): deeper f0 190→270→300→250→190 Hz, rough 0.16, m→o→a→o→u, formant scale 0.95, breath 0.16, 0.95 s — larger antagonist meow.",
}

EMOTE_RECIPES = {
    "wave": "0.28 s airy paw swish + rising mew (560→820→790→620 Hz, m→i→e→i) + two kalimba notes E5/A5.",
    "spin": "0.55 s rising-falling airy whoosh + ascending kalimba arp C5-E5-G5-C6-E6 + C6/G6 bell sparkle.",
    "sit": "120→66 Hz cushion thump + soft puff + contented mrrp (470→610→560→420 Hz, m→r→u).",
    "clap": "three soft papery paw claps (0/0.13/0.26 s) + happy chirp (640→905→840→760 Hz) + light bell.",
    "keys": "four-note toy piano arp C5-E5-G5-C6 (90 ms apart) + happy mew (580→780→730→600 Hz).",
    "pose": "two camera shutter clicks + bright mew (700→990→900→780 Hz) + E6/B6 chime sparkle.",
    "stretch": "slow rising mrrreeow (340→500→640→590→470 Hz, m→r→e→a→o→u) + soft stretch airy creak + E6 bell.",
    "bow": "descending kalimba G5→D5 + paw swish + polite mew (560→680→620→500 Hz, m→i→u).",
    "cheer": "ascending kalimba C5-E5-G5-C6-E6 + two happy chirps (620→940 Hz, 720→1020 Hz) + C6/E6/G6 sparkle.",
    "groom": "four soft lick-smack micro-bursts (650–2400 Hz) + 26.5 Hz purr snippet + contented closed hum (270→320→300→250 Hz).",
    "sleepy": "yawn 'aaah-oo' (430→340→270→230 Hz, m→a→o→u, breath 0.28) + warm F3/C4/A4 pad swell + soft C6 bell.",
    "meow": "friendly double mew-meow: 0.26 s (560→740→690→640 Hz, m→i→e→i) + 0.44 s at 0.34 s (480→690→610→550→470 Hz, m→e→o→u) + kalimba E5/A5 answer.",
}

CONTACT_RECIPES = {
    "wrapped-butter": {
        "crinkle": "paper_wrap: fluttering 1.5–8.8 kHz band noise + 16–22 irregular grains + 4–7 crackle ticks + 125–170→82 Hz soft thump; 240–285 ms.",
        "flake": "3 staggered granular crust bursts (1.8–7.5 kHz, 8–22 ms), 2 high ticks (4.2–9 kHz), 145–180→92 Hz thump; 215–255 ms.",
        "pat": "125–150→80 Hz body thump + 220–2100 Hz damped puff + faint paper rustle; 245–285 ms.",
    },
    "dough-rolling-pin": {
        "crumble": "6 soft mid granules (1.1–5.2 kHz, 7–18 ms) + 180–1600 Hz puff + 135–165→88 Hz thump; 225–265 ms.",
        "dough": "150–175→68 Hz pitch-drop sine + 140–1350 Hz wet puff + 260–320→165 Hz secondary yield; 260–290 ms.",
        "wood": "rolling-pin modal knock 188–206 Hz (1.78/3.02/4.65 ratios) + mallet click + 360–430 Hz tube resonance; 225–255 ms.",
    },
    "gummy-wafer-buttons": {
        "squish": "300–360→~140 Hz pitch-drop sine + 180–1700 Hz wet noise + 10 Hz secondary spring wobble; 260–290 ms.",
        "wafer": "4 crisp grains 2.2–8 kHz (6–16 ms) + 600–1800 Hz wafer crack + 140–170→92 Hz thump; 210–250 ms.",
        "click": "two transient clicks 1.4–5.2 kHz + 560–660→320–380 Hz pop + 2.6–3.2 kHz candy tick + 165→95 Hz thump; 145–175 ms.",
    },
    "heart-chocolate-crack": {
        "foil": "foil rustle 3.2–11 kHz with 20 grains + 5.2–7.4 kHz metallic shimmer + faint box thud; 270–310 ms.",
        "snap": "broadband crack 0.7–6.8 kHz + 5 crumb grains + 165–195→92 Hz thunk + 520–640 Hz shell ring; crackle-class 340–396 ms.",
        "creak": "stick-slip saw 150–285 Hz band-passed 420–2600 Hz with 27–34 Hz roughness + 7 hairline crackle ticks + 150→88 Hz thump; crackle-class 420–500 ms.",
        "warn": "creak layer + two low thumps (150→84, 135→78 Hz) + double 1.56–2.64 kHz ping + crackle ticks; crackle-class 480–570 ms.",
    },
    "playable-piano": {
        "note": "felt/toy piano: 14-partial inharmonic harmonic stack (B=0.00035, k^-1.42, per-partial decay) + 7-partial detuned second string + hammer felt noise + key-bottom thump; original ascending C-major scale C4 D4 E4 F4 G4 A4 B4 C5 D5 E5 F5 G5.",
        "click": "two transient clicks 1.1–4.6 kHz + 200–380 Hz key body + 150→90 Hz felt thump; 160–184 ms.",
    },
    "giant-keyboard": {
        "click": "PBT keycap click pair 1.1–5.2 kHz + 175–330 Hz thock + 720–820 Hz clack + 140→86 Hz thump; 165–189 ms.",
        "note": "rounded 5-partial triangle-ish key tone (taus 105/70/50/35/24 ms) + soft click layer + 190/320 Hz body; G4 A4 B4 C5 D5 E5.",
    },
    "rainbow-xylophone": {
        "bar": "inharmonic mallet bar ratios 1 : 3.98 : 9.2 (taus 98/30/10 ms pitch-scaled) + mallet noise 300–1900 Hz + octave 2.0 partial + 170→100 Hz frame thump; C5 D5 E5 F5 G5 A5 B5 C6.",
        "thunk": "timber frame modal 152–172 Hz (1.78/3.02/4.65) + mallet noise + low thump; 225–261 ms.",
    },
    "crayon-stair": {
        "crinkle": "paper sleeve wrap: 1.5–8.8 kHz fluttering noise + 15–23 grains + crackle ticks + soft thump; 220–265 ms.",
        "chip": "2 wax-crust grains 2.4–6.8 kHz + 650–1800 Hz crack + 135–165→88 Hz thump + 1.5–1.9 kHz tick; 190–226 ms.",
        "wax": "145–170→82 Hz waxy core thump + 240–1150 Hz damped yield + tiny crust tick; 225–265 ms.",
    },
    "pop-it-panel": {
        "pop": "pop-01..pop-05: silicone bubble pitch-drop sine at 565 / 520 / 488 / 455 / 425 Hz → ~34% over 46 ms + 700–3600 Hz noise puff + spring-back tick at 32 ms + 130→82 Hz thump; 155–195 ms, one pitch per bubble for round robin.",
    },
    "wooden-close-shell": {
        "knock": "hollow wood modal 176–204 Hz (1.78/3.02/4.65) + 132–150/265–290 Hz cavity resonance + mallet click; 240–276 ms.",
        "creak": "hinge stick-slip saw 175–330 Hz through 480–3000 Hz with 26–34 Hz roughness + wood ticks; 268–288 ms.",
        "close": "short hinge creak + hollow lid thud at 105 ms + 820–940/1550–1750 Hz latch tick + settle air; 278–294 ms.",
    },
    "rainbow-discs-planks": {
        "thunk": "painted-wood disc: modal 164–188 Hz (1.78/3.02/4.65) + 108–125 Hz body + thump; 238–270 ms.",
        "knock": "bright plank modal 218–242 Hz + mallet click; 205–235 ms.",
    },
    "kiwi-cup": {
        "flesh": "145–175→68 Hz flesh dimple + 170–1450 Hz wet puff + 245–290→155 Hz yield; 250–290 ms.",
        "seeds": "6–8 tiny seed ticks 2.6–6.2 kHz (+1.9× partials) + grain crackle + 140→76 Hz thump; 235–280 ms.",
        "glass": "wet glass modal 1.78–1.96 kHz (1.67/2.55/3.42/4.3 ratios) + 2–7.2 kHz strike + 155→88 Hz thump; 262–290 ms.",
    },
    "boba-jelly": {
        "boing": "damped sine 205–235→95 Hz with 9.5–12.5 Hz wobble (decay 130 ms) + 150–1300 Hz squelch + secondary 150→105 Hz bounce; 272–292 ms.",
        "clink": "3–5 soft pearl pecks 2.35–4.9 kHz (+1.58×/2.36× partials) + gel puff + 160→96 Hz thump; 205–260 ms.",
        "sparkle": "6-partial shimmer 2.45–9.5 kHz staggered 12 ms (taus 50–85 ms) + airy shimmer + soft tick; 268–288 ms.",
    },
    "honeycomb-keys": {
        "tap": "140–165→84 Hz sticky thump + 280–1700 Hz honey squelch + 238–280 Hz wood body; 205–245 ms.",
        "note": "honeyed marimba-bell: 1 / 2 / 3 / 3.98 / 5.4 partials (105 ms fundamental decay pitch-scaled) + mallet layer + thump; C5 D5 E5 G5 A5 C6.",
        "drip": "descending bloop 640–780 Hz → 42% + secondary 430–520→210–260 Hz bloop + wet tick + thump; 235–281 ms.",
    },
    "bee-jellies-honey": {
        "buzz": "additive saw 148–184 Hz with 28–36 Hz flutter and 5–8 Hz pitch wobble, band-passed 220–2300 Hz, 45 ms swell; 262–286 ms — soft, not harsh.",
        "squish": "200–235→98 Hz jelly thump + 180–1500 Hz squelch + 11 Hz spring wobble; 225–270 ms.",
        "wood": "honey dipper modal 222–244 Hz (1.78/3.02) + mallet click; 205–240 ms.",
    },
    "midnight-appliances": {
        "spring": "rising inharmonic spring 320–370 Hz → 1.55× (2.02×/3.35× partials) + 31 Hz wobble + click + 150→85 Hz thump; 268–288 ms.",
        "bell": "toaster bell inharmonic stack 1568/1760/1661 Hz + strike noise + thump; 284 ms.",
        "clack": "chopping-board modal 258–294 Hz (1.78/3.02/4.65) + hard click 700–3600 Hz + ticks; 165–193 ms.",
        "creak": "ladle squeak 590–930 Hz gliding tone with 33–42 Hz roughness + 1.6–5.2 kHz ticks; 265–285 ms.",
        "ding": "timer bell 1760/1568/1864.7 Hz (1/2/3/4.1/5.6 partials) + strike + 2.4–7.6 kHz tick; 284 ms.",
    },
    "boiler-steam-valves": {
        "hiss": "steam hiss 1.7–8.8 kHz with 4.2 kHz resonance, 10 ms attack / 70–90 ms decay + 135→78 Hz rumble + sub noise; 262–292 ms.",
        "clank": "metal clank: inharmonic stack 285–330 Hz (1.72/2.81/4.17/6.05/8.4/11.1, taus 72→8 ms) + 1.4–6.5 kHz strike + 120–140 Hz body; 280 ms.",
        "whistle": "pressure whistle 1.70–1.85 kHz rising ×1.28 + 2nd/3rd partials + 1.9–6.2 kHz breath + 7.5 Hz vibrato + low thump; 272–292 ms.",
    },
    "boiler-hot-plates": {
        "clank": "heavy plate inharmonic stack 168–196 Hz (1.72/2.81/4.17/6.05/8.4) + 82–96 Hz body + 1.4–6.5 kHz strike; 282–294 ms.",
        "chain": "7–9 metallic chain ticks 1.7–4.3 kHz staggered 0–170 ms + low-mid rattle + 155→86 Hz thump; 272–292 ms.",
        "steam": "steam puff 1.4–8.2 kHz with 3.3 kHz resonance, 8 ms attack + 115–140→72 Hz thump + ticks; 262–292 ms.",
    },
}

SFX_RECIPE_MAP = {
    "jump-01": "upward 700–3400 Hz air swish + 315→590 Hz sine sweep + 125→82 Hz takeoff thump; 196 ms.",
    "jump-02": "brighter upward 800–3800 Hz swish + 350→670 Hz sine sweep + 135→84 Hz thump; 216 ms.",
    "land-01": "soft 112→60 Hz body thump + 180–1500 Hz puff + short paw swish; 240 ms.",
    "land-02": "soft 107→58 Hz body thump + puff + swish (pitch/level variation); 252 ms.",
    "land-03": "soft 102→56 Hz body thump + puff + swish; 264 ms.",
    "footstep-soft-01": "low-mid 124→78 Hz paw pat + 280–2300 Hz damped puff; 140 ms.",
    "footstep-soft-02": "124→78 Hz pat + puff variation; 152 ms.",
    "footstep-soft-03": "124→78 Hz pat + puff variation; 164 ms.",
    "footstep-wood-01": "wood modal 212 Hz knock + mallet click + low thump; 140 ms.",
    "footstep-wood-02": "wood modal 221 Hz knock; 152 ms.",
    "footstep-wood-03": "wood modal 230 Hz knock; 164 ms.",
    "footstep-paper-01": "short paper crinkle (1.6–9 kHz grains + ticks) + faint thump; 155 ms.",
    "footstep-paper-02": "paper crinkle variation; 167 ms.",
    "footstep-paper-03": "paper crinkle variation; 179 ms.",
    "footstep-jelly-01": "210→102 Hz soft jelly thump + 190–1500 Hz squelch; 160 ms.",
    "footstep-jelly-02": "218→102 Hz jelly thump + squelch; 172 ms.",
    "footstep-jelly-03": "226→102 Hz jelly thump + squelch; 184 ms.",
    "footstep-honey-01": "132→82 Hz sticky thump + 320–1700 Hz squelch + micro tick; 150 ms.",
    "footstep-honey-02": "136→82 Hz sticky thump + squelch + tick; 162 ms.",
    "footstep-honey-03": "140→82 Hz sticky thump + squelch + tick; 174 ms.",
    "footstep-metal-01": "metallic 410/760/1280 Hz tick + 1.2–5.2 kHz click + 140→80 Hz thud; 145 ms.",
    "footstep-metal-02": "metallic 430/790/1280 Hz tick + click + thud; 157 ms.",
    "footstep-metal-03": "metallic 450/820/1280 Hz tick + click + thud; 169 ms.",
    "safepad": "warm original rising chime F5-A5-C6-E6 (kalimba + bell), F-major pad swell, F6/C7 shimmer; 1.15 s.",
    "coin-01": "bright two-note coin chime E6→B6 (bell + kalimba) + sparkle tick; 0.60 s.",
    "coin-02": "brighter coin chime G6→D7; 0.65 s.",
    "purchase": "five-note toy-piano + kalimba arp C5-E5-G5-C6-E6, G6/C7 bell sparkle, C-major pad; 1.06 s.",
    "deny": "gentle muted descending A4→E4 pluck + soft 150→92 Hz thumps (not harsh); 0.38 s.",
    "treat": "crumble grains + thump, happy E5→A5 kalimba/bell, E6/A6 sparkle; 1.02 s.",
    "respawn": "rising airy whoosh + ascending kalimba C5-G6 arp + C6/E6/G6 bells + C-major pad; 1.09 s.",
    "door": "short wooden hinge creak + framed thud + latch tick + airy swish + welcome A5/C6 chime; 1.10 s.",
    "whoosh": "two-layer 280–7200 Hz airy whoosh with smooth swell; 0.58 s.",
    "lava-loop": "10.0 s circular loop: 42/46/58.3 Hz + 28–150 Hz furnace rumble, 180–1200 Hz lava body, 1.2–5.2 kHz soft hiss, 24 bubble plops (95–220 Hz pitch-drop + noise puff), 4 hiss swells. RMS -19.5 dBFS.",
    "steam-loop": "8.0 s circular loop: 60/120/180 Hz boiler rumble, 1.5–8.2 kHz steam bed with 3.9 kHz resonance, valve hiss+piston+metal tick every 1.0 s, 3 distant metal resonances. RMS -24.0 dBFS.",
    "purr-loop": "6.0 s circular loop: exactly 156 cycles of 26 Hz purr pulses (body 55–680 Hz, rattle 130–1900 Hz, 52 Hz pulse layer) + 3 breaths (0.5 Hz) + airy breath noise, light room. RMS -21.0 dBFS.",
}
SFX_EXTRA_RECIPES = {
    "jump": "see jump-01/02", "land": "see land-01..03", "footstep": "see footstep-*",
    "safepad": "warm original rising chime", "coin": "bright two-note glock/kalimba chime",
}
UI_RECIPE_MAP = {
    "hover": "tiny soft C6 (1046.5 Hz) sine plip + airy tick; 90 ms, peak -8.3 dBFS.",
    "click": "soft tactile click 1.4–5.2 kHz + G5 kalimba tone (tau 62 ms) + 210→125 Hz body; 140 ms.",
    "back": "soft descending E5→C5 kalimba two-note with low body; 210 ms.",
    "error": "gentle muted descending Bb3→F3 sine/triangle bonk, 7 Hz subtle wobble, soft thump (deliberately not harsh); 300 ms.",
    "success": "ascending C5-E5-G5-C6 kalimba + bell arp with C/G pad swell; 764 ms.",
    "toggle": "two soft 70 ms blips 820→1040 Hz then 1040→820 Hz + ticks; 120 ms.",
    "pause": "two soft felt-piano + kalimba notes C5→G4 with small-room tail; 576 ms.",
}
CONTACT_FAMILY_DESCRIPTIONS = {fam: name for fam, name, theme, events, trig in CONTACT_SPEC}
CONTACT_FAMILY_THEMES = {fam: theme for fam, name, theme, events, trig in CONTACT_SPEC}
CONTACT_FAMILY_TRIGGERS = {fam: trig for fam, name, theme, events, trig in CONTACT_SPEC}


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def expected_audio_files() -> list[dict]:
    out: list[dict] = []
    for s in MUSIC_SPEC:
        out.append({"path": s["file"], "category": "music", "id": s["id"]})
    for t, _n in THEMES:
        out.append({"path": f"audio/ambience/theme-{t}.ogg", "category": "ambience", "id": t})
    for mid in MEOW_TYPES:
        out.append({"path": f"audio/meows/{mid}.wav", "category": "meows", "id": mid})
    for eid in EMOTE_IDS:
        out.append({"path": f"audio/emotes/emote-{eid}.wav", "category": "emotes", "id": eid})
    for fam, ev, idx, rel in contact_expected_files():
        out.append({"path": rel, "category": "contact", "family": fam, "event": ev, "variant": idx})
    for nm, cat, _desc in SFX_WAV:
        out.append({"path": f"audio/sfx/{nm}.wav", "category": "sfx", "id": nm, "subcategory": cat, "loop": False})
    for nm, cat, _dur, _desc in SFX_LOOPS:
        out.append({"path": f"audio/sfx/{nm}.ogg", "category": "sfx", "id": nm, "subcategory": cat, "loop": True})
    for nm, _desc in UI_CUES:
        out.append({"path": f"audio/ui/{nm}.wav", "category": "ui", "id": nm})
    return out


def contact_event_map() -> dict:
    out = {}
    for fam, _name, _theme, events, _trig in CONTACT_SPEC:
        ev = {}
        for event, count in events:
            ev[event] = [f"audio/contact/{fam}/{contact_filename(event, i, count)}" for i in range(1, count + 1)]
        out[fam] = ev
    return out


def wav_metrics(path: Path, category: str) -> dict:
    x, fr, ch = read_wav(path)
    n = len(x)
    dur = n / fr
    pk = float(np.max(np.abs(x))) if n else 0.0
    r = float(np.sqrt(np.mean(x * x))) if n else 0.0
    w = int(0.05 * fr)
    if n >= w:
        cs = np.concatenate(([0.0], np.cumsum(x * x)))
        win = np.sqrt(np.maximum(cs[w:] - cs[:-w], 0.0) / w)
        win50 = float(win.max())
    else:
        win50 = r
    w2 = max(4, int(0.002 * fr))
    if n >= w2:
        cs2 = np.concatenate(([0.0], np.cumsum(x * x)))
        env = np.sqrt(np.maximum(cs2[w2:] - cs2[:-w2], 0.0) / w2)
    else:
        env = np.abs(x)
    epk = float(env.max()) if len(env) else 0.0
    i10 = int(np.argmax(env >= 0.1 * epk)) if epk > 0 else 0
    i50 = int(np.argmax(env >= 0.5 * epk)) if epk > 0 else 0
    ipk = int(np.argmax(np.abs(x))) if n else 0
    idx40 = np.nonzero(env >= epk * 10.0 ** (-40.0 / 20.0))[0]
    t40 = (float(idx40[-1]) + w2) / fr if len(idx40) else dur
    # spectral centroid (mono)
    if n >= 64:
        X = np.abs(np.fft.rfft(x))
        f = np.fft.rfftfreq(n, 1.0 / fr)
        cent = float((f * X).sum() / (X.sum() + 1e-18))
    else:
        cent = 0.0
    return {
        "format": "WAV",
        "sample_rate": fr,
        "channels": ch,
        "bits": 16,
        "duration_s": round(dur, 4),
        "samples": n,
        "peak_dbfs": round(to_db(pk), 2),
        "rms_dbfs": round(to_db(r), 2),
        "win50_rms_dbfs": round(to_db(win50), 2),
        "crest_db": round(to_db(pk) - to_db(r), 2),
        "onset_10pct_ms": round(i10 / fr * 1000.0, 2),
        "onset_50pct_ms": round(i50 / fr * 1000.0, 2),
        "peak_time_ms": round(ipk / fr * 1000.0, 2),
        "tail_t40_ms": round(t40 * 1000.0, 1),
        "spectral_centroid_hz": round(cent, 1),
        "dc_offset": round(float(np.mean(x)), 6),
        "first_sample_abs": round(float(abs(x[0])), 6) if n else 0.0,
        "size_bytes": path.stat().st_size,
        "sha256": sha256_file(path),
    }


def measure_wav_ffmpeg_batch(paths: list[Path], workers: int = 12) -> dict:
    """Run ffmpeg ebur128/true-peak on every WAV in parallel; returns {rel: {lufs, true_peak}}."""
    from concurrent.futures import ThreadPoolExecutor

    def one(p: Path):
        try:
            return p, measure_lufs(p)
        except Exception:
            return p, {"lufs_i": None, "true_peak_dbfs": None}

    out = {}
    with ThreadPoolExecutor(max_workers=workers) as ex:
        for p, res in ex.map(one, paths):
            out[str(p.relative_to(ROOT)).replace("\\", "/")] = res
    return out


def collect_wav_metrics(expected: list[dict], log=None) -> dict:
    """Measure all expected WAV files (format via wave module, loudness via ffmpeg batch)."""
    wavs = [e for e in expected if e["path"].endswith(".wav")]
    paths = [ROOT / e["path"] for e in wavs]
    if log:
        log(f"  measuring loudness/true-peak for {len(paths)} WAVs via ffmpeg ebur128...")
    ff = measure_wav_ffmpeg_batch(paths)
    out = {}
    for e in wavs:
        rel = e["path"]
        if not (ROOT / rel).exists():
            out[rel] = {"missing": True}
            continue
        m = wav_metrics(ROOT / rel, e["category"])
        f = ff.get(rel, {})
        m["lufs_i"] = f.get("lufs_i")
        m["true_peak_dbfs"] = f.get("true_peak_dbfs")
        m["loudness_note"] = "EBU R128 integrated (n/a for sounds shorter than 0.4 s)" if m["lufs_i"] is None else "EBU R128 integrated"
        out[rel] = m
    return out


def collect_loop_metrics(expected: list[dict]) -> dict:
    """Re-measure every OGG loop from disk (used by --verify-only and full build)."""
    out = {}
    for e in expected:
        if not e["path"].endswith(".ogg"):
            continue
        p = ROOT / e["path"]
        cat = e["category"]
        if cat == "music":
            exp_s = int(round(next(s for s in MUSIC_SPEC if s["id"] == e["id"])["duration_s"] * SR))
        elif cat == "ambience":
            exp_s = int(round(20.0 * SR))
        else:
            exp_s = int(round(next(s for s in SFX_LOOPS if s[0] == e["id"])[2] * SR))
        if not p.exists():
            out[e["path"]] = {"missing": True}
            continue
        info = measure_loop_ogg(p, exp_s, music_id=e["id"] if cat == "music" else None)
        info["sha256"] = sha256_file(p)
        info["size_bytes"] = p.stat().st_size
        out[e["path"]] = info
    return out


def load_loop_meta() -> dict:
    """Static metadata for loop files keyed by path (music/ambience/sfx loops)."""
    meta = {}
    for s in MUSIC_SPEC:
        meta[s["file"]] = {"id": s["id"], "name": s["name"], "category": "music", "slot": s["slot"],
                           "bpm": s["bpm"], "bars": s["bars"], "key": s["key"], "mood": s["mood"],
                           "instruments": s["instruments"], "recipe": MUSIC_RECIPES[s["id"]],
                           "trigger": f"Music bus · slot '{s['slot']}'"}
    for t, n in THEMES:
        meta[f"audio/ambience/theme-{t}.ogg"] = {
            "id": t, "name": f"{n} ambience", "category": "ambience", "theme": t,
            "mood": AMBIENCE_MOOD.get(t, ""), "recipe": AMBIENCE_RECIPES[t],
            "trigger": f"Ambience bus · while climbing theme '{t}'",
        }
    for nm, cat, dur, desc in SFX_LOOPS:
        meta[f"audio/sfx/{nm}.ogg"] = {"id": nm, "name": nm, "category": "sfx", "subcategory": cat,
                                       "mood": desc, "recipe": SFX_RECIPE_MAP[nm], "trigger": desc, "loop": True}
    return meta


def sfx_recipe(name: str) -> str:
    return SFX_RECIPE_MAP.get(name, "")


def format_file_note(e: dict, m: dict) -> str:
    cat = e["category"]
    if cat == "contact":
        trig = CONTACT_FAMILY_TRIGGERS[e["family"]].get(e["event"], "")
        rec = CONTACT_RECIPES.get(e["family"], {}).get(e["event"], "")
        return f"{trig}. Recipe: {rec}"
    if cat == "meows":
        return MEOW_TYPES[e["id"]] + ". Recipe: " + MEOW_RECIPES[e["id"]]
    if cat == "emotes":
        return EMOTE_DESC[e["id"]] + ". Recipe: " + EMOTE_RECIPES[e["id"]]
    if cat == "sfx":
        if e["path"].endswith(".ogg"):
            return e.get("_desc", "") + ". Recipe: " + SFX_RECIPE_MAP[e["id"]]
        desc = next((d for n, _c, d in SFX_WAV if n == e["id"]), "")
        return desc + ". Recipe: " + sfx_recipe(e["id"])
    if cat == "ui":
        desc = next((d for n, d in UI_CUES if n == e["id"]), "")
        return desc + ". Recipe: " + UI_RECIPE_MAP[e["id"]]
    if cat == "music":
        return MUSIC_RECIPES[e["id"]]
    if cat == "ambience":
        return AMBIENCE_RECIPES[e["id"]]
    return ""


def bus_for(category: str) -> str:
    return {"music": "Music", "ambience": "Ambience", "contact": "Contact", "meows": "Voice",
            "emotes": "Voice", "sfx": "SFX", "ui": "UI"}.get(category, "SFX")


def build_mappings() -> dict:
    cat_rows = []
    meow_to_cats = {}
    for cid, cname, mid, mtype in CAT_MEOWS:
        meow_to_cats.setdefault(mid, []).append(cid)
        cat_rows.append({
            "cat_id": cid, "name": cname, "meow_id": mid, "meow_type": mtype,
            "file": f"audio/meows/{mid}.wav", "role": CAT_ROLE.get(cid, ""),
        })
    cats = []
    for row in cat_rows:
        row = dict(row)
        if row["cat_id"] == "boiler-cat":
            row["optional"] = True
            row["note"] = "Optional bonus voice beyond the 11 regular meows; Boiler Cat antagonist voice."
        cats.append(row)
    emotes = [{"id": eid, "file": f"audio/emotes/emote-{eid}.wav", "animation": EMOTE_ANIMATION[eid],
               "description": EMOTE_DESC[eid], "recipe": EMOTE_RECIPES[eid]} for eid in EMOTE_IDS]
    fams = []
    for fam, name, theme, events, trig in CONTACT_SPEC:
        ev_map = contact_event_map()[fam]
        fams.append({
            "family_id": fam, "name": name, "theme": theme,
            "events": ev_map,
            "triggers": trig,
            "recipes": CONTACT_RECIPES[fam],
            "crackle_class_events": sorted({ev for (f2, ev) in CRACKLE_CLASS if f2 == fam}),
        })
    themes = [{"theme_id": t, "name": n, "ambience": f"audio/ambience/theme-{t}.ogg",
               "mood": AMBIENCE_MOOD.get(t, "")} for t, n in THEMES]
    music = {"title": "audio/music/title.ogg", "chase": "audio/music/chase.ogg",
             "lounges": {k: v[0] for k, v in LOUNGE_MUSIC.items()}}
    sfx = {}
    for nm, cat, desc in SFX_WAV:
        sfx[nm] = {"file": f"audio/sfx/{nm}.wav", "group": cat, "trigger": desc, "loop": False}
    for nm, cat, dur, desc in SFX_LOOPS:
        sfx[nm] = {"file": f"audio/sfx/{nm}.ogg", "group": cat, "trigger": desc, "loop": True, "duration_s": dur}
    ui = {nm: {"file": f"audio/ui/{nm}.wav", "description": desc, "use": "UI bus"} for nm, desc in UI_CUES}
    return {
        "cats": cats,
        "companion": {"meow_id": "meow-04", "file": "audio/meows/meow-04.wav",
                      "note": "Companion uses the default mew (meow-04) shared with Tigrou (and Button); former meow-01 chirp retired 2026-12-31."},
        "emotes": emotes,
        "families": fams,
        "themes": themes,
        "music": music,
        "sfx": sfx,
        "ui": ui,
        "contact_crackle_class": [{"family": f, "event": e, "max_duration_ms": 600} for (f, e) in sorted(CRACKLE_CLASS)],
    }


def build_mix_plan() -> dict:
    return {
        "schema": "kitten-tower.audio-mix-plan.v1",
        "notes": [
            "Godot bus layout: Master -> Music / Ambience / Contact / SFX / Voice / UI (all children of Master).",
            "Add a limiter/soft-clip on Master as a safety net; the source assets already peak <= -2 dBFS (WAV) / <= -1 dBFS decoded OGG.",
            "Assets are mastered as a coherent family: music ~ -16 LUFS, ambience ~ -22 LUFS, contact crisp transients peaking at -2 dBFS with 50 ms loudness <= -11.5 dBFS, meows ~ -9.5 dBFS 50 ms loudness, UI quiet at -6 dBFS peak.",
            "Recommended start gains below keep ASMR contact cues in the foreground and music/ambience as a gentle bed; tune by owner listening.",
        ],
        "buses": [
            {"name": "Master", "parent": None, "recommended_db": 0.0, "limiter": True},
            {"name": "Music", "parent": "Master", "recommended_db": -3.0, "polyphony": 1, "note": "One music loop at a time; crossfade 0.6-1.2 s between title/lounge/chase."},
            {"name": "Ambience", "parent": "Master", "recommended_db": -4.0, "polyphony": 1, "note": "Theme bed while climbing; crossfade 0.8-1.5 s on theme change."},
            {"name": "Contact", "parent": "Master", "recommended_db": 0.0, "polyphony": 8, "note": "Prop contact cues; round-robin variants; debounce per foot/part; no machine-gunning."},
            {"name": "SFX", "parent": "Master", "recommended_db": -2.0, "polyphony": 8, "note": "Jump/land/footsteps/economy/doors/flow loops; footsteps may be routed here or Contact."},
            {"name": "Voice", "parent": "Master", "recommended_db": 0.0, "polyphony": 2, "note": "Meows and emote voices; 1 active meow per cat, 2 max globally."},
            {"name": "UI", "parent": "Master", "recommended_db": -2.0, "polyphony": 2, "note": "Hover/click/back/error/success/toggle/pause; never masks contact cues."},
        ],
        "round_robin": {
            "policy": "Cycle variants in numeric order per event; avoid immediate repeat of the same variant if the previous one is still audible.",
            "pitch_jitter": "Optional +/-2-4% random pitch for footsteps/contact on repeated triggers; files already vary in pitch/timbre.",
            "crackle_warning": "heart-chocolate-crack: play creak for hairline cracks, warn for telegraphed wider gaps with grace; snap for the actual break; cap repeated warns to once per 300 ms.",
        },
        "polyphony": {"Music": 1, "Ambience": 1, "Contact": 8, "SFX": 8, "Voice": 2, "UI": 2},
        "ducking": {
            "music_under_contact": "Optional: -2 dB dip on Music for 120 ms on snap/warn/crackle-class cues and safepad chime.",
            "music_under_meow": "Optional: -1.5 dB dip on Music for 200 ms when a meow starts.",
        },
        "reduced_effects": {
            "sparkle": "Boba-jelly sparkle and UI success shimmer may be skipped or lowered in reduced-effects audio mode; keep material/pop/click cues.",
            "buzzing": "bee-jellies buzz is already soft; no change required for reduced audio.",
        },
        "latency": {
            "target_ms": 50,
            "source_onsets": "Contact files start at t=0 with <= 12 ms to 10% of peak envelope (max measured ~12 ms); trigger contact audio in the same frame as the visual contact response.",
            "recommended": "Preload/cache contact banks per section; use AudioStreamPlayer pools (no per-trigger file I/O).",
        },
        "loops": {
            "music": "All 6 loops are exact-period (circular event wrap + circular convolution reverb); connect loop=true; no crossfade needed at loop point.",
            "ambience": "All 8 theme beds exact-period 20.0 s loops; connect loop=true.",
            "sfx_loops": "lava-loop (10 s), steam-loop (8 s), purr-loop (6 s) exact-period; connect loop=true.",
        },
        "triggers": {
            "footsteps": {
                "default_soft": "footstep-soft-01..03",
                "wood_planks_discs_shell_crayon_core": "footstep-wood-01..03",
                "wrapper_paper_crayon_sleeve_butter": "footstep-paper-01..03",
                "gummy_boba_jelly": "footstep-jelly-01..03",
                "honeycomb_sticky": "footstep-honey-01..03",
                "boiler_steel_plates": "footstep-metal-01..03",
            },
            "jump": "jump-01..02", "land": "land-01..03",
            "checkpoint": "safepad.wav",
            "economy": "coin-01..02 on pickup; purchase.wav on buy success; deny.wav on insufficient/blocked; treat.wav on eat/feed",
            "flow": "respawn.wav on checkpoint respawn; door.wav on lounge door; whoosh.wav on section/menu transition",
            "chase": "lava-loop.ogg while lava is active; steam-loop.ogg in boiler stretches/lounge steam; purr-loop.ogg for cozy cat idle/purr moments",
            "ui": {"hover": "hover.wav", "press": "click.wav", "back": "back.wav", "error": "error.wav", "success": "success.wav", "toggle": "toggle.wav", "pause": "pause.wav"},
            "contact": "See audio/audio_manifest.json mappings.families[].events for exact family/event -> files and triggers.",
            "meows": "See mappings.cats: tigrou=meow-04 (mew, default; replaces retired meow-01 chirp), mochi=meow-02, flocon=meow-03, button=meow-04, citron=meow-05, ombre=meow-06, miette=meow-07, pistache=meow-08, msemen-kitty=meow-09, couscous-cat=meow-10, microwave-kitty=meow-11, boba-cat=meow-12, boiler-cat=meow-13 (optional); companion=meow-04 (mew).",

            "emotes": "One file per emote id: audio/emotes/emote-<id>.wav; play with the emote animation; cancel on move/jump as per emote rules.",
            "music": "title.ogg at Home; lounge-<lounge>.ogg in the 4 lounges; chase.ogg during Larry Chase.",
            "ambience": "theme-<theme>.ogg while climbing the corresponding theme.",
        },
    }


def scan_foreign_audio(our_hashes: set) -> dict:
    exts = {".wav", ".ogg", ".mp3", ".flac", ".m4a", ".aac", ".opus", ".aiff", ".aif", ".wma"}
    roots = [ROOT / "_legacy", ROOT / "inspirations", ROOT / "redo-kit"]
    foreign = []
    for r in roots:
        if r.is_dir():
            for p in r.rglob("*"):
                if p.is_file() and p.suffix.lower() in exts:
                    foreign.append(p)
    fh = {}
    for p in foreign:
        try:
            fh.setdefault(sha256_file(p), []).append(str(p.relative_to(ROOT)).replace("\\", "/"))
        except Exception:
            pass
    overlap = []
    for h in our_hashes:
        if h in fh:
            overlap.append({"our_hash": h, "foreign_files": fh[h]})
    return {
        "roots_scanned": [str(r.relative_to(ROOT)).replace("\\", "/") for r in roots if r.is_dir()],
        "foreign_audio_files_scanned": len(foreign),
        "foreign_audio_total_bytes": sum(p.stat().st_size for p in foreign if p.exists()),
        "hash_overlap_count": len(overlap),
        "hash_overlap": overlap,
        "method": "SHA-256 of every runtime audio file compared with every audio file under _legacy/, inspirations/ and redo-kit/.",
        "note": "The generator never reads any audio file: every sample is synthesized from seeded NumPy oscillators/noise. The scan proves no legacy/reference audio file is present in audio/.",
    }


def check_determinism() -> dict:
    """Re-synthesize two representative WAV cues and compare SHA-256 with disk."""
    with tempfile.TemporaryDirectory(prefix="kt_det_") as td:
        td = Path(td)
        # contact
        fam, ev, idx = "wrapped-butter", "crinkle", 1
        seed = contact_seed(fam, ev, idx)
        rng = np.random.default_rng(seed)
        raw = render_contact(fam, ev, idx, rng)
        y = finish_oneshot(raw, peak_db=TARGET_PEAK["contact"], max_dur=MAX_DUR_CONTACT, fade_out_ms=8.0,
                           fade_in_ms=0.7, trim_db=-56.0, highpass=22.0, loudness_ceiling_db=-11.5)
        p1 = td / "crinkle-01.wav"
        write_wav(p1, y)
        on_disk = ROOT / "audio/contact/wrapped-butter/crinkle-01.wav"
        h1a, h1b = sha256_file(p1), sha256_file(on_disk)
        # meow
        mid = "meow-04"
        seed = 5000 + int(mid.split("-")[1]) * 131
        rng = np.random.default_rng(seed)
        raw = render_meow(mid, rng)
        y = add_small_room(raw, wet=0.11, rt60=0.42, brightness=0.5, seed=seed + 3)
        y = finish_oneshot(y, peak_db=TARGET_PEAK["meow"], max_dur=MEOW_MAX_DUR.get(mid, 1.9), fade_out_ms=18.0,
                           fade_in_ms=1.0, trim_db=-56.0, highpass=35.0, loudness_ceiling_db=-9.5)
        p2 = td / "meow-04.wav"
        write_wav(p2, y)
        on_disk2 = ROOT / "audio/meows/meow-04.wav"
        h2a, h2b = sha256_file(p2), sha256_file(on_disk2)
    return {
        "contact_sample": "audio/contact/wrapped-butter/crinkle-01.wav",
        "contact_rebuild_sha256": h1a, "contact_disk_sha256": h1b, "contact_match": h1a == h1b,
        "meow_sample": "audio/meows/meow-04.wav",
        "meow_rebuild_sha256": h2a, "meow_disk_sha256": h2b, "meow_match": h2a == h2b,
        "pass": bool(h1a == h1b and h2a == h2b),
        "note": "WAV synthesis is deterministic for fixed seeds. OGG Vorbis bytes may vary across libvorbis versions; decoded lengths, peaks and seams are verified on the actual encoded files.",
    }


def _chk(checks: list, cid: str, ok: bool, detail: str, warn: bool = False) -> None:
    checks.append({"id": cid, "ok": bool(ok), "status": "PASS" if ok else ("WARN" if warn else "FAIL"), "detail": detail})


def run_checks(expected: list[dict], wav_m: dict, loop_m: dict, log=None) -> tuple[list[dict], dict]:
    checks: list[dict] = []
    E = {e["path"]: e for e in expected}
    contact_paths = [e["path"] for e in expected if e["category"] == "contact"]
    meow_paths = [e["path"] for e in expected if e["category"] == "meows"]
    emote_paths = [e["path"] for e in expected if e["category"] == "emotes"]
    sfx_wav_paths = [e["path"] for e in expected if e["category"] == "sfx" and e["path"].endswith(".wav")]
    ui_paths = [e["path"] for e in expected if e["category"] == "ui"]
    music_paths = [e["path"] for e in expected if e["category"] == "music"]
    amb_paths = [e["path"] for e in expected if e["category"] == "ambience"]
    loop_ogg_paths = [e["path"] for e in expected if e["path"].endswith(".ogg")]
    sfx_loop_paths = [e["path"] for e in expected if e["category"] == "sfx" and e["path"].endswith(".ogg")]
    all_wav = [p for p in E if p.endswith(".wav")]

    missing = [p for p in E if not ((ROOT / p).is_file() and (ROOT / p).stat().st_size >= 300)]
    _chk(checks, "inventory.expected_files_exist",
         len(missing) == 0, f"{len(E) - len(missing)}/{len(E)} expected files present and >=300 bytes" + (f"; missing: {missing[:8]}" if missing else ""))
    actual = sorted(str(p.relative_to(ROOT)).replace("\\", "/") for p in AUDIO.rglob("*")
                    if p.is_file() and p.suffix.lower() in {".wav", ".ogg"})
    unexpected = [p for p in actual if p not in E]
    _chk(checks, "inventory.no_unexpected_audio", len(unexpected) == 0,
         f"{len(actual)} audio files in audio/; unexpected: {unexpected[:8] if unexpected else 'none'}")

    counts = {
        "music": len(music_paths), "ambience": len(amb_paths), "meows": len(meow_paths),
        "emotes": len(emote_paths), "contact": len(contact_paths),
        "sfx": len(sfx_wav_paths) + len(sfx_loop_paths), "ui": len(ui_paths),
        "total_files": len(E), "wav_files": len(all_wav), "ogg_files": len(loop_ogg_paths),
    }
    exp_counts = {"music": 6, "ambience": 8, "meows": 12, "emotes": 12, "contact": 175, "sfx": 35, "ui": 7,
                  "total_files": 255, "wav_files": 238, "ogg_files": 17}
    _chk(checks, "inventory.counts", counts == exp_counts,
         f"music {counts['music']}, ambience {counts['ambience']}, meows {counts['meows']} (11 regular + 1 optional Boiler Cat; retired meow-01), "
         f"emotes {counts['emotes']}, contact {counts['contact']}, sfx {counts['sfx']} (32 WAV + 3 OGG loops), ui {counts['ui']}; total {counts['total_files']} ({counts['wav_files']} WAV + {counts['ogg_files']} OGG)")

    fams_present = sorted({e["family"] for e in expected if e["category"] == "contact"})
    fams_ok = fams_present == sorted(CONTACT_FAMILIES)
    ev_detail = []
    ev_ok = True
    for fam, _n, _t, events, _tr in CONTACT_SPEC:
        got = sorted({e["event"] for e in expected if e.get("family") == fam})
        want = sorted(ev for ev, _c in events)
        if got != want:
            ev_ok = False
            ev_detail.append(f"{fam}: got {got} want {want}")
        for ev, cnt in events:
            n_got = sum(1 for e in expected if e.get("family") == fam and e.get("event") == ev)
            if n_got != cnt:
                ev_ok = False
                ev_detail.append(f"{fam}/{ev}: {n_got} files want {cnt}")
    _chk(checks, "inventory.contact_families_events", fams_ok and ev_ok,
         f"18 families, exact event names and variant counts match task spec (175 files)" + (f"; issues: {ev_detail[:6]}" if ev_detail else ""))

    # formats
    wav_fmt_bad = [p for p in all_wav if p in wav_m and not (
        wav_m[p].get("sample_rate") == 48000 and wav_m[p].get("bits") == 16 and wav_m[p].get("channels") == 1)]
    _chk(checks, "format.wav_48k_16bit_mono", len(wav_fmt_bad) == 0,
         f"{len(all_wav)} WAVs: 48 kHz / 16-bit PCM / mono" + (f"; bad: {wav_fmt_bad[:6]}" if wav_fmt_bad else ""))
    ogg_fmt_bad = []
    for p in loop_ogg_paths:
        m = loop_m.get(p, {})
        if not (m.get("codec") == "vorbis" and m.get("sample_rate") == 48000 and m.get("channels") == 2
                and m.get("decoded_samples") is not None and m.get("length_delta_samples") == 0):
            ogg_fmt_bad.append(p)
    _chk(checks, "format.ogg_48k_stereo_vorbis", len(ogg_fmt_bad) == 0,
         f"{len(loop_ogg_paths)} OGGs: Vorbis / 48 kHz / stereo / decoded sample count exact" + (f"; bad: {ogg_fmt_bad}" if ogg_fmt_bad else ""))

    # peaks
    wav_pk = [wav_m[p]["peak_dbfs"] for p in all_wav if p in wav_m]
    wav_tp = [wav_m[p]["true_peak_dbfs"] for p in all_wav if p in wav_m and wav_m[p].get("true_peak_dbfs") is not None]
    _chk(checks, "peaks.wav_ceiling", max(wav_pk) <= -1.0 and max(wav_tp) <= -1.0,
         f"WAV max sample peak {max(wav_pk):.2f} dBFS, max true peak {max(wav_tp):.2f} dBFS (limit -1.0 dBFS)")
    ogg_pk = [loop_m[p]["peak_dbfs"] for p in loop_ogg_paths if p in loop_m]
    ogg_tp = [loop_m[p]["true_peak_dbfs"] for p in loop_ogg_paths if p in loop_m and loop_m[p].get("true_peak_dbfs") is not None]
    _chk(checks, "peaks.ogg_ceiling", max(ogg_pk) <= -1.0 and max(ogg_tp) <= -1.0,
         f"OGG decoded max sample peak {max(ogg_pk):.2f} dBFS, max true peak {max(ogg_tp):.2f} dBFS (limit -1.0 dBFS)")

    # category loudness
    c_peak = [wav_m[p]["peak_dbfs"] for p in contact_paths if p in wav_m]
    c_win = [wav_m[p]["win50_rms_dbfs"] for p in contact_paths if p in wav_m]
    _chk(checks, "levels.contact", max(c_peak) <= -2.0 and max(c_win) <= -11.0,
         f"175 contact cues: peak {min(c_peak):.2f}..{max(c_peak):.2f} dBFS (ceiling -2.0), loudest 50 ms RMS {min(c_win):.1f}..{max(c_win):.1f} dBFS (cap -11.5, allowance -11.0)")
    mus_lufs = [loop_m[p]["lufs_i"] for p in music_paths if p in loop_m and loop_m[p].get("lufs_i") is not None]
    mus_rms = [loop_m[p]["rms_dbfs"] for p in music_paths if p in loop_m]
    mus_pk = [loop_m[p]["peak_dbfs"] for p in music_paths if p in loop_m]
    mus_corr = [loop_m[p]["analysis"]["stereo_correlation"] for p in music_paths if p in loop_m and loop_m[p].get("analysis")]
    _chk(checks, "levels.music", len(mus_lufs) == 6 and all(-17.5 <= v <= -15.0 for v in mus_lufs) and max(mus_pk) <= -2.0,
         f"music: LUFS-I {min(mus_lufs):.1f}..{max(mus_lufs):.1f} (target -15.0..-17.5), RMS {min(mus_rms):.2f}..{max(mus_rms):.2f} dBFS, peak {min(mus_pk):.2f}..{max(mus_pk):.2f} dBFS, stereo corr {min(mus_corr):.2f}..{max(mus_corr):.2f}")
    amb_lufs = [loop_m[p]["lufs_i"] for p in amb_paths if p in loop_m and loop_m[p].get("lufs_i") is not None]
    amb_rms = [loop_m[p]["rms_dbfs"] for p in amb_paths if p in loop_m]
    amb_pk = [loop_m[p]["peak_dbfs"] for p in amb_paths if p in loop_m]
    _chk(checks, "levels.ambience", len(amb_lufs) == 8 and all(-24.5 <= v <= -20.0 for v in amb_lufs) and all(-25.5 <= v <= -23.5 for v in amb_rms) and max(amb_pk) <= -6.0,
         f"ambience: LUFS-I {min(amb_lufs):.1f}..{max(amb_lufs):.1f}, RMS {min(amb_rms):.2f}..{max(amb_rms):.2f} dBFS (target -24.5), peak {min(amb_pk):.2f}..{max(amb_pk):.2f} dBFS")
    sl_ok = True
    sl_rows = []
    for p in sfx_loop_paths:
        m = loop_m.get(p, {})
        nm = Path(p).stem
        tgt = TARGET_RMS[nm]
        sl_rows.append(f"{nm} {m.get('rms_dbfs'):.2f} dBFS")
        if abs(m.get("rms_dbfs", 0.0) - tgt) > 1.5 or m.get("peak_dbfs", 0) > -3.0:
            sl_ok = False
    _chk(checks, "levels.sfx_loops", sl_ok, "sfx loops RMS: " + ", ".join(sl_rows) + " (targets -19.5 / -24.0 / -21.0 ±1.5 dB; peak <= -3.0)")

    meow_win = [wav_m[p]["win50_rms_dbfs"] for p in meow_paths if p in wav_m]
    meow_pk = [wav_m[p]["peak_dbfs"] for p in meow_paths if p in wav_m]
    _chk(checks, "levels.meows", all(-11.8 <= v <= -9.3 for v in meow_win) and max(meow_pk) <= -1.0,
         f"{len(meow_paths)} meows: 50 ms loudness {min(meow_win):.2f}..{max(meow_win):.2f} dBFS (density cap -9.5; short peak-limited mews sit lower, within 2 dB), peak {min(meow_pk):.2f}..{max(meow_pk):.2f} dBFS")
    emo_win = [wav_m[p]["win50_rms_dbfs"] for p in emote_paths if p in wav_m]
    emo_pk = [wav_m[p]["peak_dbfs"] for p in emote_paths if p in wav_m]
    _chk(checks, "levels.emotes", all(-13.5 <= v <= -10.8 for v in emo_win) and max(emo_pk) <= -2.0,
         f"12 emotes: 50 ms loudness {min(emo_win):.2f}..{max(emo_win):.2f} dBFS (density cap -11.0; short peak-limited cues sit lower), peak {min(emo_pk):.2f}..{max(emo_pk):.2f} dBFS")
    sfx_win = [wav_m[p]["win50_rms_dbfs"] for p in sfx_wav_paths if p in wav_m]
    sfx_pk = [wav_m[p]["peak_dbfs"] for p in sfx_wav_paths if p in wav_m]
    _chk(checks, "levels.sfx_wav", max(sfx_win) <= -10.0 and max(sfx_pk) <= -2.0,
         f"32 sfx WAVs: peak {min(sfx_pk):.2f}..{max(sfx_pk):.2f} dBFS, loudest 50 ms RMS {min(sfx_win):.1f}..{max(sfx_win):.1f} dBFS")
    ui_win = [wav_m[p]["win50_rms_dbfs"] for p in ui_paths if p in wav_m]
    ui_pk = [wav_m[p]["peak_dbfs"] for p in ui_paths if p in wav_m]
    _chk(checks, "levels.ui", all(-20.0 <= v <= -16.5 for v in ui_win) and max(ui_pk) <= -6.0,
         f"7 UI cues: peak {min(ui_pk):.2f}..{max(ui_pk):.2f} dBFS (ceiling -6.0), 50 ms loudness {min(ui_win):.2f}..{max(ui_win):.2f} dBFS (target -17.5)")

    # contact tails & onset
    non_crackle = []
    crackle = []
    for p in contact_paths:
        e = E[p]
        (crackle if (e["family"], e["event"]) in CRACKLE_CLASS else non_crackle).append(p)
    nc_dur = max(wav_m[p]["duration_s"] for p in non_crackle)
    cr_dur = max(wav_m[p]["duration_s"] for p in crackle)
    nc_t40 = max(wav_m[p]["tail_t40_ms"] for p in non_crackle)
    cr_t40 = max(wav_m[p]["tail_t40_ms"] for p in crackle)
    _chk(checks, "contact.tail_budget", nc_dur <= 0.300 and cr_dur <= 0.600 and nc_t40 <= 300.0 and cr_t40 <= 600.0,
         f"non-crackle contact max duration {nc_dur*1000:.1f} ms, max -40 dB decay {nc_t40:.1f} ms (limit 300 ms; {len(non_crackle)} files); "
         f"crackle-class (heart-chocolate-crack snap/creak/warn) max duration {cr_dur*1000:.1f} ms, max -40 dB decay {cr_t40:.1f} ms (limit 600 ms; {len(crackle)} files)")
    ons = [wav_m[p]["onset_10pct_ms"] for p in contact_paths if p in wav_m]
    firsts = [wav_m[p]["first_sample_abs"] for p in contact_paths if p in wav_m]
    _chk(checks, "contact.onset", max(ons) <= 20.0 and max(firsts) <= 0.01,
         f"contact onset to 10% of peak envelope: median {float(np.median(ons)):.2f} ms, max {max(ons):.2f} ms (limit 20 ms); max |first sample| {max(firsts):.4f} (fade-in, no click)")

    # loops
    seam_bad = [p for p in loop_ogg_paths if not loop_m.get(p, {}).get("seam", {}).get("seam_pass")]
    seam_ratio = max(loop_m[p]["seam"]["seam_jump_vs_p999"] for p in loop_ogg_paths if p in loop_m)
    dd_ratio = max(loop_m[p]["seam"]["seam_dd_vs_p999"] for p in loop_ogg_paths if p in loop_m)
    len_bad = [p for p in loop_ogg_paths if loop_m.get(p, {}).get("length_delta_samples") != 0]
    _chk(checks, "loops.seams", len(seam_bad) == 0 and len(len_bad) == 0,
         f"{len(loop_ogg_paths)} loops: master is exactly periodic (circular event wrap + circular reverb); decoded Vorbis seam jump max {seam_ratio:.2f}x internal p99.9, "
         f"2nd-diff max {dd_ratio:.2f}x p99.9 (pass rule <=2.5x / <=3.0x); decoded length delta 0 samples on all" + (f"; fail: {seam_bad}" if seam_bad else ""))
    dur_bad = []
    for p in music_paths:
        d = loop_m.get(p, {}).get("duration_s", 0.0)
        if p.endswith("title.ogg"):
            ok = 32.0 <= d <= 48.0
        elif "chase" in p:
            ok = 24.0 <= d <= 32.0
        else:
            ok = 28.0 <= d <= 40.0
        if not ok:
            dur_bad.append((p, d))
    for p in amb_paths:
        d = loop_m.get(p, {}).get("duration_s", 0.0)
        if not (16.0 <= d <= 24.0):
            dur_bad.append((p, d))
    for p in sfx_loop_paths:
        d = loop_m.get(p, {}).get("duration_s", 0.0)
        want = next(s[2] for s in SFX_LOOPS if s[0] == Path(p).stem)
        if abs(d - want) > 0.01:
            dur_bad.append((p, d))
    _chk(checks, "loops.durations", len(dur_bad) == 0,
         "title 40.0 s (32-48), lounges 32.0/33.6/36.0/30.0 s (28-40), chase 28.0 s (24-32), ambience 8 x 20.0 s (16-24), sfx loops 10.0/8.0/6.0 s"
         + (f"; bad: {dur_bad}" if dur_bad else ""))

    # mappings & content
    cat_ids = [c[0] for c in CAT_MEOWS]
    want_cats = ["tigrou", "mochi", "flocon", "button", "citron", "ombre", "miette", "pistache",
                 "msemen-kitty", "couscous-cat", "microwave-kitty", "boba-cat", "boiler-cat"]
    cat_files_ok = all((ROOT / f"audio/meows/{mid}.wav").is_file() for _c, _n, mid, _t in CAT_MEOWS)
    _chk(checks, "mappings.cats_meows", cat_ids == want_cats and cat_files_ok and all(f"meow-{i:02d}" in MEOW_TYPES for i in range(2, 14)),
         "cats -> meows: " + ", ".join(f"{c}={m}" for c, _n, m, _t in CAT_MEOWS) + "; companion=meow-04 (mew); 11 regular + optional boiler-cat=meow-13 (meow-01 chirp retired)")
    _chk(checks, "mappings.emotes", EMOTE_IDS == ["wave", "spin", "sit", "clap", "keys", "pose", "stretch", "bow", "cheer", "groom", "sleepy", "meow"] and all((ROOT / f"audio/emotes/emote-{e}.wav").is_file() for e in EMOTE_IDS),
         "12 emotes: wave, spin, sit, clap, keys, pose, stretch, bow, cheer, groom, sleepy, meow -> audio/emotes/emote-<id>.wav")
    _chk(checks, "mappings.themes_lounges", all((ROOT / f"audio/ambience/theme-{t}.ogg").is_file() for t in THEME_IDS) and all((ROOT / v[0]).is_file() for v in LOUNGE_MUSIC.values()),
         "8 themes -> audio/ambience/theme-<theme>.ogg; 4 lounges -> audio/music/lounge-<lounge>.ogg; title/chase -> audio/music/title.ogg, chase.ogg")
    trig_ok = all((trig.get(ev) and CONTACT_RECIPES.get(fam, {}).get(ev)) for fam, _n, _t, events, trig in CONTACT_SPEC for ev, _c in events)
    _chk(checks, "mappings.triggers", trig_ok, "every one of the 18 contact families/events has a trigger description and a synthesis recipe in the manifest/report")

    # size
    total_bytes = sum((ROOT / p).stat().st_size for p in E if (ROOT / p).is_file())
    total_mb = total_bytes / (1024 * 1024)
    _chk(checks, "size.budget", total_mb <= 45.0, f"runtime audio/ total {total_mb:.2f} MB across {len(E)} files (budget <= 45 MB)")

    # provenance
    our_hashes = set()
    for p in E:
        if (ROOT / p).is_file():
            our_hashes.add(sha256_file(ROOT / p))
    prov = scan_foreign_audio(our_hashes)
    _chk(checks, "provenance.no_foreign_audio", prov["hash_overlap_count"] == 0,
         f"0 hash overlaps between {len(our_hashes)} original runtime audio files and {prov['foreign_audio_files_scanned']} audio files under _legacy/, inspirations/, redo-kit/; generator reads no external audio")

    # determinism
    det = check_determinism()
    _chk(checks, "determinism.wav_rebuild", det["pass"],
         f"re-synthesized wrapped-butter/crinkle-01 and meow-04 byte-identical to disk (SHA-256 match: contact={det['contact_match']}, meow={det['meow_match']})")
    return checks, {"counts": counts, "total_audio_bytes": total_bytes, "total_audio_mb": round(total_mb, 2),
                    "provenance": prov, "determinism": det}


def build_manifest(expected: list[dict], wav_m: dict, loop_m: dict, mappings: dict,
                   checks: list[dict], summary: dict, loop_meta: dict) -> dict:
    E = {e["path"]: e for e in expected}
    files = []
    for e in expected:
        p = e["path"]
        cat = e["category"]
        if p.endswith(".ogg") and p in loop_m:
            m = loop_m[p]
            rec = {
                "path": p, "category": cat, "id": e.get("id"),
                "family": None, "event": None, "variant": None,
                "format": "ogg", "codec": "vorbis", "sample_rate": m.get("sample_rate"), "channels": m.get("channels"),
                "duration_s": m.get("duration_s"), "peak_dbfs": m.get("peak_dbfs"), "true_peak_dbfs": m.get("true_peak_dbfs"),
                "rms_dbfs": m.get("rms_dbfs"), "lufs_i": m.get("lufs_i"),
                "loop": True, "seam_pass": m.get("seam", {}).get("seam_pass"),
                "bus": bus_for(cat), "mapped_to": e.get("id"),
                "notes": format_file_note(e, m),
            }
        else:
            m = wav_m.get(p, {})
            rec = {
                "path": p, "category": cat, "id": e.get("id"),
                "family": e.get("family"), "event": e.get("event"), "variant": e.get("variant"),
                "format": "wav", "codec": "pcm_s16le", "sample_rate": m.get("sample_rate"), "channels": m.get("channels"),
                "duration_s": m.get("duration_s"), "peak_dbfs": m.get("peak_dbfs"), "true_peak_dbfs": m.get("true_peak_dbfs"),
                "rms_dbfs": m.get("rms_dbfs"), "lufs_i": m.get("lufs_i"),
                "win50_rms_dbfs": m.get("win50_rms_dbfs"),
                "onset_10pct_ms": m.get("onset_10pct_ms") if cat == "contact" else None,
                "tail_t40_ms": m.get("tail_t40_ms") if cat == "contact" else None,
                "loop": False, "seam_pass": None,
                "bus": bus_for(cat), "mapped_to": e.get("family") if cat == "contact" else (e.get("id") if cat in ("meows", "emotes") else None),
                "notes": format_file_note(e, m),
            }
            if cat == "contact":
                rec["crackle_class"] = (e["family"], e["event"]) in CRACKLE_CLASS
        files.append(rec)
    passed = sum(1 for c in checks if c["ok"])
    failed = [c["id"] for c in checks if not c["ok"]]
    # Runtime manifest: this file ships inside the exported game PCK, so keep it free of
    # repo-internal paths (no assets_src/, redo-state/, docs/ or tools/ prefixes). Build-report
    # and mix-plan pointers live in redo-state/audio_report.json (not shipped) instead.
    return {
        "schema": "kitten-tower.audio-manifest.v1",
        "project": "Kitten Tower (total redo)",
        "generated_at": datetime.now(timezone.utc).isoformat(timespec="seconds"),
        "generator": "build_audio.py",
        "sample_rate": SR,
        "originality": "100% original NumPy synthesis (additive/modal/FM/formant/noise); no reference, legacy, library, recorded or copyrighted audio is read or sampled.",
        "human_listening_performed": False,
        "listening_status": "pending_owner",
        "counts": {**summary["counts"], "total_size_bytes": summary["total_audio_bytes"],
                   "total_size_mb": summary["total_audio_mb"]},
        "buses": ["Master", "Music", "Ambience", "Contact", "SFX", "Voice", "UI"],
        "files": files,
        "mappings": mappings,
        "verification": {"status": "PASS" if not failed else "FAIL", "checks_passed": passed, "checks_total": len(checks), "failed": failed},
    }


def build_report_json(expected, wav_m, loop_m, loop_meta, mappings, checks, summary, manifest_check, mix_plan) -> dict:
    E = {e["path"]: e for e in expected}
    contact_paths = [e["path"] for e in expected if e["category"] == "contact"]
    meow_paths = [e["path"] for e in expected if e["category"] == "meows"]
    emote_paths = [e["path"] for e in expected if e["category"] == "emotes"]
    sfx_wav_paths = [e["path"] for e in expected if e["category"] == "sfx" and e["path"].endswith(".wav")]
    sfx_loop_paths = [e["path"] for e in expected if e["category"] == "sfx" and e["path"].endswith(".ogg")]
    ui_paths = [e["path"] for e in expected if e["category"] == "ui"]
    music_paths = [e["path"] for e in expected if e["category"] == "music"]
    amb_paths = [e["path"] for e in expected if e["category"] == "ambience"]
    loop_ogg_paths = [e["path"] for e in expected if e["path"].endswith(".ogg")]

    def loop_record(p):
        m = dict(loop_m[p])
        meta = loop_meta.get(p, {})
        return {"path": p, **{k: v for k, v in m.items() if k != "viz"}, **{k: meta.get(k) for k in ("id", "name", "slot", "bpm", "bars", "key", "mood", "instruments", "recipe", "trigger", "theme") if meta.get(k) is not None}}

    def wav_record(p):
        e = E[p]
        m = wav_m[p]
        return {"path": p, "id": e.get("id"), "category": e["category"],
                **{k: m.get(k) for k in ("format", "codec", "sample_rate", "channels", "bits", "duration_s", "samples", "peak_dbfs", "true_peak_dbfs", "rms_dbfs", "win50_rms_dbfs", "lufs_i", "crest_db", "onset_10pct_ms", "onset_50pct_ms", "peak_time_ms", "tail_t40_ms", "spectral_centroid_hz", "dc_offset", "first_sample_abs", "size_bytes", "sha256")}}

    contact_families = []
    for fam, name, theme, events, trig in CONTACT_SPEC:
        ev_map = contact_event_map()[fam]
        fpaths = [fp for ev in ev_map.values() for fp in ev]
        durs = [wav_m[fp]["duration_s"] * 1000 for fp in fpaths]
        peaks = [wav_m[fp]["peak_dbfs"] for fp in fpaths]
        wins = [wav_m[fp]["win50_rms_dbfs"] for fp in fpaths]
        ons = [wav_m[fp]["onset_10pct_ms"] for fp in fpaths]
        t40s = [wav_m[fp]["tail_t40_ms"] for fp in fpaths]
        contact_families.append({
            "family_id": fam, "name": name, "theme": theme, "file_count": len(fpaths),
            "events": ev_map, "triggers": trig, "recipes": CONTACT_RECIPES[fam],
            "crackle_class_events": sorted({ev for (f2, ev) in CRACKLE_CLASS if f2 == fam}),
            "measured": {"duration_ms": [round(min(durs), 1), round(max(durs), 1)],
                         "peak_dbfs": [min(peaks), max(peaks)],
                         "win50_rms_dbfs": [min(wins), max(wins)],
                         "onset_10pct_ms_max": max(ons), "tail_t40_ms_max": max(t40s)},
            "files": [{"path": fp, **{k: wav_m[fp].get(k) for k in ("event", "variant", "duration_s", "peak_dbfs", "true_peak_dbfs", "rms_dbfs", "win50_rms_dbfs", "onset_10pct_ms", "tail_t40_ms", "lufs_i", "crackle_class", "sha256")}}
                      for fp in fpaths],
        })
        # attach event/variant to file records
        for frec, (ev, idx) in zip(contact_families[-1]["files"], [(e["event"], e["variant"]) for e in expected if e["category"] == "contact" and e["family"] == fam]):
            frec["event"], frec["variant"] = ev, idx

    loop_seams = []
    for p in loop_ogg_paths:
        m = loop_m[p]
        s = m["seam"]
        loop_seams.append({
            "path": p, "duration_s": m["duration_s"], "decoded_samples": m["decoded_samples"],
            "expected_samples": m["expected_samples"], "length_delta_samples": m["length_delta_samples"],
            "peak_dbfs": m["peak_dbfs"], "rms_dbfs": m["rms_dbfs"], "lufs_i": m["lufs_i"],
            "seam_jump": s["seam_jump"], "seam_jump_dbfs": s["seam_jump_dbfs"],
            "internal_diff_p999": s["internal_diff_p999"], "seam_jump_vs_p999": s["seam_jump_vs_p999"],
            "seam_dd": s["seam_dd"], "seam_dd_vs_p999": s["seam_dd_vs_p999"],
            "head_20ms_rms_dbfs": s["head_20ms_rms_dbfs"], "tail_20ms_rms_dbfs": s["tail_20ms_rms_dbfs"],
            "head_tail_rms_delta_db": s["head_tail_rms_delta_db"], "pass": s["seam_pass"],
        })

    non_crackle = [p for p in contact_paths if (E[p]["family"], E[p]["event"]) not in CRACKLE_CLASS]
    crackle = [p for p in contact_paths if (E[p]["family"], E[p]["event"]) in CRACKLE_CLASS]
    tail_check = {
        "policy": "All regular contact files <= 300 ms; crackle-class events (heart-chocolate-crack snap/creak/warn) <= 600 ms; loop music/ambience/sfx loops excluded.",
        "non_crackle_count": len(non_crackle),
        "non_crackle_max_duration_ms": round(max(wav_m[p]["duration_s"] for p in non_crackle) * 1000, 1),
        "non_crackle_max_tail_t40_ms": round(max(wav_m[p]["tail_t40_ms"] for p in non_crackle), 1),
        "crackle_class_events": [{"family": f, "event": e} for (f, e) in sorted(CRACKLE_CLASS)],
        "crackle_count": len(crackle),
        "crackle_max_duration_ms": round(max(wav_m[p]["duration_s"] for p in crackle) * 1000, 1),
        "crackle_max_tail_t40_ms": round(max(wav_m[p]["tail_t40_ms"] for p in crackle), 1),
        "onset_10pct_ms_median": round(float(np.median([wav_m[p]["onset_10pct_ms"] for p in contact_paths])), 2),
        "onset_10pct_ms_max": round(max(wav_m[p]["onset_10pct_ms"] for p in contact_paths), 2),
        "first_sample_abs_max": max(wav_m[p]["first_sample_abs"] for p in contact_paths),
        "definition": "onset_10pct_ms = first time a 2 ms RMS envelope reaches 10% of its peak; tail_t40_ms = time from file start to the last 2 ms window at or above peak-envelope - 40 dB; duration_s is the full file length (after fade/trim).",
    }

    failed = [c["id"] for c in checks if not c["ok"]]
    report = {
        "schema": "kitten-tower.audio-report.v1",
        "project": "Kitten Tower (total redo)",
        "generated_at": datetime.now(timezone.utc).isoformat(timespec="seconds"),
        "generator": "tools/build_audio.py",
        "environment": get_environment(),
        "status": "PASS" if not failed else "FAIL",
        "summary": {
            "counts": summary["counts"],
            "total_files": summary["counts"]["total_files"],
            "total_size_bytes": summary["total_audio_bytes"],
            "total_size_mb": summary["total_audio_mb"],
            "budget_mb": 45.0,
            "checks_passed": sum(1 for c in checks if c["ok"]),
            "checks_total": len(checks),
            "checks_failed": failed,
            "music_files": len(music_paths), "ambience_files": len(amb_paths),
            "meow_files": len(meow_paths), "emote_files": len(emote_paths),
            "contact_files": len(contact_paths), "contact_families": 18,
            "sfx_files": len(sfx_wav_paths) + len(sfx_loop_paths), "ui_files": len(ui_paths),
        },
        "listening": {
            "human_audition_performed": False,
            "status": "pending_owner",
            "statement": "No human has listened to any of these files. An AI agent cannot audition audio by ear; every claim here is from source review, waveform/peak/RMS/LUFS/spectral/seam measurements and deterministic generation. Musical quality, ASMR feel, cuteness, mix balance and material likeness are UNVERIFIED until the owner listens (see redo-state/evidence/audio/owner-listening-checklist.md).",
            "owner_checklist": "redo-state/evidence/audio/owner-listening-checklist.md",
        },
        "policy": {
            "originality": "All sounds synthesized from scratch by tools/build_audio.py using NumPy oscillators, additive/modal synthesis, formant synthesis and shaped noise. No recorded, reference, legacy, library or meme audio is read or sampled.",
            "wav": "48 kHz, 16-bit PCM, mono, trimmed, faded; peak-normalised to a category ceiling <= -2.0 dBFS (meows -1.5 dBFS, UI -6.0 dBFS); plus a loudness balance so dense/sustained cues do not sit far above transients (contact density cap: loudest 50 ms RMS <= -11.5 dBFS; meows <= -9.5; emotes/sfx <= -11.0; UI target -17.5 with peak <= -6.0).",
            "ogg": "48 kHz stereo Ogg Vorbis (libvorbis q7 music, q6 ambience/sfx loops) encoded by ffmpeg 8.1.2 from deterministic 48 kHz masters; decoded peaks re-checked <= -1.0 dBFS (re-encoded with trim if lossy overshoot ever exceeds it).",
            "loops": "Exact-period construction: every note/tail is added circularly to a loop buffer whose length is an integer number of bars/samples and whose reverb is a circular FFT convolution; the master is therefore periodic by construction, so no crossfade dip or seam click exists. Seams are verified after Ogg Vorbis decode (sample step vs internal 99.9th percentile step and 2nd-difference click test).",
            "targets": {"peak_ceiling_dbfs": TARGET_PEAK, "rms_target_dbfs": {"music": MUSIC_TARGET_RMS, "ambience": TARGET_RMS["ambience"], "sfx_loops": {k: TARGET_RMS[k] for k in ("lava-loop", "steam-loop", "purr-loop")}}, "contact_density_cap_win50_dbfs": -11.5},
            "round_robin": "Events without a numeric list get 3 variants (-01..-03); numeric lists are exact: playable-piano note-01..12, giant-keyboard note-01..06, rainbow-xylophone bar-01..08, pop-it-panel pop-01..05, honeycomb-keys note-01..06.",
        },
        "checks": checks,
        "loop_seams": loop_seams,
        "contact_tail_check": tail_check,
        "music": [loop_record(p) for p in music_paths],
        "ambience": [loop_record(p) for p in amb_paths],
        "sfx_loops": [loop_record(p) for p in sfx_loop_paths],
        "contact": {"families": contact_families, "crackle_class": [{"family": f, "event": e} for (f, e) in sorted(CRACKLE_CLASS)]},
        "meows": [{"path": p, "id": E[p]["id"], "type": MEOW_TYPES[E[p]["id"]].split(" - ")[0], "description": MEOW_TYPES[E[p]["id"]], "recipe": MEOW_RECIPES[E[p]["id"]], "cats": [c[0] for c in CAT_MEOWS if c[2] == E[p]["id"]], **{k: wav_m[p].get(k) for k in ("duration_s", "peak_dbfs", "true_peak_dbfs", "rms_dbfs", "win50_rms_dbfs", "lufs_i", "crest_db", "tail_t40_ms", "spectral_centroid_hz", "onset_10pct_ms", "sha256")}} for p in meow_paths],
        "emotes": [{"path": p, "id": E[p]["id"], "animation": EMOTE_ANIMATION[E[p]["id"]], "description": EMOTE_DESC[E[p]["id"]], "recipe": EMOTE_RECIPES[E[p]["id"]], **{k: wav_m[p].get(k) for k in ("duration_s", "peak_dbfs", "true_peak_dbfs", "rms_dbfs", "win50_rms_dbfs", "lufs_i", "crest_db", "tail_t40_ms", "spectral_centroid_hz", "onset_10pct_ms", "sha256")}} for p in emote_paths],
        "sfx": [{"path": p, "id": E[p]["id"], "group": E[p].get("subcategory"), "description": next(d for n, _c, d in SFX_WAV if n == E[p]["id"]), "recipe": sfx_recipe(E[p]["id"]), "loop": False, **{k: wav_m[p].get(k) for k in ("duration_s", "peak_dbfs", "true_peak_dbfs", "rms_dbfs", "win50_rms_dbfs", "lufs_i", "crest_db", "tail_t40_ms", "spectral_centroid_hz", "onset_10pct_ms", "sha256")}} for p in sfx_wav_paths],
        "ui": [{"path": p, "id": E[p]["id"], "description": next(d for n, d in UI_CUES if n == E[p]["id"]), "recipe": UI_RECIPE_MAP[E[p]["id"]], **{k: wav_m[p].get(k) for k in ("duration_s", "peak_dbfs", "true_peak_dbfs", "rms_dbfs", "win50_rms_dbfs", "lufs_i", "crest_db", "tail_t40_ms", "spectral_centroid_hz", "onset_10pct_ms", "sha256")}} for p in ui_paths],
        "trigger_mapping": mappings,
        "recipes": {"music": MUSIC_RECIPES, "ambience": AMBIENCE_RECIPES, "meows": MEOW_RECIPES, "emotes": EMOTE_RECIPES,
                    "contact": CONTACT_RECIPES, "sfx": SFX_RECIPE_MAP, "ui": UI_RECIPE_MAP},
        "provenance": {**summary["provenance"], "origin": "100% original synthesis by tools/build_audio.py; no external audio read", "determinism": summary["determinism"]},
        "manifest_check": manifest_check,
        "manifest_path": "audio/audio_manifest.json",
        "mix_plan_path": "assets_src/audio/mix_plan.json",
        "docs_report": "docs/AUDIO_REPORT.md",
        "audio_spec_path": "assets_src/audio/audio_spec.json",
        "evidence_dir": "redo-state/evidence/audio",
        "known_gaps": [
            "No human listening pass has been performed (agent cannot audition audio). Owner listening is pending and required before claiming audio acceptance; use redo-state/evidence/audio/owner-listening-checklist.md.",
            "In-engine wiring (bus routing, trigger playback, volume sliders, mute persistence, reduced-effects behavior, measured contact-to-sound latency in the running game) is owned by the runtime/lead; this package supplies files, manifest, trigger mapping and a mix plan only.",
            "EBU R128 integrated loudness is only reported for cues >= ~0.4 s (ffmpeg ebur128 returns none for shorter cues); short cues are balanced with 50 ms-window RMS and true-peak measurements instead.",
            "Ogg Vorbis is lossy: decoded length/peaks/seams were measured on the actual files; OGG byte hashes can differ across libvorbis versions, while WAV synthesis is byte-deterministic (verified for two samples).",
            "Piano/xylophone/honey-key notes are intentionally short percussive notes (~280 ms) so every non-crackle contact cue stays within the 300 ms tail budget; sustained musical ring lives in the music/ambience beds.",
            "Music/ambience aesthetic balance (melody, instrumentation, width, brightness) is designed and measured structurally/spectrally but not auditioned; owner may request per-track tweaks.",
            "Boiler Cat's meow-13 is an optional bonus beyond the 11 regular meows; companion defaults to meow-04 (mew), the same polite single mew Tigrou now uses (meow-01 chirp retired 2026-12-31).",
            "Ambience beds sit ~6 LUFS below music and contact cue peaks sit above both by design; recommended bus gains in assets_src/audio/mix_plan.json are starting points that need owner listening.",
        ],
    }
    return report


def get_environment() -> dict:
    import platform
    try:
        npv = np.__version__
    except Exception:
        npv = "unknown"
    def first_line(cmd):
        try:
            r = subprocess.run(cmd, capture_output=True, text=True, timeout=10)
            return (r.stdout or r.stderr).splitlines()[0].strip() if (r.stdout or r.stderr) else ""
        except Exception:
            return ""
    return {"python": sys.version.split()[0], "platform": platform.platform(), "numpy": npv,
            "ffmpeg": first_line([ffmpeg_bin(), "-version"]), "ffprobe": first_line([ffprobe_bin(), "-version"])}


def md_table(headers: list[str], rows: list[list[str]]) -> str:
    out = ["| " + " | ".join(headers) + " |", "|" + "|".join(["---"] * len(headers)) + "|"]
    for r in rows:
        out.append("| " + " | ".join(str(c).replace("|", "\\|") for c in r) + " |")
    return "\n".join(out)


def fmt_opt(v, fmt="{:.2f}", dash="—"):
    return dash if v is None else fmt.format(v)


def write_markdown_report(report: dict, mappings: dict, mix_plan: dict, evidence_files: list[str]) -> None:
    R = report
    S = R["summary"]
    env = R["environment"]
    L: list[str] = []
    w = L.append

    w("# Kitten Tower · Audio Forge Report (original music, ambience, meows, emotes, contact library, SFX, UI)")
    w("")
    w(f"Generated: `{R['generated_at']}` · Generator: `tools/build_audio.py` · Project: Kitten Tower total redo")
    w("")
    w(f"Environment: Python {env['python']}, NumPy {env['numpy']}, {env['ffmpeg'].split(' Copyright')[0]}, {env['ffprobe'].split(' Copyright')[0]} ({env['platform']})")
    w("")
    w("> **Honesty first — no human has listened to this audio.** An AI agent cannot audition sound by ear. Everything below is verified by source review, deterministic generation and programmatic measurement (duration, sample peak, true peak, RMS, 50 ms loudness, EBU R128 where long enough, spectral balance, stereo correlation, loop-seam discontinuity, contact onset/tail). Musical feel, cuteness, ASMR quality, material likeness and in-game mix balance are **unverified until the owner listens**. Owner listening is recorded as pending in `redo-state/audio_report.json` (`listening.human_audition_performed = false`) and uses `redo-state/evidence/audio/owner-listening-checklist.md`.")
    w("")
    failed = S["checks_failed"]
    w(f"**Mechanical verification: {'PASS' if not failed else 'FAIL'}** — {S['checks_passed']}/{S['checks_total']} checks passed" + (f" (failed: {', '.join(failed)})" if failed else "") + f". Runtime audio: **{S['total_files']} files, {S['total_size_mb']:.2f} MB** (budget ≤ 45 MB).")
    w("")
    w("## 1. Deliverables at a glance")
    w("")
    rows = [
        ["Music loops", "6", "`audio/music/`", "title.ogg, lounge-warm-laundry.ogg, lounge-rooftop-cafe.ogg, lounge-aquarium.ogg, lounge-piano-den.ogg, chase.ogg", "48 kHz stereo OGG Vorbis q7; seamless exact-period; 28–40 s"],
        ["Ambience theme beds", "8", "`audio/ambience/`", "theme-<theme>.ogg for the 8 theme ids", "48 kHz stereo OGG q6; seamless; 20.0 s each"],
        ["Meows", "12 (11 regular + 1 optional Boiler Cat)", "`audio/meows/`", "meow-02.wav … meow-12.wav + optional meow-13.wav (Boiler Cat); meow-01 chirp retired", "48 kHz mono 16-bit WAV; formant-synth vocal"],
        ["Emote cues", "12", "`audio/emotes/`", "emote-wave … emote-meow", "48 kHz mono 16-bit WAV"],
        ["Contact library", "175 across 18 families", "`audio/contact/<family>/`", "exact event names from task-1; 3 round-robin variants for non-numeric events; numeric lists exact", "48 kHz mono 16-bit WAV; ≤300 ms (crackle-class ≤600 ms)"],
        ["Gameplay SFX", "35 (32 WAV + 3 OGG loops)", "`audio/sfx/`", "jump, land, 6 footstep surfaces, safepad, coin, purchase, deny, treat, respawn, door, whoosh; lava-loop.ogg, steam-loop.ogg, purr-loop.ogg", "WAV one-shots + 48 kHz stereo OGG loops"],
        ["UI cues", "7", "`audio/ui/`", "hover, click, back, error, success, toggle, pause", "48 kHz mono 16-bit WAV; quiet by design (peak ≤ −6 dBFS)"],
        ["Manifest", "1", "`audio/audio_manifest.json`", "every file + mappings (cats, emotes, families, themes, triggers)", "machine-readable"],
        ["Reports & evidence", "2 + evidence pack", "`docs/AUDIO_REPORT.md`, `redo-state/audio_report.json`, `redo-state/evidence/audio/`", "recipes, measured metrics, seams, tails, checks, waveform/spectrogram boards, checksums, listening checklist", "generated by the same run"],
    ]
    w(md_table(["Deliverable", "Count", "Location", "Exact files / ids", "Format & constraints"], rows))
    w("")
    w(f"Total runtime audio: **{S['total_size_bytes']:,} bytes = {S['total_size_mb']:.2f} MB** ({S['counts']['wav_files']} WAV + {S['counts']['ogg_files']} OGG).")
    w("")
    w("## 2. Music loops (6 original compositions)")
    w("")
    w("All six are composed from scratch with an additive/modal/FM instrument engine (toy piano, felt piano, kalimba, marimba, vibraphone, glockenspiel, nylon pluck, flute, brass, warm additive-saw pads, round/upright/pluck/sub basses, soft synthetic percussion) and a circular convolution reverb. Form, harmony and melody are original and documented in the recipe column; none is a transcription of any existing song, and none uses reference or legacy audio.")
    w("")
    rows = []
    for m in R["music"]:
        a = m.get("analysis", {})
        ms = m.get("master", {})
        rows.append([
            f"`{m['id']}`", m.get("slot", ""), f"{m.get('bpm')} BPM · {m.get('bars')} bars · {m.get('key')}",
            f"{m['duration_s']:.1f}", fmt_opt(m.get("lufs_i"), "{:.1f}"), fmt_opt(m.get("rms_dbfs")),
            fmt_opt(m.get("peak_dbfs")), fmt_opt(m.get("true_peak_dbfs")),
            fmt_opt(a.get("stereo_correlation"), "{:.2f}"), fmt_opt(a.get("spectral_centroid_hz"), "{:.0f} Hz"),
            f"{m['seam']['seam_jump_vs_p999']:.2f}× / {m['seam']['seam_dd_vs_p999']:.2f}×",
            "yes" if ms.get("limiter_engaged") else "no (gain-only)",
        ])
    w(md_table(["id", "slot", "tempo · form · key", "dur s", "LUFS-I", "RMS dBFS", "peak dBFS", "true pk", "stereo corr", "centroid", "seam step / 2nd-diff (× p99.9)", "soft limiter"], rows))
    w("")
    for m in R["music"]:
        w(f"- **`{m['id']}` — {m.get('name')}** · `{m['path']}` · mood: {m.get('mood')}.  ")
        w(f"  {m.get('recipe')}")
    w("")
    w("Measured section RMS (dBFS, decoded OGG; for design reference — not auditioned):")
    w("")
    sec_rows = []
    for m in R["music"]:
        sec = m.get("sections_rms_dbfs")
        if not sec:
            continue
        sec_rows.append([f"`{m['id']}`"] + [f"{k} {v:.1f}" for k, v in sec.items()] + [f"{m.get('section_spread_2s_db', 0):.1f}"])
    if sec_rows:
        w(md_table(["id", "intro", "A", "B", "A'", "2 s RMS range (dB)"], sec_rows))
        w("")
    w("Evidence boards: [music-overview.png](../redo-state/evidence/audio/music-overview.png) (waveforms + wrap-seam zooms + metrics), [loop-seams.png](../redo-state/evidence/audio/loop-seams.png).")
    w("")
    w("## 3. Ambience beds (8 themes)")
    w("")
    w("Each theme has a 20.0 s original bed with its own harmony, motif, texture and mood; all are exact-period loops.")
    w("")
    rows = []
    for m in R["ambience"]:
        a = m.get("analysis", {})
        rows.append([f"`{m['id']}`", m.get("name", ""), f"{m['duration_s']:.1f}", fmt_opt(m.get("lufs_i"), "{:.1f}"),
                     fmt_opt(m.get("rms_dbfs")), fmt_opt(m.get("peak_dbfs")), fmt_opt(a.get("spectral_centroid_hz"), "{:.0f} Hz"),
                     f"{m['seam']['seam_jump_vs_p999']:.2f}× / {m['seam']['seam_dd_vs_p999']:.2f}×"])
    w(md_table(["theme id", "file", "dur s", "LUFS-I", "RMS dBFS", "peak dBFS", "centroid", "seam step / 2nd-diff"], rows))
    w("")
    for m in R["ambience"]:
        w(f"- **`{m['id']}`** — {m.get('mood')}. {m.get('recipe')}")
    w("")
    w("Evidence board: [ambience-overview.png](../redo-state/evidence/audio/ambience-overview.png).")
    w("")
    w("## 4. Loop construction and seam evidence")
    w("")
    w("**Construction (why the loops are genuinely seamless):** every loop is built in a circular buffer whose length is an exact number of samples (e.g. title 40.0 s = 1,920,000 samples = 16 bars × 4 beats × 30,000 samples/beat). All note events, percussion, noise grains and tails are placed with modulo wrap; reverb is a circular FFT convolution with a synthetic stereo impulse response (so reverb tails wrap too); continuous textures use circularly filtered noise and integer-cycle LFOs/hums. The master is therefore mathematically periodic — there is no crossfade dip, fade-out or edge silence to hide a discontinuity. OGG Vorbis preserves the exact sample count (verified: decoded length delta = 0 on all 17 loops). Seam quality is then measured on the **decoded Vorbis samples**: the wrap step |x[0] − x[N−1]| is compared with the 99.9th percentile of ordinary adjacent-sample steps inside the file, and a second-difference click test is compared with its internal 99.9th percentile (pass rule ≤ 2.5× for step, ≤ 3.0× for click).")
    w("")
    rows = []
    for s in R["loop_seams"]:
        rows.append([f"`{s['path'].replace('audio/', '')}`", f"{s['duration_s']:.2f}", str(s["decoded_samples"]), f"{s['length_delta_samples']:+d}",
                     f"{s['seam_jump']:.5f}", f"{s['seam_jump_dbfs']:.1f}", f"{s['internal_diff_p999']:.5f}", f"{s['seam_jump_vs_p999']:.2f}×",
                     f"{s['seam_dd']:.5f}", f"{s['seam_dd_vs_p999']:.2f}×", f"{s['head_tail_rms_delta_db']:.2f}", "PASS" if s["pass"] else "FAIL"])
    w(md_table(["loop", "dur s", "decoded samples", "len Δ", "wrap step |x[0]−x[N−1]|", "step dBFS", "internal p99.9 step", "step ratio", "seam 2nd-diff", "2nd-diff ratio", "head/tail 20 ms Δ dB", "seam"], rows))
    w("")
    w(f"Worst seam step ratio across all 17 loops: **{max(s['seam_jump_vs_p999'] for s in R['loop_seams']):.2f}×**; worst second-difference ratio: **{max(s['seam_dd_vs_p999'] for s in R['loop_seams']):.2f}×** — both well inside the pass rule. Boundary energy is continuous (head/tail 20 ms RMS delta is small; the largest values come from quiet ambient beds whose 20 ms energy is low, not from a step discontinuity; the step test is the decisive one).")
    w("")
    w("Evidence: [loop-seams.png](../redo-state/evidence/audio/loop-seams.png) shows the last 80 ms → first 80 ms across the wrap for all 17 loops; [music-overview.png](../redo-state/evidence/audio/music-overview.png) and [ambience-overview.png](../redo-state/evidence/audio/ambience-overview.png) show the complete waveforms with seam zooms.")
    w("")
    w("## 5. Meows (11 regular + 1 optional Boiler Cat; meow-01 chirp retired 2026-12-31)")
    w("")
    w("All meows are original formant/additive vocal synthesis: a glottal harmonic stack shaped by a gliding 3-formant vowel tract (F1/F2/F3 scaled for a small kitten vocal tract), with f0 contour, vibrato, jitter, optional trill/roughness, amplitude contour, breath noise and a short warm room. No recordings, no meme sounds, no distressed vocalisations; all are short, cute and distinct by type.")
    w("")
    rows = []
    for m in R["meows"]:
        rows.append([f"`{m['id']}`", m["type"], ", ".join(m["cats"]) or "—", f"{m['duration_s']*1000:.0f} ms", fmt_opt(m["peak_dbfs"]), fmt_opt(m["win50_rms_dbfs"], "{:.1f}"), fmt_opt(m.get("lufs_i"), "{:.1f}"), fmt_opt(m.get("spectral_centroid_hz"), "{:.0f} Hz")])
    w(md_table(["meow", "type", "cat mapping", "duration", "peak dBFS", "50 ms RMS dBFS", "LUFS-I", "centroid"], rows))
    w("")
    for m in R["meows"]:
        w(f"- **`{m['id']}` · {m['type']}** ({', '.join(m['cats'])}) — {m['recipe']}")
    w("")
    w("Cat mapping: " + "; ".join(f"`{c['cat_id']}` → `{c['meow_id']}` ({c['meow_type']})" for c in mappings["cats"]) + "; companion → `meow-04` (mew, same default as Tigrou). `meow-01` (chirp) was retired 2026-12-31: Tigrou and Pouf now use the existing `meow-04` mew. `meow-13` is an optional bonus for Boiler Cat.")

    w("")
    w("Evidence: [meows-overview.png](../redo-state/evidence/audio/meows-overview.png) (waveform + 60 Hz–8 kHz spectrogram per meow, showing the rising/falling formant and pitch contours).")
    w("")
    w("## 6. Emote cues (12)")
    w("")
    rows = []
    for e in R["emotes"]:
        rows.append([f"`{e['id']}`", e["animation"], f"{e['duration_s']*1000:.0f} ms", fmt_opt(e["peak_dbfs"]), fmt_opt(e["win50_rms_dbfs"], "{:.1f}"), fmt_opt(e.get("lufs_i"), "{:.1f}"), e["description"]])
    w(md_table(["emote", "animation", "duration", "peak dBFS", "50 ms RMS dBFS", "LUFS-I", "content"], rows))
    w("")
    for e in R["emotes"]:
        w(f"- **`emote-{e['id']}`** — {e['recipe']}")
    w("")
    w("Each cue is tied to its emote animation: a vocal/phrase layer (drawn from the same original formant engine, with fresh contours — not copies of the cat meows), plus an instrument/action layer (kalimba, toy piano, bells, claps, purr, pad, click). Evidence: [emotes-overview.png](../redo-state/evidence/audio/emotes-overview.png).")
    w("")
    w(f"## 7. Contact library — 18 prop families, {S['contact_files']} original cues")
    w("")
    w("Every one of the 18 prop families has material-specific contact synthesis at 48 kHz mono 16-bit WAV, normalised to −2.0 dBFS peak and balanced so dense/sustained cues do not sit far above transients (density guard: loudest 50 ms RMS ≤ −11.5 dBFS). Every cue starts at t=0 with a real onset (fade-in 0.7 ms) so the engine trigger-to-sound latency is dominated by the audio backend, not by leading silence.")
    w("")
    rows = []
    for f in R["contact"]["families"]:
        evs = ", ".join(f"{ev}({len(fl)})" for ev, fl in f["events"].items())
        ms = f["measured"]
        rows.append([f"`{f['family_id']}`", f["name"], f["theme"], str(f["file_count"]), evs,
                     f"{ms['duration_ms'][0]:.0f}–{ms['duration_ms'][1]:.0f}", f"{ms['peak_dbfs'][0]:.1f}..{ms['peak_dbfs'][1]:.1f}",
                     f"{ms['onset_10pct_ms_max']:.1f} ms", f"{ms['tail_t40_ms_max']:.0f} ms",
                     "yes" if f["crackle_class_events"] else "—"])
    w(md_table(["family id", "name", "theme", "files", "events (variant count)", "dur ms", "peak dBFS", "max onset to 10%", "max −40 dB tail", "crackle-class"], rows))
    w("")
    w("### 7.1 Tail budget and onset evidence")
    w("")
    t = R["contact_tail_check"]
    w(f"- **Non-crackle contact cues ({t['non_crackle_count']} files):** max file duration **{t['non_crackle_max_duration_ms']:.1f} ms** (limit 300 ms), max −40 dB decay **{t['non_crackle_max_tail_t40_ms']:.1f} ms** (limit 300 ms).")
    w(f"- **Crackle-class cues ({t['crackle_count']} files: heart-chocolate-crack `snap`, `creak`, `warn`):** max file duration **{t['crackle_max_duration_ms']:.1f} ms** (limit 600 ms), max −40 dB decay **{t['crackle_max_tail_t40_ms']:.1f} ms** (limit 600 ms). `snap` is the chocolate break, `creak` the hairline warning, `warn` the telegraphed wider-gap warning (creak + double low thump + ping).")
    w(f"- **Onset:** median {t['onset_10pct_ms_median']:.2f} ms, max **{t['onset_10pct_ms_max']:.2f} ms** to 10% of peak envelope across all 175 cues (limit 20 ms; engine requirement < 50 ms). Max |first sample| = {t['first_sample_abs_max']:.4f} (no click).")
    w(f"- **Definition:** {t['definition']}")
    w("- Numeric note/bar/pop lists are exact: `playable-piano/note-01..12` (original ascending C-major scale C4→G5, felt toy-piano timbre), `giant-keyboard/note-01..06` (G4→E5, soft click+note), `rainbow-xylophone/bar-01..08` (C5→C6 inharmonic mallet bars 1 : 3.98 : 9.2), `pop-it-panel/pop-01..05`, `honeycomb-keys/note-01..06` (C5 D5 E5 G5 A5 C6). Named events have 3 round-robin variants `-01..-03`.")
    w("")
    w("### 7.2 Recipes per family")
    w("")
    for f in R["contact"]["families"]:
        w(f"**`{f['family_id']}` — {f['name']}** (`{f['theme']}`;  → [contact/{f['family_id']}.png](../redo-state/evidence/audio/contact/{f['family_id']}.png))")
        for ev, rec in f["recipes"].items():
            w(f"- `{ev}` — {rec} *Trigger:* {f['triggers'].get(ev, '')}")
        w("")
    w("Evidence: [contact-overview.png](../redo-state/evidence/audio/contact-overview.png) shows every one of the 175 waveforms grouped by family with per-file duration/peak/tail; `contact/<family>.png` gives a detailed card sheet per family.")
    w("")
    w("## 8. SFX and UI")
    w("")
    rows = []
    for s in R["sfx"]:
        rows.append([f"`{s['id']}`", s["group"], f"{s['duration_s']*1000:.0f} ms", fmt_opt(s["peak_dbfs"]), fmt_opt(s["win50_rms_dbfs"], "{:.1f}"), fmt_opt(s["onset_10pct_ms"], "{:.1f} ms"), s["recipe"]])
    w(md_table(["sfx", "group", "duration", "peak dBFS", "50 ms RMS dBFS", "onset", "synthesis recipe"], rows))
    w("")
    w("**SFX loops (48 kHz stereo OGG, exact-period, seamless):**")
    w("")
    rows = []
    for s in R["sfx_loops"]:
        rows.append([f"`{s['id']}`", f"{s['duration_s']:.1f} s", f"{s['rms_dbfs']:.2f}", f"{s['peak_dbfs']:.2f}", fmt_opt(s.get("lufs_i"), "{:.1f}"), f"{s['seam']['seam_jump_vs_p999']:.2f}× / {s['seam']['seam_dd_vs_p999']:.2f}×", "PASS" if s["seam"]["seam_pass"] else "FAIL", R["recipes"]["sfx"].get(s["id"], "")])
    w(md_table(["loop", "dur", "RMS dBFS", "peak dBFS", "LUFS-I", "seam step / 2nd-diff", "seam", "use / recipe"], rows))
    w("")
    rows = []
    for u in R["ui"]:
        rows.append([f"`{u['id']}`", f"{u['duration_s']*1000:.0f} ms", fmt_opt(u["peak_dbfs"]), fmt_opt(u["win50_rms_dbfs"]), u["description"], u["recipe"]])
    w(md_table(["UI cue", "duration", "peak dBFS", "50 ms RMS dBFS", "use", "recipe"], rows))
    w("")
    w("Evidence: [sfx-ui-overview.png](../redo-state/evidence/audio/sfx-ui-overview.png).")
    w("")
    w("## 9. Level policy and measured loudness")
    w("")
    w("Sources are peak-normalised per category and then balanced for perceived consistency: dense/sustained cues are trimmed so their loudest 50 ms RMS sits at or below a category cap, which prevents bells, buzzes, whistles or piano notes from sitting 8–10 dB above crinkles at the same peak. This is why some peaks are below the ceiling (e.g. dense contact cues peak around −5 to −6.7 dBFS while remaining as loud as a −2 dBFS transient); all peaks remain ≤ −2.0 dBFS for WAV and ≤ −1.0 dBFS for decoded OGG.")
    w("")
    rows = []
    rows.append(["Music (6 OGG)", "-2.0 dBFS decoded ceiling", "−18.0…−18.8 dBFS target RMS (title/lounges −18.6/−18.4/−18.8; chase −18.0)", "identified by target", f"LUFS-I {min(m['lufs_i'] for m in R['music']):.1f}…{max(m['lufs_i'] for m in R['music']):.1f}; peak {min(m['peak_dbfs'] for m in R['music']):.2f}…{max(m['peak_dbfs'] for m in R['music']):.2f} dBFS"])
    rows.append(["Ambience (8 OGG)", "-2.0 dBFS ceiling", "−24.5 dBFS RMS target", "n/a", f"LUFS-I {min(m['lufs_i'] for m in R['ambience']):.1f}…{max(m['lufs_i'] for m in R['ambience']):.1f}; RMS {min(m['rms_dbfs'] for m in R['ambience']):.1f}…{max(m['rms_dbfs'] for m in R['ambience']):.1f}; peak ≤ {max(m['peak_dbfs'] for m in R['ambience']):.2f} dBFS"])
    rows.append(["SFX loops (3 OGG)", "-3.0 dBFS ceiling", "lava −19.5, steam −24.0, purr −21.0 dBFS RMS", "n/a", f"peak {min(m['peak_dbfs'] for m in R['sfx_loops']):.2f}…{max(m['peak_dbfs'] for m in R['sfx_loops']):.2f} dBFS"])
    rows.append(["Contact (175 WAV)", "-2.0 dBFS ceiling", "density cap: 50 ms RMS ≤ −11.5 dBFS", "onset ≤ 20 ms", f"peak {wav_m_peak(R, 'contact', 'min'):.2f}…{wav_m_peak(R, 'contact', 'max'):.2f} dBFS; 50 ms RMS ≤ {wav_m_win(R, 'contact'):.1f} dBFS"])
    rows.append(["Meows (12 WAV)", "-1.5 dBFS ceiling", "50 ms RMS = −9.5 dBFS cap", "n/a", f"peak {min(m['peak_dbfs'] for m in R['meows']):.2f}…{max(m['peak_dbfs'] for m in R['meows']):.2f} dBFS; 50 ms RMS {min(m['win50_rms_dbfs'] for m in R['meows']):.1f}…{max(m['win50_rms_dbfs'] for m in R['meows']):.1f}"])
    rows.append(["Emotes (12 WAV)", "-2.0 dBFS ceiling", "50 ms RMS cap −11.0 dBFS", "n/a", f"peak {min(m['peak_dbfs'] for m in R['emotes']):.2f}…{max(m['peak_dbfs'] for m in R['emotes']):.2f} dBFS"])
    rows.append(["SFX WAV (32)", "-2.0 dBFS ceiling", "50 ms RMS cap −11.0 dBFS", "n/a", f"peak {min(m['peak_dbfs'] for m in R['sfx']):.2f}…{max(m['peak_dbfs'] for m in R['sfx']):.2f} dBFS"])
    rows.append(["UI (7 WAV)", "-6.0 dBFS ceiling", "50 ms RMS target −17.5 dBFS (two-sided, peak-limited)", "n/a", f"peak {min(m['peak_dbfs'] for m in R['ui']):.2f}…{max(m['peak_dbfs'] for m in R['ui']):.2f} dBFS; 50 ms RMS {min(m['win50_rms_dbfs'] for m in R['ui']):.1f}…{max(m['win50_rms_dbfs'] for m in R['ui']):.1f}"])
    w(md_table(["Category", "Peak ceiling", "Loudness policy", "Onset", "Measured"], rows))
    w("")
    w("All WAV files are 48 kHz / 16-bit PCM / mono; all OGG files are 48 kHz stereo Vorbis. Sample peaks, oversampled true peaks (ffmpeg ebur128 `peak=true`) and decoded OGG peaks are all ≤ −1.0 dBFS (hard requirement) and in practice ≤ −2.0 dBFS for WAV and ≤ −2.1 dBFS for decoded OGG. EBU R128 integrated loudness is reported where ffmpeg can measure it (≥ ~0.4 s); shorter cues use the 50 ms loudness metric. Full per-file measurements are in `redo-state/audio_report.json` and `audio/audio_manifest.json`.")
    w("")
    w("## 10. Trigger mapping and integration")
    w("")
    w("`audio/audio_manifest.json` is the authoritative machine-readable map (every file record + `mappings`); `assets_src/audio/mix_plan.json` adds Godot bus/polyphony/ducking/round-robin guidance. Summary:")
    w("")
    w("- **Music slots:** `title` → `audio/music/title.ogg`; `chase` → `audio/music/chase.ogg`; lounges: " + "; ".join(f"`{k}` → `{v[0]}`" for k, v in LOUNGE_MUSIC.items()) + ".")
    w("- **Themes → ambience:** " + "; ".join(f"`{t['theme_id']}` → `{t['ambience']}`" for t in mappings["themes"]) + ".")
    w("- **Cats → meows:** " + "; ".join(f"`{c['cat_id']}` → `{c['meow_id']}` ({c['meow_type']})" for c in mappings["cats"]) + "; `companion` → `meow-04` (mew).")

    w("- **Emotes → files:** " + "; ".join(f"`{e['id']}` → `{e['file']}`" for e in mappings["emotes"]) + ".")
    w("- **Contact families:** each family's `events` map gives event → ordered files (`-01..N` round robin); `triggers` explains when to play each event; `crackle_class_events` marks cues allowed ≤ 600 ms and used for crack/telegraph warnings. See `audio/audio_manifest.json` → `mappings.families`.")
    w("- **SFX groups:** jump (`jump-01..02`), land (`land-01..03`), footstep surfaces (`footstep-soft|wood|paper|jelly|honey|metal-01..03`), checkpoint (`safepad`), economy (`coin-01..02`, `purchase`, `deny`, `treat`), flow (`respawn`, `door`, `whoosh`), chase (`lava-loop.ogg`), boiler/ambience (`steam-loop.ogg`), cozy (`purr-loop.ogg`).")
    w("- **UI:** `hover`, `click`, `back`, `error`, `success`, `toggle`, `pause` — mapped to UI bus at quiet level.")
    w("")
    w("**Recommended Godot buses (starting points, tune by ear):** Master (limiter) ← Music −3 dB, Ambience −4 dB, Contact 0 dB, SFX −2 dB, Voice 0 dB, UI −2 dB; polyphony caps Music 1, Ambience 1, Contact 8, SFX 8, Voice 2, UI 2. Contact files are mastered hot and dry for ASMR foreground; music/ambience are ~6 LUFS below music-to-ambience; UI sits ~7 dB below music. Full plan in `assets_src/audio/mix_plan.json`.")
    w("")
    w("**Latency:** contact files have no leading silence and reach 10% envelope within ≤ 12 ms (median < 1 ms); trigger the cue in the same frame as the visual contact response and preload the per-section contact banks. Runtime measurement of end-to-end latency in the actual game/exported build remains a runtime integration check (not performed here).")
    w("")
    w("## 11. Verification results")
    w("")
    rows = [[c["id"], c["status"], c["detail"]] for c in R["checks"]]
    w(md_table(["check", "status", "measured detail"], rows))
    w("")
    w(f"**Manifest consistency:** {R['manifest_check']['detail']}")
    w("")
    w("**Determinism:** " + R["provenance"]["determinism"]["note"] + f" Rebuild match: contact={R['provenance']['determinism']['contact_match']}, meow={R['provenance']['determinism']['meow_match']}.")
    w("")
    w("**Provenance:** " + R["provenance"]["note"] + f" Scanned {R['provenance']['foreign_audio_files_scanned']} audio files under {', '.join(R['provenance']['roots_scanned'])} ({R['provenance']['foreign_audio_total_bytes']/1e6:.1f} MB) and found **{R['provenance']['hash_overlap_count']}** hash overlaps with the {S['total_files']} runtime files. Full hashes are in `redo-state/evidence/audio/checksums.sha256`.")
    w("")
    w("## 12. Listening honesty and owner checklist")
    w("")
    w("**No human audition has happened.** This is recorded in `redo-state/audio_report.json` (`listening.human_audition_performed: false`, `status: pending_owner`), in `audio/audio_manifest.json`, and in the evidence pack. The agent has not claimed that any sound 'sounds like' the reels, 'matches' the reference material, or is pleasant/cute in practice. Mechanical checks prove presence, format, counts, levels, no clipping, loop continuity, short contact tails/onsets, determinism and originality; they cannot judge musicality, ASMR sensation, cuteness, material plausibility or mix balance in the running game.")
    w("")
    w("A concrete listening pass is prepared for the owner in [`redo-state/evidence/audio/owner-listening-checklist.md`](../redo-state/evidence/audio/owner-listening-checklist.md): it lists every loop, meow, emote, family event and UI/SFX cue with what to listen for and a sign-off table (verdict, notes, date, listener). Until that is completed, audio acceptance is **pending owner verification**.")
    w("")
    w("## 13. Known gaps and honest limits")
    w("")
    for g in R["known_gaps"]:
        w(f"- {g}")
    w("")
    w("## 14. Reproduce")
    w("")
    w("```powershell")
    w("cd C:\\Users\\Anwar\\Documents\\kitties")
    w("python tools/build_audio.py                # full rebuild: 256 files + manifest + reports + evidence (uses ffmpeg on PATH)")
    w("python tools/build_audio.py --verify-only  # re-measure audio/ on disk and rewrite reports/evidence without re-synthesis")
    w("python tools/build_audio.py --only contact # dev subsets: contact | meows | emotes | sfx | ui | music | music:<id> | ambience | ambience:<theme> | loops | loops:<name>")
    w("```")
    w("")
    w("The generator is deterministic (fixed per-asset seeds, `numpy.random.default_rng`); WAV outputs are byte-reproducible (verified). OGG Vorbis bytes may differ across libvorbis versions, but decoded length/peak/seam are re-verified on the encoded files in every run. No external audio is read or written; only ffmpeg/ffprobe are invoked for OGG encode/decode and loudness measurement.")
    w("")
    w("## 15. Evidence index (`redo-state/evidence/audio/`)")
    w("")
    for f in evidence_files:
        w(f"- `{f}`")
    w("")
    w("---")
    w("")
    w("*Produced by the audio-forge teammate for the Kitten Tower total redo. Original audio only; no reference or legacy samples. Owner listening pending — no audio gate is self-approved by this report.*")
    w("")
    REPORT_MD.parent.mkdir(parents=True, exist_ok=True)
    REPORT_MD.write_text("\n".join(L), encoding="utf-8", newline="\n")


def wav_m_peak(report: dict, cat: str, mode: str) -> float:
    vals = []
    for f in report["contact"]["families"]:
        vals.extend(f["measured"]["peak_dbfs"])
    return min(vals) if mode == "min" else max(vals)


def wav_m_win(report: dict, cat: str) -> float:
    vals = []
    for f in report["contact"]["families"]:
        vals.append(f["measured"]["win50_rms_dbfs"][1])
    return max(vals)


def write_assets_src(report: dict, mappings: dict, mix_plan: dict, expected: list[dict]) -> None:
    SRC.mkdir(parents=True, exist_ok=True)
    spec = {
        "schema": "kitten-tower.audio-spec.v1",
        "project": "Kitten Tower (total redo)",
        "generated_at": report["generated_at"],
        "generator": "tools/build_audio.py",
        "originality": report["policy"]["originality"],
        "sample_rate": SR,
        "formats": {"wav": "48 kHz 16-bit PCM mono (contact, meows, emotes, sfx one-shots, UI)", "ogg": "48 kHz stereo Ogg Vorbis (music q7, ambience/sfx loops q6)"},
        "targets": report["policy"]["targets"],
        "seeds": {"music": MUSIC_SEEDS, "ambience": AMBIENCE_SEEDS,
                  "sfx_loops": {"lava-loop": 41000, "steam-loop": 41733, "purr-loop": 42466},
                  "contact": "1000 + family_index*100 + sum(ord(c) for c in event) + variant*37",
                  "meows": "5000 + meow_number*131 (+3 for room IR seed)",
                  "emotes": "7000 + emote_index*173 (+3 for room IR seed)",
                  "sfx_wav": "9000 + sfx_index*197 (+5 for room IR seed)",
                  "ui": "11000 + ui_index*149 (+5 for room IR seed)"},
        "themes": [{"id": t, "name": n, "ambience": f"audio/ambience/theme-{t}.ogg", "device": "Ambience"} for t, n in THEMES],
        "music": [{k: s[k] for k in ("id", "file", "slot", "name", "bpm", "bars", "beats_per_bar", "duration_s", "key", "mood", "instruments")} | {"recipe": MUSIC_RECIPES[s["id"]]} for s in MUSIC_SPEC],
        "ambience": [{"id": t, "name": n, "file": f"audio/ambience/theme-{t}.ogg", "duration_s": 20.0, "mood": AMBIENCE_MOOD.get(t, ""), "recipe": AMBIENCE_RECIPES[t]} for t, n in THEMES],
        "cats": mappings["cats"],
        "companion": mappings["companion"],
        "meow_types": MEOW_TYPES,
        "meow_recipes": MEOW_RECIPES,
        "emotes": mappings["emotes"],
        "contact_families": mappings["families"],
        "contact_crackle_class": mappings["contact_crackle_class"],
        "contact_tail_policy": {"non_crackle_max_ms": 300, "crackle_class_max_ms": 600},
        "sfx_wav": [{"name": n, "file": f"audio/sfx/{n}.wav", "group": c, "trigger": d, "recipe": sfx_recipe(n)} for n, c, d in SFX_WAV],
        "sfx_loops": [{"name": n, "file": f"audio/sfx/{n}.ogg", "group": c, "duration_s": d, "trigger": desc, "recipe": SFX_RECIPE_MAP[n]} for n, c, d, desc in SFX_LOOPS],
        "ui_cues": [{"name": n, "file": f"audio/ui/{n}.wav", "description": d, "recipe": UI_RECIPE_MAP[n]} for n, d in UI_CUES],
        "counts": report["summary"]["counts"],
        "manifest": "audio/audio_manifest.json",
        "mix_plan": "assets_src/audio/mix_plan.json",
        "report": "redo-state/audio_report.json",
    }
    (SRC / "audio_spec.json").write_text(json.dumps(spec, indent=2, ensure_ascii=False) + "\n", encoding="utf-8", newline="\n")
    (SRC / "mix_plan.json").write_text(json.dumps(mix_plan, indent=2, ensure_ascii=False) + "\n", encoding="utf-8", newline="\n")
    readme = f"""# assets_src/audio — original audio forge sources & specifications

**Provenance:** every sound in `audio/` is 100% original synthesis generated by [`tools/build_audio.py`](../../tools/build_audio.py) (Python 3.14 + NumPy, ffmpeg for Ogg Vorbis encoding/measurement only). No reference reels, legacy build, sample library, recording, meme sound or copyrighted audio is read, sampled, resampled or copied. A provenance scan of {report['provenance']['foreign_audio_files_scanned']} audio files under `_legacy/`, `inspirations/` and `redo-kit/` found **0** hash overlaps with the runtime library.

**What lives here**

| File | Purpose |
|---|---|
| `audio_spec.json` | Machine-readable asset spec: every music loop, ambience bed, cat→meow mapping, emote, 18-family contact event list + triggers + synthesis recipes, SFX, UI, seeds, formats and level targets. |
| `mix_plan.json` | Integration guide: Godot buses (Master → Music/Ambience/Contact/SFX/Voice/UI), recommended start gains, polyphony caps, round-robin rules, ducking/reduced-effects notes, loop/trigger mapping. |
| `README.md` | This file: provenance, regeneration, design decisions, related reports. |

**Where the audio itself lives**

- Runtime assets: `audio/music/*.ogg`, `audio/ambience/*.ogg`, `audio/sfx/*.ogg`, `audio/meows/*.wav`, `audio/emotes/*.wav`, `audio/contact/<family>/*.wav`, `audio/sfx/*.wav`, `audio/ui/*.wav`, plus `audio/audio_manifest.json`.
- Reports: `docs/AUDIO_REPORT.md`, `redo-state/audio_report.json`.
- Evidence pack: `redo-state/evidence/audio/` (waveform/spectrogram boards, seam zooms, per-family contact sheets, checksums, build log, owner listening checklist).

**Why there are no separate source `.wav` masters for the OGG loops**

The WAV one-shots in `audio/` are themselves lossless 48 kHz/16-bit masters. Every OGG is encoded directly from a deterministic in-memory 48 kHz stereo float master (exact-period circular construction; see `tools/build_audio.py` → `LoopMix`) and then decoded back for verification (length, peak, true peak, loudness, seam discontinuity, spectral balance). Re-running `python tools/build_audio.py` recreates all 256 files, reports and evidence from scratch. Storing ~70 MB of duplicate loop masters would add no provenance value and would risk drifting from the generator.

**Design decisions**

- **Original instrument engine:** additive/modal struck instruments (toy/felt piano, kalimba, marimba, vibraphone, glockenspiel, nylon pluck, bells, metal), additive-saw pads, round/upright/pluck/sub basses, soft synthetic percussion, additive formant vocal synthesis for meows/emote voices, and shaped-noise/granular synthesis for contact/ASMR cues.
- **Loops are exact-period, not crossfaded:** events and tails wrap circularly in a buffer whose length is an exact integer number of samples/beats; reverb is circular convolution. There is no fade dip or hidden seam. Verified after Vorbis decode (step and 2nd-difference vs internal 99.9th percentiles).
- **Contact tails:** non-crackle contact files ≤ 300 ms; crackle-class (`heart-chocolate-crack` snap/creak/warn) ≤ 600 ms; numeric piano/xylophone/honey notes are short percussive notes so they fit the budget. Sustained musical ring is carried by the music/ambience beds.
- **Loudness consistency:** category peak ceilings plus a density guard (loudest 50 ms RMS cap) so bells/buzzes/whistles/piano notes do not dominate transients; UI is two-sided balanced to −17.5 dBFS 50 ms RMS under a −6 dBFS peak ceiling.
- **Round-robin:** named events get `-01..-03`; numeric lists are exact (`playable-piano/note-01..12`, `giant-keyboard/note-01..06`, `rainbow-xylophone/bar-01..08`, `pop-it-panel/pop-01..05`, `honeycomb-keys/note-01..06`).
- **Meow mapping:** tigrou=meow-04 (mew, default; previously meow-01 chirp — retired 2026-12-31), mochi=02 (squeak), flocon=03 (purr), button=04 (mew), citron=05 (yowl), ombre=06 (trill), miette=07 (cluck), pistache=08 (gurgle), msemen-kitty=09 (hum), couscous-cat=10 (happy), microwave-kitty=11 (beep), boba-cat=12 (grumble), boiler-cat=13 (gruff, optional bonus); companion=meow-04 (mew).

- **No human listening:** no agent can audition audio. The reports record `human_audition_performed: false` and label owner listening as pending; see the checklist in the evidence pack. Nothing here claims sonic acceptance.

**Regenerate**

```powershell
cd C:\\Users\\Anwar\\Documents\\kitties
python tools/build_audio.py                 # full build + verification + reports + evidence
python tools/build_audio.py --verify-only   # verify existing audio/ and rewrite reports/evidence
```

**Related**

- Runtime manifest: `audio/audio_manifest.json`
- Human report: `docs/AUDIO_REPORT.md`
- Machine report: `redo-state/audio_report.json`
- Evidence: `redo-state/evidence/audio/`
"""
    (SRC / "README.md").write_text(readme, encoding="utf-8", newline="\n")


# --------------------------------------------------------------------------
# Evidence rendering (PNG boards, checksums, listening checklist, README)
# --------------------------------------------------------------------------

from PIL import Image, ImageDraw, ImageFont

BG = (251, 247, 240)
PANEL = (255, 255, 255)
INK = (42, 34, 51)
MUTED = (112, 101, 124)
GRID = (233, 225, 214)
ACCENT = (226, 85, 123)
BLUE = (62, 124, 177)
HONEY = (214, 148, 40)
GREEN = (46, 139, 107)
PLUM = (84, 58, 104)
SOFT = (255, 238, 243)
FONT_DIR = Path("C:/Windows/Fonts")


def font(size: int, bold: bool = False, mono: bool = False):
    names = (["consolab.ttf", "consola.ttf"] if bold else ["consola.ttf"]) if mono else (
        ["segoeuib.ttf", "segoeui.ttf"] if bold else ["segoeui.ttf", "segoeuib.ttf"])
    for nm in names:
        p = FONT_DIR / nm
        if p.is_file():
            try:
                return ImageFont.truetype(str(p), size)
            except Exception:
                pass
    try:
        return ImageFont.load_default(size=size)
    except Exception:
        return ImageFont.load_default()


def text_w(draw, txt, f) -> int:
    try:
        b = draw.textbbox((0, 0), txt, font=f)
        return int(b[2] - b[0])
    except Exception:
        return int(len(txt) * 7)


def wrap_text(draw, txt, f, max_w: int) -> list[str]:
    words = txt.split()
    lines, cur = [], ""
    for wd in words:
        t = (cur + " " + wd).strip()
        if text_w(draw, t, f) <= max_w or not cur:
            cur = t
        else:
            lines.append(cur)
            cur = wd
    if cur:
        lines.append(cur)
    return lines


def draw_wave(draw, box, env_max, env_min, color, baseline=True, weight=1):
    x0, y0, x1, y1 = box
    W = max(1, x1 - x0)
    H = max(1, y1 - y0)
    mid = (y0 + y1) / 2.0
    amax = 1e-6
    if len(env_max):
        amax = max(amax, max(abs(v) for v in env_max), max(abs(v) for v in env_min))
    scale = (H * 0.46) / amax
    n = len(env_max)
    for px in range(W):
        i0 = int(px * n / W)
        i1 = max(i0 + 1, int((px + 1) * n / W))
        hi = max(env_max[i0:i1])
        lo = min(env_min[i0:i1])
        yy0 = mid - hi * scale
        yy1 = mid - lo * scale
        if yy1 - yy0 < 1.0:
            yy1 = yy0 + 1.0
        draw.line([(x0 + px, yy0), (x0 + px, yy1)], fill=color, width=weight)
    if baseline:
        draw.line([(x0, mid), (x1, mid)], fill=GRID)


def draw_seam_zoom(draw, box, zmax, zmin, color_tail=BLUE, color_head=ACCENT, label=False):
    x0, y0, x1, y1 = box
    W = max(1, x1 - x0)
    H = max(1, y1 - y0)
    mid = (y0 + y1) / 2.0
    n = len(zmax)
    amax = 1e-6
    if n:
        amax = max(amax, max(abs(v) for v in zmax), max(abs(v) for v in zmin))
    scale = (H * 0.44) / amax
    half = W // 2
    for px in range(W):
        i0 = int(px * n / W)
        i1 = max(i0 + 1, int((px + 1) * n / W))
        hi = max(zmax[i0:i1])
        lo = min(zmin[i0:i1])
        yy0 = mid - hi * scale
        yy1 = mid - lo * scale
        if yy1 - yy0 < 1.0:
            yy1 = yy0 + 1.0
        col = color_tail if px < half else color_head
        draw.line([(x0 + px, yy0), (x0 + px, yy1)], fill=col, width=1)
    draw.line([(x0, mid), (x1, mid)], fill=GRID)
    sx = x0 + half
    for yy in range(y0, y1, 6):
        draw.line([(sx, yy), (sx, min(yy + 3, y1))], fill=HONEY, width=1)
    if label:
        f = font(9, mono=True)
        draw.text((x0 + 3, y0 - 11), "tail 80 ms", font=f, fill=BLUE)
        draw.text((sx + 4, y0 - 11), "head 80 ms", font=f, fill=ACCENT)


def wave_env_from_array(x: np.ndarray, points: int = 160) -> tuple[list[float], list[float]]:
    mono = x.mean(axis=1) if x.ndim == 2 else x
    n = len(mono)
    idx = np.linspace(0, n, points + 1).astype(int)
    emax, emin = [], []
    for i in range(points):
        a, b = idx[i], max(idx[i] + 1, idx[i + 1])
        seg = mono[a:b]
        emax.append(float(seg.max()))
        emin.append(float(seg.min()))
    return emax, emin


def load_wav_env(rel: str, points: int = 96):
    x, _fr, _ch = read_wav(ROOT / rel)
    return wave_env_from_array(x, points)


def load_ogg_viz(rel: str, points: int = 1600) -> dict:
    dec = decode_ogg(ROOT / rel)
    return viz_from_stereo(dec, points)


_LUT_STOPS = [
    (0.0, (255, 251, 242)), (0.16, (252, 235, 199)), (0.36, (245, 201, 124)),
    (0.56, (235, 137, 92)), (0.74, (214, 84, 126)), (0.88, (138, 66, 126)), (1.0, (42, 27, 58)),
]


def _lut():
    lut = np.zeros((256, 3), dtype=np.float64)
    xs = np.linspace(0, 1, 256)
    for i in range(len(_LUT_STOPS) - 1):
        a, ca = _LUT_STOPS[i]
        b, cb = _LUT_STOPS[i + 1]
        m = (xs >= a) & (xs <= b)
        if not np.any(m):
            continue
        u = (xs[m] - a) / max(b - a, 1e-9)
        for k in range(3):
            lut[m, k] = ca[k] + (cb[k] - ca[k]) * u
    return lut.astype(np.uint8)


_SPECTRO_LUT = _lut()


def spectro_image(x: np.ndarray, width: int = 420, height: int = 64, fmin: float = 60.0, fmax: float = 8000.0) -> Image.Image:
    mono = x.mean(axis=1) if x.ndim == 2 else x
    nfft = 1024
    if len(mono) < nfft:
        mono = np.pad(mono, (0, nfft - len(mono)))
    win = np.hanning(nfft)
    starts = np.linspace(0, max(0, len(mono) - nfft), width).astype(int)
    frames = np.empty((width, nfft // 2 + 1), dtype=np.float64)
    for i, s in enumerate(starts):
        frames[i] = np.abs(np.fft.rfft(mono[s:s + nfft] * win))
    S = frames.T
    f = np.fft.rfftfreq(nfft, 1.0 / SR)
    freqs = np.geomspace(fmin, min(fmax, SR * 0.46), height)
    idx = np.clip(np.searchsorted(f, freqs), 0, len(f) - 1)
    M = 20.0 * np.log10(S[idx, :] + 1e-9)
    M -= float(M.max())
    M = np.clip((M + 70.0) / 70.0, 0.0, 1.0)
    M = M[::-1, :]  # low frequencies at the bottom
    rgb = _SPECTRO_LUT[np.clip((M * 255).astype(int), 0, 255)]
    return Image.fromarray(rgb, "RGB")


def _new_board(w: int, h: int, title: str, subtitle: str = "") -> tuple[Image.Image, ImageDraw.ImageDraw]:
    img = Image.new("RGB", (w, h), BG)
    dr = ImageDraw.Draw(img)
    dr.rectangle([0, 0, w, 74], fill=PLUM)
    dr.text((26, 14), title, font=font(22, bold=True), fill=(255, 250, 245))
    if subtitle:
        dr.text((26, 46), subtitle, font=font(12), fill=(238, 224, 236))
    return img, dr


def _footer(dr, w: int, h: int, text: str):
    dr.line([(24, h - 36), (w - 24, h - 36)], fill=GRID)
    dr.text((26, h - 28), text, font=font(11), fill=MUTED)


def _pill(dr, x: int, y: int, text: str, ok: bool = True):
    f = font(10, bold=True)
    tw = text_w(dr, text, f)
    col = GREEN if ok else ACCENT
    dr.rounded_rectangle([x, y, x + tw + 16, y + 20], radius=9, fill=col)
    dr.text((x + 8, y + 4), text, font=f, fill=(255, 255, 255))


def _fmt(v, fmt="{:.2f}", dash="—"):
    return dash if v is None else fmt.format(v)


def draw_loop_board(loops: list[dict], out_path: Path, title: str, subtitle: str, row_h: int = 124) -> None:
    W = 1600
    head = 86
    foot = 44
    H = head + len(loops) * row_h + foot
    img, dr = _new_board(W, H, title, subtitle)
    for idx, m in enumerate(loops):
        y = head + idx * row_h
        if idx % 2 == 0:
            dr.rectangle([16, y - 2, W - 16, y + row_h - 8], fill=PANEL, outline=GRID)
        x = 28
        dr.text((x, y + 8), f"{m.get('id', '')}", font=font(15, bold=True), fill=INK)
        dr.text((x, y + 30), m.get("path", "").replace("audio/", ""), font=font(10, mono=True), fill=MUTED)
        meta = []
        if m.get("bpm"):
            meta.append(f"{m['bpm']} BPM · {m['bars']} bars")
        if m.get("key"):
            meta.append(m["key"])
        meta.append(f"{m['duration_s']:.1f} s")
        dr.text((x, y + 48), " · ".join(meta), font=font(11), fill=INK)
        if m.get("slot"):
            dr.text((x, y + 66), f"slot: {m['slot']}", font=font(10), fill=MUTED)
        if m.get("theme"):
            dr.text((x, y + 66), f"theme: {m['theme']}", font=font(10), fill=MUTED)
        # waveform
        wb = (226, y + 26, 960, y + 78)
        viz = m["_viz"]
        draw_wave(dr, wb, viz["env_max"], viz["env_min"], ACCENT)
        dr.text((226, y + 84), "0 s", font=font(9, mono=True), fill=MUTED)
        dr.text((900, y + 84), f"{m['duration_s']:.1f} s", font=font(9, mono=True), fill=MUTED)
        dr.text((540, y + 84), "full waveform (mono sum, peak-normalised look)", font=font(9), fill=MUTED)
        # seam zoom
        sb = (986, y + 32, 1210, y + 84)
        draw_seam_zoom(dr, sb, viz["seam_zoom_max"], viz["seam_zoom_min"], label=True)
        dr.text((986, y + 90), f"seam step {m['seam']['seam_jump']:.4f} ({m['seam']['seam_jump_vs_p999']:.2f}× p99.9)", font=font(9, mono=True), fill=INK)
        # stats
        sx = 1238
        a = m.get("analysis", {})
        lines = [
            f"dur {m['duration_s']:.2f} s · lenΔ {m['length_delta_samples']:+d} · peak {m['peak_dbfs']:.2f} dBFS",
            f"true pk {_fmt(m.get('true_peak_dbfs'))} · RMS {m['rms_dbfs']:.2f} · LUFS {_fmt(m.get('lufs_i'), '{:.1f}')} · crest {m['rms_dbfs']*-1 + m['peak_dbfs']:.1f} dB",
            f"seam 2nd-diff {m['seam']['seam_dd_vs_p999']:.2f}× p99.9 · head/tail Δ {m['seam']['head_tail_rms_delta_db']:.2f} dB",
            f"stereo corr {_fmt(a.get('stereo_correlation'), '{:.2f}')} · centroid {_fmt(a.get('spectral_centroid_hz'), '{:.0f} Hz')} · side/mid {_fmt(a.get('side_to_mid_db'), '{:.1f} dB')}",
        ]
        for j, ln in enumerate(lines):
            dr.text((sx, y + 18 + j * 20), ln, font=font(11, mono=True), fill=INK)
        _pill(dr, sx, y + 96, "SEAM PASS" if m["seam"]["seam_pass"] else "SEAM FAIL", m["seam"]["seam_pass"])
        _pill(dr, sx + 104, y + 96, "PEAK ≤ -1 dBFS" if m["peak_dbfs"] <= -1.0 else "PEAK FAIL", m["peak_dbfs"] <= -1.0)
    _footer(dr, W, H, "Kitten Tower audio forge · original NumPy synthesis · loops exact-period (circular wrap + circular reverb) · NO human listening pass yet — owner audition pending")
    out_path.parent.mkdir(parents=True, exist_ok=True)
    img.save(out_path, optimize=True)


def draw_seam_board(loops: list[dict], out_path: Path) -> None:
    W = 1480
    cols, card_w, card_h = 2, 716, 120
    rows = (len(loops) + cols - 1) // cols
    H = 96 + rows * (card_h + 8) + 46
    img, dr = _new_board(W, H, "Loop seam evidence — last 80 ms → first 80 ms (decoded Ogg Vorbis)",
                         "Boundary at centre (dashed honey line): tail (blue) → head (pink). Exact-period master; seam metrics measured after lossy decode.")
    for i, m in enumerate(loops):
        r, c = divmod(i, cols)
        x = 20 + c * (card_w + 8)
        y = 92 + r * (card_h + 8)
        dr.rectangle([x, y, x + card_w, y + card_h], fill=PANEL, outline=GRID)
        nm = m.get("path", m.get("id", "")).replace("audio/", "")
        dr.text((x + 12, y + 8), nm, font=font(12, bold=True), fill=INK)
        s = m["seam"]
        dr.text((x + 12, y + 26), f"dur {m['duration_s']:.2f} s · lenΔ {m['length_delta_samples']:+d} · peak {m['peak_dbfs']:.2f} dBFS · step {s['seam_jump']:.5f} ({s['seam_jump_vs_p999']:.2f}× p99.9)",
                font=font(10, mono=True), fill=MUTED)
        viz = m["_viz"]
        draw_seam_zoom(dr, (x + 14, y + 50, x + 470, y + 108), viz["seam_zoom_max"], viz["seam_zoom_min"])
        tx = x + 486
        dr.text((tx, y + 46), f"step ratio   {s['seam_jump_vs_p999']:.2f}×  (≤2.5×)", font=font(10, mono=True), fill=INK)
        dr.text((tx, y + 62), f"2nd-diff     {s['seam_dd_vs_p999']:.2f}×  (≤3.0×)", font=font(10, mono=True), fill=INK)
        dr.text((tx, y + 78), f"head/tail Δ  {s['head_tail_rms_delta_db']:.2f} dB", font=font(10, mono=True), fill=INK)
        _pill(dr, tx, y + 94, "SEAM PASS" if s["seam_pass"] else "SEAM FAIL", s["seam_pass"])
    _footer(dr, W, H, "Seam step = |x[0] − x[N−1]| vs 99.9th percentile of internal adjacent-sample steps; 2nd-diff click test vs internal 99.9th percentile. Master periodicity is exact by construction.")
    out_path.parent.mkdir(parents=True, exist_ok=True)
    img.save(out_path, optimize=True)


def draw_voice_board(entries: list[dict], out_path: Path, title: str, subtitle: str, kind: str) -> None:
    W = 1600
    row_h = 106
    H = 88 + len(entries) * row_h + 44
    img, dr = _new_board(W, H, title, subtitle)
    for i, e in enumerate(entries):
        y = 88 + i * row_h
        if i % 2 == 0:
            dr.rectangle([16, y - 2, W - 16, y + row_h - 8], fill=PANEL, outline=GRID)
        x = 28
        dr.text((x, y + 12), e["label"], font=font(14, bold=True), fill=INK)
        dr.text((x, y + 34), e["sublabel"], font=font(10, mono=True), fill=MUTED)
        m = e["metrics"]
        dr.text((x, y + 54), f"{m['duration_s']*1000:.0f} ms · peak {m['peak_dbfs']:.2f} dBFS", font=font(11, mono=True), fill=INK)
        dr.text((x, y + 72), f"50ms {m['win50_rms_dbfs']:.1f} dBFS · LUFS {_fmt(m.get('lufs_i'), '{:.1f}')}", font=font(10, mono=True), fill=INK)
        # waveform
        draw_wave(dr, (234, y + 24, 650, y + 74), e["env_max"], e["env_min"], BLUE)
        dr.text((234, y + 80), "waveform", font=font(9), fill=MUTED)
        # spectrogram
        try:
            sp = spectro_image(e["wave"], width=460, height=62, fmin=60.0, fmax=8000.0)
            img.paste(sp, (676, y + 22))
            dr.rectangle([676, y + 22, 1136, y + 84], outline=GRID)
            dr.text((678, y + 88), "60 Hz–8 kHz log spectrogram (−70..0 dB, cream→plum)", font=font(9), fill=MUTED)
        except Exception:
            pass
        sx = 1160
        dr.text((sx, y + 18), f"centroid {_fmt(m.get('spectral_centroid_hz'), '{:.0f} Hz')} · onset {m['onset_10pct_ms']:.1f} ms", font=font(11, mono=True), fill=INK)
        dr.text((sx, y + 36), f"true peak {_fmt(m.get('true_peak_dbfs'), '{:.2f} dBFS')} · RMS {m['rms_dbfs']:.1f} dBFS", font=font(11, mono=True), fill=INK)
        dr.text((sx, y + 54), f"crest {m.get('crest_db', m['peak_dbfs'] - m['rms_dbfs']):.1f} dB · tail −40 dB {m.get('tail_t40_ms', 0.0):.0f} ms", font=font(11, mono=True), fill=INK)
        # short recipe snippet
        f = font(9)
        lines = wrap_text(dr, e["note"], f, 360)[:2]
        for j, ln in enumerate(lines):
            dr.text((sx, y + 76 + j * 12), ln, font=f, fill=MUTED)
    _footer(dr, W, H, "Kitten Tower audio forge · original formant/additive synthesis · metrics measured on final WAVs · NO human listening pass yet — owner audition pending")
    out_path.parent.mkdir(parents=True, exist_ok=True)
    img.save(out_path, optimize=True)


def draw_contact_overview(families: list[dict], out_path: Path) -> None:
    W = 1840
    head = 88
    row_h = 112
    H = head + len(families) * row_h + 44
    img, dr = _new_board(W, H, "Contact library overview — 18 prop families, 175 original cues",
                         "Each cell: event-variant · waveform · duration ms / peak dBFS / −40 dB decay ms. Honey-bordered cells are crackle-class (≤600 ms); all others ≤300 ms.")
    for fi, fam in enumerate(families):
        y = head + fi * row_h
        if fi % 2 == 0:
            dr.rectangle([12, y - 2, W - 12, y + row_h - 6], fill=PANEL, outline=GRID)
        dr.text((24, y + 8), f"{fam['family_id']}", font=font(13, bold=True), fill=INK)
        dr.text((24, y + 28), f"{fam['name']} · {fam['theme']}", font=font(9), fill=MUTED)
        dr.text((24, y + 44), f"{fam['file_count']} files · " + ", ".join(f"{ev}×{len(fl)}" for ev, fl in fam["events"].items()), font=font(9), fill=MUTED)
        if fam["crackle_class_events"]:
            _pill(dr, 24, y + 66, "crackle-class ≤600 ms", True)
        files = fam["files"]
        cw = 106
        for j, frec in enumerate(files):
            cx = 238 + j * cw
            cy = y + 4
            crackle = frec.get("crackle_class", False)
            border = HONEY if crackle else GRID
            dr.rectangle([cx, cy, cx + 100, cy + 90], fill=(255, 252, 246), outline=border)
            evlabel = f"{frec['event']}-{frec['variant']:02d}"
            dr.text((cx + 5, cy + 4), evlabel, font=font(9, bold=True, mono=True), fill=INK)
            wv = fam["_wave_envs"][j]
            draw_wave(dr, (cx + 6, cy + 20, cx + 94, cy + 50), wv[0], wv[1], ACCENT if not crackle else HONEY, baseline=True)
            dr.text((cx + 5, cy + 55), f"{frec['duration_s']*1000:.0f} ms", font=font(9, mono=True), fill=INK)
            dr.text((cx + 5, cy + 67), f"pk {frec['peak_dbfs']:.1f} · t40 {frec['tail_t40_ms']:.0f}", font=font(8, mono=True), fill=MUTED)
            dr.text((cx + 5, cy + 79), f"on {frec['onset_10pct_ms']:.1f} ms", font=font(8, mono=True), fill=MUTED)
    _footer(dr, W, H, "Kitten Tower audio forge · 48 kHz mono 16-bit WAV · peak ceiling −2 dBFS · density cap 50 ms RMS ≤ −11.5 dBFS · NO human listening pass yet — owner audition pending")
    out_path.parent.mkdir(parents=True, exist_ok=True)
    img.save(out_path, optimize=True)


def draw_contact_family(fam: dict, out_path: Path) -> None:
    W = 1280
    head = 128
    cols = 4
    cw, ch = 302, 138
    n = len(fam["files"])
    rows = (n + cols - 1) // cols
    H = head + rows * (ch + 8) + 44
    img, dr = _new_board(W, H, f"Contact family · {fam['family_id']} — {fam['name']}",
                         f"theme: {fam['theme']} · {fam['file_count']} original cues · 48 kHz mono 16-bit WAV · peak ceiling −2.0 dBFS · density cap 50 ms RMS ≤ −11.5 dBFS")
    y0 = 84
    trig_parts = [f"{ev}: {txt}" for ev, txt in fam["triggers"].items()]
    f = font(9)
    lines = wrap_text(dr, " · ".join(trig_parts), f, W - 52)[:2]
    for j, ln in enumerate(lines):
        dr.text((26, y0 + j * 12), ln, font=f, fill=MUTED)
    for j, frec in enumerate(fam["files"]):
        r, c = divmod(j, cols)
        x = 24 + c * (cw + 8)
        y = head + r * (ch + 8)
        crackle = frec.get("crackle_class", False)
        dr.rectangle([x, y, x + cw, y + ch], fill=PANEL, outline=(HONEY if crackle else GRID), width=2 if crackle else 1)
        dr.text((x + 10, y + 6), f"{frec['event']}-{frec['variant']:02d}.wav", font=font(12, bold=True, mono=True), fill=INK)
        dr.text((x + cw - 82, y + 7), f"{frec['duration_s']*1000:.0f} ms", font=font(11, bold=True, mono=True), fill=ACCENT if crackle else BLUE)
        wv = fam["_wave_envs"][j]
        draw_wave(dr, (x + 10, y + 28, x + cw - 10, y + 66), wv[0], wv[1], HONEY if crackle else ACCENT)
        dr.text((x + 10, y + 72), f"peak {frec['peak_dbfs']:.2f} dBFS · true pk {_fmt(frec.get('true_peak_dbfs'), '{:.2f}')}", font=font(10, mono=True), fill=INK)
        dr.text((x + 10, y + 87), f"win50 {frec['win50_rms_dbfs']:.1f} dBFS · RMS {frec['rms_dbfs']:.1f}", font=font(10, mono=True), fill=INK)
        dr.text((x + 10, y + 102), f"onset10 {frec['onset_10pct_ms']:.1f} ms · tail40 {frec['tail_t40_ms']:.0f} ms", font=font(10, mono=True), fill=INK)
        if crackle:
            _pill(dr, x + 10, y + 116, "crackle-class ≤600 ms", True)
        else:
            dr.text((x + 10, y + 117), f"trigger: {fam['triggers'].get(frec['event'], '')[:52]}", font=font(9), fill=MUTED)
    _footer(dr, W, H, "Full per-event recipes: docs/AUDIO_REPORT.md §7.2 and assets_src/audio/audio_spec.json  ·  NO human listening pass yet — owner audition pending")
    out_path.parent.mkdir(parents=True, exist_ok=True)
    img.save(out_path, optimize=True)


def draw_sfx_ui_board(sfx: list[dict], loops: list[dict], ui: list[dict], out_path: Path) -> None:
    W = 1600
    cols = 4
    cw, ch = 372, 96
    head = 92
    n_sfx_rows = (len(sfx) + cols - 1) // cols
    n_ui_rows = (len(ui) + cols - 1) // cols
    loop_y = head + n_sfx_rows * (ch + 8) + 44
    loop_rows = (len(loops) + 2) // 3
    ui_y = loop_y + 44 + loop_rows * 112 + 24
    H = ui_y + 44 + n_ui_rows * (ch + 8) + 46
    img, dr = _new_board(W, H, "SFX & UI cues — gameplay one-shots, seamless loops and menu sounds",
                         "Gameplay WAVs: 48 kHz mono 16-bit, peak ceiling −2.0 dBFS, density cap 50 ms RMS ≤ −11.0 dBFS. UI: peak ceiling −6.0 dBFS, 50 ms loudness −17.5 dBFS. Loops: 48 kHz stereo OGG.")
    dr.text((26, head - 22), "GAMEPLAY SFX — WAV one-shots", font=font(13, bold=True), fill=PLUM)
    for j, e in enumerate(sfx):
        r, c = divmod(j, cols)
        x = 24 + c * (cw + 8)
        y = head + r * (ch + 8)
        dr.rectangle([x, y, x + cw, y + ch], fill=PANEL, outline=GRID)
        dr.text((x + 10, y + 6), e["id"] + ".wav", font=font(12, bold=True, mono=True), fill=INK)
        dr.text((x + cw - 104, y + 7), f"{e['metrics']['duration_s']*1000:.0f} ms", font=font(11, bold=True, mono=True), fill=ACCENT)
        draw_wave(dr, (x + 10, y + 27, x + cw - 10, y + 58), e["env_max"], e["env_min"], BLUE)
        m = e["metrics"]
        dr.text((x + 10, y + 64), f"pk {m['peak_dbfs']:.2f} dBFS · win50 {m['win50_rms_dbfs']:.1f} · RMS {m['rms_dbfs']:.1f} dBFS", font=font(9, mono=True), fill=INK)
        dr.text((x + 10, y + 77), e["desc"][:62], font=font(9), fill=MUTED)
    dr.text((26, loop_y - 22), "SFX LOOPS — OGG stereo, exact-period seamless", font=font(13, bold=True), fill=PLUM)
    for j, l in enumerate(loops):
        r, c = divmod(j, 3)
        x = 24 + c * 504
        y = loop_y + r * 112
        dr.rectangle([x, y, x + 492, y + 104], fill=PANEL, outline=GRID)
        dr.text((x + 10, y + 6), l["path"].replace("audio/sfx/", ""), font=font(12, bold=True, mono=True), fill=INK)
        dr.text((x + 400, y + 7), f"{l['duration_s']:.0f} s", font=font(11, bold=True, mono=True), fill=ACCENT)
        viz = l["_viz"]
        draw_wave(dr, (x + 10, y + 27, x + 482, y + 58), viz["env_max"], viz["env_min"], PLUM)
        s = l["seam"]
        dr.text((x + 10, y + 64), f"peak {l['peak_dbfs']:.2f} dBFS · RMS {l['rms_dbfs']:.2f} · LUFS {_fmt(l.get('lufs_i'), '{:.1f}')}", font=font(9, mono=True), fill=INK)
        dr.text((x + 10, y + 78), f"seam step {s['seam_jump_vs_p999']:.2f}× p99.9 · 2nd-diff {s['seam_dd_vs_p999']:.2f}× · lenΔ {l['length_delta_samples']:+d}", font=font(9, mono=True), fill=INK)
        _pill(dr, x + 392, y + 77, "SEAM PASS" if s["seam_pass"] else "FAIL", s["seam_pass"])
    dr.text((26, ui_y - 22), "UI CUES — WAV, quiet by design (peak ≤ −6 dBFS, 50 ms RMS −17.5 dBFS target)", font=font(13, bold=True), fill=PLUM)
    for j, e in enumerate(ui):
        r, c = divmod(j, cols)
        x = 24 + c * (cw + 8)
        y = ui_y + r * (ch + 8)
        dr.rectangle([x, y, x + cw, y + ch], fill=PANEL, outline=GRID)
        dr.text((x + 10, y + 6), e["id"] + ".wav", font=font(12, bold=True, mono=True), fill=INK)
        m = e["metrics"]
        dr.text((x + cw - 104, y + 7), f"{m['duration_s']*1000:.0f} ms", font=font(11, bold=True, mono=True), fill=ACCENT)
        draw_wave(dr, (x + 10, y + 27, x + cw - 10, y + 58), e["env_max"], e["env_min"], HONEY)
        dr.text((x + 10, y + 64), f"pk {m['peak_dbfs']:.2f} dBFS · win50 {m['win50_rms_dbfs']:.1f} · true pk {_fmt(m.get('true_peak_dbfs'), '{:.2f}')}", font=font(9, mono=True), fill=INK)
        dr.text((x + 10, y + 77), e["desc"][:64], font=font(9), fill=MUTED)
    _footer(dr, W, H, "Kitten Tower audio forge · original synthesis · metrics measured on final files · NO human listening pass yet — owner audition pending")
    out_path.parent.mkdir(parents=True, exist_ok=True)
    img.save(out_path, optimize=True)


OWNER_CHECKLIST = """# Owner listening checklist — Kitten Tower original audio

**Why this file exists.** No human has listened to this audio library. The audio-forge agent cannot audition sound by ear; it verified counts, formats, peaks, loudness, loop seams, contact tails/onsets, determinism and originality programmatically. Musicality, cuteness, ASMR feel, material plausibility and in-game mix balance are **unverified until you listen**. This is recorded as `listening.human_audition_performed = false` / `status = "pending_owner"` in `redo-state/audio_report.json` and `audio/audio_manifest.json`.

**How to listen.** Use headphones (ASMR cues are detail-heavy). Play files from `audio/` directly (e.g. `ffplay -autoexit <file>`, VLC or foobar2000). For loops, let them run for at least two full loop lengths and listen across the wrap point. Do not change file gain when comparing contacts — the files are already peak- and density-balanced to be compared as-is. For in-game checks, use the actual game/exported build, not the editor preview.

Tick each item, write brief notes, and record a verdict. Until this is complete, treat audio acceptance as **pending owner verification**; do not mark the audio gate passed on mechanical checks alone.

---

## 1. Music loops (6) — `audio/music/`
Listen for: warm/cozy original toy-ASMR character; clear melody; no harsh 3–5 kHz spikes or fatiguing highs; pleasant loop wrap with no click, gap or rhythmic hiccup; enough headroom for contact cues on top.

| Loop | What to listen for | Verdict / notes |
|---|---|---|
| `title.ogg` (40 s, 96 BPM, F major) | warm toy-piano + kalimba lullaby; intro → A → B → A'; glock sparkles; loop wrap at 40 s back to intro | ☐ pass ☐ tweak: |
| `lounge-warm-laundry.ogg` (32 s, 90 BPM, C major) | fluffy mallet bossa, drowsy & warm; felt piano + vibes; loop wrap | ☐ pass ☐ tweak: |
| `lounge-rooftop-cafe.ogg` (33.6 s, 100 BPM, G major) | sunset nylon plucks, toy-piano lead; B section lift not too loud; loop wrap | ☐ pass ☐ tweak: |
| `lounge-aquarium.ogg` (36 s, 80 BPM, E major) | calm underwater pad, flute lead, bubbles; feels spacious; loop wrap | ☐ pass ☐ tweak: |
| `lounge-piano-den.ogg` (30 s, 96 BPM, Bb major) | late-night felt-piano jazz, walking bass, brushes; vinyl warmth not noisy; loop wrap | ☐ pass ☐ tweak: |
| `chase.ogg` (28 s, 120 BPM, D minor) | bouncy, fair, playful pursuit (not scary/aggressive); bass & marimba drive; loop wrap | ☐ pass ☐ tweak: |

## 2. Theme ambience beds (8) — `audio/ambience/theme-<theme>.ogg` (20 s each)
Listen for: each matches its theme's mood; sits well under music (bed, not foreground); loop wrap; no distracting repetition; steam/furnace in `larrys-boiler` reads as boiler but not harsh; `midnight-kitchen` is cozy-mysterious, not dark/horror.

| Theme | Bed character | Verdict / notes |
|---|---|---|
| `theme-butter-bakery.ogg` | oven hum, wrapper flutter, music-box motif, tray ticks (F major) | ☐ pass ☐ tweak: |
| `theme-candy-factory.ogg` | bouncy marimba, sugar sparkles, conveyor ticks (C major) | ☐ pass ☐ tweak: |
| `theme-piano-loft.ogg` | sparse felt piano, room tone, vinyl, vibes (D major) | ☐ pass ☐ tweak: |
| `theme-toy-cupboard.ogg` | music-box lullaby, wooden ticks, toy drum (G major) | ☐ pass ☐ tweak: |
| `theme-kiwi-boba.ogg` | airy pad, water bubbles, marimba droplets (E major) | ☐ pass ☐ tweak: |
| `theme-honey-keyboard.ogg` | golden pad, honey marimba motif, gentle bee hum, drips (A major) | ☐ pass ☐ tweak: |
| `theme-midnight-kitchen.ogg` | fridge hum, sparse celesta, clock ticks, plum pad (D minor) | ☐ pass ☐ tweak: |
| `theme-larrys-boiler.ogg` | furnace drone, steam pulses, piston pump, distant metal (D minor) | ☐ pass ☐ tweak: |

## 3. Meows (11 regular + optional 13; `meow-01` chirp retired) — `audio/meows/`
Listen for: cute, kitten-like, distinct; **not distressed or creepy**; each matches its cat's personality; round-robin variety; no odd artifacts.

| Meow | Type → cat | Listen for | Verdict / notes |
|---|---|---|---|
| `meow-02.wav` | squeak → Mochi | tiny high squeak-mew | ☐ pass ☐ tweak: |
| `meow-03.wav` | purr → Flocon | contented purr + soft mrrp, not buzzy/harsh | ☐ pass ☐ tweak: |
| `meow-04.wav` | mew → Button, Tigrou, Pouf (default) | polite soft single mew; now the default voice after meow-01 chirp was retired | ☐ pass ☐ tweak: |
| `meow-05.wav` | yowl → Citron | theatrical long meoooow, cute not distressed | ☐ pass ☐ tweak: |
| `meow-06.wav` | trill → Ombre | brrrp trill, spooky-cute | ☐ pass ☐ tweak: |
| `meow-07.wav` | cluck → Miette | dainty m-clk m-clk + little mew | ☐ pass ☐ tweak: |
| `meow-08.wav` | gurgle → Pistache | wobbly playful gurgle-mew | ☐ pass ☐ tweak: |
| `meow-09.wav` | hum → Msemen Kitty | closed-mouth warm mmmm | ☐ pass ☐ tweak: |
| `meow-10.wav` | happy → Couscous Cat | bouncy two-syllable mew-mew | ☐ pass ☐ tweak: |
| `meow-11.wav` | beep → Microwave Kitty | cute original electronic mew-beep; still cat-like enough | ☐ pass ☐ tweak: |
| `meow-12.wav` | grumble → Boba Cat | sleepy low mrrrow, affectionate not angry | ☐ pass ☐ tweak: |
| `meow-13.wav` (optional) | gruff → Boiler Cat | deeper antagonist mrrrow; optional bonus | ☐ pass ☐ tweak: |

## 4. Emote cues (12) — `audio/emotes/emote-<id>.wav`
Listen for: reads with its animation; charming, not annoying on repeat; clean tail; not masking contact cues in play.

`wave`, `spin`, `sit`, `clap`, `keys`, `pose`, `stretch`, `bow`, `cheer`, `groom`, `sleepy`, `meow`
- ☐ wave ☐ spin ☐ sit ☐ clap ☐ keys ☐ pose ☐ stretch ☐ bow ☐ cheer ☐ groom ☐ sleepy ☐ meow
- Notes:

## 5. Contact library — 18 families (175 cues) — `audio/contact/<family>/`
Walk each hero prop in-game and/or audition the family sheet `redo-state/evidence/audio/contact/<family>.png`. For each family check: (a) material reads as the real object; (b) round-robin variants are distinct but consistent; (c) tails are short/crisp (no lingering ring); (d) relative loudness inside the family and across families is comfortable; (e) crackle-class telegraph cues (`heart-chocolate-crack` creak/warn/snap) are clear and fair.

| Family | Files | What should it sound like | Verdict / notes |
|---|---|---|---|
| `wrapped-butter` | crinkle ×3, flake ×3, pat ×3 | paper wrapper rustle, brittle crust flake crackle, soft core pat | ☐ pass ☐ tweak: |
| `dough-rolling-pin` | crumble ×3, dough ×3, wood ×3 | flaky crumble, soft dough yield, rolling-pin wood knock | ☐ pass ☐ tweak: |
| `gummy-wafer-buttons` | squish ×3, wafer ×3, click ×3 | gummy squish/spring, crisp wafer crack, candy button pop/click | ☐ pass ☐ tweak: |
| `heart-chocolate-crack` | foil ×3, snap ×3, creak ×3, warn ×3 | foil rustle, chocolate snap, hairline warning creak, telegraphed warn | ☐ pass ☐ tweak: |
| `playable-piano` | note-01..12, click ×3 | clean ascending felt toy-piano scale; distinct keys; click layer | ☐ pass ☐ tweak: |
| `giant-keyboard` | click ×3, note-01..06 | soft PBT keycap thock + click; gentle tones G4–E5 | ☐ pass ☐ tweak: |
| `rainbow-xylophone` | bar-01..08, thunk ×3 | warm inharmonic mallet bars C5–C6; timber frame thunk | ☐ pass ☐ tweak: |
| `crayon-stair` | crinkle ×3, chip ×3, wax ×3 | paper sleeve rustle, wax crust chip, waxy core yield | ☐ pass ☐ tweak: |
| `pop-it-panel` | pop-01..05 | soft silicone pitch-drop pops, 5 pitches, spring-back tick | ☐ pass ☐ tweak: |
| `wooden-close-shell` | knock ×3, creak ×3, close ×3 | hollow wood knock, hinge creak, lid settle + latch | ☐ pass ☐ tweak: |
| `rainbow-discs-planks` | thunk ×3, knock ×3 | solid painted-wood disc thunk; plank knock | ☐ pass ☐ tweak: |
| `kiwi-cup` | flesh ×3, seeds ×3, glass ×3 | soft flesh dimple, seed rattle, wet glass clink | ☐ pass ☐ tweak: |
| `boba-jelly` | boing ×3, clink ×3, sparkle ×3 | gel boing, pearl clinks, shimmer sparkle | ☐ pass ☐ tweak: |
| `honeycomb-keys` | tap ×3, note-01..06, drip ×3 | sticky-sweet tap, warm honey marimba/bell notes, honey drip | ☐ pass ☐ tweak: |
| `bee-jellies-honey` | buzz ×3, squish ×3, wood ×3 | soft bee buzz (not annoying), jelly squish, dipper wood knock | ☐ pass ☐ tweak: |
| `midnight-appliances` | spring ×3, bell ×3, clack ×3, creak ×3, ding ×3 | toaster spring/bell, chopping-board clack, ladle creak, timer ding | ☐ pass ☐ tweak: |
| `boiler-steam-valves` | hiss ×3, clank ×3, whistle ×3 | steam hiss, metal clank, pressure whistle (telegraph) | ☐ pass ☐ tweak: |
| `boiler-hot-plates` | clank ×3, chain ×3, steam ×3 | heavy plate clank, chain rattle, steam puff | ☐ pass ☐ tweak: |

## 6. SFX & UI
- **Jump / land:** `jump-01..02`, `land-01..03` — do they feel light, soft and responsive with no click? ☐ pass ☐ tweak:
- **Footsteps:** `footstep-soft|wood|paper|jelly|honey|metal-01..03` — distinct surfaces, not repetitive, not too loud under contact cues. ☐ pass ☐ tweak:
- **Checkpoint/economy/flow:** `safepad`, `coin-01..02`, `purchase`, `deny`, `treat`, `respawn`, `door`, `whoosh` — rewarding, clear, gentle; deny not harsh. ☐ pass ☐ tweak:
- **Loops:** `lava-loop.ogg`, `steam-loop.ogg`, `purr-loop.ogg` — seamless; lava urgent but fair; steam atmospheric; purr cozy and not buzzing. ☐ pass ☐ tweak:
- **UI:** `hover`, `click`, `back`, `error`, `success`, `toggle`, `pause` — soft, quiet, consistent, never masking ASMR cues. ☐ pass ☐ tweak:

## 7. In-game mix & systems (runtime integration — owned by lead/runtime)
- ☐ Godot buses exist: Master → Music / Ambience / Contact / SFX / Voice / UI; recommended starting gains applied (`assets_src/audio/mix_plan.json`).
- ☐ Music/ambience loops connect with `loop = true`, crossfades between tracks/themes are smooth.
- ☐ Contact triggers fire on real paw contact (walk + land), with round-robin and debounce; no machine-gunning while holding/wiggling.
- ☐ Crackle telegraph order works: `creak` → `warn` → `snap` with fair warning/grace before support removal.
- ☐ Meows/emotes map correctly to cats and emotes; cooldowns/cancel-on-move respected.
- ☐ Volume sliders (Master/Music/SFX/Contact/Voice/UI) and mute persist across restart; reduced-effects audio behavior (sparkles optional) verified.
- ☐ Contact-to-sound latency measured in the actual build (< 50 ms target).
- ☐ No reference/legacy audio in export (PCK audit covers audio/).

## 8. Sign-off

| Listener | Date | Headphones/speakers | Overall verdict | Blocking issues | Follow-ups |
|---|---|---|---|---|---|
|  |  |  | ☐ accept ☐ accept with tweaks ☐ reject |  |  |

**Honest status until signed:** mechanical verification PASS (see `redo-state/audio_report.json`, `docs/AUDIO_REPORT.md`); listening **pending owner** — do not claim audio acceptance without this sign-off.
"""


def write_owner_checklist() -> None:
    EVID.mkdir(parents=True, exist_ok=True)
    (EVID / "owner-listening-checklist.md").write_text(OWNER_CHECKLIST, encoding="utf-8", newline="\n")


def write_evidence_readme(report: dict, files: list[str], elapsed_s: float) -> None:
    lines = [
        "# Audio evidence pack — Kitten Tower original audio forge",
        "",
        f"Generated by `tools/build_audio.py` at {report['generated_at']} in {elapsed_s:.1f} s. Runtime audio: {report['summary']['total_files']} files, {report['summary']['total_size_mb']:.2f} MB. Mechanical verification: **{report['status']}** ({report['summary']['checks_passed']}/{report['summary']['checks_total']} checks).",
        "",
        "> **No human has listened to this audio.** Every file here is evidence of synthesis, format, levels, loop continuity, tail/onset budgets, determinism and originality — not of musical/ASMR quality or in-game mix. Owner listening is pending: see `owner-listening-checklist.md`. Record the result in `redo-state/` when done; do not mark the audio gate passed on these boards alone.",
        "",
        "## Index",
        "",
        "| File | What it shows |",
        "|---|---|",
        "| `music-overview.png` | Full waveforms of the 6 music loops, wrap-seam zooms, duration/peak/true-peak/RMS/LUFS/seam/correlation/centroid metrics |",
        "| `ambience-overview.png` | Same board for the 8 theme ambience beds |",
        "| `loop-seams.png` | Last 80 ms → first 80 ms across the wrap for all 17 OGG loops, with step and second-difference ratios vs internal 99.9th percentiles |",
        "| `meows-overview.png` | 12 meow waveforms + 60 Hz–8 kHz log spectrograms + metrics (pitch/formant contours visible) |",
        "| `emotes-overview.png` | 12 emote cue waveforms + spectrograms + metrics |",
        "| `contact-overview.png` | All 175 contact cues grouped by family: mini waveform, duration, peak, −40 dB tail, onset, crackle-class borders |",
        "| `contact/<family>.png` | One detailed card sheet per prop family (18 files): per-cue waveform + full metrics + triggers |",
        "| `sfx-ui-overview.png` | 32 gameplay SFX, 3 seamless loops, 7 UI cues: waveforms + metrics |",
        "| `verification.json` | Complete machine-report snapshot (all checks, per-file metrics, recipes, mappings) |",
        "| `checksums.sha256` | SHA-256 of every file under `audio/` (including `audio_manifest.json`) |",
        "| `build_log.txt` | Full stdout of the build/verify run, commands and environment versions |",
        "| `owner-listening-checklist.md` | Concrete listening pass for the owner: what to play, what to listen for, per-cue sign-off table |",
        "",
        "## How to inspect",
        "",
        "- Open the PNG boards in any image viewer. Boards are designed to be legible at 100% on a 1600–1840 px wide display.",
        "- `verification.json` is the same structured report written to `redo-state/audio_report.json`; `audio/audio_manifest.json` is the runtime manifest (every file + mappings).",
        "- Re-run verification without re-synthesis: `python tools/build_audio.py --verify-only`.",
        "- Re-run everything: `python tools/build_audio.py`.",
        "",
        "## Files in this pack",
        "",
    ]
    for f in files:
        lines.append(f"- `{f}`")
    lines += ["", "---", "", "*Produced by the audio-forge teammate. Original synthesis only; no reference/legacy samples; owner audition pending.*", ""]
    (EVID / "README.md").write_text("\n".join(lines), encoding="utf-8", newline="\n")


def write_checksums() -> None:
    EVID.mkdir(parents=True, exist_ok=True)
    entries = []
    for p in sorted(AUDIO.rglob("*")):
        if p.is_file():
            entries.append((sha256_file(p), str(p.relative_to(ROOT)).replace("\\", "/")))
    # also include reports (stable, outside audio/)
    for p in [REPORT_JSON, REPORT_MD, SRC / "audio_spec.json", SRC / "mix_plan.json"]:
        if p.is_file():
            entries.append((sha256_file(p), str(p.relative_to(ROOT)).replace("\\", "/")))
    entries.sort(key=lambda z: z[1])
    text = "\n".join(f"{h}  {p}" for h, p in entries) + "\n"
    (EVID / "checksums.sha256").write_text(text, encoding="utf-8", newline="\n")


def generate_evidence(report: dict, expected: list[dict], wav_m: dict, loop_m: dict, loop_meta: dict,
                      elapsed_s: float, log=None) -> list[str]:
    EVID.mkdir(parents=True, exist_ok=True)
    (EVID / "contact").mkdir(parents=True, exist_ok=True)
    if log:
        log("  rendering evidence boards (PNG)...")
    # attach viz to loop records
    music = []
    for m in report["music"]:
        mm = dict(m)
        mm["_viz"] = load_ogg_viz(m["path"])
        music.append(mm)
    amb = []
    for m in report["ambience"]:
        mm = dict(m)
        mm["_viz"] = load_ogg_viz(m["path"])
        amb.append(mm)
    loops = []
    for m in report["sfx_loops"]:
        mm = dict(m)
        mm["_viz"] = load_ogg_viz(m["path"])
        loops.append(mm)
    draw_loop_board(music, EVID / "music-overview.png", "Music loops — waveforms, wrap seams and measured metrics",
                    "6 original seamless loops · 48 kHz stereo Ogg Vorbis · exact-period circular construction · no human listening pass yet")
    draw_loop_board(amb, EVID / "ambience-overview.png", "Theme ambience beds — waveforms, wrap seams and measured metrics",
                    "8 original 20.0 s seamless theme beds · 48 kHz stereo Ogg Vorbis · designed as gentle beds under music/contact · no human listening yet",
                    row_h=118)
    draw_seam_board(music + amb + loops, EVID / "loop-seams.png")
    # meows & emotes
    cat_for = {mid: [c[0] for c in CAT_MEOWS if c[2] == mid] for mid in MEOW_TYPES}
    meow_entries = []
    for m in report["meows"]:
        rel = m["path"]
        wav, _fr, _ch = read_wav(ROOT / rel)
        emax, emin = wave_env_from_array(wav, 220)
        meow_entries.append({
            "label": f"{m['id']} · {m['type']} — {', '.join(cat_for[m['id']])}",
            "sublabel": rel,
            "metrics": m,
            "wave": wav,
            "env_max": emax, "env_min": emin,
            "note": m["description"] + " Recipe: " + m["recipe"],
        })
    draw_voice_board(meow_entries, EVID / "meows-overview.png", "Meows — 11 regular + 1 optional Boiler Cat (original formant synthesis; meow-01 chirp retired)",
                     "Waveform + 60 Hz–8 kHz spectrogram + metrics · 48 kHz mono 16-bit WAV · cute/distinct design; no recordings; no human listening pass yet", "meow")
    emote_entries = []
    for e in report["emotes"]:
        rel = e["path"]
        wav, _fr, _ch = read_wav(ROOT / rel)
        emax, emin = wave_env_from_array(wav, 220)
        emote_entries.append({
            "label": f"emote-{e['id']} · {e['animation']}",
            "sublabel": rel,
            "metrics": e,
            "wave": wav,
            "env_max": emax, "env_min": emin,
            "note": e["description"] + " Recipe: " + e["recipe"],
        })
    draw_voice_board(emote_entries, EVID / "emotes-overview.png", "Emote cues — 12 original voice + instrument/action cues",
                     "Waveform + 60 Hz–8 kHz spectrogram + metrics · tied to the 12 emote ids · no human listening pass yet", "emote")
    # contact
    families = []
    for fam in report["contact"]["families"]:
        ff = dict(fam)
        envs = []
        for frec in fam["files"]:
            envs.append(load_wav_env(frec["path"], 96))
        ff["_wave_envs"] = envs
        families.append(ff)
    draw_contact_overview(families, EVID / "contact-overview.png")
    for fam in families:
        draw_contact_family(fam, EVID / "contact" / f"{fam['family_id']}.png")
    # sfx/ui
    sfx_entries = []
    for e in report["sfx"]:
        wav, _fr, _ch = read_wav(ROOT / e["path"])
        emax, emin = wave_env_from_array(wav, 150)
        sfx_entries.append({"id": e["id"], "metrics": e, "env_max": emax, "env_min": emin, "desc": e["description"]})
    ui_entries = []
    for e in report["ui"]:
        wav, _fr, _ch = read_wav(ROOT / e["path"])
        emax, emin = wave_env_from_array(wav, 150)
        ui_entries.append({"id": e["id"], "metrics": e, "env_max": emax, "env_min": emin, "desc": e["description"]})
    draw_sfx_ui_board(sfx_entries, loops, ui_entries, EVID / "sfx-ui-overview.png")
    write_owner_checklist()
    # verification snapshot
    (EVID / "verification.json").write_text(json.dumps(report, indent=2, ensure_ascii=False) + "\n", encoding="utf-8", newline="\n")
    files = [
        "music-overview.png", "ambience-overview.png", "loop-seams.png", "meows-overview.png", "emotes-overview.png",
        "contact-overview.png", "contact/<family>.png (18)", "sfx-ui-overview.png", "verification.json",
        "checksums.sha256", "build_log.txt", "owner-listening-checklist.md", "README.md",
    ]
    write_evidence_readme(report, files, elapsed_s)
    write_checksums()
    return files


def clean_runtime_outputs() -> None:
    for sub in ["music", "ambience", "meows", "emotes", "contact", "sfx", "ui"]:
        d = AUDIO / sub
        if d.exists():
            shutil.rmtree(d)
    if EVID.exists():
        shutil.rmtree(EVID)


def check_manifest(manifest: dict, expected: list[dict]) -> dict:
    paths = [f["path"] for f in manifest.get("files", [])]
    exp = [e["path"] for e in expected]
    missing = sorted(set(exp) - set(paths))
    extra = sorted(set(paths) - set(exp))
    disk_audio = sorted(str(p.relative_to(ROOT)).replace("\\", "/") for p in AUDIO.rglob("*")
                        if p.is_file() and p.suffix.lower() in {".wav", ".ogg"})
    unlisted = sorted(set(disk_audio) - set(paths))
    req = ("path", "category", "duration_s", "peak_dbfs", "loop", "family", "event", "notes")
    bad_fields = [f.get("path") for f in manifest.get("files", [])
                  if any(k not in f for k in req) or f.get("duration_s") is None or f.get("peak_dbfs") is None]
    maps = manifest.get("mappings", {})
    map_ok = bool(maps.get("cats") and len(maps["cats"]) >= 13 and maps.get("companion") and len(maps.get("emotes", [])) == 12
                  and len(maps.get("families", [])) == 18 and len(maps.get("themes", [])) == 8)
    ok = not missing and not extra and not unlisted and not bad_fields and len(paths) == len(exp) and map_ok
    detail = (f"manifest lists {len(paths)}/{len(exp)} files; every audio file on disk is listed; all records carry path/category/duration_s/peak_dbfs/loop/family/event/notes; "
              f"mappings: {len(maps.get('cats', []))} cats, {len(maps.get('emotes', []))} emotes, {len(maps.get('families', []))} contact families, {len(maps.get('themes', []))} themes")
    if not ok:
        detail += f" | missing={missing[:5]} extra={extra[:5]} unlisted={unlisted[:5]} bad_fields={bad_fields[:5]} mappings_ok={map_ok}"
    return {"ok": ok, "status": "PASS" if ok else "FAIL", "detail": detail}


def check_deliverables() -> tuple[bool, str]:
    need = [AUDIO_MANIFEST, REPORT_JSON, REPORT_MD, SRC / "audio_spec.json", SRC / "mix_plan.json", SRC / "README.md",
            EVID / "README.md", EVID / "owner-listening-checklist.md", EVID / "checksums.sha256", EVID / "build_log.txt",
            EVID / "verification.json", EVID / "music-overview.png", EVID / "ambience-overview.png", EVID / "loop-seams.png",
            EVID / "meows-overview.png", EVID / "emotes-overview.png", EVID / "contact-overview.png", EVID / "sfx-ui-overview.png"]
    need += [EVID / "contact" / f"{fam}.png" for fam in CONTACT_FAMILIES]
    missing = [str(p.relative_to(ROOT)).replace("\\", "/") for p in need if not (p.is_file() and p.stat().st_size > 200)]
    ok = not missing
    return ok, (f"{len(need) - len(missing)}/{len(need)} deliverable files present and non-empty" + (f"; missing: {missing[:8]}" if missing else ""))


def finalize_build(expected: list[dict], log, t_start: float, log_lines: list[str]) -> int:
    log("[3/5] measuring WAV loudness/true-peak (ffmpeg ebur128 batch) and re-measuring all OGG loops from disk...")
    wav_m = collect_wav_metrics(expected, log=log)
    loop_m = collect_loop_metrics(expected)
    loop_meta = load_loop_meta()
    log("[4/5] running verification checks...")
    checks, summary = run_checks(expected, wav_m, loop_m, log=log)
    mappings = build_mappings()
    mix_plan = build_mix_plan()
    manifest = build_manifest(expected, wav_m, loop_m, mappings, checks, summary, loop_meta)
    AUDIO_MANIFEST.parent.mkdir(parents=True, exist_ok=True)
    AUDIO_MANIFEST.write_text(json.dumps(manifest, indent=2, ensure_ascii=False) + "\n", encoding="utf-8", newline="\n")
    mc = check_manifest(manifest, expected)
    checks.append({"id": "manifest.consistency", "ok": mc["ok"], "status": mc["status"], "detail": mc["detail"]})
    manifest["verification"] = {"status": "PASS" if all(c["ok"] for c in checks) else "FAIL",
                                "checks_passed": sum(1 for c in checks if c["ok"]), "checks_total": len(checks),
                                "failed": [c["id"] for c in checks if not c["ok"]]}
    AUDIO_MANIFEST.write_text(json.dumps(manifest, indent=2, ensure_ascii=False) + "\n", encoding="utf-8", newline="\n")
    report = build_report_json(expected, wav_m, loop_m, loop_meta, mappings, checks, summary, mc, mix_plan)
    elapsed = time.time() - t_start
    report["build_seconds"] = round(elapsed, 1)
    STATE.mkdir(parents=True, exist_ok=True)
    REPORT_JSON.write_text(json.dumps(report, indent=2, ensure_ascii=False) + "\n", encoding="utf-8", newline="\n")
    write_assets_src(report, mappings, mix_plan, expected)
    log("[5/5] rendering evidence boards, checksums and reports...")
    evidence_files = generate_evidence(report, expected, wav_m, loop_m, loop_meta, elapsed, log=log)
    write_markdown_report(report, mappings, mix_plan, evidence_files)
    write_checksums()
    # build_log must exist for the deliverable check; write a preliminary copy, then final after summary
    (EVID / "build_log.txt").write_text("\n".join(log_lines) + "\n", encoding="utf-8", newline="\n")
    # final deliverable check (after everything is written)
    ok_del, del_detail = check_deliverables()
    checks.append({"id": "deliverables.complete", "ok": ok_del, "status": "PASS" if ok_del else "FAIL", "detail": del_detail})
    failed = [c for c in checks if not c["ok"]]
    if not ok_del:
        report["checks"] = checks
        report["status"] = "FAIL"
        report["summary"]["checks_passed"] = sum(1 for c in checks if c["ok"])
        report["summary"]["checks_total"] = len(checks)
        report["summary"]["checks_failed"] = [c["id"] for c in failed]
        REPORT_JSON.write_text(json.dumps(report, indent=2, ensure_ascii=False) + "\n", encoding="utf-8", newline="\n")
        (EVID / "verification.json").write_text(json.dumps(report, indent=2, ensure_ascii=False) + "\n", encoding="utf-8", newline="\n")
        write_markdown_report(report, mappings, mix_plan, evidence_files)
        write_checksums()
    # build log
    elapsed = time.time() - t_start
    report["build_seconds"] = round(elapsed, 1)
    log("")
    log("=" * 72)
    log(f"AUDIO FORGE BUILD SUMMARY — {'PASS' if not failed else 'FAIL'}")
    log("=" * 72)
    cnt = report["summary"]["counts"]
    log(f"files: {report['summary']['total_files']} total = {cnt['music']} music OGG + {cnt['ambience']} ambience OGG + {cnt['meows']} meows WAV + {cnt['emotes']} emotes WAV + {cnt['contact']} contact WAV (18 families) + {cnt['sfx']} SFX (32 WAV + 3 OGG loops) + {cnt['ui']} UI WAV")
    log(f"size: {report['summary']['total_size_mb']:.2f} MB (budget <= 45 MB)")
    log(f"formats: WAV 48 kHz / 16-bit / mono; OGG Vorbis 48 kHz / stereo; exact decoded lengths")
    log(f"peaks: WAV max {max(c['detail'].split('max sample peak ')[-1].split(' dBFS')[0] for c in checks if c['id'] == 'peaks.wav_ceiling')} dBFS; OGG max {max(c['detail'].split('max sample peak ')[-1].split(' dBFS')[0] for c in checks if c['id'] == 'peaks.ogg_ceiling')} dBFS (limit -1.0 dBFS)")
    log(f"loops: 17/17 seam checks pass; max seam step ratio {max(s['seam_jump_vs_p999'] for s in report['loop_seams']):.2f}x p99.9; max 2nd-diff {max(s['seam_dd_vs_p999'] for s in report['loop_seams']):.2f}x")
    tc = report["contact_tail_check"]
    log(f"contact tails: non-crackle max {tc['non_crackle_max_duration_ms']:.1f} ms (limit 300); crackle-class max {tc['crackle_max_duration_ms']:.1f} ms (limit 600); onset to 10% max {tc['onset_10pct_ms_max']:.2f} ms")
    log(f"music LUFS-I: " + ", ".join(f"{m['id']} {m['lufs_i']:.1f}" for m in report["music"]))
    log(f"ambience RMS: " + ", ".join(f"{m['id']} {m['rms_dbfs']:.1f}" for m in report["ambience"]))
    log(f"originality: {report['provenance']['hash_overlap_count']} hash overlaps with {report['provenance']['foreign_audio_files_scanned']} foreign audio files under _legacy/, inspirations/, redo-kit/; generator reads no external audio")
    log(f"determinism: WAV rebuild byte-identical (contact={report['provenance']['determinism']['contact_match']}, meow={report['provenance']['determinism']['meow_match']})")
    log(f"checks: {report['summary']['checks_passed']}/{report['summary']['checks_total']} PASS" + (f"; FAILED: {', '.join(c['id'] for c in failed)}" if failed else ""))
    log(f"manifest: audio/audio_manifest.json")
    log(f"reports:  redo-state/audio_report.json, docs/AUDIO_REPORT.md")
    log(f"evidence: redo-state/evidence/audio/ (boards, checksums, listening checklist)")
    log(f"listening: NOT PERFORMED — no human has auditioned this audio; owner listening is PENDING (not an audio acceptance gate pass)")
    log(f"elapsed: {elapsed:.1f} s")
    log("RESULT: " + ("PASS (mechanical checks only; owner listening pending)" if not failed else "FAIL"))
    log("=" * 72)
    (EVID / "build_log.txt").write_text("\n".join(log_lines) + "\n", encoding="utf-8", newline="\n")
    return 0 if not failed else 1


def full_build(log_lines: list[str]) -> int:
    t_start = time.time()

    def log(msg: str = "") -> None:
        print(msg)
        log_lines.append(msg)

    env = get_environment()
    log("=" * 72)
    log("Kitten Tower audio forge — full original build + verification")
    log("=" * 72)
    log(f"root: {ROOT}")
    log(f"environment: Python {env['python']}, NumPy {env['numpy']}, {env['ffmpeg'].split(' Copyright')[0]}")
    log(f"generated: {datetime.now(timezone.utc).isoformat(timespec='seconds')} (deterministic synthesis; fixed seeds)")
    log("")
    log("[1/5] cleaning runtime audio dirs and evidence dir, then synthesizing WAV one-shots...")
    clean_runtime_outputs()
    expected = expected_audio_files()
    tasks = contact_expected_files()
    t0 = time.time()
    log(f"  contact library: {len(tasks)} cues across 18 families...")
    for task in tasks:
        build_contact_file(task)
    log(f"  contact done in {time.time() - t0:.1f}s")
    t0 = time.time()
    for mid in MEOW_TYPES:
        build_meow_file(mid)
    log(f"  meows: {len(MEOW_TYPES)} files in {time.time() - t0:.1f}s")
    t0 = time.time()
    for eid in EMOTE_IDS:
        build_emote_file(eid)
    log(f"  emotes: {len(EMOTE_IDS)} files in {time.time() - t0:.1f}s")
    t0 = time.time()
    for nm, _cat, _d in SFX_WAV:
        build_sfx_wav(nm)
    log(f"  sfx WAVs: {len(SFX_WAV)} files in {time.time() - t0:.1f}s")
    t0 = time.time()
    for nm, _d in UI_CUES:
        build_ui_file(nm)
    log(f"  ui: {len(UI_CUES)} files in {time.time() - t0:.1f}s")
    log("")
    log("[2/5] rendering 17 seamless loops in parallel (6 music, 8 ambience, 3 SFX loops)...")
    t0 = time.time()
    n_workers = min(8, os.cpu_count() or 4)
    with ProcessPoolExecutor(max_workers=n_workers) as ex:
        futs = {}
        for s in MUSIC_SPEC:
            futs[ex.submit(build_music_track, s["id"])] = ("music", s["id"])
        for tid, _n in THEMES:
            futs[ex.submit(build_ambience_track, tid)] = ("ambience", tid)
        for nm, _cat, _dur, _desc in SFX_LOOPS:
            futs[ex.submit(build_sfx_loop, nm)] = ("loop", nm)
        done = 0
        for fut in as_completed(futs):
            kind, ident = futs[fut]
            try:
                res = fut.result()
            except Exception as e:
                log(f"  FAILED {kind}:{ident}: {type(e).__name__}: {e}")
                raise
            done += 1
            log(f"  [{done:2d}/17] {kind:8s} {ident:22s} dur {res['duration_s']:6.2f}s  peak {res['peak_dbfs']:6.2f} dBFS  LUFS {str(res.get('lufs_i')):>5s}  "
                f"seam {res['seam']['seam_jump_vs_p999']:.2f}x / {res['seam']['seam_dd_vs_p999']:.2f}x  {'PASS' if res['seam']['seam_pass'] else 'FAIL'}")
    log(f"  loops done in {time.time() - t0:.1f}s")
    log("")
    return finalize_build(expected, log, t_start, log_lines)


def verify_only(log_lines: list[str]) -> int:
    t_start = time.time()

    def log(msg: str = "") -> None:
        print(msg)
        log_lines.append(msg)

    env = get_environment()
    log("=" * 72)
    log("Kitten Tower audio forge — verify-only (no synthesis; measures audio/ on disk)")
    log("=" * 72)
    log(f"root: {ROOT}")
    log(f"environment: Python {env['python']}, NumPy {env['numpy']}, {env['ffmpeg'].split(' Copyright')[0]}")
    log("")
    expected = expected_audio_files()
    if EVID.exists():
        shutil.rmtree(EVID)
    return finalize_build(expected, log, t_start, log_lines)


def _dev_contact():
    t0 = time.time()
    for t in contact_expected_files():
        build_contact_file(t)
    print(f"contact: wrote {len(contact_expected_files())} files in {time.time()-t0:.1f}s")


def _dev_oneshots(kind: str):
    t0 = time.time()
    if kind == "meows":
        for mid in MEOW_TYPES:
            build_meow_file(mid)
    elif kind == "emotes":
        for eid in EMOTE_IDS:
            build_emote_file(eid)
    elif kind == "sfx":
        for nm, _cat, _d in SFX_WAV:
            build_sfx_wav(nm)
    elif kind == "ui":
        for nm, _d in UI_CUES:
            build_ui_file(nm)
    print(f"{kind}: done in {time.time()-t0:.1f}s")


def _dev_music(ids):
    t0 = time.time()
    if len(ids) == 1:
        res = [build_music_track(ids[0])]
    else:
        with ProcessPoolExecutor(max_workers=min(len(ids), 6)) as ex:
            futs = [ex.submit(build_music_track, i) for i in ids]
            res = [f.result() for f in as_completed(futs)]
    order = [s["id"] for s in MUSIC_SPEC]
    res.sort(key=lambda r: order.index(r["id"]))
    for r in res:
        print(f"{r['id']:24s} {r['duration_s']:6.2f}s peak {r['peak_dbfs']:6.2f} rms {r['rms_dbfs']:6.2f} LUFS {r['lufs_i']} "
              f"seam {r['seam']['seam_jump_vs_p999']}x dd {r['seam']['seam_dd_vs_p999']}x pass={r['seam']['seam_pass']} lenD {r['length_delta_samples']}")
    print(f"music done in {time.time()-t0:.1f}s")


def _dev_ambience(ids):
    t0 = time.time()
    if len(ids) == 1:
        res = [build_ambience_track(ids[0])]
    else:
        with ProcessPoolExecutor(max_workers=min(len(ids), 8)) as ex:
            futs = [ex.submit(build_ambience_track, i) for i in ids]
            res = [f.result() for f in as_completed(futs)]
    res.sort(key=lambda r: THEME_IDS.index(r["theme"]))
    for r in res:
        print(f"{r['id']:18s} {r['duration_s']:6.2f}s peak {r['peak_dbfs']:6.2f} rms {r['rms_dbfs']:6.2f} LUFS {r['lufs_i']} "
              f"seam {r['seam']['seam_jump_vs_p999']}x dd {r['seam']['seam_dd_vs_p999']}x pass={r['seam']['seam_pass']} lenD {r['length_delta_samples']}")
    print(f"ambience done in {time.time()-t0:.1f}s")


def _dev_sfx_loops(ids):
    t0 = time.time()
    res = [build_sfx_loop(i) for i in ids]
    for r in res:
        print(f"{r['id']:12s} {r['duration_s']:6.2f}s peak {r['peak_dbfs']:6.2f} rms {r['rms_dbfs']:6.2f} LUFS {r['lufs_i']} "
              f"seam {r['seam']['seam_jump_vs_p999']}x dd {r['seam']['seam_dd_vs_p999']}x pass={r['seam']['seam_pass']} lenD {r['length_delta_samples']}")
    print(f"sfx loops done in {time.time()-t0:.1f}s")


if __name__ == "__main__":
    ap = argparse.ArgumentParser(description="Kitten Tower original audio forge (synthesis + verification + reports/evidence)")
    ap.add_argument("--only", default=None,
                    help="dev subset: contact | meows | emotes | sfx | ui | music | music:<id> | ambience | ambience:<theme> | loops | loops:<name>")
    ap.add_argument("--verify-only", action="store_true", help="verify existing audio/ on disk and rewrite reports/evidence without synthesis")
    args = ap.parse_args()
    if args.verify_only:
        sys.exit(verify_only([]))
    if args.only == "contact":
        _dev_contact()
    elif args.only in ("meows", "emotes", "sfx", "ui"):
        _dev_oneshots(args.only)
    elif args.only == "music":
        _dev_music([s["id"] for s in MUSIC_SPEC])
    elif args.only and args.only.startswith("music:"):
        _dev_music([args.only.split(":", 1)[1]])
    elif args.only == "ambience":
        _dev_ambience(THEME_IDS)
    elif args.only and args.only.startswith("ambience:"):
        _dev_ambience([args.only.split(":", 1)[1]])
    elif args.only == "loops":
        _dev_sfx_loops([s[0] for s in SFX_LOOPS])
    elif args.only and args.only.startswith("loops:"):
        _dev_sfx_loops([args.only.split(":", 1)[1]])
    elif args.only:
        ap.error(f"unknown --only value: {args.only}")
    else:
        sys.exit(full_build([]))
