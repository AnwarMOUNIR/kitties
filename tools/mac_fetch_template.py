"""Fetch only the macOS entry from Godot 4.7.2 export_templates.tpz via HTTP Range requests.

The TPZ is 1.28 GB; we parse its ZIP central directory remotely, download just
`templates/macos.zip` (universal macOS export template), verify size + CRC32, and
install it into %APPDATA%/Godot/export_templates/4.7.2.stable/macos.zip.
"""
import io
import json
import os
import struct
import sys
import time
import urllib.request
import zlib
from pathlib import Path

URL = "https://github.com/godotengine/godot-builds/releases/download/4.7.2-stable/Godot_v4.7.2-stable_export_templates.tpz"
EXPECTED_TPZ_SIZE = 1281349702
DEST_DIR = Path(os.environ.get("APPDATA", "")) / "Godot" / "export_templates" / "4.7.2.stable"
OUT = DEST_DIR / "macos.zip"
META = Path("redo-state/macos").resolve()


def http_range(start: int, end: int, retries: int = 5) -> bytes:
    for attempt in range(retries):
        try:
            req = urllib.request.Request(URL, headers={"User-Agent": "dsh", "Range": f"bytes={start}-{end}"})
            with urllib.request.urlopen(req, timeout=120) as r:
                if r.status not in (200, 206):
                    raise RuntimeError(f"HTTP {r.status}")
                data = r.read()
            want = end - start + 1
            if len(data) != want:
                # Server ignored Range? Never accept the full body.
                raise RuntimeError(f"range length mismatch want={want} got={len(data)}")
            return data
        except Exception as e:
            print(f"range {start}-{end} attempt {attempt + 1} failed: {e}")
            time.sleep(2 * (attempt + 1))
    raise RuntimeError("range download failed")


