"""Build a valid macOS .icns from the Godot-rendered icon PNGs (16..1024).

The ICNS container stores PNG payloads for the standard types so Finder/Dock get
crisp icons at every size (including @2x Retina variants).
"""
import struct
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SRC = ROOT / "redo-state" / "macos" / "icon"
OUT = ROOT / "assets" / "icons" / "icon.icns"

# type -> source pixel size
TYPES = [
    (b"icp4", 16), (b"icp5", 32), (b"icp6", 64),
    (b"ic07", 128), (b"ic08", 256), (b"ic09", 512), (b"ic10", 1024),
    (b"ic11", 32), (b"ic12", 64), (b"ic13", 256), (b"ic14", 512),
]

def main():
    chunks = []
    for typ, sz in TYPES:
        p = SRC / f"icon-{sz}.png"
        data = p.read_bytes()
        if data[:8] != b"\x89PNG\r\n\x1a\n":
            raise SystemExit(f"not a PNG: {p}")
        chunks.append(typ + struct.pack(">I", len(data) + 8) + data)
    body = b"".join(chunks)
    icns = b"icns" + struct.pack(">I", len(body) + 8) + body
    OUT.write_bytes(icns)
    print("ICNS", OUT, len(icns), "chunks", len(chunks))

if __name__ == "__main__":
    main()
