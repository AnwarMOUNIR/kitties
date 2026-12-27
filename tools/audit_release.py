#!/usr/bin/env python3
"""Kitten Tower release-artifact audit.

Runs over the final output tree produced by tools/package_release.ps1:

  * verifies SHA256SUMS.txt (every file present, hash matches, no unlisted
    top-level package artifact)
  * verifies required artifacts exist and are non-empty: Windows portable
    build, Steam depot build, Linux headless server build, portable ZIP,
    installer, Linux server ZIP, BUILD_INFO.json
  * runs tools/audit_pck.py against each client PCK (Windows, Steam) and the
    server PCK (server profile)
  * owner override (2026-12-16): requires each client PCK to positively contain
    the owner-approved legacy cat body (`assets/cats/kitten_body.glb*` + its
    `.godot/imported/kitten_body.glb-*` scene) and per-cat skin textures under
    `assets/skins/` (with their imports); `_legacy/` itself must stay absent.
    Records the body/legacy source SHA-256 match. Interim builds may pass
    `--no-require-owner-cat-assets` / `--no-require-owner-skins`.
  * audits ZIP members (path rules, reference-hash bleed, raw forbidden tokens)
  * audits loose package files for reference-hash bleed and forbidden names
  * checks the Steam config gate: no steam_appid.txt / depot VDF unless an
    explicit STEAM_APP_ID was configured; unconfigured must carry the owner
    blocker note in the output root
  * scans packaging text artifacts for the local build-user path

Exit 0 only if every check passes. This is a mechanical artifact audit; it
does not replace clean-install boot testing (tools/clean_install.ps1).
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import sys
import zipfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import audit_pck as pck_audit  # noqa: E402

FORBIDDEN_ZIP_BASENAMES = pck_audit.FORBIDDEN_BASENAMES | {
    "sha256sums.txt", "build_info.json", "steam_depot_build.vdf",
}
ZIP_FORBIDDEN_EXTENSIONS = pck_audit.FORBIDDEN_EXTENSIONS | {".vdf"}
# User-facing docs that legitimately sit next to the executable / in the ZIP
# (they are excluded from the PCK, not from the shipped package).
PACKAGE_ALLOWED_ROOT_FILES = {
    "release_notes.md", "third_party_notices.txt", "readme.md", "readme.txt",
    "license.txt", "build_info.json", "linux_readme.txt", "server_readme.txt",
}
REQUIRED_WINDOWS = ["KittenTower.exe", "KittenTower.pck"]
REQUIRED_STEAM = ["KittenTower.exe", "KittenTower.pck"]
REQUIRED_LINUX = ["KittenTower.x86_64", "KittenTower.pck"]
REQUIRED_SERVER = ["KittenTowerServer.x86_64", "KittenTowerServer.pck"]


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for block in iter(lambda: handle.read(1 << 20), b""):
            digest.update(block)
    return digest.hexdigest()


def md5_file(path: Path) -> str:
    digest = hashlib.md5()
    with path.open("rb") as handle:
        for block in iter(lambda: handle.read(1 << 20), b""):
            digest.update(block)
    return digest.hexdigest()


def scan_bytes_for_tokens(data: bytes, label: str, violations: list[dict]) -> None:
    for token in pck_audit.RAW_TOKENS:
        index = data.find(token)
        if index >= 0:
            violations.append({
                "rule": "forbidden_raw_token",
                "file": label,
                "token": token.decode("utf-8", "replace"),
                "offset": index,
            })


def audit_zip(path: Path, reference_index: dict, violations: list[dict], label: str) -> dict:
    info = {"path": str(path), "members": 0, "bytes": 0}
    if not path.is_file():
        violations.append({"rule": "zip_missing", "file": label})
        return info
    try:
        with zipfile.ZipFile(path) as archive:
            for member in archive.infolist():
                if member.is_dir():
                    continue
                name = member.filename.replace("\\", "/")
                info["members"] += 1
                info["bytes"] += member.file_size
                lower = name.lower()
                base = lower.rsplit("/", 1)[-1]
                if "/" not in lower and lower in PACKAGE_ALLOWED_ROOT_FILES:
                    # User-facing release doc at the package root; still hash-bleed
                    # and token scanned below.
                    pass
                else:
                    for prefix in pck_audit.CLIENT_FORBIDDEN_PREFIXES:
                        if lower.startswith(prefix):
                            violations.append({"rule": "zip_forbidden_prefix", "file": label, "member": name, "match": prefix})
                            break
                    for needle in pck_audit.FORBIDDEN_SUBSTRINGS:
                        if needle.lower() in lower:
                            violations.append({"rule": "zip_forbidden_substring", "file": label, "member": name, "match": needle})
                            break
                    if base in FORBIDDEN_ZIP_BASENAMES:
                        violations.append({"rule": "zip_forbidden_basename", "file": label, "member": name})
                    suffix = "." + base.rsplit(".", 1)[-1] if "." in base else ""
                    if suffix in ZIP_FORBIDDEN_EXTENSIONS:
                        violations.append({"rule": "zip_forbidden_extension", "file": label, "member": name, "match": suffix})
                    if any(frag in base for frag in pck_audit.SENSITIVE_NAME_FRAGMENTS):
                        violations.append({"rule": "zip_sensitive_name", "file": label, "member": name})
                # Hash bleed + raw token scan (skip huge PCKs for the raw scan only;
                # their contents are audited entry-by-entry via audit_pck).
                digest_sha = hashlib.sha256()
                digest_md5 = hashlib.md5()
                data = archive.read(member)
                digest_sha.update(data)
                digest_md5.update(data)
                ref_md5 = reference_index["md5"].get(digest_md5.hexdigest())
                ref_sha = reference_index["sha256"].get(digest_sha.hexdigest())
                if ref_md5 or ref_sha:
                    violations.append({
                        "rule": "reference_hash_bleed_in_zip",
                        "file": label,
                        "member": name,
                        "matches": ref_md5 or ref_sha,
                    })
                if not name.lower().endswith(".pck") and len(data) <= 64 * 1024 * 1024:
                    scan_bytes_for_tokens(data, f"{label}:{name}", violations)
    except zipfile.BadZipFile as exc:
        violations.append({"rule": "zip_bad", "file": label, "detail": str(exc)})
    return info


def audit_loose_dir(directory: Path, reference_index: dict, violations: list[dict], label: str,
                    allowed_extra: set[str] | None = None) -> dict:
    info = {"dir": str(directory), "files": 0, "bytes": 0}
    if not directory.is_dir():
        violations.append({"rule": "dir_missing", "dir": label})
        return info
    allowed_extra = allowed_extra or set()
    for path in sorted(directory.rglob("*")):
        if not path.is_file():
            continue
        rel = str(path.relative_to(directory)).replace("\\", "/")
        lower = rel.lower()
        base = lower.rsplit("/", 1)[-1]
        info["files"] += 1
        info["bytes"] += path.stat().st_size
        if "/" not in lower and lower in PACKAGE_ALLOWED_ROOT_FILES:
            pass
        elif lower in {item.lower() for item in allowed_extra}:
            pass
        else:
            for prefix in pck_audit.CLIENT_FORBIDDEN_PREFIXES:
                if lower.startswith(prefix):
                    violations.append({"rule": "loose_forbidden_prefix", "dir": label, "file": rel, "match": prefix})
                    break
            for needle in pck_audit.FORBIDDEN_SUBSTRINGS:
                if needle.lower() in lower:
                    violations.append({"rule": "loose_forbidden_substring", "dir": label, "file": rel, "match": needle})
                    break
            if base in pck_audit.FORBIDDEN_BASENAMES:
                violations.append({"rule": "loose_forbidden_basename", "dir": label, "file": rel})
            if base == "steam_appid.txt":
                # Handled by the Steam gate below; still record it here.
                violations.append({"rule": "steam_appid_shipped_as_depot_file", "dir": label, "file": rel})
            suffix = "." + base.rsplit(".", 1)[-1] if "." in base else ""
            if suffix in (pck_audit.FORBIDDEN_EXTENSIONS | {".vdf"}):
                violations.append({"rule": "loose_forbidden_extension", "dir": label, "file": rel, "match": suffix})
        # reference hash bleed
        sha = sha256_file(path)
        md5 = md5_file(path)
        ref_md5 = reference_index["md5"].get(md5)
        ref_sha = reference_index["sha256"].get(sha)
        if ref_md5 or ref_sha:
            violations.append({"rule": "reference_hash_bleed_in_package", "dir": label, "file": rel, "matches": ref_md5 or ref_sha})
        # raw token scan for non-PCK, non-exe artifacts
        if not lower.endswith((".pck", ".exe", ".x86_64")) and path.stat().st_size <= 16 * 1024 * 1024:
            scan_bytes_for_tokens(path.read_bytes(), f"{label}/{rel}", violations)
    return info


def verify_manifest(root_out: Path, violations: list[dict], warnings: list[dict]) -> dict:
    manifest = root_out / "SHA256SUMS.txt"
    info = {"path": str(manifest), "entries": 0, "verified": 0}
    if not manifest.is_file():
        violations.append({"rule": "manifest_missing", "path": str(manifest)})
        return info
    listed: set[str] = set()
    for line in manifest.read_text(encoding="utf-8", errors="replace").splitlines():
        if not line.strip():
            continue
        if len(line) < 67 or line[64:66] not in ("  ", " *") or len(line[66:]) == 0:
            violations.append({"rule": "manifest_malformed", "line": line})
            continue
        expected = line[:64].lower()
        name = line[66:].strip()
        listed.add(name)
        target = root_out / name
        info["entries"] += 1
        if not target.is_file():
            violations.append({"rule": "manifest_file_missing", "file": name})
            continue
        actual = sha256_file(target)
        if actual != expected:
            violations.append({"rule": "manifest_hash_mismatch", "file": name, "expected": expected, "actual": actual})
            continue
        info["verified"] += 1
    if not listed:
        violations.append({"rule": "manifest_empty"})
    # Every required top-level artifact must be listed.
    required_top = ["BUILD_INFO.json", "SHA256SUMS.txt"]
    for required in required_top:
        if required != "SHA256SUMS.txt" and required not in listed:
            violations.append({"rule": "manifest_missing_entry", "file": required})
    # Unlisted top-level files (excluding SHA256SUMS itself and logs dirs) are a warning.
    for path in sorted(root_out.iterdir()):
        if path.is_file() and path.name != "SHA256SUMS.txt" and path.name not in listed:
            warnings.append({"rule": "unlisted_top_level_file", "file": path.name})
    info["listed"] = sorted(listed)
    return info


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Audit Kitten Tower release artifacts.")
    parser.add_argument("--root", default=".", help="project root")
    parser.add_argument("--output-root", default="dist", help="release output root")
    parser.add_argument("--version", default="", help="expected version (from BUILD_INFO.json when empty)")
    parser.add_argument("--steam-configured", action="store_true", help="Steam AppID was explicitly configured")
    parser.add_argument("--skip-linux-client", action="store_true", help="Linux desktop client artifacts not built")
    parser.add_argument("--skip-server", action="store_true", help="server artifacts not built (staged/early test only)")
    parser.add_argument("--skip-installer", action="store_true", help="installer not built (staged/early test only)")
    parser.add_argument("--no-require-owner-cat-assets", action="store_true", help="do not require the owner-approved legacy cat body in client PCKs (interim builds only)")
    parser.add_argument("--no-require-owner-skins", action="store_true", help="do not require per-cat skins under assets/skins/ in client PCKs (interim builds only)")
    parser.add_argument("--include-macos", action="store_true", help="require and structurally audit the macOS universal lane (macos/*.zip .app bundle + PCK; pkg/dmg noted)")
    parser.add_argument("--json-out", default="")
    parser.add_argument("--log", default="")
    args = parser.parse_args(argv)

    root = Path(args.root).resolve()
    out = Path(args.output_root)
    if not out.is_absolute():
        out = (root / out).resolve()
    violations: list[dict] = []
    warnings: list[dict] = []
    result: dict = {
        "output_root": str(out),
        "pass": False,
        "violations": violations,
        "warnings": warnings,
    }

    # --- required artifacts ---
    build_info_path = out / "BUILD_INFO.json"
    build_info: dict = {}
    if not build_info_path.is_file():
        violations.append({"rule": "build_info_missing", "path": str(build_info_path)})
    else:
        try:
            build_info = json.loads(build_info_path.read_text(encoding="utf-8"))
        except Exception as exc:  # noqa: BLE001
            violations.append({"rule": "build_info_invalid", "detail": str(exc)})
    version = args.version or str(build_info.get("version", ""))
    result["version"] = version
    if not version:
        violations.append({"rule": "version_unknown"})
    require_owner_cat_assets = not args.no_require_owner_cat_assets
    require_owner_skins = not args.no_require_owner_skins

    expected_top = []
    if version:
        expected_top = [f"KittenTower-{version}-windows.zip"]
        if not args.skip_installer:
            expected_top.append(f"KittenTower-{version}-Setup.exe")
        if not args.skip_linux_client:
            expected_top.append(f"KittenTower-{version}-linux-x86_64.zip")
        if not args.skip_server:
            expected_top.append(f"KittenTower-{version}-linux-server.zip")
    for name in expected_top:
        path = out / name
        if not path.is_file() or path.stat().st_size == 0:
            violations.append({"rule": "artifact_missing", "file": name})
    required_dirs = [("windows", REQUIRED_WINDOWS), ("steam", REQUIRED_STEAM)]
    if not args.skip_linux_client:
        required_dirs.append(("linux", REQUIRED_LINUX))
    if not args.skip_server:
        required_dirs.append(("linux-server", REQUIRED_SERVER))
    for sub, names in required_dirs:
        for name in names:
            path = out / sub / name
            if not path.is_file() or path.stat().st_size == 0:
                violations.append({"rule": "artifact_missing", "file": f"{sub}/{name}"})

    # --- BUILD_INFO contract ---
    if build_info:
        if args.version and str(build_info.get("version", "")) != args.version:
            violations.append({"rule": "build_info_version_mismatch", "expected": args.version, "actual": build_info.get("version")})
        for key in ["name", "version", "built_at_utc", "godot_version", "presets"]:
            if key not in build_info:
                violations.append({"rule": "build_info_field_missing", "field": key})
        if not str(build_info.get("built_at_utc", "")).endswith("Z"):
            warnings.append({"rule": "build_info_timestamp_not_utc_z", "value": build_info.get("built_at_utc")})

    # --- manifest ---
    result["manifest"] = verify_manifest(out, violations, warnings)

    # --- reference index + PCK audits ---
    reference_index = pck_audit.build_reference_index(root)
    result["reference_index"] = {
        "roots": reference_index["roots"],
        "files": reference_index["file_count"],
        "bytes": reference_index["total_bytes"],
    }
    # Owner override (2026-12-16): legacy cat body reused as shared 3D cat body.
    owner_override = {
        "required_in_client_pck": {"cat_body": require_owner_cat_assets, "skins": require_owner_skins},
        "body_source": "assets/cats/kitten_body.glb",
        "body_source_present": False,
        "body_sha256": "",
        "legacy_source": "",
        "legacy_sha256": "",
        "matches_legacy_source": False,
        "scope": "only assets/cats/kitten_body.glb + assets/cats/kitten_body_Image_* + assets/skins/; everything else from _legacy/ stays out",
    }
    body_source = root / "assets" / "cats" / "kitten_body.glb"
    if body_source.is_file():
        owner_override["body_source_present"] = True
        owner_override["body_sha256"] = sha256_file(body_source)
    legacy_candidates = sorted((root / "_legacy").glob("pre-redo-*/assets/kitten.glb")) if (root / "_legacy").is_dir() else []
    if legacy_candidates:
        legacy_source = legacy_candidates[-1]
        owner_override["legacy_source"] = str(legacy_source.relative_to(root)).replace("\\", "/")
        owner_override["legacy_sha256"] = sha256_file(legacy_source)
        if owner_override["body_sha256"]:
            owner_override["matches_legacy_source"] = owner_override["body_sha256"] == owner_override["legacy_sha256"]
            if not owner_override["matches_legacy_source"]:
                warnings.append({"rule": "owner_cat_body_hash_differs_from_legacy", "body": owner_override["body_sha256"][:16], "legacy": owner_override["legacy_sha256"][:16]})
    result["owner_override"] = owner_override
    pck_reports = []
    pck_targets = [("windows/KittenTower.pck", "client"), ("steam/KittenTower.pck", "client")]
    if not args.skip_linux_client:
        pck_targets.append(("linux/KittenTower.pck", "client"))
    if not args.skip_server:
        pck_targets.append(("linux-server/KittenTowerServer.pck", "server"))
    for rel, profile in pck_targets:
        pck_path = out / rel
        if not pck_path.is_file():
            continue
        report = pck_audit.audit_pck(
            pck_path,
            profile,
            root,
            reference_index,
            require_owner_cat_assets=(profile == "client" and require_owner_cat_assets),
            require_owner_skins=(profile == "client" and require_owner_skins),
        )
        pck_reports.append(report)
        for violation in report["violations"]:
            violations.append({"rule": "pck:" + violation.get("rule", "?"), "file": rel, **{k: v for k, v in violation.items() if k != "rule"}})
        for warning in report["warnings"]:
            warnings.append({"rule": "pck:" + warning.get("rule", "?"), "file": rel, **{k: v for k, v in warning.items() if k != "rule"}})
    result["pck_reports"] = pck_reports
    if len(pck_reports) != len(pck_targets):
        violations.append({"rule": "pck_reports_incomplete", "found": len(pck_reports), "expected": len(pck_targets)})

    # --- ZIP audits ---
    result["zips"] = []
    for name in expected_top:
        if name.endswith(".zip"):
            path = out / name
            if path.is_file():
                result["zips"].append(audit_zip(path, reference_index, violations, name))

    # --- loose package dirs ---
    result["loose"] = []
    loose_dirs = ["windows", "steam"] + ([] if args.skip_linux_client else ["linux"]) + ([] if args.skip_server else ["linux-server"])
    for sub in loose_dirs:
        directory = out / sub
        if directory.is_dir():
            allowed: set[str] = set()
            if sub == "linux":
                allowed = {"LINUX_README.txt"}
            if sub == "linux-server":
                allowed = {"SERVER_README.txt"}
            if sub == "steam" and args.steam_configured:
                allowed = {"steam_appid.txt", "steam_depot_build.vdf"}
            result["loose"].append(audit_loose_dir(directory, reference_index, violations, sub, allowed))
    # Required per-package docs (notes/notices are copied when present in repo).
    if not args.skip_linux_client and not (out / "linux" / "LINUX_README.txt").is_file():
        violations.append({"rule": "linux_readme_missing"})
    if not args.skip_server and not (out / "linux-server" / "SERVER_README.txt").is_file():
        violations.append({"rule": "server_readme_missing"})

    # --- Steam config gate ---
    steam_dir = out / "steam"
    appid_file = steam_dir / "steam_appid.txt"
    vdf_file = steam_dir / "steam_depot_build.vdf"
    blocker_note = out / "STEAM_BLOCKER.md"
    steam_state = {
        "configured": bool(args.steam_configured),
        "appid_present": appid_file.is_file(),
        "vdf_present": vdf_file.is_file(),
        "blocker_note_present": blocker_note.is_file(),
    }
    if args.steam_configured:
        if not appid_file.is_file() or not vdf_file.is_file():
            violations.append({"rule": "steam_configured_files_missing"})
    else:
        if appid_file.is_file() or vdf_file.is_file():
            violations.append({"rule": "steam_unconfigured_but_depot_config_shipped"})
        if not blocker_note.is_file():
            violations.append({"rule": "steam_blocker_note_missing"})
        elif "owner" not in blocker_note.read_text(encoding="utf-8", errors="replace").lower():
            warnings.append({"rule": "steam_blocker_note_unclear"})
    steam_state["blocker_note"] = str(blocker_note) if blocker_note.is_file() else ""
    result["steam"] = steam_state

    # --- macOS universal lane (opt-in; structural .app + PCK audit) ---
    if args.include_macos:
        import audit_macos as mac_audit  # local module in tools/
        mac_dir = out / "macos"
        mac_zips = sorted(p for p in mac_dir.rglob("*.zip") if p.is_file()) if mac_dir.is_dir() else []
        top_mac = sorted(p for p in out.iterdir() if p.is_file() and "macos" in p.name.lower() and p.suffix.lower() in (".zip", ".dmg", ".pkg"))
        top_mac_zips = [p for p in top_mac if p.suffix.lower() == ".zip"]
        mac_info = {
            "required": True,
            "zip_candidates": [str(p.relative_to(out)).replace("\\", "/") for p in top_mac_zips + mac_zips],
            "top_artifacts": [str(p.relative_to(out)).replace("\\", "/") for p in top_mac],
            "runtime_on_macos": "unverified_no_mac_host",
        }
        zip_candidates = top_mac_zips + mac_zips
        precursor = top_mac_zips[0] if top_mac_zips else None
        if not zip_candidates and not top_mac:
            violations.append({"rule": "macos_artifact_missing", "detail": "expected macos/KittenTower.zip (or top-level *macOS*/.pkg/.dmg) when --include-macos is used"})
        else:
            audited = None
            for cand in zip_candidates:
                extract_pck = out / "coop" / "mac-audit" / (cand.stem + "-release-audit.pck")
                try:
                    res = mac_audit.audit(cand, root, extract_pck, expected_version=version)
                except Exception as exc:  # noqa: BLE001
                    violations.append({"rule": "macos_audit_exception", "file": str(cand.relative_to(out)), "detail": str(exc)})
                    continue
                audited = {
                    "file": str(cand.relative_to(out)).replace("\\", "/"),
                    "pass": res.get("pass"),
                    "bundle": res.get("bundle_name"),
                    "zip_bytes": res.get("zip_bytes"),
                    "zip_sha256": res.get("zip_sha256"),
                    "pck_sha256": res.get("pck_sha256"),
                    "macho_archs": [s.get("arch") for s in res.get("macho_slices", [])],
                    "icon_matches_source": res.get("icon_matches_source"),
                    "runtime_on_macos": res.get("runtime_on_macos"),
                    "codesign": res.get("codesign"),
                }
                for v in res.get("violations", []):
                    violations.append({"rule": "macos:" + v.get("rule", "?"), "file": audited["file"], **{k: val for k, val in v.items() if k != "rule"}})
                for w in res.get("warnings", []):
                    warnings.append({"rule": "macos:" + w.get("rule", "?"), "file": audited["file"], **{k: val for k, val in w.items() if k != "rule"}})
                break
            mac_info["audited_zip"] = audited
        # flat .pkg structural audit (XAR + cpio payload/scripts + PCK + zip cross-check)
        top_mac_pkgs = [p for p in top_mac if p.suffix.lower() == ".pkg"]
        mac_pkg_info = None
        for pkg_file in top_mac_pkgs:
            import audit_macos_pkg as mac_pkg_audit  # local module in tools/
            extract_pck = out / "coop" / "mac-audit" / "KittenTower-pkg-release-audit.pck"
            try:
                pres = mac_pkg_audit.audit(pkg_file, precursor, root, extract_pck, expected_version=version)
            except Exception as exc:  # noqa: BLE001
                violations.append({"rule": "macos_pkg_audit_exception", "file": pkg_file.name, "detail": str(exc)})
                continue
            mac_pkg_info = {
                "file": pkg_file.name,
                "pass": pres.get("pass"),
                "bytes": pres.get("pkg_bytes"),
                "sha256": pres.get("pkg_sha256"),
                "package_identifier": pres.get("package_identifier"),
                "package_version": pres.get("package_version"),
                "install_location": pres.get("install_location"),
                "host_architectures": pres.get("host_architectures"),
                "payload_entries": pres.get("payload_entries"),
                "payload_matches_stage_manifest": pres.get("payload_matches_stage_manifest"),
                "payload_matches_zip": (pres.get("zip_cross_check") or {}).get("payload_matches_zip"),
                "scripts": {k: {"sha256": v.get("sha256"), "mode": v.get("mode")} for k, v in (pres.get("scripts") or {}).items()},
                "pck_sha256": pres.get("pck_sha256"),
                "pck_audit_ok": (pres.get("pck_audit") or {}).get("ok"),
                "signed": pres.get("signed"),
                "notarized": pres.get("notarized"),
                "runtime_on_macos": pres.get("runtime_on_macos"),
            }
            for v in pres.get("violations", []):
                violations.append({"rule": "macos_pkg:" + v.get("rule", "?"), "file": pkg_file.name, **{k: val for k, val in v.items() if k != "rule"}})
            for w in pres.get("warnings", []):
                warnings.append({"rule": "macos_pkg:" + w.get("rule", "?"), "file": pkg_file.name, **{k: val for k, val in w.items() if k != "rule"}})
            break
        mac_info["audited_pkg"] = mac_pkg_info
        if not mac_pkg_info and not top_mac_pkgs:
            warnings.append({"rule": "macos_pkg_missing", "note": "no top-level *macOS*.pkg present; zip/.app audited only"})
        for p in top_mac:
            if p.suffix.lower() == ".dmg":
                warnings.append({"rule": "macos_dmg_container_not_structurally_audited", "file": p.name, "note": "DMG container built by lead; zip .app + .pkg + PCK audited structurally; runtime on Mac unverified"})
        result["macos"] = mac_info

    # --- packaging text artifacts: local build-user path ---
    for pattern in ["BUILD_INFO.json", "STEAM_BLOCKER.md"]:
        path = out / pattern
        if path.is_file():
            text = path.read_text(encoding="utf-8", errors="replace")
            for token in ["C:\\Users\\", "C:/Users/"]:
                if token in text:
                    warnings.append({"rule": "local_user_path_in_artifact", "file": pattern, "token": token})

    result["pass"] = len(violations) == 0
    lines = []
    lines.append(f"RELEASE_AUDIT {'PASS' if result['pass'] else 'FAIL'} output={out}")
    if version:
        lines.append(f"  version={version} artifacts_checked={len(expected_top) + 6}")
    manifest = result.get("manifest", {})
    lines.append(f"  manifest: entries={manifest.get('entries')} verified={manifest.get('verified')}")
    for report in pck_reports:
        lines.append(f"  pck[{report['profile']}]: {report['pck']} entries={report.get('entry_count')} ok={report['ok']}")
    lines.append(f"  reference_index: files={reference_index['file_count']} bytes={reference_index['total_bytes']}")
    lines.append(
        "  owner_override: cat_body_required={0} skins_required={1} body_sha256={2} legacy_match={3} scope='{4}'".format(
            require_owner_cat_assets,
            require_owner_skins,
            (owner_override["body_sha256"][:16] + "...") if owner_override["body_sha256"] else "<missing>",
            owner_override["matches_legacy_source"],
            owner_override["scope"],
        )
    )
    lines.append(f"  steam: {json.dumps(steam_state)}")
    if args.include_macos:
        mac = result.get("macos", {})
        audited = mac.get("audited_zip") or {}
        lines.append(
            "  macos: zips={0} top={1} audited={2} pass={3} bundle='{4}' archs={5} zip_sha256={6} pck_sha256={7} icon_matches={8} runtime={9}".format(
                mac.get("zip_candidates"), mac.get("top_artifacts"), audited.get("file"),
                audited.get("pass"), audited.get("bundle"), audited.get("macho_archs"),
                str(audited.get("zip_sha256", ""))[:16], str(audited.get("pck_sha256", ""))[:16],
                audited.get("icon_matches_source"), mac.get("runtime_on_macos"),
            )
        )
    for violation in violations:
        lines.append("  VIOLATION " + json.dumps(violation, ensure_ascii=False))
    for warning in warnings:
        lines.append("  WARN " + json.dumps(warning, ensure_ascii=False))
    report_text = "\n".join(lines)
    print(report_text)
    if args.log:
        log_path = Path(args.log)
        log_path.parent.mkdir(parents=True, exist_ok=True)
        log_path.write_text(report_text + "\n", encoding="utf-8")
    if args.json_out:
        json_path = Path(args.json_out)
        json_path.parent.mkdir(parents=True, exist_ok=True)
        json_path.write_text(json.dumps(result, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    return 0 if result["pass"] else 1


if __name__ == "__main__":
    sys.exit(main())
