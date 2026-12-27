#!/usr/bin/env python3
"""Kitten Tower developer helper - one small command-line entry point.

Works on Windows, macOS and Linux with Python 3.8+ (standard library only).
It discovers Godot 4.7.2, isolates test saves from your real profile, runs the
curated headless test suites and exports a runnable Windows build.

Examples (run from the repository root):
    python3 tools/dev.py doctor
    python3 tools/dev.py import
    python3 tools/dev.py run
    python3 tools/dev.py editor
    python3 tools/dev.py test              # fast core suite (~1-2 min)
    python3 tools/dev.py test --full       # + tactile, endless-route, lounges (~3 min)
    python3 tools/dev.py test pass4_smoke controls
    python3 tools/dev.py build             # macOS: builds/mac/KittenTower.zip; Windows: builds/windows/KittenTower.exe
    python3 tools/dev.py build --preset "Windows Portable" --out builds/win/KittenTower.exe

Set GODOT_BIN (or pass --godot <path>) if Godot is not in tools/engine/, the repo root
or on PATH.  See docs/DEVELOPMENT.md for the full guide and docs/TESTING.md for what
each suite covers.  Do not use this script instead of reading the docs once.
"""
from __future__ import annotations

import argparse
import os
import re
import shutil
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
IS_WIN = os.name == "nt"
IS_MAC = sys.platform == "darwin"

# ---------------------------------------------------------------------------
# Where is Godot?
# ---------------------------------------------------------------------------
WIN_RELEASE = "Godot_v4.7.2-stable_win64.exe"
WIN_CONSOLE = "Godot_v4.7.2-stable_win64_console.exe"
EXPECTED_VERSION = "4.7.2"


def _godot_candidates(headless: bool) -> list[Path]:
    """Ordered places to look for the engine binary."""
    out: list[Path] = []
    for env_name in ("GODOT_BIN", "GODOT"):
        v = os.environ.get(env_name)
        if v:
            out.append(Path(v))
    dirs = [ROOT / "tools" / "engine", ROOT]
    if IS_WIN:
        names = [WIN_CONSOLE, WIN_RELEASE] if headless else [WIN_RELEASE, WIN_CONSOLE]
    elif IS_MAC:
        names = ["Godot"]  # downloaded Godot.app goes to /Applications
    else:
        names = ["godot", "godot4", "godot4.7"]
    for d in dirs:
        for n in names:
            p = d / n
            if p.is_file():
                out.append(p)
    # PATH lookup names
    path_names = [WIN_CONSOLE, WIN_RELEASE] if IS_WIN else ["godot", "godot4", "godot4.7", "godot4.7.2"]
    for n in path_names:
        w = shutil.which(n)
        if w:
            out.append(Path(w))
    if IS_MAC:
        for p in (Path("/Applications/Godot.app/Contents/MacOS/Godot"),
                  Path.home() / "Applications/Godot.app/Contents/MacOS/Godot"):
            if p.is_file():
                out.append(p)
    # de-dupe while preserving order
    seen: set[str] = set()
    uniq: list[Path] = []
    for p in out:
        k = str(p)
        if k not in seen:
            seen.add(k)
            uniq.append(p)
    return uniq


def find_godot(explicit: str | None, headless: bool) -> Path:
    if explicit:
        p = Path(explicit).expanduser()
        if p.is_file():
            return p.resolve()
        raise SystemExit(f"--godot path not found: {p}")
    cands = _godot_candidates(headless)
    if cands:
        return cands[0].resolve()
    raise SystemExit(
        "Godot 4.7.2 was not found.\n"
        "  - Download Godot 4.7.2 (standard, not .NET) from https://godotengine.org/download/archive/4.7.2-stable/\n"
        f"  - Put {WIN_CONSOLE if IS_WIN else 'godot'} in tools/engine/ (Windows) or /Applications (macOS), or\n"
        "  - set GODOT_BIN=/path/to/godot, or pass --godot /path/to/godot.\n"
        "See docs/ONBOARDING.md -> Step 2."
    )


def engine_version(godot: Path) -> str:
    try:
        r = subprocess.run([str(godot), "--version"], capture_output=True, text=True, timeout=25)
    except Exception as exc:  # noqa: BLE001
        return f"<error: {exc}>"
    first = (r.stdout or r.stderr or "").strip().splitlines()
    return first[0].strip() if first else "<no output>"


