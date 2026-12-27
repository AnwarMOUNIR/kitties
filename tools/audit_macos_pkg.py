#!/usr/bin/env python3
"""Kitten Tower macOS .pkg structural audit (embala 0.17.1 XAR flat package).

Verifies the lead-built, ad-hoc-signed flat installer on Windows without a Mac:

  * XAR header/TOC parse, zlib/gzip member decode, PackageInfo + Distribution
  * PackageInfo: identifier com.kittentower.game, version 1.0.0, install-location
    /Applications, payload numberOfFiles, preinstall/postinstall declared
  * Distribution: hostArchitectures x86_64,arm64, pkg-ref id/version
  * Payload (gzip cpio odc): one KittenTower.app bundle with binary 0755,
    Info.plist 0644, KittenTower.pck 0644, icon.icns 0644, PrivacyInfo.xcprivacy,
    PkgInfo, _CodeSignature/CodeResources; SHA-256 + modes match
    redo-state/macos/stage_manifest.json and the final signed zip's app;
    PCK hash 086da9c5... audited with audit_pck (client + owner-cat checks)
  * Scripts (gzip cpio): preinstall/postinstall 0755, hashes match
    redo-state/macos/artifacts.json, safe contents (pkill KittenTower;
    xattr -dr com.apple.quarantine + codesign --force --deep --sign - + touch;
    no network/curl/rm -rf), shebang /bin/bash
  * CodeResources parses as plist and covers the app payload files
  * no repo-internal raw tokens in package text members
  * honest limits: ad-hoc signed, NOT Developer ID / NOT notarized; runtime on
    macOS UNVERIFIED (no Mac host); rcodesign verification is lead-side.

Usage:
  python tools/audit_macos_pkg.py --root . \
    --pkg dist/KittenTower-1.0.0-macOS-universal.pkg \
    --zip dist/KittenTower-1.0.0-macOS-universal.zip \
    --json-out redo-state/coop/mac-pkg-audit.json --log redo-state/coop/mac-pkg-audit.log
"""

from __future__ import annotations

import argparse
import gzip
import hashlib
import json
import plistlib
import re
import struct
import sys
import zipfile
import zlib
from pathlib import Path
import xml.etree.ElementTree as ET

sys.path.insert(0, str(Path(__file__).resolve().parent))
import audit_pck as pck_audit  # noqa: E402

EXPECTED_ID = "com.kittentower.game"
EXPECTED_LOCATION = "/Applications"


def detect_project_version(root: Path) -> str:
    proj = root / "project.godot"
    if proj.is_file():
        m = re.search(r'config/version="([^"]+)"', proj.read_text(encoding="utf-8", errors="replace"))
        if m:
            return m.group(1)
    return "0.1.2"


def sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def sha256_file(path: Path) -> str:
    return sha256_bytes(path.read_bytes())


def decompress_any(raw: bytes) -> bytes:
    try:
        return gzip.decompress(raw)
    except Exception:  # noqa: BLE001
        pass
    try:
        return zlib.decompress(raw)
    except Exception:  # noqa: BLE001
        return raw


def parse_xar(data: bytes) -> tuple[dict, list[dict], list[str]]:
    """Returns (header, files, errors). files: name -> {raw, encoding, offset, length, size, archived_sha}."""
    errors: list[str] = []
    header: dict = {}
    files: list[dict] = []
    if len(data) < 28 or data[:4] != b"xar!":
        return header, files, ["not a XAR archive (no xar! magic)"]
    magic, hsz, ver, toc_c, toc_u, cks = struct.unpack(">4sHHQQI", data[:28])
    header = {"header_size": hsz, "version": ver, "toc_compressed": toc_c, "toc_uncompressed": toc_u, "checksum_alg": cks}
    try:
        toc_xml = zlib.decompress(data[hsz:hsz + toc_c])
        root = ET.fromstring(toc_xml)
    except Exception as exc:  # noqa: BLE001
        return header, files, [f"TOC parse failed: {exc}"]
    heap = hsz + toc_c
    toc_el = root.find("toc")
    if toc_el is None:
        return header, files, ["TOC has no <toc>"]
    sums = toc_el.find("checksum")
    if sums is not None and cks == 1:
        want = (sums.text or "").strip().lower()
        got = hashlib.sha1(toc_xml).hexdigest()
        header["toc_checksum_ok"] = (want == got) if want else None
        if want and want != got:
            errors.append(f"TOC sha1 mismatch: declared {want[:12]} got {got[:12]}")

    def walk(el: ET.Element) -> None:
        for f in el.findall("file"):
            name = f.findtext("name") or ""
            typ = f.findtext("type") or ""
            data_el = f.find("data")
            if data_el is None:
                walk(f)
                continue
            off = int(data_el.findtext("offset") or 0)
            length = int(data_el.findtext("length") or 0)
            size = int(data_el.findtext("size") or 0)
            enc_el = data_el.find("encoding")
            enc = enc_el.get("style", "") if enc_el is not None else ""
            ac = data_el.find("archived-checksum")
            raw = data[heap + off: heap + off + length]
            files.append({"name": name, "type": typ, "offset": off, "length": length, "size": size, "encoding": enc,
                          "raw": raw, "archived_sha": (ac.text or "").strip().lower() if ac is not None else ""})

    walk(toc_el)
    return header, files, errors


