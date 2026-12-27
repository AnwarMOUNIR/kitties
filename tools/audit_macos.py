#!/usr/bin/env python3
"""Kitten Tower macOS universal build audit (structural + PCK + provenance).

Audits the Godot-exported macOS zip produced by tools/export_macos.ps1 (and any
re-signed/re-zipped macOS bundle produced by the lead):

  * zip integrity + SHA-256 + member list / executable permissions preserved
  * single `<Name>.app` bundle with Info.plist, PkgInfo, PrivacyInfo.xcprivacy,
    Contents/MacOS/<exe>, Contents/Resources/<pck>, Contents/Resources/icon.icns
  * Info.plist contract: bundle id com.kittentower.game, 1.0.0 version,
    CFBundleExecutable matches the Mach-O, CFBundleIconFile, min macOS versions
  * Universal 2 Mach-O: FAT header with both x86_64 (0x01000007) and arm64
    (0x0100000c) slices, each a valid 64-bit Mach-O, executable bit 0755
  * custom icon: bundle icon.icns matches assets/icons/icon.icns (when present)
  * PCK content audit via audit_pck.py (client profile + owner cat body/skins
    required): no reference/legacy/tests/tools/redo-state/server/secret leaks,
    root only project.binary, 14 skins + approved body present
  * owner override provenance: assets/cats/kitten_body.glb SHA-256 equals the
    legacy _legacy/pre-redo-*/assets/kitten.glb source
  * raw token scan of non-PCK zip members

Honest limits: the app is unsigned at Godot export (lead signs externally);
this help cannot execute the app on macOS — runtime on a Mac is UNVERIFIED
until a Mac user/friend runs it. Signed/final artifacts are checked
structurally only (signature verification belongs to the signing tool/rcodesign).

Usage:
  python tools/audit_macos.py --root . --zip dist/macos/KittenTower.zip \
      --json-out redo-state/coop/mac-audit.json --log redo-state/coop/mac-audit.log
Exit 0 only when all checks pass.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import plistlib
import re
import struct
import sys
import zipfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import audit_pck as pck_audit  # noqa: E402

CPU_X86_64 = 0x01000007
CPU_ARM64 = 0x0100000C
FAT_MAGIC = 0xCafebabe
FAT_MAGIC_64 = 0xCafebabf
MH_MAGIC_64 = 0xFEEDFACF
EXPECTED_BUNDLE_ID = "com.kittentower.game"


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
    h = hashlib.sha256()
    with path.open("rb") as fh:
        for block in iter(lambda: fh.read(1 << 20), b""):
            h.update(block)
    return h.hexdigest()


def parse_fat(data: bytes) -> tuple[list[dict], list[str]]:
    """Returns (slices, errors). Validates FAT + each 64-bit Mach-O slice."""
    slices: list[dict] = []
    errors: list[str] = []
    if len(data) < 8:
        return slices, ["file too small for Mach-O"]
    magic = struct.unpack(">I", data[:4])[0]
    if magic not in (FAT_MAGIC, FAT_MAGIC_64):
        return slices, [f"not a universal FAT binary (magic 0x{magic:08x})"]
    nfat = struct.unpack(">I", data[4:8])[0]
    if nfat > 8:
        return slices, [f"implausible FAT slice count {nfat}"]
    for k in range(nfat):
        if magic == FAT_MAGIC:
            if len(data) < 8 + (k + 1) * 20:
                return slices, ["truncated FAT header"]
            cpu, sub, off, size, align = struct.unpack(">iiIII", data[8 + k * 20: 8 + (k + 1) * 20])
        else:
            if len(data) < 8 + (k + 1) * 32:
                return slices, ["truncated FAT64 header"]
            cpu, sub, off, size, align, res = struct.unpack(">iiQQII", data[8 + k * 32: 8 + (k + 1) * 32])
        arch = {CPU_X86_64: "x86_64", CPU_ARM64: "arm64"}.get(cpu, f"cpu_0x{cpu & 0xFFFFFFFF:08x}")
        entry = {"cpu_hex": f"0x{cpu & 0xFFFFFFFF:08x}", "arch": arch, "offset": off, "size": size}
        if off + size > len(data) or size < 1_000_000:
            errors.append(f"slice {arch} out of bounds/too small (off={off}, size={size})")
        elif struct.unpack("<I", data[off:off + 4])[0] != MH_MAGIC_64:
            errors.append(f"slice {arch} is not a 64-bit Mach-O (magic {data[off:off + 4].hex()})")
        slices.append(entry)
    return slices, errors


def audit(zip_path: Path, root: Path, extract_pck: Path | None = None, expected_version: str = "") -> dict:
    expected_ver = expected_version or detect_project_version(root)
    violations: list[dict] = []
    warnings: list[dict] = []
    result: dict = {
        "zip": str(zip_path),
        "pass": False,
        "violations": violations,
        "warnings": warnings,
        "runtime_on_macos": "unverified_no_mac_host",
        "codesign": "unsigned_at_godot_export_lead_signs_externally",
    }
    if not zip_path.is_file():
        violations.append({"rule": "zip_missing", "path": str(zip_path)})
        return result
    raw = zip_path.read_bytes()
    result["zip_bytes"] = len(raw)
    result["zip_sha256"] = sha256_bytes(raw)
    try:
        zf = zipfile.ZipFile(zip_path)
    except zipfile.BadZipFile as exc:
        violations.append({"rule": "zip_bad", "detail": str(exc)})
        return result
    names = [n for n in zf.namelist() if not n.endswith("/")]
    result["member_count"] = len(names)

    apps = sorted({n.split("/", 1)[0] for n in names if n.split("/", 1)[0].endswith(".app")})
    if len(apps) != 1:
        violations.append({"rule": "bundle_count", "found": apps, "expected": 1})
        return result
    app = apps[0]
    result["bundle_name"] = app
    result["bundle_base"] = app[:-4]
    prefix = app + "/"
    # Signature state is structural only (rcodesign verification is lead/Mac-side):
    # the lead re-signs the Godot-exported bundle ad-hoc after export, which adds
    # Contents/_CodeSignature/CodeResources. Godot's raw export has no such member.
    code_resources = prefix + "Contents/_CodeSignature/CodeResources"
    has_code_resources = code_resources in names
    result["code_resources_present"] = has_code_resources
    if has_code_resources:
        result["codesign"] = "ad-hoc_signed_externally (CodeResources present; rcodesign verify is lead/Mac-side; structural only)"
        try:
            cr = plistlib.loads(zf.read(code_resources))
            ff = cr.get("files2", cr.get("files", {}))
            result["code_resources_entries"] = len(ff)
            result["code_resources_parse"] = True
        except Exception as exc:  # noqa: BLE001
            violations.append({"rule": "code_resources_invalid", "detail": str(exc)})

    def member(rel: str) -> str | None:
        return prefix + rel if (prefix + rel) in names else None

    plist_name = member("Contents/Info.plist")
    if not plist_name:
        violations.append({"rule": "info_plist_missing"})
        return result
    try:
        plist = plistlib.loads(zf.read(plist_name))
    except Exception as exc:  # noqa: BLE001
        violations.append({"rule": "info_plist_invalid", "detail": str(exc)})
        return result

    exe_name = str(plist.get("CFBundleExecutable", ""))
    result["executable"] = exe_name
    exe_path = member(f"Contents/MacOS/{exe_name}") if exe_name else None
    if not exe_path:
        violations.append({"rule": "executable_missing", "expected": f"Contents/MacOS/{exe_name or '?'}", "members": names})
        return result
    exe_info = zf.getinfo(exe_path)
    exe_mode = (exe_info.external_attr >> 16) & 0o777
    result["executable_mode"] = oct(exe_mode)
    if (exe_mode & 0o111) != 0o111:
        violations.append({"rule": "executable_bit_not_preserved_in_zip", "mode": oct(exe_mode), "path": exe_path})
    exe_data = zf.read(exe_path)
    result["executable_bytes"] = len(exe_data)
    result["executable_sha256"] = sha256_bytes(exe_data)
    slices, fat_errors = parse_fat(exe_data)
    result["macho_slices"] = slices
    for err in fat_errors:
        violations.append({"rule": "macho_invalid", "detail": err})
    archs = {s["arch"] for s in slices}
    if not {"x86_64", "arm64"}.issubset(archs):
        violations.append({"rule": "universal_slices_missing", "found": sorted(archs), "expected": ["arm64", "x86_64"]})

    pck_names = [n for n in names if n.startswith(prefix + "Contents/Resources/") and n.endswith(".pck")]
    if len(pck_names) != 1:
        violations.append({"rule": "pck_count", "found": pck_names, "expected": 1})
    else:
        pck_name = pck_names[0]
        pck_data = zf.read(pck_name)
        result["pck_member"] = pck_name
        result["pck_bytes"] = len(pck_data)
        result["pck_sha256"] = sha256_bytes(pck_data)
        if not pck_data.startswith(b"GDPC"):
            violations.append({"rule": "pck_magic", "detail": "PCK does not start with GDPC"})
        target = extract_pck or (zip_path.parent / (zip_path.stem + "-audit.pck"))
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(pck_data)
        result["pck_extracted"] = str(target)
        ref_index = pck_audit.build_reference_index(root)
        pck_report = pck_audit.audit_pck(
            target, "client", root, ref_index,
            require_owner_cat_assets=True, require_owner_skins=True,
        )
        result["pck_audit"] = pck_report
        for v in pck_report["violations"]:
            violations.append({"rule": "pck:" + v.get("rule", "?"), **{k: val for k, val in v.items() if k != "rule"}})
        for w in pck_report["warnings"]:
            warnings.append({"rule": "pck:" + w.get("rule", "?"), **{k: val for k, val in w.items() if k != "rule"}})

    # Info.plist contract
    checks = [
        ("CFBundleIdentifier", EXPECTED_BUNDLE_ID),
        ("CFBundleShortVersionString", expected_ver),
        ("CFBundleVersion", expected_ver),
    ]
    for key, expected in checks:
        if str(plist.get(key, "")) != expected:
            violations.append({"rule": "plist_field", "field": key, "expected": expected, "actual": plist.get(key)})
    result["bundle_identifier"] = plist.get("CFBundleIdentifier")
    result["short_version"] = plist.get("CFBundleShortVersionString")
    result["bundle_version"] = plist.get("CFBundleVersion")
    result["bundle_display_name"] = plist.get("CFBundleDisplayName")
    result["app_category"] = plist.get("LSApplicationCategoryType")
    result["min_macos"] = plist.get("LSMinimumSystemVersionByArchitecture")
    if plist.get("CFBundleIconFile") and not member(f"Contents/Resources/{plist.get('CFBundleIconFile')}"):
        violations.append({"rule": "icon_missing", "icon": plist.get("CFBundleIconFile")})
    for required in ("Contents/PkgInfo", "Contents/Resources/PrivacyInfo.xcprivacy"):
        if not member(required):
            warnings.append({"rule": "bundle_member_missing", "member": required})

    # custom icon check
    icon_entry = member("Contents/Resources/icon.icns")
    src_icon = root / "assets" / "icons" / "icon.icns"
    if icon_entry:
        icon_data = zf.read(icon_entry)
        result["bundle_icon_bytes"] = len(icon_data)
        result["bundle_icon_sha256"] = sha256_bytes(icon_data)
        if icon_data[:4] != b"icns":
            violations.append({"rule": "icon_not_icns", "magic": icon_data[:4].hex()})
        if src_icon.is_file():
            result["source_icon_sha256"] = sha256_file(src_icon)
            result["icon_matches_source"] = result["bundle_icon_sha256"] == result["source_icon_sha256"]
            if not result["icon_matches_source"]:
                violations.append({"rule": "icon_not_custom", "detail": "bundle icon.icns differs from assets/icons/icon.icns (template default icon?)"})
        else:
            warnings.append({"rule": "source_icon_missing", "path": str(src_icon)})
    else:
        violations.append({"rule": "bundle_icon_missing"})

    # owner-override provenance (source tree, not PCK)
    body = root / "assets" / "cats" / "kitten_body.glb"
    legacy = sorted((root / "_legacy").glob("pre-redo-*/assets/kitten.glb")) if (root / "_legacy").is_dir() else []
    if body.is_file():
        body_hash = sha256_file(body)
        result["kitten_body_sha256"] = body_hash
        if legacy:
            legacy_hash = sha256_file(legacy[-1])
            result["legacy_kitten_glb_sha256"] = legacy_hash
            result["kitten_body_matches_legacy"] = body_hash == legacy_hash
            if body_hash != legacy_hash:
                violations.append({"rule": "owner_body_hash_mismatch", "body": body_hash, "legacy": legacy_hash})
        else:
            warnings.append({"rule": "legacy_source_missing"})
    else:
        violations.append({"rule": "kitten_body_missing"})

    # raw token scan on non-PCK zip members
    for n in names:
        if n.endswith(".pck"):
            continue
        data = zf.read(n)
        if len(data) > 40 * 1024 * 1024:
            continue
        for tok in pck_audit.RAW_TOKENS:
            idx = data.find(tok)
            if idx >= 0:
                violations.append({"rule": "zip_forbidden_raw_token", "member": n, "token": tok.decode("utf-8", "replace"), "offset": idx})

    result["pass"] = len(violations) == 0
    return result


def format_report(r: dict) -> str:
    lines = [f"MACOS_AUDIT {'PASS' if r.get('pass') else 'FAIL'} zip={r.get('zip')}"]
    if "zip_sha256" in r:
        lines.append(f"  zip: {r.get('zip_bytes')} B sha256={r.get('zip_sha256')}")
    if "bundle_name" in r:
        lines.append(f"  bundle={r.get('bundle_name')} exec={r.get('executable')} mode={r.get('executable_mode')} bytes={r.get('executable_bytes')}")
        lines.append(f"  macho_slices={[(s['arch'], s['size']) for s in r.get('macho_slices', [])]}")
    if "pck_sha256" in r:
        lines.append(f"  pck={r.get('pck_member')} bytes={r.get('pck_bytes')} sha256={r.get('pck_sha256')}")
    if "pck_audit" in r:
        pa = r["pck_audit"]
        lines.append(f"  pck_audit: ok={pa.get('ok')} entries={pa.get('entry_count')} ext={pa.get('ext_counts')}")
        lines.append(f"  pck_top={pa.get('top_counts')}")
    lines.append(f"  bundle_id={r.get('bundle_identifier')} version={r.get('short_version')}/{r.get('bundle_version')} icon_bytes={r.get('bundle_icon_bytes')} icon_matches_source={r.get('icon_matches_source')}")
    lines.append(f"  min_macos={r.get('min_macos')} owner_body_sha256={str(r.get('kitten_body_sha256', ''))[:16]}... matches_legacy={r.get('kitten_body_matches_legacy')}")
    lines.append(f"  runtime_on_macos={r.get('runtime_on_macos')} codesign={r.get('codesign')}")
    for v in r["violations"]:
        lines.append("  VIOLATION " + json.dumps(v, ensure_ascii=False))
    for w in r["warnings"]:
        lines.append("  WARN " + json.dumps(w, ensure_ascii=False))
    return "\n".join(lines)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Audit Kitten Tower macOS universal build.")
    parser.add_argument("--root", default=".")
    parser.add_argument("--zip", required=True, help="macOS export zip (or zip containing the .app)")
    parser.add_argument("--extract-pck", default="", help="write extracted PCK here for standalone audit")
    parser.add_argument("--version", default="", help="expected bundle version (default: from project.godot)")
    parser.add_argument("--json-out", default="")
    parser.add_argument("--log", default="")
    args = parser.parse_args(argv)
    root = Path(args.root).resolve()
    zip_path = Path(args.zip)
    if not zip_path.is_absolute():
        zip_path = (root / zip_path).resolve()
    extract = Path(args.extract_pck) if args.extract_pck else None
    if extract is not None and not extract.is_absolute():
        extract = (root / extract).resolve()
    result = audit(zip_path, root, extract, expected_version=args.version)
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