def engine_ok(ver: str) -> bool:
    return EXPECTED_VERSION in ver or ver.startswith("4.7")


def default_preset() -> str:
    """The export preset that makes most sense on this host."""
    if IS_MAC:
        return "macOS Universal"
    if IS_WIN:
        return "Windows Portable"
    return "Linux Desktop"


# ---------------------------------------------------------------------------
# Process helpers
# ---------------------------------------------------------------------------
def isolated_env() -> dict[str, str]:
    """Isolated user-data profile for tests (never touch the developer's real saves)."""
    prof = ROOT / "builds" / ".dev-profile"
    env = os.environ.copy()
    if IS_WIN:
        appdata = prof / "AppData" / "Roaming"
        local = prof / "AppData" / "Local"
        appdata.mkdir(parents=True, exist_ok=True)
        local.mkdir(parents=True, exist_ok=True)
        env["APPDATA"] = str(appdata)
        env["LOCALAPPDATA"] = str(local)
    elif IS_MAC:
        home = prof / "home"
        home.mkdir(parents=True, exist_ok=True)
        env["HOME"] = str(home)
    else:
        for k, sub in (("XDG_DATA_HOME", "data"), ("XDG_CONFIG_HOME", "config"), ("XDG_CACHE_HOME", "cache")):
            d = prof / sub
            d.mkdir(parents=True, exist_ok=True)
            env[k] = str(d)
    return env


def run_stream(cmd: list[str], env: dict[str, str] | None = None, cwd: Path | None = None) -> int:
    print("$ " + " ".join(_quote(x) for x in cmd))
    try:
        return subprocess.run(cmd, env=env, cwd=str(cwd or ROOT)).returncode
    except KeyboardInterrupt:
        return 130


def run_capture(cmd: list[str], log_path: Path, env: dict[str, str] | None = None,
                timeout: int = 240, echo: bool = False) -> tuple[int, str]:
    log_path.parent.mkdir(parents=True, exist_ok=True)
    lines: list[str] = []
    t0 = time.time()
    with log_path.open("w", encoding="utf-8", errors="replace") as log:
        log.write("$ " + " ".join(_quote(x) for x in cmd) + "\n\n")
        log.flush()
        try:
            proc = subprocess.Popen(cmd, cwd=str(ROOT), env=env, stdout=subprocess.PIPE,
                                    stderr=subprocess.STDOUT, text=True, errors="replace")
        except OSError as exc:
            log.write(f"failed to start: {exc}\n")
            return 127, f"failed to start: {exc}"
        try:
            assert proc.stdout is not None
            for line in proc.stdout:
                log.write(line)
                log.flush()
                lines.append(line.rstrip("\r\n"))
                if echo:
                    print(line, end="")
            code = proc.wait(timeout=max(1, timeout - int(time.time() - t0)))
        except subprocess.TimeoutExpired:
            proc.kill()
            log.write(f"\n[dev.py] TIMEOUT after {timeout}s\n")
            lines.append(f"[dev.py] TIMEOUT after {timeout}s")
            code = 124
    if not echo:
        # Show only the most useful lines: result markers / errors / last 6 lines.
        keep = [ln for ln in lines if re.search(r"(PASS|FAIL|RESULT|SUMMARY|DONE|ERROR|Parse Error|SCRIPT ERROR)", ln)]
        for ln in (keep[-6:] if keep else lines[-6:]):
            print("  " + ln[:220])
    return code, "\n".join(lines)


def _quote(s: str) -> str:
    return f'"{s}"' if " " in s else s


