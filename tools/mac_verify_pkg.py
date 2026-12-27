"""Structurally verify the native flat macOS .pkg built by embala on Windows.

We cannot run Apple's `installer`/`pkgutil` here (no Mac host), so this parses the
flat package the same way Installer would consume it: XAR members (Bom, Payload,
Scripts, PackageInfo, Distribution), the odc-cpio payload (paths, modes, bytes,
sha256), PackageInfo contract, scripts, and comparison with the signed stage app.
"""
import gzip
import hashlib
import json
import re
import shutil
import subprocess
import sys
import tempfile
import xml.etree.ElementTree as ET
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
PKG = ROOT / "dist" / f"KittenTower-{VERSION}-macOS-universal.pkg"
MAN = json.loads((ROOT / "redo-state" / "macos" / "stage_manifest.json").read_text(encoding="utf-8"))
SUP = ROOT / "tools" / "mac_support"

def sha_bytes(b: bytes) -> str:
    return hashlib.sha256(b).hexdigest()

def parse_odc(raw: bytes):
    out = []
    i = 0
    while i + 76 <= len(raw):
        h = raw[i:i + 76]
        if not h.startswith(b"070707"):
            raise RuntimeError(f"bad odc magic at {i}: {h[:8]!r}")
        mode = int(h[18:24], 8)
        nsize = int(h[59:65], 8)
        fsize = int(h[65:76], 8)
        name = raw[i + 76:i + 76 + nsize - 1].decode("utf-8", "replace")
        if name == "TRAILER!!!":
            break
        data = raw[i + 76 + nsize:i + 76 + nsize + fsize]
        out.append({"name": name, "mode": mode, "size": fsize, "data": data})
        i += 76 + nsize + fsize
    return out