def main():
    META.mkdir(parents=True, exist_ok=True)
    DEST_DIR.mkdir(parents=True, exist_ok=True)
    total = EXPECTED_TPZ_SIZE
    print("TPZ bytes:", total, "->", OUT)
    # --- EOCD in last 65557 bytes ---
    tail_start = max(0, total - 65557)
    tail = http_range(tail_start, total - 1)
    i = tail.rfind(b"PK\x05\x06")
    if i < 0:
        raise RuntimeError("EOCD not found")
    (sig, disk, cd_disk, n_disk, n_total, cd_size, cd_off, com_len) = struct.unpack("<IHHHHIIH", tail[i:i + 22])
    print("EOCD entries:", n_total, "cd_size:", cd_size, "cd_off:", cd_off)
    # --- Zip64 locator + EOCD if needed ---
    if n_total == 0xFFFF or cd_off == 0xFFFFFFFF or cd_size == 0xFFFFFFFF:
        j = tail.rfind(b"PK\x06\x07", 0, i)
        if j < 0:
            raise RuntimeError("ZIP64 locator missing")
        z64_off = struct.unpack("<Q", tail[j + 8:j + 16])[0]
        z64 = http_range(z64_off, z64_off + 55)
        if z64[:4] != b"PK\x06\x06":
            raise RuntimeError("ZIP64 EOCD signature mismatch")
        n_total, cd_size, cd_off = struct.unpack("<QQQ", z64[32:56])
        print("ZIP64 entries:", n_total, "cd_size:", cd_size, "cd_off:", cd_off)
    # --- download central directory ---
    cd = http_range(cd_off, cd_off + cd_size - 1)
    p = 0
    entries = []
    for _ in range(n_total):
        if cd[p:p + 4] != b"PK\x01\x02":
            raise RuntimeError(f"bad central header at {p}")
        (sig, vmade, vneed, flags, method, mtime, mdate, crc, csize, usize, nlen, elen, clen, diskno, iattr, eattr, lho) = struct.unpack("<IHHHHHHIIIHHHHHII", cd[p:p + 46])
        name = cd[p + 46:p + 46 + nlen].decode("utf-8", "replace")
        extra = cd[p + 46 + nlen:p + 46 + nlen + elen]
        # parse ZIP64 extra if any field is 0xFFFFFFFF
        if csize == 0xFFFFFFFF or usize == 0xFFFFFFFF or lho == 0xFFFFFFFF:
            q = 0
            while q + 4 <= len(extra):
                hid, hsz = struct.unpack("<HH", extra[q:q + 4])
                if hid == 0x0001:
                    vals = extra[q + 4:q + 4 + hsz]
                    vp = 0
                    if usize == 0xFFFFFFFF:
                        usize = struct.unpack("<Q", vals[vp:vp + 8])[0]; vp += 8
                    if csize == 0xFFFFFFFF:
                        csize = struct.unpack("<Q", vals[vp:vp + 8])[0]; vp += 8
                    if lho == 0xFFFFFFFF:
                        lho = struct.unpack("<Q", vals[vp:vp + 8])[0]; vp += 8
                q += 4 + hsz
        entries.append({"name": name, "method": method, "crc": crc, "csize": csize, "usize": usize, "lho": lho, "eattr": eattr, "flags": flags})
        p += 46 + nlen + elen + clen
    names = [e["name"] for e in entries]
    print("entries:", len(names), "sample:", [n for n in names if "mac" in n.lower()][:6])
    mac = [e for e in entries if e["name"].lower().endswith("macos.zip")]
    if not mac:
        raise RuntimeError("macos.zip not found; entries=" + ", ".join(names[:40]))
    e = mac[0]
    print("TARGET", json.dumps(e))
    (META / "tpz_mac_entry.json").write_text(json.dumps({"url": URL, "tpz_size": total, "entry": e}, indent=2), encoding="utf-8")
    # --- read local header to find payload offset ---
    lh = http_range(e["lho"], e["lho"] + 29)
    if lh[:4] != b"PK\x03\x04":
        raise RuntimeError("bad local header")
    nlen, elen = struct.unpack("<HH", lh[26:30])
    data_start = e["lho"] + 30 + nlen + elen
    data_end = data_start + e["csize"] - 1
    print(f"downloading macos.zip: {e['csize']} bytes compressed / {e['usize']} raw, range {data_start}-{data_end}")
    # chunked download (range per 32 MB) for progress + resilience
    CH = 32 * 1024 * 1024
    chunks = []
    got = 0
    t0 = time.time()
    cur = data_start
    while cur <= data_end:
        hi = min(data_end, cur + CH - 1)
        b = http_range(cur, hi)
        chunks.append(b)
        got += len(b)
        cur = hi + 1
        el = time.time() - t0
        print(f"  {got}/{e['csize']} bytes ({got / 1048576 / max(0.01, el):.1f} MB/s)")
    raw = b"".join(chunks)
    if e["method"] == 0:
        payload = raw
    elif e["method"] == 8:
        payload = zlib.decompress(raw, -15)
    else:
        raise RuntimeError(f"unsupported compression method {e['method']}")
    if len(payload) != e["usize"]:
        raise RuntimeError(f"size mismatch {len(payload)} != {e['usize']}")
    crc = zlib.crc32(payload) & 0xFFFFFFFF
    if crc != e["crc"]:
        raise RuntimeError(f"CRC mismatch {crc:08x} != {e['crc']:08x}")
    OUT.write_bytes(payload)
    import hashlib
    h = hashlib.sha256(payload).hexdigest()
    print("INSTALLED", OUT, len(payload), "sha256", h, "crc32 ok")
    (META / "template_macos.json").write_text(json.dumps({"path": str(OUT), "bytes": len(payload), "sha256": h, "crc32": f"{crc:08x}", "filename": "macos.zip", "source": URL}, indent=2), encoding="utf-8")
    # sanity: list inside macos.zip
    import zipfile
    with zipfile.ZipFile(OUT) as z:
        infos = z.infolist()
        print("macos.zip entries:", len(infos))
        for zi in infos[:20]:
            print("  ", zi.filename, zi.file_size, "mode=%o" % ((zi.external_attr >> 16) & 0xFFFF))


if __name__ == "__main__":
    main()
