#!/usr/bin/env python3
"""macOS-native build + sign + package helper for Kitten Tower.

RUN THIS ON A MAC (macOS 11+; requires Godot 4.7.2 with the macOS export templates,
Xcode Command Line Tools for `codesign` / `ditto` / `pkgbuild`, and `hdiutil` which
ships with macOS).

Why this exists: the 1.0.0 release artifacts were cross-built on a Windows machine
with rcodesign/embala and could not be launched on a Mac there. A Mac-based developer
can use this helper to produce a natively exported, natively signed ad-hoc app plus a
real DMG, a native pkg and a signed zip — and, most importantly, actually run/test it.

What it does (all output stays under builds/mac/release/ by default):
  1. exports the project with Godot's own "macOS Universal" preset (or reuses --zip)
  2. extracts the app, renames the bundle/exe/pck Kitten Tower.app -> KittenTower.app,
     patches Info.plist CFBundleExecutable, and ad-hoc signs it with Apple `codesign`
  3. verifies with `codesign --verify --deep --strict`
  4. builds:
       KittenTower-1.0.0-macOS-universal.zip   (app + Install KittenTower.command + READ-ME-Mac.txt)
       KittenTower-1.0.0-macOS-universal.dmg   (drag-to-Applications DMG with an Applications symlink)
       KittenTower-1.0.0-macOS-universal.pkg   (native component installer via pkgbuild; postinstall clears quarantine + re-signs)
  5. writes SHA256SUMS.txt + mac_native_manifest.json and prints a summary.

If this is the first native run, try:
    /Applications/Godot.app/Contents/MacOS/Godot --version   # expect 4.7.2...
    python3 tools/dev.py doctor
    python3 tools/macos_package_native.py
Report the output (and any error text) to the team.  This helper is intentionally
plain Python + Apple's standard tools; it has not been run on the Windows machine
where the repo is normally maintained.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import plistlib
import re
import shutil
import stat
import subprocess
import sys
import tempfile
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def _detect_version() -> str:
    proj = ROOT / "project.godot"
    if proj.is_file():
        m = re.search(r'config/version="([^"]+)"', proj.read_text(encoding="utf-8", errors="replace"))
        if m:
            return m.group(1)
    return "0.1.2"


VERSION = _detect_version()
BUNDLE_ID = "com.kittentower.game"
SUPPORT = ROOT / "tools" / "mac_support"
RELEASE = ROOT / "builds" / "mac" / "release"


def sha256(p: Path) -> str:
    h = hashlib.sha256()
    with p.open("rb") as f:
        for b in iter(lambda: f.read(1 << 20), b""):
            h.update(b)
    return h.hexdigest()


def run(cmd: list[str], check: bool = True, capture: bool = False) -> subprocess.CompletedProcess:
    print("$ " + " ".join(str(c) for c in cmd))
    return subprocess.run([str(c) for c in cmd], check=check, text=True,
                          capture_output=capture)


def find_godot(explicit: str | None) -> Path:
    for cand in ([explicit] if explicit else []) + [os.environ.get("GODOT_BIN"), os.environ.get("GODOT")]:
        if cand and Path(cand).expanduser().is_file():
            return Path(cand).expanduser().resolve()
    for cand in [ROOT / "tools/engine/Godot", ROOT / "tools/engine/godot", Path("/Applications/Godot.app/Contents/MacOS/Godot")]:
        if cand.is_file():
            return cand
    w = shutil.which("godot") or shutil.which("godot4")
    if w:
        return Path(w)
    raise SystemExit("Godot 4.7.2 not found. Put Godot.app in /Applications, or pass --godot /path/to/Godot, or set GODOT_BIN.")


def export_or_unzip(godot: Path, zip_arg: str | None, work: Path) -> Path:
    """Return the extracted Godot-exported .app (named 'Kitten Tower.app' or already renamed)."""
    zip_path = work / "godot-export.zip"
    if zip_arg:
        src = Path(zip_arg).expanduser().resolve()
        if not src.is_file():
            raise SystemExit(f"--zip not found: {src}")
        shutil.copyfile(src, zip_path)
    else:
        # Export directly as a zip so permissions survive; Godot creates a "Kitten Tower.app" inside.
        run([godot, "--headless", "--path", str(ROOT), "--export-release", "macOS Universal", str(zip_path)])
        if not zip_path.is_file():
            raise SystemExit("Godot export did not produce " + str(zip_path))
    extract = work / "export"
    extract.mkdir()
    # ditto preserves Unix permissions and symlinks; unzip is a fallback.
    if shutil.which("ditto"):
        run(["ditto", "-x", "-k", str(zip_path), str(extract)])
    else:
        run(["unzip", "-q", str(zip_path), "-d", str(extract)])
    apps = [p for p in extract.iterdir() if p.is_dir() and p.name.endswith(".app")]
    if not apps:
        apps = [p for p in extract.rglob("*.app") if p.is_dir()]
    if not apps:
        raise SystemExit("No .app found in exported zip: " + str(zip_path))
    return apps[0]


def patch_and_sign(app_src: Path, stage_app: Path) -> None:
    """Copy/rename to KittenTower.app, patch Info.plist, ad-hoc sign with Apple codesign."""
    if stage_app.exists():
        shutil.rmtree(stage_app)
    shutil.copytree(app_src, stage_app, symlinks=True)
    contents = stage_app / "Contents"
    macos = contents / "MacOS"
    res = contents / "Resources"
    # executable: prefer CFBundleExecutable from Info.plist; fall back to the first Mach-O
    pl_path = contents / "Info.plist"
    with pl_path.open("rb") as f:
        pl = plistlib.load(f)
    old_exe = macos / str(pl.get("CFBundleExecutable", "Kitten Tower"))
    if not old_exe.exists():
        cands = [p for p in macos.iterdir() if p.is_file() and not p.name.endswith(".dSYM")]
        if not cands:
            raise SystemExit("No executable inside " + str(macos))
        old_exe = cands[0]
    new_exe = macos / "KittenTower"
    if old_exe != new_exe:
        old_exe.rename(new_exe)
    # remove debug binary if Godot exported both
    for extra in macos.glob("godot_macos_debug*"):
        extra.unlink()
    # PCK: Godot finds Contents/Resources/<executable basename>.pck
    old_pcks = list(res.glob("*.pck"))
    new_pck = res / "KittenTower.pck"
    if old_pcks and old_pcks[0] != new_pck:
        old_pcks[0].rename(new_pck)
    if not new_pck.exists():
        raise SystemExit(f"Exported PCK not found under {res}")
    pl["CFBundleExecutable"] = "KittenTower"
    pl["CFBundleName"] = "Kitten Tower"
    pl["CFBundleDisplayName"] = "Kitten Tower"
    pl["CFBundleIdentifier"] = BUNDLE_ID
    pl["CFBundleShortVersionString"] = VERSION
    pl["CFBundleVersion"] = VERSION
    pl["CFBundleIconFile"] = "icon.icns"
    pl.setdefault("LSMinimumSystemVersionByArchitecture", {"arm64": "11.00", "x86_64": "10.15"})
    with pl_path.open("wb") as f:
        plistlib.dump(pl, f, fmt=plistlib.FMT_XML, sort_keys=False)
    # clear any stale signature, then ad-hoc sign with Apple's codesign
    sig = contents / "_CodeSignature"
    if sig.exists():
        shutil.rmtree(sig)
    run(["codesign", "--force", "--deep", "--sign", "-", str(stage_app)])
    run(["codesign", "--verify", "--deep", "--strict", "--verbose=2", str(stage_app)])
    # Quick architecture report (lipo ships with macOS)
    if shutil.which("lipo"):
        r = run(["lipo", "-archs", str(new_exe)], check=False, capture=True)
        print("  architectures:", (r.stdout or r.stderr).strip())


def make_zip(stage_dir: Path, out_zip: Path) -> None:
    """Zip a staging folder using ditto (preserves Unix modes); fallback to Python zipfile."""
    if out_zip.exists():
        out_zip.unlink()
    if shutil.which("ditto"):
        run(["ditto", "-c", "-k", "--sequesterRsrc", "--keepParent", str(stage_dir), str(out_zip)])
    else:
        # Python's zipfile on macOS stores st_mode; explicit modes for safety.
        with zipfile.ZipFile(out_zip, "w", zipfile.ZIP_DEFLATED) as z:
            for dirpath, dirnames, filenames in os.walk(stage_dir):
                dp = Path(dirpath)
                arc_dir = (Path(stage_dir.name) / dp.relative_to(stage_dir)).as_posix()
                zi = zipfile.ZipInfo(arc_dir + "/")
                zi.external_attr = (stat.S_IFDIR | 0o755) << 16
                z.writestr(zi, b"")
                for fn in sorted(filenames):
                    f = dp / fn
                    arc = (Path(stage_dir.name) / f.relative_to(stage_dir)).as_posix()
                    st_mode = f.stat().st_mode
                    mode = 0o755 if (st_mode & stat.S_IXUSR) else 0o644
                    zi = zipfile.ZipInfo(arc, date_time=(2026, 12, 21, 0, 0, 0))
                    zi.create_system = 3
                    zi.external_attr = (stat.S_IFREG | mode) << 16
                    zi.compress_type = zipfile.ZIP_DEFLATED
                    z.writestr(zi, f.read_bytes())


def make_dmg(stage_dir: Path, out_dmg: Path) -> None:
    if out_dmg.exists():
        out_dmg.unlink()
    run(["hdiutil", "create", "-volname", "Kitten Tower", "-srcfolder", str(stage_dir),
         "-ov", "-format", "UDZO", "-fs", "HFS+", str(out_dmg)])
    run(["hdiutil", "verify", str(out_dmg)])


def make_pkg(app: Path, out_pkg: Path, work: Path) -> None:
    if out_pkg.exists():
        out_pkg.unlink()
    root = work / "pkgroot"
    if root.exists():
        shutil.rmtree(root)
    root.mkdir(parents=True)
    shutil.copytree(app, root / "KittenTower.app", symlinks=True)
    scripts = work / "pkg_scripts"
    if scripts.exists():
        shutil.rmtree(scripts)
    shutil.copytree(SUPPORT / "pkg_scripts", scripts)
    for s in scripts.iterdir():
        s.chmod(0o755)
    run(["pkgbuild", "--root", str(root), "--identifier", BUNDLE_ID, "--version", VERSION,
         "--install-location", "/Applications", "--scripts", str(scripts), str(out_pkg)])
    r = run(["pkgutil", "--check-signature", str(out_pkg)], check=False, capture=True)
    print("  pkgutil --check-signature:", (r.stdout or r.stderr).strip().splitlines()[0] if (r.stdout or r.stderr).strip() else "(no output)")
    print("  NOTE: this component pkg is unsigned. It installs with Gatekeeper approval (System Settings -> Privacy & Security -> Open Anyway,")
    print("        or `sudo installer -pkg <file> -target /`). Real Developer ID signing + notarization needs the owner's Apple certificate.")


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description="Build, ad-hoc sign and package Kitten Tower natively on macOS.")
    ap.add_argument("--godot", default=None, help="path to Godot 4.7.2 (default: auto-detect)")
    ap.add_argument("--zip", default=None, help="reuse an existing Godot macOS export zip instead of exporting")
    ap.add_argument("--out-dir", default=str(RELEASE), help="output folder (default: builds/mac/release)")
    ap.add_argument("--skip-pkg", action="store_true", help="do not build the .pkg")
    ap.add_argument("--skip-dmg", action="store_true", help="do not build the .dmg")
    ap.add_argument("--skip-zip", action="store_true", help="do not build the .zip")
    ap.add_argument("--keep-work", action="store_true", help="keep the temporary work directory for inspection")
    args = ap.parse_args(argv)
    if sys.platform != "darwin":
        print("This helper must be run on macOS (it uses Apple codesign / ditto / hdiutil / pkgbuild).")
        print("On Windows use tools/mac_stage_app.py + tools/mac_make_zip.py + redo-state/macos/embala.toml (cross-build path).")
        print("On any host, `python tools/dev.py build --preset \"macOS Universal\"` only exports the unsigned zip.")
        return 2
    out_dir = Path(args.out_dir).expanduser().resolve()
    out_dir.mkdir(parents=True, exist_ok=True)
    work = Path(tempfile.mkdtemp(prefix="kittentower-mac-"))
    try:
        godot = find_godot(args.godot)
        ver = subprocess.run([str(godot), "--version"], capture_output=True, text=True).stdout.strip()
        print("Godot:", godot, "|", ver)
        if "4.7" not in ver:
            print("WARNING: expected Godot 4.7.2; continuing with", ver)
        exported = export_or_unzip(godot, args.zip, work)
        print("Exported app:", exported.name)
        stage = work / "stage"
        stage.mkdir()
        app = stage / "KittenTower.app"
        patch_and_sign(exported, app)

        base = f"KittenTower-{VERSION}-macOS-universal"
        # --- zip: app + install command + readme ---
        if not args.skip_zip:
            zstage = work / "zipstage"
            zdir = zstage / base
            zdir.mkdir(parents=True)
            shutil.copytree(app, zdir / "KittenTower.app", symlinks=True)
            shutil.copy2(SUPPORT / "Install KittenTower.command", zdir / "Install KittenTower.command")
            (zdir / "Install KittenTower.command").chmod(0o755)
            shutil.copy2(SUPPORT / "READ-ME-Mac.txt", zdir / "READ-ME-Mac.txt")
            make_zip(zdir, out_dir / f"{base}.zip")
        # --- dmg: app + Applications symlink + install command + readme ---
        if not args.skip_dmg:
            dstage = work / "dmgstage"
            dstage.mkdir()
            shutil.copytree(app, dstage / "KittenTower.app", symlinks=True)
            try:
                os.symlink("/Applications", dstage / "Applications")
            except OSError as exc:
                print("  (could not create Applications symlink:", exc, ")")
            shutil.copy2(SUPPORT / "Install KittenTower.command", dstage / "Install KittenTower.command")
            (dstage / "Install KittenTower.command").chmod(0o755)
            shutil.copy2(SUPPORT / "READ-ME-Mac.txt", dstage / "READ-ME-Mac.txt")
            make_dmg(dstage, out_dir / f"{base}.dmg")
        # --- native component pkg ---
        if not args.skip_pkg:
            make_pkg(app, out_dir / f"{base}.pkg", work)
        # --- manifest / checksums ---
        files = sorted([p for p in out_dir.iterdir() if p.is_file() and p.name.startswith(base)])
        sums = []
        manifest = {"version": VERSION, "built_on": "macOS native (tools/macos_package_native.py)",
                    "bundle_id": BUNDLE_ID, "min_macos": {"arm64": "11.00", "x86_64": "10.15"},
                    "signing": "ad-hoc via Apple codesign", "notarized": False,
                    "runtime_on_macos": "verified local launch still required", "artifacts": {}}
        for f in files:
            h = sha256(f)
            sums.append(f"{h}  {f.name}")
            manifest["artifacts"][f.name] = {"bytes": f.stat().st_size, "sha256": h}
        (out_dir / "SHA256SUMS-macOS.txt").write_text("\n".join(sums) + "\n", encoding="utf-8")
        manifest["stage_app"] = {"executable_sha256": sha256(app / "Contents/MacOS/KittenTower"),
                                 "pck_sha256": sha256(app / "Contents/Resources/KittenTower.pck")}
        (out_dir / "mac_native_manifest.json").write_text(json.dumps(manifest, indent=2), encoding="utf-8")
        print("\nDone. Outputs in", out_dir)
        for line in sums:
            print("  " + line)
        print("\nNext: run the app you just built (open the .dmg or unzip the zip), play a few sections,")
        print("and report the result. A DMG/pkg is unsigned/not notarized (ad-hoc app only) — first launch")
        print("needs Gatekeeper approval as described in READ-ME-Mac.txt.")
        return 0
    finally:
        if args.keep_work:
            print("Work directory kept:", work)
        else:
            shutil.rmtree(work, ignore_errors=True)


if __name__ == "__main__":
    sys.exit(main())
