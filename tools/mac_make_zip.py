"""Build the fallback macOS ZIP (no installer dialog) with correct Unix permissions.

Contents: signed KittenTower.app/ + Install KittenTower.command (0755) + READ-ME-Mac.txt.
Python's zipfile on Windows does not set Unix modes by default, so every entry gets an
explicit create_system=3 + external_attr mode (dirs 040755, executables 0100755, files 0100644).
Godot's own zip export preserves 0755, but we need to add the installer/readme and our
renamed+ad-hoc-signed app, so the archive is rebuilt deterministically here.
"""
import hashlib
import json
import os
import re
import shutil
import time
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def detect_version() -> str:
    proj = ROOT / "project.godot"
    if proj.is_file():
        m = re.search(r'config/version="([^"]+)"', proj.read_text(encoding="utf-8", errors="replace"))
        if m:
            return m.group(1)
    return "0.1.2"


VERSION = detect_version()
APP = ROOT / "redo-state" / "macos" / "stage" / "KittenTower.app"
SUP = ROOT / "tools" / "mac_support"
OUT = ROOT / "dist" / f"KittenTower-{VERSION}-macOS-universal.zip"

def sha(p: Path) -> str:
    h = hashlib.sha256()
    with p.open("rb") as f:
        for b in iter(lambda: f.read(1 << 20), b""):
            h.update(b)
    return h.hexdigest()

def main():
    assert APP.is_dir(), APP
    if OUT.exists():
        OUT.unlink()
    mtime = time.localtime()[:6]
    entries = []
    # app bundle
    for dirpath, dirnames, filenames in os.walk(APP):
        dp = Path(dirpath)
        rel_dir = dp.relative_to(APP.parent).as_posix()
        entries.append((dp, rel_dir + "/", 0o40755, True))
        for fn in sorted(filenames):
            f = dp / fn
            rel = f.relative_to(APP.parent).as_posix()
            mode = 0o100755 if rel == "KittenTower.app/Contents/MacOS/KittenTower" else 0o100644
            entries.append((f, rel, mode, False))
    # support files
    entries.append((SUP / "Install KittenTower.command", "Install KittenTower.command", 0o100755, False))
    entries.append((SUP / "READ-ME-Mac.txt", "READ-ME-Mac.txt", 0o100644, False))
    entries.sort(key=lambda e: (0 if e[1].startswith("KittenTower.app") else 1, e[1]))
    with zipfile.ZipFile(OUT, "w", zipfile.ZIP_DEFLATED, compresslevel=6, allowZip64=True) as z:
        for src, arc, mode, is_dir in entries:
            zi = zipfile.ZipInfo(arc, mtime)
            zi.create_system = 3  # Unix — macOS Archive Utility honours external_attr modes
            zi.external_attr = (mode << 16) | (0x10 if is_dir else 0)
            zi.compress_type = zipfile.ZIP_STORED if is_dir else zipfile.ZIP_DEFLATED
            if is_dir:
                z.writestr(zi, b"")
            else:
                zi.file_size = src.stat().st_size
                with src.open("rb") as f, z.open(zi, "w") as w:
                    shutil.copyfileobj(f, w)
    # ---- verify archive modes + hashes ----
    with zipfile.ZipFile(OUT) as z:
        names = z.namelist()
        modes = {zi.filename: oct((zi.external_attr >> 16) & 0xFFFF) for zi in z.infolist()}
        assert modes.get("Install KittenTower.command") == "0o100755", modes.get("Install KittenTower.command")
        assert modes.get("KittenTower.app/Contents/MacOS/KittenTower") == "0o100755"
        assert modes.get("KittenTower.app/Contents/Resources/KittenTower.pck") == "0o100644"
        assert modes.get("KittenTower.app/Contents/Info.plist") == "0o100644"
        bad = [n for n in z.namelist() if n.startswith("KittenTower.app/Contents/MacOS/") and not n.endswith("/") and modes[n] != "0o100755"]
        assert not bad, bad
        # test extraction hash for critical files
        man = json.loads((ROOT / "redo-state" / "macos" / "stage_manifest.json").read_text(encoding="utf-8"))
        for key, arc in [("executable", "KittenTower.app/Contents/MacOS/KittenTower"),
                         ("pck", "KittenTower.app/Contents/Resources/KittenTower.pck"),
                         ("icon", "KittenTower.app/Contents/Resources/icon.icns"),
                         ("info_plist", "KittenTower.app/Contents/Info.plist")]:
            got = hashlib.sha256(z.read(arc)).hexdigest()
            assert got == man["files"][key]["sha256"], (key, got, man["files"][key]["sha256"])
        assert "KittenTower.app/Contents/_CodeSignature/CodeResources" in names
    info = {
        "zip": str(OUT), "bytes": OUT.stat().st_size, "sha256": sha(OUT), "entries": len(names),
        "executables_0755": ["KittenTower.app/Contents/MacOS/KittenTower", "Install KittenTower.command"],
        "contents": ["KittenTower.app/ (ad-hoc signed Universal 2)", "Install KittenTower.command (0755)", "READ-ME-Mac.txt"],
        "install_command_sha256": sha(SUP / "Install KittenTower.command"),
        "readme_sha256": sha(SUP / "READ-ME-Mac.txt"),
        "note": "same signed app + PCK as .pkg; Unix permissions embedded via zip external_attr (create_system=3); runtime on macOS unverified (no Mac host in build env)",
    }
    (ROOT / "redo-state" / "macos" / "zip_manifest.json").write_text(json.dumps(info, indent=2), encoding="utf-8")
    print("ZIP_OK", OUT, info["bytes"], info["sha256"], "entries", len(names))

if __name__ == "__main__":
    main()
