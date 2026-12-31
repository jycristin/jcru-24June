#!/bin/bash
# Scan-XMP-Clips.command
# Scans MP4/MOV/M4V files for large XMP / Content Credentials (uuid) boxes
# WITHOUT modifying or copying anything. Prints the worst offenders first,
# so you only need to clean/replace those few clips in Premiere.
#
# Usage: open Terminal, drag this file in, press Space,
#        drag your media FOLDER (or individual clips) in, press Return.

exec /usr/bin/env python3 - "$@" <<'PYEOF'
import os, sys, struct, shlex
from pathlib import Path

EXTS = {".mp4", ".mov", ".m4v"}
CONTAINERS = {b"moov", b"trak", b"mdia", b"minf", b"stbl", b"edts",
              b"dinf", b"udta", b"meta", b"ilst", b"tref", b"mvex", b"moof", b"traf"}

def scan_boxes(f, start, end, depth, out):
    pos = start
    while pos + 8 <= end:
        f.seek(pos)
        header = f.read(8)
        if len(header) < 8:
            break
        size32, btype = struct.unpack(">I4s", header)
        header_len = 8
        if size32 == 1:
            raw = f.read(8)
            if len(raw) < 8:
                break
            size = struct.unpack(">Q", raw)[0]
            header_len = 16
        elif size32 == 0:
            size = end - pos
        else:
            size = size32
        if size < header_len or pos + size > end + 8:
            break
        if btype == b"uuid":
            content_len = size - header_len
            read_len = min(content_len, 8 * 1024 * 1024)
            f.seek(pos + header_len)
            data = f.read(read_len)
            out["uuid_total"] += size
            out["uuid_count"] += 1
            out["ingredients"] += data.count(b"ingredient") + data.count(b"stRef:filePath")
            out["xmp"] += data.count(b"xmpmeta") + data.count(b"XMP")
            out["c2pa"] += data.count(b"c2pa") + data.count(b"jumb")
        elif btype in CONTAINERS and depth < 8:
            inner = pos + header_len + (4 if btype == b"meta" else 0)
            if btype in (b"udta", b"meta"):
                out["meta_total"] += size
            scan_boxes(f, inner, pos + size, depth + 1, out)
        pos += size

def scan_file(path):
    out = {"uuid_total": 0, "uuid_count": 0, "ingredients": 0,
           "xmp": 0, "c2pa": 0, "meta_total": 0, "path": str(path)}
    try:
        size = path.stat().st_size
        out["file_size"] = size
        with open(path, "rb") as f:
            scan_boxes(f, 0, size, 0, out)
    except Exception as e:
        out["error"] = str(e)
    return out

def ask(prompt=""):
    try:
        with open("/dev/tty", "r") as tty:
            if prompt:
                print(prompt, end="", flush=True)
            return tty.readline().strip()
    except Exception:
        return ""

args = sys.argv[1:]
if not args:
    line = ask("Drag your media folder (or clips) into this window, then press Return:\n")
    args = shlex.split(line)

files, sidecars = [], []
for a in args:
    p = Path(os.path.expanduser(a))
    if p.is_dir():
        for root, _dirs, names in os.walk(p):
            for n in names:
                fp = Path(root) / n
                if fp.suffix.lower() in EXTS:
                    files.append(fp)
                elif fp.suffix.lower() == ".xmp":
                    sidecars.append(fp)
    elif p.is_file() and p.suffix.lower() in EXTS:
        files.append(p)

print(f"\nScanning {len(files)} video file(s) — headers only, nothing is modified...\n")
results = [scan_file(f) for f in files]
results.sort(key=lambda r: (r["uuid_total"], r["ingredients"], r["meta_total"]), reverse=True)

lines = []
lines.append("Worst XMP / Content Credentials offenders (clean + Replace Footage these first):")
lines.append("")
shown = 0
for r in results:
    if r["uuid_total"] == 0 and r["meta_total"] < 20000:
        continue
    shown += 1
    if shown > 25:
        break
    lines.append(f"{shown:2}. uuid/XMP {r['uuid_total']/1024:,.0f} KB in {r['uuid_count']} box(es)"
                 f" | ingredient refs ~{r['ingredients']}"
                 f" | meta {r['meta_total']/1024:,.0f} KB"
                 f" | file {r.get('file_size',0)/1024/1024:,.1f} MB")
    lines.append(f"    {r['path']}")
if shown == 0:
    lines.append("No large uuid/XMP boxes found in MP4/MOV/M4V files.")
    lines.append("The culprit may be another format (MXF, stills, audio) or a nested sequence.")
if sidecars:
    lines.append("")
    lines.append(f"Sidecar .xmp files found: {len(sidecars)} (largest first)")
    for s in sorted(sidecars, key=lambda x: x.stat().st_size, reverse=True)[:10]:
        lines.append(f"    {s.stat().st_size/1024:,.0f} KB  {s}")

report = "\n".join(lines)
print(report)
try:
    out_path = Path.home() / "Desktop" / "XMP-scan-report.txt"
    out_path.write_text(report + "\n")
    print(f"\nReport saved to {out_path}")
except Exception:
    pass
ask("\nPress Return to close...")
PYEOF