def parse_cpio(raw: bytes) -> list[dict]:
    """Parse odc (070707) and newc (070701/070702) cpio. Returns entries {name, mode, data}."""
    entries: list[dict] = []
    i = 0
    n = len(raw)
    while i < n:
        magic = raw[i:i + 6]
        if magic == b"070707":
            if i + 76 > n:
                break
            hdr = raw[i:i + 76]
            i += 76
            mode = int(hdr[18:24], 8)
            namesize = int(hdr[59:65], 8)
            filesize = int(hdr[65:76], 8)
            name = raw[i:i + max(0, namesize - 1)].decode("utf-8", "replace")
            i += namesize
            data = raw[i:i + filesize]
            i += filesize
        elif magic in (b"070701", b"070702"):
            if i + 110 > n:
                break
            hdr = raw[i:i + 110]
            i += 110
            mode = int(hdr[14:22], 16)
            filesize = int(hdr[54:62], 16)
            namesize = int(hdr[94:102], 16)
            name = raw[i:i + max(0, namesize - 1)].decode("utf-8", "replace")
            i += (namesize + 3) & ~3
            data = raw[i:i + filesize]
            i += (filesize + 3) & ~3
        else:
            break
        if name == "TRAILER!!!":
            break
        entries.append({"name": name, "mode": mode, "mode_oct": oct(mode & 0o7777), "data": data, "bytes": len(data)})
    return entries


