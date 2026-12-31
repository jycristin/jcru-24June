#!/bin/bash
# Clean-Big-XMP-InPlace.command
# Scans MP4/MOV/M4V files and cleans IN PLACE, same filename and location,
# ONLY clips whose XMP / Content Credentials (uuid) boxes total over 100 KB.
# Premiere links stay valid, so no Replace Footage is needed.
# WARNING: this overwrites those files. Run it only on a duplicated/backup
# media folder, with Premiere closed. Each file is cleaned to a temp file,
# verified, and only then swapped over the original.
#
# Usage: open Terminal, drag this file in, press Space,
#        drag your media FOLDER (or individual clips) in, press Return.

exec /usr/bin/env python3 - "$@" <<'PYEOF'
import os, sys, struct, shlex, subprocess, shutil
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
            _dirs[:] = [d for d in _dirs if d.lower() != 'clean']
            for n in names:
                fp = Path(root) / n
                if fp.suffix.lower() in EXTS and not fp.stem.endswith("_clean"):
                    files.append(fp)
                elif fp.suffix.lower() == ".xmp":
                    sidecars.append(fp)
    elif p.is_file() and p.suffix.lower() in EXTS:
        files.append(p)

print(f"\nScanning {len(files)} video file(s) — headers only, nothing is modified...\n")
results = [scan_file(f) for f in files]
results.sort(key=lambda r: (r["uuid_total"], r["ingredients"], r["meta_total"]), reverse=True)

THRESHOLD = 100 * 1024
candidates = [r for r in results if r["uuid_total"] > THRESHOLD]
print(f"Found {len(candidates)} clip(s) with over 100 KB of XMP/Content Credentials:")
for i, r in enumerate(candidates, 1):
    print(f"{i:2}. {r['uuid_total']/1024:,.0f} KB | ingredient refs ~{r['ingredients']} | {Path(r['path']).name}")
if not candidates:
    ask("\nNothing to clean. Press Return to close...")
    sys.exit(0)
if not shutil.which("ffmpeg"):
    print("\nffmpeg is not installed. Install with: brew install ffmpeg")
    ask("Press Return to close...")
    sys.exit(1)
ask("\nIN PLACE: these files will be overwritten with cleaned versions, same name.")
ask("Premiere should be CLOSED, and you should have a backup. Press Return to continue, or Ctrl+C to cancel...")

def duration(path):
    if not shutil.which("ffprobe"):
        return None
    try:
        out = subprocess.run(
            ["ffprobe", "-v", "error", "-show_entries", "format=duration",
             "-of", "default=noprint_wrappers=1:nokey=1", str(path)],
            capture_output=True, text=True, timeout=60)
        return float(out.stdout.strip())
    except Exception:
        return None

done = failed = 0
for r in candidates:
    src = Path(r["path"])
    tmp = src.with_name("." + src.stem + ".cleaning" + src.suffix.lower())
    tmp.unlink(missing_ok=True)
    print(f"Cleaning in place: {src.name}")
    cmd = ["ffmpeg", "-hide_banner", "-loglevel", "error", "-n", "-i", str(src),
           "-map", "0:v:0", "-map", "0:a?",
           "-map_metadata", "-1", "-map_chapters", "-1", "-fflags", "+bitexact",
           "-c", "copy", "-movflags", "+faststart", str(tmp)]
    if subprocess.run(cmd).returncode != 0 or not tmp.exists() or tmp.stat().st_size == 0:
        tmp.unlink(missing_ok=True)
        print("  FAILED (original untouched)")
        failed += 1
        continue
    d_src, d_tmp = duration(src), duration(tmp)
    if d_src is not None and d_tmp is not None and abs(d_src - d_tmp) > 0.5:
        tmp.unlink(missing_ok=True)
        print(f"  FAILED duration check {d_src:.2f}s vs {d_tmp:.2f}s (original untouched)")
        failed += 1
        continue
    os.replace(tmp, src)
    print(f"  OK replaced same name: {src.name}")
    done += 1
print(f"\nDone: {done} cleaned in place, {failed} failed/untouched.")
print("Reopen Premiere and export. No Replace Footage needed - names and paths are unchanged.")
ask("Press Return to close...")
PYEOF
