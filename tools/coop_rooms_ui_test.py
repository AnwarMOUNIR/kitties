#!/usr/bin/env python3
"""Run the Kitten Tower Rooms-screen headless integration test.

`tests/coop_rooms_ui_test.gd` exercises the real `ui/rooms_screen.gd` against a
real hub server on 127.0.0.1:28700 (create/join/redraw/invalid-code/offline
fallback). It needs project autoloads (Loc/Save/Catalog/Settings/AudioDir), so
it must run as a main scene rather than via `--script`. This wrapper generates
a tiny harness scene under `dist/coop/harness/` (build artifact, never shipped),
runs it headless, and independently verifies the PASS marker, result JSON and
server log.

Usage:
  python tools/coop_rooms_ui_test.py
  python tools/coop_rooms_ui_test.py --log-dir redo-state/coop --godot <console exe>
"""

from __future__ import annotations

import argparse
import datetime as dt
import json
import os
import subprocess
import sys
from pathlib import Path

SCENE_TEXT = """[gd_scene load_steps=2 format=3]

[ext_resource type="Script" path="res://tests/coop_rooms_ui_test.gd" id="1"]

[node name="RoomsUiTest" type="Node"]
script = ExtResource("1")
"""


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Run the Rooms-screen co-op UI integration test.")
    parser.add_argument("--root", default=".", help="project root")
    parser.add_argument("--godot", default="", help="Godot 4.7.2 console executable (default: root console exe / GODOT_BIN)")
    parser.add_argument("--log-dir", default="redo-state/coop", help="log directory (relative to root)")
    parser.add_argument("--timeout", type=int, default=150, help="seconds before the runner is killed")
    args = parser.parse_args(argv)

    root = Path(args.root).resolve()
    log_dir = Path(args.log_dir)
    if not log_dir.is_absolute():
        log_dir = (root / log_dir).resolve()
    log_dir.mkdir(parents=True, exist_ok=True)

    godot = args.godot or os.environ.get("GODOT_BIN", "")
    if not godot:
        for name in ("Godot_v4.7.2-stable_win64_console.exe", "Godot_v4.7.2-stable_win64.exe"):
            candidate = root / name
            if candidate.is_file():
                godot = str(candidate)
                break
    if not godot or not Path(godot).is_file():
        print(f"COOP_ROOMS_UI_RUNNER FAIL: Godot console executable not found ({godot or 'unset'})")
        return 2

    harness_dir = root / "dist" / "coop" / "harness"
    harness_dir.mkdir(parents=True, exist_ok=True)
    scene_path = harness_dir / "rooms_ui_test.tscn"
    scene_path.write_text(SCENE_TEXT, encoding="utf-8")
    rel_scene = "res://" + str(scene_path.relative_to(root)).replace("\\", "/")

    cmd = [
        godot,
        "--headless",
        "--path", str(root),
        rel_scene,
        "--",
        f"--log-dir={log_dir}",
    ]
    started = dt.datetime.now(dt.timezone.utc)
    print(f"COOP_ROOMS_UI_RUNNER start {started.isoformat()} scene={rel_scene} log_dir={log_dir}", flush=True)
    try:
        proc = subprocess.run(cmd, cwd=str(root), capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=args.timeout)
        exit_code = proc.returncode
        output = (proc.stdout or "") + (("\n" + proc.stderr) if proc.stderr else "")
    except subprocess.TimeoutExpired as exc:
        exit_code = 124
        out = exc.stdout.decode("utf-8", "replace") if isinstance(exc.stdout, bytes) else (exc.stdout or "")
        err = exc.stderr.decode("utf-8", "replace") if isinstance(exc.stderr, bytes) else (exc.stderr or "")
        output = out + "\n" + err + f"\nTIMEOUT after {args.timeout}s"
    print(output)
    runner_log = log_dir / "coop_rooms_ui_runner.log"
    runner_log.write_text(output + "\n", encoding="utf-8")

    result_path = log_dir / "coop_rooms_ui_test_result.json"
    result: dict = {}
    if result_path.is_file():
        try:
            result = json.loads(result_path.read_text(encoding="utf-8"))
        except Exception as exc:  # noqa: BLE001
            print(f"COOP_ROOMS_UI_RUNNER: could not parse {result_path}: {exc}")
    server_log = result.get("server_log", "")
    server_log_ok = False
    if server_log:
        path = Path(server_log)
        if not path.is_absolute():
            path = root / path
        if path.is_file():
            text = path.read_text(encoding="utf-8", errors="replace")
            server_log_ok = ("COOP_SERVER_READY" in text) and ("SCRIPT ERROR" not in text) and ("ERROR:" not in text)
            if not server_log_ok:
                print(f"COOP_ROOMS_UI_RUNNER: server log missing ready marker or contains errors: {path}")
        else:
            print(f"COOP_ROOMS_UI_RUNNER: missing server log {path}")
    else:
        print("COOP_ROOMS_UI_RUNNER: result JSON has no server_log path")

    checks = [
        ("test process exits 0", exit_code == 0, f"exit={exit_code}"),
        ("COOP_ROOMS_UI_TEST PASS marker in output", "COOP_ROOMS_UI_TEST PASS" in output, ""),
        ("result JSON reports pass", bool(result.get("pass")), str(result_path)),
        ("all UI checks passed", bool(result) and int(result.get("checks_passed", 0)) == int(result.get("checks_total", -1)) and int(result.get("checks_total", 0)) > 0,
         f"{result.get('checks_passed')}/{result.get('checks_total')}"),
        ("no failures recorded", not result.get("failures"), str(result.get("failures"))),
        ("hub server log present and clean", server_log_ok, str(server_log)),
    ]
    passed = True
    for name, ok, detail in checks:
        print(f"[{'PASS' if ok else 'FAIL'}] rooms-ui runner: {name}" + (f" :: {detail}" if detail and not ok else ""))
        if not ok:
            passed = False
    summary = {
        "pass": passed,
        "exit_code": exit_code,
        "checks": [{"name": n, "pass": ok, "detail": d} for n, ok, d in checks],
        "runner_log": str(runner_log),
        "result_json": str(result_path),
        "test_result": result,
        "finished_at_utc": dt.datetime.now(dt.timezone.utc).isoformat(),
    }
    (log_dir / "coop_rooms_ui_runner.json").write_text(json.dumps(summary, indent=2) + "\n", encoding="utf-8")
    print(f"COOP_ROOMS_UI_RUNNER {'PASS' if passed else 'FAIL'} checks={sum(1 for _, ok, _ in checks if ok)}/{len(checks)}")
    return 0 if passed else 1


if __name__ == "__main__":
    sys.exit(main())