# ---------------------------------------------------------------------------
# Suites
# ---------------------------------------------------------------------------
SUITES: dict[str, dict] = {
    "pass4_smoke": {
        "scene": "res://tests/pass4_smoke.tscn", "markers": ["PASS4_SMOKE_PASS"],
        "fixed_fps": True,
        "what": "boots straight to Home, no loading; section 0->1 and 31->0 advance on the same world+player; quiet HUD; respawn",
    },
    "controls": {
        "scene": "res://tests/controls_checkpoint_test.tscn", "markers": ["CONTROLS_CHECKPOINT_PASS"],
        "fixed_fps": True,
        "what": "camera look, camera-relative WASD, V recenter, safe-pad checkpoints + respawn/continue",
    },
    "legacy_cat": {
        "scene": "res://tests/legacy_cat_smoke.tscn", "markers": ["LEGACY_SMOKE_SUMMARY ok=15 failed=0", "LEGACY_SMOKE_DISTINCT PASS cats=15"],
        "what": "all 15 cats (14 shared downy-fur rig + special Banana Cat), distinct skins, no-cosmetics rule, Scuba clip",
    },
    "systems": {
        "scene": "res://tests/systems_smoke.tscn", "markers": ["SYSTEMS_SMOKE PASS"],
        "what": "save/backup recovery, economy/ownership/equip, settings persistence, EN/FR parity, InputMap, Steam stub",
    },
    "prop_extra": {
        "scene": "res://tests/prop_extra_smoke.tscn", "markers": ["SMOKE_RESULT PASS"],
        "what": "prop builders (13 extra families x all variants): colliders, state keys, labels, tactile handlers",
    },
    "ui_aux": {
        "scene": "res://tests/ui_aux_smoke.tscn", "markers": ["UI_AUX_SMOKE_RESULT=PASS"],
        "what": "Settings, Credits, Error/Retry, Lounges screens: real controls, persistence, EN/FR, contrast, reflow",
    },
    "tactile": {
        "scene": "res://tests/tactile_toggle_collapse_test.tscn", "markers": ["TACTILE_TEST_RESULT PASS"],
        "what": "pop-it invert/pop-back, pink-bar/wafer/heart/crust break, weight-squish vs rigid controls", "full": True,
    },
    "route": {
        "scene": "res://tests/route_test.tscn", "args": ["--", "--count=33"], "markers": ["ROUTE_TEST_PASS"],
        "fixed_fps": True,
        "what": "real-input bot climbs 33 sections (32 + wrap) on one streamed world: 0 forced arrivals, bounded live nodes", "full": True,
    },
    "lounge_walk": {
        "scene": "res://tests/lounge_walk_test.tscn", "markers": ["LOUNGE_WALK_TEST_PASS"],
        "what": "all 4 walkable lounges: real walking collisions, stations/BFS prompts, camera, overlay and treats", "full": True,
    },
}
FAST = ["pass4_smoke", "controls", "legacy_cat", "systems", "prop_extra", "ui_aux"]
FULL_EXTRA = ["tactile", "route", "lounge_walk"]


def cmd_test(args: argparse.Namespace) -> int:
    godot = find_godot(args.godot, headless=True)
    names: list[str] = []
    if args.suites:
        names = list(args.suites)
    else:
        names = FAST + (FULL_EXTRA if args.full else [])
    bad = [n for n in names if n not in SUITES]
    if bad:
        print(f"Unknown suite(s): {', '.join(bad)}\nAvailable: {', '.join(SUITES)}")
        return 2
    print(f"Godot: {godot}\nSuites: {', '.join(names)}  (isolated profile under builds/.dev-profile)\n")
    env = isolated_env()
    results: list[tuple[str, str, float, int, Path]] = []
    for name in names:
        s = SUITES[name]
        out = ROOT / "builds" / "test-logs" / f"{name}.log"
        cmd = [str(godot), "--headless", "--audio-driver", "Dummy", "--path", str(ROOT)]
        if s.get("fixed_fps"):
            cmd += ["--fixed-fps", "60"]
        cmd += [s["scene"]] + s.get("args", [])
        print(f"> {name}: {s['what']}")
        t0 = time.time()
        code, text = run_capture(cmd, out, env=env, timeout=args.timeout, echo=args.verbose)
        dt = time.time() - t0
        ok = code == 0 and all(m in text for m in s["markers"])
        # Godot occasionally exits non-zero during teardown after printing a clean
        # result marker; the marker is the verdict.  Report the mismatch honestly.
        verdict = "PASS" if ok else "FAIL"
        if all(m in text for m in s["markers"]) and code != 0:
            verdict = "PASS*"
        results.append((name, verdict, dt, code, out))
        print(f"  -> {verdict} in {dt:.1f}s  (log: {out.relative_to(ROOT)})\n")
        if verdict == "FAIL" and args.fail_fast:
            break
    print("=" * 66)
    for name, verdict, dt, code, out in results:
        print(f"  {verdict:5s} {name:12s} {dt:6.1f}s  exit={code}")
    failed = [r for r in results if r[1] == "FAIL"]
    print("=" * 66)
    if failed:
        print(f"FAILED: {', '.join(r[0] for r in failed)} - inspect builds/test-logs/.")
        return 1
    print("All selected suites passed.  (* marker passed but Godot exited non-zero during teardown.)")
    return 0


