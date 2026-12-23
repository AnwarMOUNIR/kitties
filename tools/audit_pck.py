#!/usr/bin/env python3
"""Kitten Tower PCK content, exclusion and reference-leak audit.

Parses Godot 4.7.2 PCK files directly (pack format v4 directory at end, v2/v3
fallback) so the audit inspects the *actual packed bytes*, not the source tree.

Checks:
  * forbidden directory prefixes / file names / extensions (reference media,
    source assets, tests, tools, docs, secrets, packaging files)
  * for the client profile: no authoritative server code, no tests/tools
  * reference-hash bleed: no PCK entry may match (MD5/SHA-256 + size) a file
    from `inspirations/`, `redo-kit/reference/` or the reference boards
  * raw-byte token scan on the whole PCK for reference paths, local user
    paths, staging tickets/issuers and private-key markers
  * PCK integrity (directory entry MD5 vs actual bytes)
  * owner override (2026-12-16): with `--require-owner-cat-assets` /
    `--require-owner-skins`, client PCKs must positively contain the
    owner-approved legacy cat body (`assets/cats/kitten_body.glb*` + its
    imported `.scn` under `.godot/imported/`) and per-cat skin textures under
    `assets/skins/` (plus matching imports); `_legacy/` itself stays forbidden.

This cannot prove that no reference image was re-encoded into an original
asset; it proves that no reference file, path, hash or secret string is packed
verbatim. Re-encoded reference use remains a human provenance review item.

Usage:
  python tools/audit_pck.py --root . --profile client \
      --pck dist/windows/KittenTower.pck --json-out redo-state/coop/pck-audit.json \
      --log redo-state/coop/pck-audit.log
  python tools/audit_pck.py --root . --profile server --pck dist/linux-server/KittenTowerServer.pck

Exit code 0 only when every audited PCK passes.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import struct
import sys
from pathlib import Path

MAGIC = b"GDPC"

# --- rule tables -------------------------------------------------------------

CLIENT_FORBIDDEN_PREFIXES = [
    "inspirations/", "redo-kit/", "_legacy/", "redo-state/", "assets_src/",
    "tests/", "tools/", "docs/", "server/", "dist/", "builds/", "test-results/",
    "userdata/", "logs/", "tmp/", ".git/", ".claude/", ".agents/",
]
SERVER_FORBIDDEN_PREFIXES = [
    "inspirations/", "redo-kit/", "_legacy/", "redo-state/", "assets_src/",
    "tests/", "tools/", "docs/", "dist/", "builds/", "test-results/",
    "userdata/", "logs/", "tmp/", ".git/", ".claude/", ".agents/",
]

FORBIDDEN_SUBSTRINGS = [
    "inspirations", "redo-kit", "_legacy", "redo-state", "assets_src",
    "test-results", "contact_sheet", "reference_frames", "reference_media",
    "/reference/", "clip01", "clip02", "clip03", "clip04", "yt1_", "yt2_",
    "youtube", "instagram",
]

FORBIDDEN_EXTENSIONS = {
    ".blend", ".ptex", ".nsi", ".ps1", ".py", ".pyc", ".sh", ".bat", ".cmd",
    ".log", ".tmp", ".pem", ".key", ".p12", ".pfx", ".env", ".md",
    ".mp4", ".mov", ".webm", ".mkv", ".avi", ".wmv", ".m4v",
}

FORBIDDEN_BASENAMES = {
    "project.godot", "readme.md", "release_notes.md", "agents.md", "claude.md",
    "codex.md", "redo_prompt.txt", "third_party_notices.txt", "project_spec.md",
    "progress.md", "handoff.md", "export_credentials.cfg", "steam_appid.txt",
    "steam_appid.txt", ".env", "secrets.json", "credentials.json",
}

# Legitimate root-level packed entries (client + server). Everything else at the
# PCK root is a stray capture/report/source file that should have been excluded.
ALLOWED_ROOT_ENTRIES = {
    "project.binary",
    "default_bus_layout.tres",
    "icon.svg",
    "icon.png",
}

# Owner override (2026-12-16): the shared 3D cat body is the preserved pre-redo
# Meshy GLB (assets/cats/kitten_body.glb, unchanged) and cats vary by 2D skins
# under assets/skins/. Client builds must positively contain the imported body
# (import sidecars + .godot/imported/kitten_body.glb-* .scn) and the skins;
# `_legacy/` itself must stay out (forbidden prefix/substring/raw tokens above).
OWNER_CAT_BODY_PREFIX = "assets/cats/kitten_body.glb"
OWNER_CAT_IMPORT_PREFIX = ".godot/imported/kitten_body.glb-"
OWNER_SKINS_PREFIX = "assets/skins/"

SENSITIVE_NAME_FRAGMENTS = ["secret", "credential", "private_key", "id_rsa", "id_ed25519"]

RAW_TOKENS = [
    b"inspirations/", b"redo-kit/", b"_legacy/", b"redo-state/", b"assets_src/",
    b"test-results/", b"KITTEN_STAGING_TICKET", b"KITTEN_STAGING_MODE",
    b"export_credentials.cfg", b"steam_appid.txt", b"BEGIN PRIVATE KEY",
    b"C:\\Users\\Anwar", b"C:/Users/Anwar", b"youtube.com", b"instagram.com",
    b"clip01_", b"clip02_", b"clip03_", b"clip04_", b"yt1_", b"yt2_",
    b"reference_board", b"redo_audit.py",
]

REFERENCE_DIRS = [
    "inspirations",
    "redo-kit/reference",
    "redo-kit/skill/kitten-reels-redo/references/boards",
]

EXCLUDED_FROM_REFERENCE_HASHES = {".gdignore"}


def sha256_file(path: Path, chunk: int = 1 << 20) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        while True:
            block = handle.read(chunk)
            if not block:
                break
            digest.update(block)
    return digest.hexdigest()


def md5_bytes(data: bytes) -> str:
    return hashlib.md5(data).hexdigest()


# --- PCK parsing -------------------------------------------------------------

class PckError(Exception):
    pass


def parse_pck(path: Path) -> dict:
    """Parse a Godot PCK file. Returns header + entries with byte slices."""
    file_bytes = path.read_bytes()
    if len(file_bytes) < 32 or file_bytes[:4] != MAGIC:
        raise PckError(f"{path}: not a Godot PCK (magic {file_bytes[:4]!r})")
    pack_version = struct.unpack_from("<I", file_bytes, 4)[0]
    ver_major, ver_minor, ver_patch = struct.unpack_from("<III", file_bytes, 8)
    flags = struct.unpack_from("<I", file_bytes, 20)[0]
    file_base = struct.unpack_from("<Q", file_bytes, 24)[0]
    header = {
        "path": str(path),
        "size_bytes": len(file_bytes),
        "pack_version": pack_version,
        "engine_version": f"{ver_major}.{ver_minor}.{ver_patch}",
        "flags": flags,
        "file_base": file_base,
    }
    entries = []
    if pack_version >= 4:
        # v4: uint64 directory offset at header+32; uint32 count at dir offset;
        # entry offsets are relative to file_base when flags & 2.
        if len(file_bytes) < 44:
            raise PckError(f"{path}: truncated v4 header")
        dir_offset = struct.unpack_from("<Q", file_bytes, 32)[0]
        if dir_offset + 4 > len(file_bytes):
            raise PckError(f"{path}: directory offset {dir_offset} outside file ({len(file_bytes)})")
        count = struct.unpack_from("<I", file_bytes, dir_offset)[0]
        pos = dir_offset + 4
        relative = bool(flags & 2)
        for index in range(count):
            if pos + 4 > len(file_bytes):
                raise PckError(f"{path}: truncated entry {index} path length")
            path_len = struct.unpack_from("<I", file_bytes, pos)[0]
            pos += 4
            if path_len > 4096 or pos + path_len + 36 > len(file_bytes):
                raise PckError(f"{path}: invalid path length {path_len} at entry {index}")
            raw_path = file_bytes[pos:pos + path_len]
            pos += path_len
            entry_path = raw_path.split(b"\x00", 1)[0].decode("utf-8", "replace")
            offset, size = struct.unpack_from("<QQ", file_bytes, pos)
            pos += 16
            stored_md5 = file_bytes[pos:pos + 16].hex()
            pos += 16
            entry_flags = struct.unpack_from("<I", file_bytes, pos)[0]
            pos += 4
            if offset < 0 or size < 0:
                raise PckError(f"{path}: bad offset/size for {entry_path}")
            abs_offset = (file_base + offset) if relative else offset
            if abs_offset + size > len(file_bytes):
                raise PckError(f"{path}: entry {entry_path} out of bounds ({abs_offset}+{size}>{len(file_bytes)})")
            entries.append({
                "path": entry_path,
                "abs_offset": abs_offset,
                "size": size,
                "stored_md5": stored_md5,
                "flags": entry_flags,
            })
        header["dir_offset"] = dir_offset
        header["dir_end"] = pos
    else:
        # Legacy v2/v3 layout: directory follows the 48-byte header; offsets
        # may be relative to file_base when flags & 2.
        count = struct.unpack_from("<I", file_bytes, 48)[0]
        pos = 52
        relative = bool(flags & 2)
        for index in range(count):
            path_len = struct.unpack_from("<I", file_bytes, pos)[0]
            pos += 4
            entry_path = file_bytes[pos:pos + path_len].split(b"\x00", 1)[0].decode("utf-8", "replace")
            pos += path_len
            offset, size = struct.unpack_from("<QQ", file_bytes, pos)
            pos += 16
            stored_md5 = file_bytes[pos:pos + 16].hex()
            pos += 16
            entry_flags = struct.unpack_from("<I", file_bytes, pos)[0]
            pos += 4
            abs_offset = (file_base + offset) if relative else offset
            entries.append({
                "path": entry_path,
                "abs_offset": abs_offset,
                "size": size,
                "stored_md5": stored_md5,
                "flags": entry_flags,
            })
        header["dir_offset"] = 48
        header["dir_end"] = pos
    header["entries"] = entries
    return {"header": header, "data": file_bytes}


# --- reference index ---------------------------------------------------------

def build_reference_index(root: Path) -> dict:
    """Indexes reference media by MD5 (for PCK entry md5s) and SHA-256."""
    md5_index: dict[str, str] = {}
    sha_index: dict[str, str] = {}
    file_count = 0
    total_bytes = 0
    roots_used = []
    for rel in REFERENCE_DIRS:
        directory = root / rel
        if not directory.is_dir():
            continue
        roots_used.append(rel)
        for path in sorted(directory.rglob("*")):
            if not path.is_file() or path.name in EXCLUDED_FROM_REFERENCE_HASHES:
                continue
            size = path.stat().st_size
            if size < 256:
                continue
            md5 = hashlib.md5()
            sha = hashlib.sha256()
            with path.open("rb") as handle:
                while True:
                    block = handle.read(1 << 20)
                    if not block:
                        break
                    md5.update(block)
                    sha.update(block)
            md5_index[md5.hexdigest()] = str(path.relative_to(root)).replace("\\", "/")
            sha_index[sha.hexdigest()] = str(path.relative_to(root)).replace("\\", "/")
            file_count += 1
            total_bytes += size
    return {
        "md5": md5_index,
        "sha256": sha_index,
        "file_count": file_count,
        "total_bytes": total_bytes,
        "roots": roots_used,
    }


# --- audit -------------------------------------------------------------------

def audit_pck(
    path: Path,
    profile: str,
    root: Path,
    reference_index: dict | None = None,
    require_owner_cat_assets: bool = False,
    require_owner_skins: bool = False,
) -> dict:
    violations: list[dict] = []
    warnings: list[dict] = []
    result = {
        "pck": str(path),
        "profile": profile,
        "ok": True,
        "violations": violations,
        "warnings": warnings,
    }
    if not path.is_file():
        violations.append({"rule": "pck_missing", "detail": str(path)})
        result["ok"] = False
        return result
    try:
        parsed = parse_pck(path)
    except PckError as exc:
        violations.append({"rule": "pck_parse", "detail": str(exc)})
        result["ok"] = False
        return result
    header = parsed["header"]
    data: bytes = parsed["data"]
    entries = header["entries"]
    forbidden_prefixes = CLIENT_FORBIDDEN_PREFIXES if profile == "client" else SERVER_FORBIDDEN_PREFIXES
    if profile not in ("client", "server"):
        raise ValueError(f"unknown profile {profile!r}")

    seen_paths: set[str] = set()
    ext_counts: dict[str, int] = {}
    top_counts: dict[str, int] = {}
    entry_bytes_total = 0
    md5_mismatch = 0
    md5_checked = 0

    for entry in entries:
        entry_path = entry["path"].replace("\\", "/")
        lower = entry_path.lower()
        normalized = lower.lstrip("./")
        entry_bytes_total += entry["size"]
        if entry_path in seen_paths:
            violations.append({"rule": "duplicate_entry", "path": entry_path})
        seen_paths.add(entry_path)

        # forbidden prefixes (directory roots)
        for prefix in forbidden_prefixes:
            if normalized.startswith(prefix.lower()):
                violations.append({"rule": "forbidden_prefix", "path": entry_path, "match": prefix})
                break
        # forbidden substrings in path
        for needle in FORBIDDEN_SUBSTRINGS:
            if needle.lower() in lower:
                violations.append({"rule": "forbidden_substring", "path": entry_path, "match": needle})
                break
        # forbidden basename / suffix rules
        basename = normalized.rsplit("/", 1)[-1]
        if basename in FORBIDDEN_BASENAMES:
            violations.append({"rule": "forbidden_basename", "path": entry_path, "match": basename})
        for fragment in SENSITIVE_NAME_FRAGMENTS:
            if fragment in basename:
                violations.append({"rule": "sensitive_basename", "path": entry_path, "match": fragment})
        suffix = "." + basename.rsplit(".", 1)[-1] if "." in basename else ""
        if suffix in FORBIDDEN_EXTENSIONS:
            violations.append({"rule": "forbidden_extension", "path": entry_path, "match": suffix})
        if any(part in (".git", ".claude", ".agents") for part in normalized.split("/")[:-1]):
            violations.append({"rule": "forbidden_meta_dir", "path": entry_path})

        # PCK directory-mD5 integrity
        raw = data[entry["abs_offset"]: entry["abs_offset"] + entry["size"]]
        actual_md5 = md5_bytes(raw)
        md5_checked += 1
        stored = entry["stored_md5"]
        if stored and stored != "0" * 32 and stored != actual_md5:
            md5_mismatch += 1
            violations.append({"rule": "pck_md5_mismatch", "path": entry_path, "stored": stored, "actual": actual_md5})
        entry["actual_md5"] = actual_md5
        entry["actual_sha256"] = hashlib.sha256(raw).hexdigest()

        # reference hash bleed
        if reference_index:
            ref_md5 = reference_index["md5"].get(entry["actual_md5"])
            ref_sha = reference_index["sha256"].get(entry["actual_sha256"])
            if ref_md5 or ref_sha:
                violations.append({
                    "rule": "reference_hash_bleed",
                    "path": entry_path,
                    "matches": ref_md5 or ref_sha,
                })

        ext = suffix or "(none)"
        ext_counts[ext] = ext_counts.get(ext, 0) + 1
        top = normalized.split("/", 1)[0] if "/" in normalized else "(root)"
        top_counts[top] = top_counts.get(top, 0) + 1

    # raw token scan over the whole PCK (headers + entry data)
    raw_hits = []
    for token in RAW_TOKENS:
        index = data.find(token)
        if index >= 0:
            context = data[max(0, index - 24): index + len(token) + 24]
            raw_hits.append({"token": token.decode("utf-8", "replace"), "offset": index, "context": context.decode("utf-8", "replace")})
            violations.append({"rule": "forbidden_raw_token", "token": token.decode("utf-8", "replace"), "offset": index})

    # sanity expectations
    if not entries:
        violations.append({"rule": "empty_pck", "detail": "no entries"})
    entry_paths = {e["path"].replace("\\", "/") for e in entries}
    if "project.binary" not in entry_paths:
        violations.append({"rule": "missing_project_binary"})
    for root_entry in sorted(p for p in entry_paths if "/" not in p):
        if root_entry not in ALLOWED_ROOT_ENTRIES:
            violations.append({"rule": "unexpected_root_entry", "path": root_entry})
    if profile == "client" and "server/" in entry_paths:
        violations.append({"rule": "server_entry_in_client"})
    if profile == "server":
        if not any(p.startswith("server/") for p in entry_paths):
            violations.append({"rule": "server_code_missing"})
        if "project.binary" not in entry_paths:
            warnings.append({"rule": "server_project_binary_missing"})

    # report-only observations
    for path_item in sorted(entry_paths):
        top = path_item.split("/", 1)[0] if "/" in path_item else "(root)"
        if profile == "client" and top not in (".godot", "project.binary", "assets", "audio", "content", "core", "game", "ui", "(root)"):
            warnings.append({"rule": "unexpected_client_top_dir", "path": path_item, "top": top})
            break
    if "res://server/" in data.decode("latin-1", "ignore") and profile == "client":
        warnings.append({"rule": "client_mentions_server_path", "note": "feature-gated boot hook string only; server/ entries are absent"})

    # owner override: cat body + skins must be packed in client builds
    owner_assets = {
        "required_in_client_pck": {"cat_body": bool(require_owner_cat_assets and profile == "client"), "skins": bool(require_owner_skins and profile == "client")},
        "body_entries": [],
        "imported_body_entries": [],
        "skin_entries": [],
        "imported_skin_entries": [],
        "skins_non_sidecar_count": 0,
    }
    if profile == "client":
        body_entries = sorted(p for p in entry_paths if p.startswith(OWNER_CAT_BODY_PREFIX))
        imported_body = sorted(p for p in entry_paths if p.startswith(OWNER_CAT_IMPORT_PREFIX))
        skin_entries = sorted(p for p in entry_paths if p.startswith(OWNER_SKINS_PREFIX))
        imported_skin = []
        for skin in skin_entries:
            stem = skin[: -len(".import")] if skin.endswith(".import") else skin
            base = stem.rsplit("/", 1)[-1]
            for p in entry_paths:
                if p.startswith(".godot/imported/") and "/" not in p[len(".godot/imported/"):] and p[len(".godot/imported/"):].startswith(base + "-"):
                    imported_skin.append(p)
        imported_skin = sorted(set(imported_skin))
        non_sidecar_skins = [p for p in skin_entries if not p.endswith((".import", ".uid", ".md5"))]
        owner_assets.update({
            "body_entries": body_entries,
            "imported_body_entries": imported_body,
            "skin_entries": skin_entries,
            "imported_skin_entries": imported_skin,
            "skins_non_sidecar_count": len(non_sidecar_skins),
        })
        if require_owner_cat_assets:
            if not (body_entries and imported_body):
                violations.append({
                    "rule": "owner_cat_body_missing",
                    "detail": f"owner override requires {OWNER_CAT_BODY_PREFIX}* and {OWNER_CAT_IMPORT_PREFIX}* in the client PCK; body={body_entries[:4]} imported={imported_body[:4]}",
                })
        if require_owner_skins:
            # Godot packs image skins as `assets/skins/<name>.png.import` sidecars
            # plus the real texture payload under `.godot/imported/<name>-*.ctex`
            # (the raw PNG is not packed). Accept either a direct non-sidecar
            # resource or matched imported texture payloads.
            if not non_sidecar_skins and not imported_skin:
                violations.append({
                    "rule": "owner_cat_skins_missing",
                    "detail": f"owner override requires per-cat 2D skin textures under {OWNER_SKINS_PREFIX} in the client PCK",
                })
            elif any(p.endswith(".import") for p in skin_entries) and not imported_skin:
                violations.append({
                    "rule": "owner_cat_skins_not_imported",
                    "detail": f"skin .import entries exist under {OWNER_SKINS_PREFIX} but no matching .godot/imported/<name>-* entry was packed: {skin_entries[:4]}",
                })

    result.update({
        "header": {k: v for k, v in header.items() if k != "entries"},
        "entry_count": len(entries),
        "entry_bytes_total": entry_bytes_total,
        "ext_counts": dict(sorted(ext_counts.items())),
        "top_counts": dict(sorted(top_counts.items())),
        "md5_checked": md5_checked,
        "md5_mismatches": md5_mismatch,
        "raw_token_hits": raw_hits,
        "owner_cat_assets": owner_assets,
        "reference_index": {
            "roots": reference_index["roots"],
            "files": reference_index["file_count"],
            "bytes": reference_index["total_bytes"],
        } if reference_index else None,
        "sample_entries": sorted(entry_paths)[:12],
        "ok": len(violations) == 0,
    })
    return result


def format_report(results: list[dict]) -> str:
    lines = []
    for result in results:
        status = "PASS" if result["ok"] else "FAIL"
        lines.append(f"PCK_AUDIT {status} profile={result['profile']} pck={result['pck']}")
        if "entry_count" in result:
            lines.append(f"  entries={result['entry_count']} bytes={result['entry_bytes_total']} ext={result['ext_counts']}")
            lines.append(f"  top={result['top_counts']}")
            if result.get("reference_index"):
                ref = result["reference_index"]
                lines.append(f"  reference_index: files={ref['files']} bytes={ref['bytes']} roots={ref['roots']}")
            owner = result.get("owner_cat_assets")
            if owner and any(owner.get("required_in_client_pck", {}).values()):
                lines.append(
                    "  owner_override: cat_body_required={0} body_entries={1} imported_body_entries={2} skins_required={3} skin_entries={4} imported_skin_entries={5}".format(
                        owner["required_in_client_pck"]["cat_body"],
                        owner["body_entries"][:3],
                        owner["imported_body_entries"][:2],
                        owner["required_in_client_pck"]["skins"],
                        owner["skin_entries"][:4],
                        owner["imported_skin_entries"][:4],
                    )
                )
        for violation in result["violations"]:
            lines.append("  VIOLATION " + json.dumps(violation, ensure_ascii=False))
        for warning in result["warnings"]:
            lines.append("  WARN " + json.dumps(warning, ensure_ascii=False))
    return "\n".join(lines)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Audit Godot PCK content for Kitten Tower.")
    parser.add_argument("--root", default=".", help="project root (reference media lookup)")
    parser.add_argument("--pck", action="append", required=True, help="PCK file to audit (repeatable)")
    parser.add_argument("--profile", choices=["client", "server"], default="client")
    parser.add_argument("--no-reference-scan", action="store_true", help="skip reference hash index")
    parser.add_argument("--require-owner-cat-assets", action="store_true", help="require the owner-approved legacy cat body (assets/cats/kitten_body.glb*) + its imported scene in the client PCK")
    parser.add_argument("--require-owner-skins", action="store_true", help="require per-cat skin textures under assets/skins/ (and their imports) in the client PCK")
    parser.add_argument("--json-out", default="")
    parser.add_argument("--log", default="")
    args = parser.parse_args(argv)

    root = Path(args.root).resolve()
    reference_index = None
    if not args.no_reference_scan:
        reference_index = build_reference_index(root)
    results = []
    for pck in args.pck:
        path = Path(pck)
        if not path.is_absolute():
            path = (root / path).resolve()
        result = audit_pck(
            path,
            args.profile,
            root,
            reference_index,
            require_owner_cat_assets=args.require_owner_cat_assets,
            require_owner_skins=args.require_owner_skins,
        )
        results.append(result)
    report = format_report(results)
    print(report)
    if args.log:
        log_path = Path(args.log)
        log_path.parent.mkdir(parents=True, exist_ok=True)
        log_path.write_text(report + "\n", encoding="utf-8")
    if args.json_out:
        json_path = Path(args.json_out)
        json_path.parent.mkdir(parents=True, exist_ok=True)
        payload = {
            "pass": all(r["ok"] for r in results),
            "reference_index": {
                "roots": reference_index["roots"],
                "files": reference_index["file_count"],
                "bytes": reference_index["total_bytes"],
            } if reference_index else None,
            "results": results,
        }
        json_path.write_text(json.dumps(payload, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    return 0 if all(r["ok"] for r in results) else 1


if __name__ == "__main__":
    sys.exit(main())