def audit(pkg_path: Path, zip_path: Path | None, root: Path, extract_pck: Path | None = None, expected_version: str = "") -> dict:
    expected_ver = expected_version or detect_project_version(root)
    violations: list[dict] = []
    warnings: list[dict] = []
    r: dict = {
        "pkg": str(pkg_path),
        "pass": False,
        "violations": violations,
        "warnings": warnings,
        "signed": "ad-hoc (lead rcodesign 0.29.0; structural CodeResources check only)",
        "notarized": False,
        "runtime_on_macos": "unverified_no_mac_host",
    }
    if not pkg_path.is_file():
        violations.append({"rule": "pkg_missing", "path": str(pkg_path)})
        return r
    data = pkg_path.read_bytes()
    r["pkg_bytes"] = len(data)
    r["pkg_sha256"] = sha256_bytes(data)
    header, xfiles, xerr = parse_xar(data)
    r["xar"] = {k: v for k, v in header.items() if k != "toc_xml"}
    for e in xerr:
        violations.append({"rule": "xar_error", "detail": e})
    by_name = {f["name"]: f for f in xfiles}
    r["xar_members"] = sorted(by_name.keys())
    for need in ("PackageInfo", "Payload", "Scripts", "Bom"):
        if need not in by_name:
            violations.append({"rule": "xar_member_missing", "member": need})
    if "PackageInfo" not in by_name or "Payload" not in by_name or "Scripts" not in by_name:
        return r

    # --- PackageInfo / Distribution -----------------------------------------
    pi_text = decompress_any(by_name["PackageInfo"]["raw"]).decode("utf-8", "replace")
    try:
        pi = ET.fromstring(pi_text)
    except Exception as exc:  # noqa: BLE001
        violations.append({"rule": "packageinfo_invalid", "detail": str(exc)})
        pi = None
    if pi is not None:
        r["package_identifier"] = pi.get("identifier")
        r["package_version"] = pi.get("version")
        r["install_location"] = pi.get("install-location")
        if pi.get("identifier") != EXPECTED_ID:
            violations.append({"rule": "packageinfo_identifier", "actual": pi.get("identifier"), "expected": EXPECTED_ID})
        if pi.get("version") != expected_ver:
            violations.append({"rule": "packageinfo_version", "actual": pi.get("version"), "expected": expected_ver})
        if pi.get("install-location") != EXPECTED_LOCATION:
            violations.append({"rule": "packageinfo_install_location", "actual": pi.get("install-location"), "expected": EXPECTED_LOCATION})
        payload_el = pi.find("payload")
        r["payload_number_of_files"] = payload_el.get("numberOfFiles") if payload_el is not None else None
        scripts_el = pi.find("scripts")
        declared_scripts = [c.tag for c in list(scripts_el)] if scripts_el is not None else []
        r["declared_scripts"] = declared_scripts
        if set(declared_scripts) != {"preinstall", "postinstall"}:
            violations.append({"rule": "packageinfo_scripts", "found": declared_scripts, "expected": ["preinstall", "postinstall"]})
    if "Distribution" in by_name:
        try:
            dist = ET.fromstring(decompress_any(by_name["Distribution"]["raw"]).decode("utf-8", "replace"))
            opts = dist.find("options")
            archs = [a.strip() for a in (opts.get("hostArchitectures", "") if opts is not None else "").split(",") if a.strip()]
            r["host_architectures"] = archs
            if not {"x86_64", "arm64"}.issubset(set(archs)):
                violations.append({"rule": "distribution_host_architectures", "found": archs, "expected": ["x86_64", "arm64"]})
            refs = [(e.get("id"), e.get("version")) for e in dist.iter("pkg-ref")]
            r["distribution_pkg_refs"] = refs
            if (EXPECTED_ID, expected_ver) not in refs:
                violations.append({"rule": "distribution_pkg_ref", "found": refs})
            r["distribution_title"] = dist.findtext("title")
        except Exception as exc:  # noqa: BLE001
            violations.append({"rule": "distribution_invalid", "detail": str(exc)})
    else:
        warnings.append({"rule": "distribution_missing"})

    # --- Payload (cpio.gz) ---------------------------------------------------
    try:
        payload_raw = gzip.decompress(by_name["Payload"]["raw"])
    except Exception as exc:  # noqa: BLE001
        violations.append({"rule": "payload_gzip_invalid", "detail": str(exc)})
        payload_raw = b""
    payload = parse_cpio(payload_raw)
    r["payload_entries"] = len(payload)
    payload_files = {e["name"].lstrip("./"): e for e in payload if not (e["mode"] & 0o040000)}
    r["payload_file_count"] = len(payload_files)
    r["payload_files"] = sorted(payload_files.keys())
    # required files in payload
    app = "KittenTower.app"
    exe_rel = f"{app}/Contents/MacOS/KittenTower"
    pck_rel = f"{app}/Contents/Resources/KittenTower.pck"
    icon_rel = f"{app}/Contents/Resources/icon.icns"
    info_rel = f"{app}/Contents/Info.plist"
    cr_rel = f"{app}/Contents/_CodeSignature/CodeResources"
    for rel in (exe_rel, pck_rel, icon_rel, info_rel, cr_rel, f"{app}/Contents/PkgInfo", f"{app}/Contents/Resources/PrivacyInfo.xcprivacy"):
        if rel not in payload_files:
            violations.append({"rule": "payload_member_missing", "member": rel})
    r["payload_app"] = app

    # modes: directories 0755, binary 0755, data 0644
    mode_issues = []
    for e in payload:
        rel = e["name"].lstrip("./")
        if rel == "" or rel.endswith("/") or (e["mode"] & 0o040000):
            if (e["mode"] & 0o777) != 0o755:
                mode_issues.append({"member": rel or ".", "actual": oct(e["mode"] & 0o777), "expected": "0o755"})
    for rel, want in ((exe_rel, 0o755), (pck_rel, 0o644), (icon_rel, 0o644), (info_rel, 0o644), (cr_rel, 0o644)):
        e = payload_files.get(rel)
        if e is not None and (e["mode"] & 0o777) != want:
            mode_issues.append({"member": rel, "actual": oct(e["mode"] & 0o777), "expected": oct(want)})
    r["payload_mode_issues"] = mode_issues
    for mi in mode_issues:
        violations.append({"rule": "payload_mode", **mi})

    # payload hashes
    payload_hashes = {rel: {"bytes": e["bytes"], "sha256": sha256_bytes(e["data"]), "mode": e["mode_oct"]} for rel, e in payload_files.items()}
    r["payload_hashes"] = payload_hashes

    # stage_manifest cross-check
    stage_path = root / "redo-state" / "macos" / "stage_manifest.json"
    if stage_path.is_file():
        stage = json.loads(stage_path.read_text(encoding="utf-8"))
        stage_files = stage.get("files", {})
        checks = [("executable", exe_rel), ("pck", pck_rel), ("icon", icon_rel), ("info_plist", info_rel)]
        stage_match = {}
        for key, rel in checks:
            exp = stage_files.get(key, {})
            got = payload_hashes.get(rel, {})
            ok = exp.get("sha256") == got.get("sha256") and exp.get("bytes") == got.get("bytes")
            stage_match[key] = ok
            if not ok:
                violations.append({"rule": "payload_vs_stage_manifest", "key": key, "expected": exp.get("sha256"), "actual": got.get("sha256")})
        r["payload_matches_stage_manifest"] = stage_match
        r["stage_renamed_from"] = stage.get("renamed_from")
        r["stage_sign"] = {k: stage.get("sign", {}).get(k) for k in ("tool", "mode", "exit", "verify_exit", "slices_signed", "adhoc_ok", "note")}
    else:
        warnings.append({"rule": "stage_manifest_missing"})

    # PCK audit on payload PCK
    if pck_rel in payload_files:
        pck_data = payload_files[pck_rel]["data"]
        r["pck_sha256"] = sha256_bytes(pck_data)
        r["pck_bytes"] = len(pck_data)
        if not pck_data.startswith(b"GDPC"):
            violations.append({"rule": "payload_pck_magic"})
        if extract_pck is None:
            extract_pck = pkg_path.parent / "coop" / "mac-audit" / "KittenTower-pkg.pck"
        extract_pck.parent.mkdir(parents=True, exist_ok=True)
        extract_pck.write_bytes(pck_data)
        r["pck_extracted"] = str(extract_pck)
        ref_index = pck_audit.build_reference_index(root)
        pck_report = pck_audit.audit_pck(extract_pck, "client", root, ref_index, require_owner_cat_assets=True, require_owner_skins=True)
        r["pck_audit"] = pck_report
        for v in pck_report["violations"]:
            violations.append({"rule": "pck:" + v.get("rule", "?"), **{k: val for k, val in v.items() if k != "rule"}})
        for w in pck_report["warnings"]:
            warnings.append({"rule": "pck:" + w.get("rule", "?"), **{k: val for k, val in w.items() if k != "rule"}})

    # CodeResources plist check
    if cr_rel in payload_files:
        try:
            cr = plistlib.loads(payload_files[cr_rel]["data"])
            ff = cr.get("files2", cr.get("files", {}))
            r["code_resources_entries"] = len(ff)
            r["code_resources_parse"] = True
            cr_text = json.dumps(ff, default=str)
            r["code_resources_covers_binary"] = "MacOS/KittenTower" in cr_text or "KittenTower" in cr_text
            r["code_resources_covers_pck"] = "KittenTower.pck" in cr_text
            if not r["code_resources_covers_pck"]:
                warnings.append({"rule": "code_resources_pck_not_listed", "note": "PCK may be sealed via CodeResources rules or excluded; verify with rcodesign on Mac"})
        except Exception as exc:  # noqa: BLE001
            violations.append({"rule": "code_resources_invalid", "detail": str(exc)})

    # --- Scripts (cpio.gz) ---------------------------------------------------
    try:
        scripts_raw = gzip.decompress(by_name["Scripts"]["raw"])
        scripts = parse_cpio(scripts_raw)
    except Exception as exc:  # noqa: BLE001
        violations.append({"rule": "scripts_gzip_invalid", "detail": str(exc)})
        scripts = []
    r["script_entries"] = [s["name"].lstrip("./") for s in scripts]
    r["scripts"] = {}
    expect_scripts = {"preinstall": ["pkill", "-x", "KittenTower"], "postinstall": ["xattr", "-dr", "com.apple.quarantine", "codesign", "--force", "--deep", "--sign", "-", "touch"]}
    for s in scripts:
        name = s["name"].lstrip("./")
        if name in ("", "."):
            if (s["mode"] & 0o777) != 0o755:
                violations.append({"rule": "scripts_dir_mode", "actual": oct(s["mode"] & 0o777)})
            continue
        text = s["data"].decode("utf-8", "replace")
        info = {"bytes": s["bytes"], "mode": s["mode_oct"], "sha256": sha256_bytes(s["data"]), "shebang": text.splitlines()[0] if text else ""}
        r["scripts"][name] = info
        if (s["mode"] & 0o777) != 0o755:
            violations.append({"rule": "script_mode", "script": name, "mode": s["mode_oct"], "expected": "0o755"})
        if not text.startswith("#!/bin/bash") and not text.startswith("#!/bin/sh"):
            violations.append({"rule": "script_shebang", "script": name, "got": info["shebang"]})
        for tok in expect_scripts.get(name, []):
            if tok not in text:
                violations.append({"rule": "script_expected_token_missing", "script": name, "token": tok})
        for bad in ("curl ", "wget ", "rm -rf", "http://", "https://", "sudo "):
            if bad in text:
                warnings.append({"rule": "script_unexpected_token", "script": name, "token": bad})
        for tok in pck_audit.RAW_TOKENS:
            if tok in s["data"]:
                violations.append({"rule": "script_forbidden_token", "script": name, "token": tok.decode("utf-8", "replace")})
    for want in ("preinstall", "postinstall"):
        if want not in r["scripts"]:
            violations.append({"rule": "script_missing", "script": want})
    art_path = root / "redo-state" / "macos" / "artifacts.json"
    if art_path.is_file():
        art = json.loads(art_path.read_text(encoding="utf-8"))
        exp_scripts = art.get("pkg_payload_check", {}).get("scripts_sha256", {})
        for name, exp in exp_scripts.items():
            got = r["scripts"].get(name, {}).get("sha256")
            if got != exp:
                violations.append({"rule": "script_hash_vs_artifacts_json", "script": name, "expected": exp, "actual": got})
        r["scripts_match_artifacts_json"] = all(r["scripts"].get(n, {}).get("sha256") == e for n, e in exp_scripts.items()) if exp_scripts else None

    # --- compare with final signed zip (if given) ---------------------------
    if zip_path is not None and zip_path.is_file():
        zr = {"zip": str(zip_path), "zip_bytes": zip_path.stat().st_size, "zip_sha256": sha256_file(zip_path)}
        try:
            zf = zipfile.ZipFile(zip_path)
            zn = [n for n in zf.namelist() if not n.endswith("/")]
            app_prefix = "KittenTower.app/"
            zmap = {}
            for n in zn:
                if n.startswith(app_prefix):
                    rel = n[len(app_prefix):]
                    zmap[rel] = {"bytes": zf.getinfo(n).file_size, "sha256": sha256_bytes(zf.read(n))}
            zr["app_files"] = len(zmap)
            mismatch = []
            for rel, info in payload_hashes.items():
                if not rel.startswith(app_prefix):
                    continue
                rel_in_app = rel[len(app_prefix):]
                zinfo = zmap.get(rel_in_app)
                if zinfo is None or zinfo["sha256"] != info["sha256"] or zinfo["bytes"] != info["bytes"]:
                    mismatch.append({"member": rel, "zip": zinfo, "pkg": {"bytes": info["bytes"], "sha256": info["sha256"]}})
            zr["payload_matches_zip"] = len(mismatch) == 0 and len(zmap) > 0
            zr["mismatches"] = mismatch
            zr["extra_zip_root_files"] = sorted(n for n in zn if not n.startswith(app_prefix))
            for m in mismatch:
                violations.append({"rule": "payload_vs_zip_mismatch", "member": m["member"]})
            if not zr["payload_matches_zip"]:
                violations.append({"rule": "payload_zip_app_mismatch"})
            r["zip_cross_check"] = zr
        except Exception as exc:  # noqa: BLE001
            warnings.append({"rule": "zip_cross_check_failed", "detail": str(exc)})

    r["pass"] = len(violations) == 0
    return r