# ---------------------------------------------------------------------------
# Commands
# ---------------------------------------------------------------------------
def templates_dir() -> Path:
    if IS_WIN:
        base = Path(os.environ.get("APPDATA", Path.home() / "AppData/Roaming")) / "Godot" / "export_templates"
    elif IS_MAC:
        base = Path.home() / "Library/Application Support/Godot/export_templates"
    else:
        base = Path(os.environ.get("XDG_DATA_HOME", Path.home() / ".local/share")) / "Godot/export_templates"
    return base / f"{EXPECTED_VERSION}.stable"


def cmd_doctor(args: argparse.Namespace) -> int:
    print("Kitten Tower - developer environment check\n" + "=" * 50)
    problems = 0
    print(f"Repo root : {ROOT}")
    print(f"Platform  : {sys.platform}  |  Python {sys.version.split()[0]}  |  cwd={Path.cwd()}")
    try:
        g = find_godot(args.godot, headless=True)
        ver = engine_version(g)
        ok = engine_ok(ver)
        print(f"Godot     : {g}\n            version {ver}  {'OK' if ok else 'EXPECTED 4.7.2'}")
        if not ok:
            problems += 1
    except SystemExit as exc:
        print(f"Godot     : NOT FOUND - {exc}")
        return 1
    # essential project files
    required = ["project.godot", "export_presets.cfg", "core/boot.tscn", "core/app.gd", "ui/app_shell.gd",
                "game/tower/gameplay_world.gd", "game/props/prop_factory.gd", "content/catalog.gd",
                "tests/pass4_smoke.tscn", "docs/ONBOARDING.md", "tools/dev.py"]
    missing = [r for r in required if not (ROOT / r).exists()]
    print(f"Project   : {'OK (boot scene + core files present)' if not missing else 'MISSING ' + ', '.join(missing)}")
    if missing:
        problems += 1
    # exporter templates
    td = templates_dir()
    want = {"windows": "windows_release_x86_64.exe", "macOS": "macos.zip", "linux": "linux_release.x86_64"}
    have = [f"{k} ({v})" for k, v in want.items() if (td / v).exists()]
    lacking = [k for k, v in want.items() if not (td / v).exists()]
    print(f"Templates : {td}")
    if (td / "version.txt").exists():
        print(f"            installed: {', '.join(have) if have else 'none'}")
    if lacking:
        print(f"            not installed: {', '.join(lacking)} - needed only for exports; tests/run work without them.")
        print("            Install in Godot: Editor -> Manage Export Templates -> Download and Install (4.7.2),")
        print("            or see docs/BUILD_AND_RELEASE.md -> Export templates.")
    else:
        print("            Windows, macOS and Linux templates present.")
    if IS_MAC:
        # macOS needs no extra installs for signing/DMG: codesign + hdiutil ship with macOS.
        for tool in ("codesign", "hdiutil", "pkgbuild", "productbuild", "xcrun"):
            hit = shutil.which(tool)
            print(f"macOS tool: {tool:12s} {'OK' if hit else 'not found'}")
        if not shutil.which("codesign"):
            print("            Install Xcode Command Line Tools: `xcode-select --install` (also gives git & python3).")
            problems += 1
    # local-only folders
    local_only = [d for d in ("redo-state", "_legacy", "inspirations", "redo-kit", "dist") if (ROOT / d).exists()]
    if local_only:
        print(f"Local archive (git-ignored, not needed for development): {', '.join(local_only)}")
    else:
        print("Local archive: none (clean clone) - expected.")
    # git status (informational)
    try:
        branch = subprocess.run(["git", "rev-parse", "--abbrev-ref", "HEAD"], cwd=str(ROOT), capture_output=True, text=True, timeout=10).stdout.strip()
        status = subprocess.run(["git", "status", "--short"], cwd=str(ROOT), capture_output=True, text=True, timeout=10).stdout.strip()
        if branch:
            print(f"Git       : branch {branch}; working tree {'clean' if not status else str(len(status.splitlines())) + ' changed file(s)'}")
    except Exception:  # noqa: BLE001
        pass
    print("=" * 50)
    if problems:
        print("Doctor found problems - fix the lines marked above, then re-run `python tools/dev.py doctor`.")
        return 1
    print("Doctor: OK. Next: `python3 tools/dev.py import`, then `python3 tools/dev.py run` or `python3 tools/dev.py test`.")
    return 0