def main() -> int:
    fails = []
    checks = []
    def ck(cond, label, detail=""):
        checks.append({"ok": bool(cond), "check": label, "detail": detail})
        if not cond:
            fails.append(f"{label}: {detail}")

    ck(PKG.is_file() and PKG.stat().st_size > 50_000_000, "pkg exists", f"{PKG.stat().st_size if PKG.exists() else 0} bytes")
    tmp = Path(tempfile.mkdtemp(prefix="kt-pkgcheck-", dir=str(ROOT / "redo-state" / "macos")))
    try:
        r = subprocess.run(["tar.exe", "-xf", str(PKG), "-C", str(tmp)], capture_output=True, text=True)
        ck(r.returncode == 0, "xar extracts with bsdtar", r.stderr[:200])
        inner = tmp / "kitten-tower.pkg"
        for n in ["Bom", "Payload", "Scripts", "PackageInfo"]:
            ck((inner / n).is_file(), f"xar member {n}", str((inner / n).stat().st_size if (inner / n).exists() else 0))
        ck((tmp / "Distribution").is_file(), "xar member Distribution")
        # ---- PackageInfo / Distribution ----
        pi = ET.parse(inner / "PackageInfo").getroot()
        ck(pi.attrib.get("identifier") == "com.kittentower.game", "pkg identifier", pi.attrib.get("identifier", ""))
        ck(pi.attrib.get("version") == VERSION, "pkg version", pi.attrib.get("version", ""))
        ck(pi.attrib.get("install-location") == "/Applications", "pkg install-location", pi.attrib.get("install-location", ""))
        ck(pi.attrib.get("auth") == "root", "pkg auth root")
        sc = {el.attrib.get("file"): el.attrib.get("timeout") for el in pi.findall("./scripts/*")}
        ck(sc.get("./preinstall") and sc.get("./postinstall"), "PackageInfo scripts", json.dumps(sc))
        dist = (tmp / "Distribution").read_text(encoding="utf-8", errors="replace")
        ck("x86_64,arm64" in dist, "Distribution hostArchitectures x86_64,arm64")
        ck('id="com.kittentower.game"' in dist and f'version="{VERSION}"' in dist, "Distribution pkg-ref id/version")
        ck("<title>Kitten Tower</title>" in dist, "Distribution title")
        # ---- Payload ----
        payload = parse_odc(gzip.decompress((inner / "Payload").read_bytes()))
        by = {e["name"]: e for e in payload}
        ck(len(payload) == 13, "payload entries=13", str(len(payload)))
        exp = {
            "./KittenTower.app/Contents/MacOS/KittenTower": (0o100755, MAN["files"]["executable"]["sha256"]),
            "./KittenTower.app/Contents/Resources/KittenTower.pck": (0o100644, MAN["files"]["pck"]["sha256"]),
            "./KittenTower.app/Contents/Resources/icon.icns": (0o100644, MAN["files"]["icon"]["sha256"]),
            "./KittenTower.app/Contents/Info.plist": (0o100644, MAN["files"]["info_plist"]["sha256"]),
        }
        for name, (mode, sha) in exp.items():
            e = by.get(name)
            ck(e is not None and e["mode"] == mode and e["size"] == len(e["data"]) and sha_bytes(e["data"]) == sha,
               f"payload {name}", f"mode={oct(e['mode']) if e else None} sha={sha_bytes(e['data'])[:16] if e else None} expected {oct(mode)} {sha[:16]}")
        ck("./KittenTower.app/Contents/_CodeSignature/CodeResources" in by, "payload includes ad-hoc CodeResources")
        ck(all(e["mode"] == 0o40755 for e in payload if e["name"] in (".", "./KittenTower.app", "./KittenTower.app/Contents", "./KittenTower.app/Contents/MacOS", "./KittenTower.app/Contents/Resources", "./KittenTower.app/Contents/_CodeSignature")), "payload dirs 0755")
        ck(not any("Kitten Tower" in e["name"] for e in payload), "payload has no space-named stale bundle")
        bad = [e["name"] for e in payload if any(t in e["name"] for t in ("_legacy", "tests/", "tools/", "redo-state", "server/", "inspirations"))]
        ck(not bad, "payload excludes legacy/tests/tools/server", str(bad))
        # ---- Scripts ----
        scripts = {e["name"]: e for e in parse_odc(gzip.decompress((inner / "Scripts").read_bytes()))}
        for nm in ("./preinstall", "./postinstall"):
            e = scripts.get(nm)
            ck(e is not None and e["mode"] == 0o100755 and e["size"] > 20, f"script {nm} 0755", f"mode={oct(e['mode']) if e else None}")
            if e:
                src = (SUP / "pkg_scripts" / nm[2:]).read_bytes()
                ck(e["data"] == src, f"script {nm} matches tools/mac_support")
        post = scripts.get("./postinstall", {}).get("data", b"").decode("utf-8", "replace")
        ck("xattr -dr com.apple.quarantine" in post and "codesign --force --deep --sign -" in post, "postinstall clears quarantine + re-signs locally")
        pre = scripts.get("./preinstall", {}).get("data", b"").decode("utf-8", "replace")
        ck("pkill -x KittenTower" in pre, "preinstall stops running copy")
    finally:
        shutil.rmtree(tmp, ignore_errors=True)
    res = {"pkg": str(PKG), "bytes": PKG.stat().st_size, "sha256": hashlib.sha256(PKG.read_bytes()).hexdigest(),
           "checks": len(checks), "fails": len(fails), "failures": fails, "details": checks,
           "note": "structural payload/XAR parse only; Apple Installer execution on macOS not possible on this Windows host"}
    (ROOT / "redo-state" / "macos" / "pkg_verify.json").write_text(json.dumps(res, indent=2), encoding="utf-8")
    print("PKG_VERIFY", "PASS" if not fails else "FAIL", f"checks={len(checks)} fails={len(fails)}")
    for f in fails:
        print("FAIL", f)
    return 0 if not fails else 1

if __name__ == "__main__":
    sys.exit(main())