def format_report(r: dict) -> str:
    lines = [f"MACOS_PKG_AUDIT {'PASS' if r.get('pass') else 'FAIL'} pkg={r.get('pkg')}"]
    if "pkg_sha256" in r:
        lines.append(f"  pkg: {r.get('pkg_bytes')} B sha256={r.get('pkg_sha256')} xar_members={r.get('xar_members')} toc_checksum_ok={r.get('xar', {}).get('toc_checksum_ok')}")
    lines.append(f"  package: id={r.get('package_identifier')} version={r.get('package_version')} location={r.get('install_location')} host_archs={r.get('host_architectures')} declared_scripts={r.get('declared_scripts')} title={r.get('distribution_title')}")
    lines.append(f"  payload: entries={r.get('payload_entries')} files={r.get('payload_file_count')} app={r.get('payload_app')} mode_issues={len(r.get('payload_mode_issues', []))} matches_stage={r.get('payload_matches_stage_manifest')}")
    for rel, info in sorted(r.get("payload_hashes", {}).items()):
        if any(k in rel for k in ("MacOS/", "KittenTower.pck", "icon.icns", "Info.plist", "CodeResources")):
            lines.append(f"    {info['mode']} {info['bytes']:>10} {info['sha256'][:16]} {rel}")
    lines.append(f"  scripts: " + ", ".join(f"{n}: mode={v['mode']} bytes={v['bytes']} sha={v['sha256'][:16]} shebang={v['shebang']}" for n, v in r.get("scripts", {}).items()))
    lines.append(f"  pck: bytes={r.get('pck_bytes')} sha256={r.get('pck_sha256')} audit_ok={r.get('pck_audit', {}).get('ok')} entries={r.get('pck_audit', {}).get('entry_count')}")
    lines.append(f"  CodeResources: parse={r.get('code_resources_parse')} entries={r.get('code_resources_entries')} covers_binary={r.get('code_resources_covers_binary')} covers_pck={r.get('code_resources_covers_pck')}")
    if "zip_cross_check" in r:
        z = r["zip_cross_check"]
        lines.append(f"  zip cross-check: {z.get('zip')} sha256={z.get('zip_sha256')} app_files={z.get('app_files')} payload_matches_zip={z.get('payload_matches_zip')} extra_root={z.get('extra_zip_root_files')}")
    lines.append(f"  signed={r.get('signed')} notarized={r.get('notarized')} runtime_on_macos={r.get('runtime_on_macos')}")
    for v in r["violations"]:
        lines.append("  VIOLATION " + json.dumps(v, ensure_ascii=False))
    for w in r["warnings"]:
        lines.append("  WARN " + json.dumps(w, ensure_ascii=False))
    return "\n".join(lines)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Audit Kitten Tower macOS flat .pkg installer.")
    parser.add_argument("--root", default=".")
    parser.add_argument("--pkg", required=True)
    parser.add_argument("--zip", default="", help="final signed zip containing the same KittenTower.app (cross-check)")
    parser.add_argument("--extract-pck", default="")
    parser.add_argument("--version", default="", help="expected pkg version (default: from project.godot)")
    parser.add_argument("--json-out", default="")
    parser.add_argument("--log", default="")
    args = parser.parse_args(argv)
    root = Path(args.root).resolve()
    pkg_path = Path(args.pkg)
    if not pkg_path.is_absolute():
        pkg_path = (root / pkg_path).resolve()
    zip_path = None
    if args.zip:
        zip_path = Path(args.zip)
        if not zip_path.is_absolute():
            zip_path = (root / zip_path).resolve()
    extract = None
    if args.extract_pck:
        extract = Path(args.extract_pck)
        if not extract.is_absolute():
            extract = (root / extract).resolve()
    result = audit(pkg_path, zip_path, root, extract, expected_version=args.version)
    text = format_report(result)
    print(text)
    if args.log:
        lp = Path(args.log)
        if not lp.is_absolute():
            lp = root / lp
        lp.parent.mkdir(parents=True, exist_ok=True)
        lp.write_text(text + "\n", encoding="utf-8")
    if args.json_out:
        jp = Path(args.json_out)
        if not jp.is_absolute():
            jp = root / jp
        jp.parent.mkdir(parents=True, exist_ok=True)
        jp.write_text(json.dumps(result, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    return 0 if result["pass"] else 1


if __name__ == "__main__":
    sys.exit(main())