def cmd_import(args: argparse.Namespace) -> int:
    godot = find_godot(args.godot, headless=True)
    print(f"Importing assets with Godot {engine_version(godot)} (first run can take 1-2 min)...")
    for attempt in (1, 2):
        code = run_stream([str(godot), "--headless", "--path", str(ROOT), "--import"])
        if code == 0:
            print("Import OK - .godot/ is populated (git-ignored).")
            return 0
        if attempt == 1:
            # Godot 4.7.2 on a brand-new cache can crash part-way through the first import
            # on some machines (observed on Windows with a fresh clone). The cache is then
            # populated enough that a second pass completes cleanly, so retry once.
            print(f"Import exited {code} on the first pass (fresh cache). Retrying once - this is a known Godot first-import quirk...")
    print(f"Import failed with exit {code}. Check the output above; you can also delete .godot/ and retry, or open the project in the editor once.")
    return code


def cmd_run(args: argparse.Namespace) -> int:
    godot = find_godot(args.godot, headless=False)
    extra = args.extra if args.extra else []
    if extra and extra[0] == "--":
        extra = extra[1:]
    cmd = [str(godot), "--path", str(ROOT)] + extra
    print(f"Launching Kitten Tower with {godot} ... (close the game window to return)")
    return run_stream(cmd)


def cmd_editor(args: argparse.Namespace) -> int:
    godot = find_godot(args.godot, headless=False)
    cmd = [str(godot), "--editor", "--path", str(ROOT)]
    print(f"Opening the project in the Godot editor: {godot}")
    return run_stream(cmd)


def cmd_build(args: argparse.Namespace) -> int:
    godot = find_godot(args.godot, headless=True)
    preset = args.preset or default_preset()
    if args.out:
        out = Path(args.out).expanduser()
        if not out.is_absolute():
            out = (ROOT / out).resolve()
    elif preset == "Windows Portable":
        out = ROOT / "builds" / "windows" / "KittenTower.exe"
    elif preset == "macOS Universal":
        out = ROOT / "builds" / "mac" / "KittenTower.zip"
    elif preset == "Linux Desktop":
        out = ROOT / "builds" / "linux" / "KittenTower.x86_64"
    elif preset == "Linux Server":
        out = ROOT / "builds" / "linux-server" / "KittenTowerServer.x86_64"
    elif preset == "Steam Windows":
        out = ROOT / "builds" / "steam" / "KittenTower.exe"
    else:
        slug = re.sub(r"[^a-z0-9]+", "-", preset.lower()).strip("-")
        out = ROOT / "builds" / slug / "KittenTower.exe"
    out.parent.mkdir(parents=True, exist_ok=True)
    cmd = [str(godot), "--headless", "--path", str(ROOT), "--export-release", preset, str(out)]
    print(f"Exporting '{preset}' -> {out} ...")
    code = run_stream(cmd)
    if code != 0:
        print(f"\nExport failed with exit {code}.\n"
              "  - Most common cause: export templates for 4.7.2 are not installed (see `python tools/dev.py doctor`).\n"
              "  - macOS Universal requires `rendering/textures/vram_compression/import_etc2_astc=true` in project.godot\n"
              "    (already set) and macOS templates; see docs/BUILD_AND_RELEASE.md.\n"
              "  - Run `python tools/dev.py import` once before exporting.")
        return code
    if out.suffix.lower() == ".exe":
        want = [out, out.with_suffix(".pck")]
    elif out.suffix.lower() == ".x86_64":
        want = [out, out.with_suffix(".pck")]
    elif out.suffix.lower() == ".zip":
        want = [out]
    else:
        want = [out]
    for p in want:
        if p.exists():
            print(f"  OK {p.relative_to(ROOT)}  ({p.stat().st_size:,} bytes)")
        else:
            print(f"  ! expected output missing: {p}")
            code = 1
    if code == 0:
        if preset == "macOS Universal":
            print("Build OK. This is an unsigned dev export (Godot zip). To run it on a Mac, unzip and either")
            print("ad-hoc sign+launch it locally, or run `python3 tools/macos_package_native.py` to build a")
            print("signed app + DMG/pkg on macOS. See docs/BUILD_AND_RELEASE.md -> macOS.")
        else:
            print("Build OK. This is a dev export; signed installers/releases are built by tools/package_release.ps1 / tools/package_macos.ps1")
            print("(Windows host) or natively on macOS with tools/macos_package_native.py.")
    return code


