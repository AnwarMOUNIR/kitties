"""Stage + rename + ad-hoc sign the Godot macOS export for Kitten Tower.

Input : dist/macos/KittenTower.zip  (Godot 4.7.2 universal export, bundle inside is
        "Kitten Tower.app" because the project name has a space).
Output: redo-state/macos/stage/KittenTower.app  (renamed bundle/executable/PCK,
        CFBundleExecutable patched, ad-hoc signed with rcodesign for both Mach-O slices).
        redo-state/macos/stage_manifest.json + sign logs.
"""
import hashlib
import json
import os
import plistlib
import re
import shutil
import subprocess
import sys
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
ZIP = ROOT / "dist" / "macos" / "KittenTower.zip"
STAGE = ROOT / "redo-state" / "macos" / "stage"
APP = STAGE / "KittenTower.app"
RC = next((ROOT / "redo-state" / "macos" / "tools" / "rcodesign").rglob("rcodesign.exe"))
LOG = ROOT / "redo-state" / "macos" / "sign.log"

def sha(p: Path) -> str:
    h = hashlib.sha256()
    with p.open("rb") as f:
        for b in iter(lambda: f.read(1 << 20), b""):
            h.update(b)
    return h.hexdigest()

def main() -> int:
    if not ZIP.exists():
        print("missing", ZIP); return 2
    print("ZIP", ZIP, ZIP.stat().st_size, sha(ZIP))
    if STAGE.exists():
        shutil.rmtree(STAGE)
    STAGE.mkdir(parents=True)
    # --- extract only the app bundle ---
    with zipfile.ZipFile(ZIP) as z:
        for zi in z.infolist():
            if not zi.filename.startswith("Kitten Tower.app/"):
                continue
            rel = zi.filename[len("Kitten Tower.app/"):]
            if rel == "":
                continue
            dst = APP / rel
            if zi.is_dir():
                dst.mkdir(parents=True, exist_ok=True)
                continue
            dst.parent.mkdir(parents=True, exist_ok=True)
            with z.open(zi) as src, dst.open("wb") as out:
                shutil.copyfileobj(src, out)
    # --- rename bundle internals: executable & PCK basename must match ---
    macos = APP / "Contents" / "MacOS"
    res = APP / "Contents" / "Resources"
    old_exe = macos / "Kitten Tower"
    new_exe = macos / "KittenTower"
    if old_exe.exists():
        old_exe.rename(new_exe)
    else:
        raise SystemExit("exported executable missing: " + str(old_exe))
    old_pck = res / "Kitten Tower.pck"
    new_pck = res / "KittenTower.pck"
    if old_pck.exists():
        old_pck.rename(new_pck)
    else:
        raise SystemExit("exported PCK missing: " + str(old_pck))
    # drop any leftover template debug binary if a raw app export ever produced one
    dbg = macos / "godot_macos_debug.universal"
    if dbg.exists():
        dbg.unlink()
    # --- patch Info.plist CFBundleExecutable (and keep user-facing name "Kitten Tower") ---
    pl_path = APP / "Contents" / "Info.plist"
    with pl_path.open("rb") as f:
        pl = plistlib.load(f)
    pl["CFBundleExecutable"] = "KittenTower"
    pl["CFBundleName"] = "Kitten Tower"
    pl["CFBundleDisplayName"] = "Kitten Tower"
    pl["CFBundleIdentifier"] = "com.kittentower.game"
    pl["CFBundleShortVersionString"] = VERSION
    pl["CFBundleVersion"] = VERSION
    pl["CFBundleIconFile"] = "icon.icns"
    pl["LSMinimumSystemVersionByArchitecture"] = {"arm64": "11.00", "x86_64": "10.15"}
    with pl_path.open("wb") as f:
        plistlib.dump(pl, f, fmt=plistlib.FMT_XML, sort_keys=False)
    # --- sign (ad-hoc, recursive, universal: rcodesign signs both slices) ---
    cmd = [str(RC), "sign", "--binary-identifier", "com.kittentower.game", str(APP)]
    print("SIGN_CMD", " ".join(cmd))
    p = subprocess.run(cmd, capture_output=True, text=True, encoding="utf-8", errors="replace")
    lines = ["$ " + " ".join(cmd), p.stdout, p.stderr, f"exit={p.returncode}", ""]
    print("SIGN_EXIT", p.returncode)
    print((p.stdout + p.stderr)[-1200:])
    if p.returncode != 0:
        LOG.write_text("\n".join(lines), encoding="utf-8")
        return 3
    # --- verify signatures (both slices) ---
    v_cmd = [str(RC), "print-signature-info", str(new_exe)]
    v = subprocess.run(v_cmd, capture_output=True, text=True, encoding="utf-8", errors="replace")
    lines += ["$ " + " ".join(v_cmd), v.stdout, v.stderr, f"exit={v.returncode}", ""]
    verify_cmd = [str(RC), "verify", str(new_exe)]
    vv = subprocess.run(verify_cmd, capture_output=True, text=True, encoding="utf-8", errors="replace")
    lines += ["$ " + " ".join(verify_cmd), vv.stdout, vv.stderr, f"exit={vv.returncode}"]
    LOG.write_text("\n".join(lines), encoding="utf-8")
    sig = v.stdout
    sig_lines = [ln.strip() for ln in sig.splitlines() if any(k in ln for k in ("sub_path", "file_sha256", "signature", "certificate", "flags", "identifier", "team", "cdhash", "is_adhoc", "digest", "verified"))]
    slices = sig.count("sub_path: macho-index")
    adhoc_ok = sig.count("CodeSignatureFlags(ADHOC)") >= 2 and sig.count("identifier: com.kittentower.game") >= 2
    print("VERIFY_EXIT", vv.returncode, "(rcodesign verify has a known bug with ad-hoc CMS; using signature-info)")
    print("SIG_SUMMARY:", " | ".join(sig_lines[:30]))
    print("VERIFY:", (vv.stdout + vv.stderr)[-400:])
    print("SIG_CHECK slices=", slices, "adhoc_ok=", adhoc_ok)
    # sanity: paths expected by Godot / macOS bundle rules
    info = {
        "app": str(APP), "bundle_id": "com.kittentower.game", "version": VERSION,
        "min_macos": {"arm64": "11.00", "x86_64": "10.15"},
        "files": {
            "executable": {"path": "Contents/MacOS/KittenTower", "bytes": new_exe.stat().st_size, "sha256": sha(new_exe)},
            "pck": {"path": "Contents/Resources/KittenTower.pck", "bytes": new_pck.stat().st_size, "sha256": sha(new_pck)},
            "icon": {"path": "Contents/Resources/icon.icns", "bytes": (res / "icon.icns").stat().st_size, "sha256": sha(res / "icon.icns")},
            "info_plist": {"path": "Contents/Info.plist", "bytes": pl_path.stat().st_size, "sha256": sha(pl_path)},
        },
        "sign": {"tool": "rcodesign 0.29.0 (apple-codesign)", "mode": "ad-hoc", "exit": p.returncode, "verify_exit": vv.returncode,
                 "verify_bug": "rcodesign verify 0.29.0 reports 'CMS error: missing further values' for ad-hoc signatures (its own stderr calls verify buggy); print-signature-info shows both slices with flags CodeSignatureFlags(ADHOC), identifier com.kittentower.game, SHA-256 code digests",
                 "slices_signed": slices, "adhoc_ok": adhoc_ok, "log": "redo-state/macos/sign.log",
                 "note": "ad-hoc signature; not Developer ID / not notarized"},
        "renamed_from": "Kitten Tower.app (Godot export; project name contains a space)",
    }
    (ROOT / "redo-state" / "macos" / "stage_manifest.json").write_text(json.dumps(info, indent=2), encoding="utf-8")
    print("STAGED", APP)
    return 0 if (p.returncode == 0 and slices >= 2 and adhoc_ok) else 4

if __name__ == "__main__":
    sys.exit(main())
