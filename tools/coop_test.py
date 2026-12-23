#!/usr/bin/env python3
"""Run the Kitten Tower co-op loopback test and verify its evidence.

Thin, honest wrapper around tests/coop_room_test.gd:
  * launches the real Godot console binary headless against the project root,
  * streams the test output, captures it to <log-dir>/coop_test_runner.log,
  * checks exit code 0, `COOP_TEST PASS`, the result JSON (`pass: true`) and the
    server logs (`COOP_SERVER_READY`, no script errors),
  * exits 0 only when all of those hold.

Usage:
  python tools/coop_test.py
  python tools/coop_test.py --log-dir redo-state/coop --godot path/to/godot_console.exe
"""

from __future__ import annotations

import argparse
import datetime as dt
import json
import os
import subprocess
import sys
from pathlib import Path


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Run the Kitten Tower co-op room loopback test.")
    parser.add_argument("--root", default=".", help="project root")
    parser.add_argument("--godot", default="", help="Godot 4.7.2 console executable (default: root console exe / GODOT_BIN)")
    parser.add_argument("--log-dir", default="redo-state/coop", help="where the test writes its logs (relative to root)")
    parser.add_argument("--timeout", type=int, default=180, help="seconds before the runner is killed")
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
        print(f"COOP_TEST_RUNNER FAIL: Godot console executable not found ({godot or 'unset'})")
        return 2

    cmd = [
        godot,
        "--headless",
        "--path", str(root),
        "--script", "res://tests/coop_room_test.gd",
        "--",
        f"--log-dir={log_dir}",
    ]
    started = dt.datetime.now(dt.timezone.utc)
    print(f"COOP_TEST_RUNNER start {started.isoformat()} godot={godot} root={root} log_dir={log_dir}", flush=True)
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
    runner_log = log_dir / "coop_test_runner.log"
    runner_log.write_text(output + "\n", encoding="utf-8")

    result_path = log_dir / "coop_room_test_result.json"
    result: dict = {}
    if result_path.is_file():
        try:
            result = json.loads(result_path.read_text(encoding="utf-8"))
        except Exception as exc:  # noqa: BLE001
            print(f"COOP_TEST_RUNNER: could not parse {result_path}: {exc}")
    server_logs = result.get("server_logs", [])
    logs_ok = bool(server_logs)
    for log_path in server_logs:
        path = Path(log_path)
        if not path.is_absolute():
            path = root / path
        if not path.is_file():
            logs_ok = False
            print(f"COOP_TEST_RUNNER: missing server log {path}")
            continue
        text = path.read_text(encoding="utf-8", errors="replace")
        if "COOP_SERVER_READY" not in text:
            logs_ok = False
            print(f"COOP_TEST_RUNNER: server log lacks COOP_SERVER_READY: {path}")
        if "SCRIPT ERROR" in text or "ERROR:" in text:
            logs_ok = False
            print(f"COOP_TEST_RUNNER: server log contains errors: {path}")

    checks = []
    checks.append(("test process exits 0", exit_code == 0, f"exit={exit_code}"))
    checks.append(("COOP_TEST PASS marker in output", "COOP_TEST PASS" in output, ""))
    checks.append(("result JSON reports pass", bool(result.get("pass")), str(result_path)))
    checks.append(("checks passed == total and > 0", bool(result) and int(result.get("checks_passed", 0)) == int(result.get("checks_total", -1)) and int(result.get("checks_total", 0)) > 0,
                   f"{result.get('checks_passed')}/{result.get('checks_total')}"))
    checks.append(("server logs present and clean", logs_ok, f"{len(server_logs)} log(s)"))
    checks.append(("no test failures recorded", not result.get("failures"), str(result.get("failures"))))

    passed = True
    for name, ok, detail in checks:
        print(f"[{'PASS' if ok else 'FAIL'}] runner: {name}" + (f" :: {detail}" if detail and not ok else ""))
        if not ok:
            passed = False
    summary = {
        "pass": passed,
        "exit_code": exit_code,
        "checks": [{"name": n, "pass": ok, "detail": d} for n, ok, d in checks],
        "result_json": str(result_path),
        "runner_log": str(runner_log),
        "test_result": result,
        "finished_at_utc": dt.datetime.now(dt.timezone.utc).isoformat(),
    }
    (log_dir / "coop_test_runner.json").write_text(json.dumps(summary, indent=2) + "\n", encoding="utf-8")
    print(f"COOP_TEST_RUNNER {'PASS' if passed else 'FAIL'} checks={sum(1 for _, ok, _ in checks if ok)}/{len(checks)}")
    return 0 if passed else 1


if __name__ == "__main__":
    sys.exit(main())