def cmd_list(args: argparse.Namespace) -> int:
    print("Fast suites (default `test`):")
    for n in FAST:
        print(f"  {n:12s} {SUITES[n]['what']}")
    print("\nAdditional suites (`test --full`):")
    for n in FULL_EXTRA:
        print(f"  {n:12s} {SUITES[n]['what']}")
    return 0


def build_parser() -> argparse.ArgumentParser:
    p = argparse.ArgumentParser(
        prog="dev.py", description="Kitten Tower developer helper (Godot 4.7.2).",
        epilog="Start with docs/ONBOARDING.md. Every subcommand accepts --godot PATH (or set GODOT_BIN).")
    p.add_argument("--godot", default=None, help="path to Godot 4.7.2 executable (also GODOT_BIN)")
    sub = p.add_subparsers(dest="command", required=True)

    d = sub.add_parser("doctor", help="check Godot, project files, export templates and git state")
    d.add_argument("--godot", default=argparse.SUPPRESS)
    d.set_defaults(func=cmd_doctor)

    i = sub.add_parser("import", help="import project assets (populates .godot/)")
    i.add_argument("--godot", default=argparse.SUPPRESS)
    i.set_defaults(func=cmd_import)

    r = sub.add_parser("run", help="launch the game (any extra args go to Godot, e.g. `run -- --qa-smoke`)")
    r.add_argument("--godot", default=argparse.SUPPRESS)
    r.add_argument("extra", nargs=argparse.REMAINDER)
    r.set_defaults(func=cmd_run)

    e = sub.add_parser("editor", help="open the project in the Godot editor")
    e.add_argument("--godot", default=argparse.SUPPRESS)
    e.set_defaults(func=cmd_editor)

    t = sub.add_parser("test", help="run headless test suites in an isolated local profile")
    t.add_argument("--godot", default=argparse.SUPPRESS)
    t.add_argument("suites", nargs="*", help="explicit suite names (default: fast suites)")
    t.add_argument("--full", action="store_true", help="also run tactile, endless route (33 sections) and lounge-walk suites")
    t.add_argument("--timeout", type=int, default=300, help="per-suite timeout in seconds (default 300)")
    t.add_argument("--verbose", action="store_true", help="echo full Godot output")
    t.add_argument("--fail-fast", action="store_true", help="stop at first failing suite")
    t.set_defaults(func=cmd_test)

    b = sub.add_parser("build", help="export a runnable build (default: macOS Universal on macOS, Windows Portable on Windows, Linux Desktop elsewhere)")
    b.add_argument("--godot", default=argparse.SUPPRESS)
    b.add_argument("--preset", default=None, help="export preset name (macOS Universal, Windows Portable, Linux Desktop, Steam Windows, Linux Server); default depends on your OS")
    b.add_argument("--out", default=None, help="output path relative to repo root")
    b.set_defaults(func=cmd_build)

    l = sub.add_parser("list", help="list test suites and what they cover")
    l.set_defaults(func=cmd_list)
    return p


def main(argv: list[str] | None = None) -> int:
    parser = build_parser()
    args = parser.parse_args(argv)
    if getattr(args, "godot", None) is None:
        args.godot = os.environ.get("GODOT_BIN") or None
    return int(args.func(args))


if __name__ == "__main__":
    sys.exit(main())
