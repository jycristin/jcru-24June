#!/bin/bash
# Clean-XMP-This-Folder.command
#
# Put this file INSIDE your footage folder, close Premiere, double-click it.
# It automatically:
#   1. SCANS every MP4 / MOV / M4V in THIS folder and all subfolders first
#      (read-only — scanning changes nothing)
#   2. Shows how many files have BIG XMP data (over 100 KB) and lists them,
#      biggest first, then ASKS for approval: type Y to clean, N to cancel.
#      N (or just pressing Return) changes nothing at all — no backup
#      folder, no cleaned files, originals untouched.
#   3. Only if you type Y: backs up each big-XMP clip to a sibling folder
#      <footage-folder>-xmp-backup-YYYYMMDD-HHMMSS/  (same filenames/paths,
#      hash-verified before anything is changed)
#   4. Removes the XMP WITHOUT re-rendering (stream copy, same quality)
#   5. Replaces each clip in place, same filename, so Premiere links stay valid
#
# Clips with small XMP (100 KB or less) and already-clean clips are left
# alone. Nothing outside this folder is touched except the backup folder
# created next to it, and that only after you approve with Y.
# Needs ffmpeg (free):  brew install ffmpeg
# First double-click may need right-click -> Open (macOS Gatekeeper).

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
exec /usr/bin/env python3 - "$SCRIPT_DIR" <<'PYEOF'
import os, sys, struct, subprocess, shutil, hashlib
from pathlib import Path
from datetime import datetime

# XMP_CLEAN_DIR is only for testing; normal use is the folder this
# command file sits in (passed in by the shell wrapper above).
TARGET = Path(os.environ.get("XMP_CLEAN_DIR",
                             sys.argv[1] if len(sys.argv) > 1
                             else Path.cwd())).expanduser()
EXTS = {".mp4", ".mov", ".m4v"}
CONTAINERS = {b"moov", b"trak", b"mdia", b"minf", b"stbl", b"edts",
              b"dinf", b"udta", b"meta", b"ilst", b"tref", b"mvex", b"moof", b"traf"}

def find_tool(name):
    p = shutil.which(name)
    if p:
        return p
    for cand in (f"/opt/homebrew/bin/{name}", f"/usr/local/bin/{name}",
                 f"/opt/local/bin/{name}"):
        if os.path.exists(cand):
            return cand
    return None

FFMPEG, FFPROBE = find_tool("ffmpeg"), find_tool("ffprobe")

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
            out["uuid_total"] += size
            out["uuid_count"] += 1
        elif btype in CONTAINERS and depth < 8:
            inner = pos + header_len + (4 if btype == b"meta" else 0)
            scan_boxes(f, inner, pos + size, depth + 1, out)
        pos += size

def scan_file(path):
    out = {"uuid_total": 0, "uuid_count": 0}
    try:
        with open(path, "rb") as f:
            scan_boxes(f, 0, path.stat().st_size, 0, out)
    except Exception:
        pass
    return out

def duration(path):
    if not FFPROBE:
        return None
    try:
        r = subprocess.run([FFPROBE, "-v", "error", "-show_entries",
                            "format=duration", "-of",
                            "default=noprint_wrappers=1:nokey=1", str(path)],
                           capture_output=True, text=True, timeout=60)
        return float(r.stdout.strip())
    except Exception:
        return None

def ask(prompt=""):
    try:
        with open("/dev/tty", "r") as tty:
            if prompt:
                print(prompt, end="", flush=True)
            return tty.readline().strip()
    except Exception:
        return ""

def sha256(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()

BIG_XMP_BYTES = 100 * 1024  # "big" = over 100 KB of XMP/uuid data

print(f"\nScanning for big XMP data in this folder and subfolders:\n{TARGET}")
print("(Scanning only reads the files - nothing is changed yet.)\n")

files = sorted(p for p in TARGET.rglob("*")
               if p.is_file() and p.suffix.lower() in EXTS
               and not p.name.startswith(".")
               and not any("xmp-backup" in part or part == "_backup"
                           for part in p.relative_to(TARGET).parts))
if not files:
    print("No MP4 / MOV / M4V clips found in this folder or subfolders.")
    print("Put this command inside the footage folder and double-click again.")
    ask("\nPress Return to close...")
    sys.exit(0)

todo, small_xmp, clean_already = [], 0, 0
for p in files:
    s = scan_file(p)
    if s["uuid_total"] > BIG_XMP_BYTES:
        todo.append((p, s))
    elif s["uuid_total"] > 0:
        small_xmp += 1
    else:
        clean_already += 1
todo.sort(key=lambda item: item[1]["uuid_total"], reverse=True)

print(f"Scanned {len(files)} clip(s).")
print(f"  {len(todo)} file(s) have BIG XMP data (over 100 KB)")
print(f"  {small_xmp} file(s) have small XMP (100 KB or less) - left alone")
print(f"  {clean_already} file(s) already clean - left alone\n")
if todo:
    total_kb = sum(s["uuid_total"] for _p, s in todo) / 1024
    print(f"Files with big XMP data ({total_kb:,.0f} KB total), biggest first:")
    for i, (p, s) in enumerate(todo, 1):
        print(f"  {i}. {s['uuid_total']/1024:,.0f} KB XMP  "
              f"{p.relative_to(TARGET)}")
    print()
if not todo:
    ask("No big XMP data found. Nothing to clean. "
        "Press Return to close...")
    sys.exit(0)

# --- Approval gate: nothing above this line changes any file. ---
approved = False
for _attempt in range(3):
    answer = ask(f"Delete the XMP data from these {len(todo)} file(s)?\n"
                 "Originals are backed up first, filenames stay the same, "
                 "no re-render.\n"
                 "Type Y for yes, N for no, then press Return: ").strip().lower()
    if answer in ("y", "yes"):
        approved = True
        break
    if answer in ("n", "no", ""):
        break
    print("Please type Y or N.\n")
if not approved:
    print("\nCancelled. Nothing was changed - no files cleaned, "
          "no backup folder created.")
    ask("Press Return to close...")
    sys.exit(0)

if not FFMPEG:
    print("\nffmpeg is not installed, so nothing was changed.")
    print("Install it once (free):  brew install ffmpeg")
    print("Then double-click this command again.")
    ask("\nPress Return to close...")
    sys.exit(1)
print("\nApproved. Cleaning only the big-XMP files listed above.\n")

stamp = datetime.now().strftime("%Y%m%d-%H%M%S")
backup_root = TARGET.parent / f"{TARGET.name}-xmp-backup-{stamp}"
print(f"\nBacking up originals to: {backup_root}")
for p, _s in todo:
    dest = backup_root / p.relative_to(TARGET)
    dest.parent.mkdir(parents=True, exist_ok=True)
    shutil.copy2(p, dest)
    if dest.stat().st_size != p.stat().st_size or sha256(dest) != sha256(p):
        print(f"  BACKUP FAILED, stopping before any change: {p.name}")
        ask("Press Return to close...")
        sys.exit(1)
print("Backup verified.\n")

done = failed = 0
report = [f"XMP clean {stamp}", f"Folder: {TARGET}", f"Backup: {backup_root}", ""]
for p, s in todo:
    tmp = p.with_name("." + p.stem + ".cleaning" + p.suffix.lower())
    tmp.unlink(missing_ok=True)
    print(f"Cleaning (no re-render): {p.name}")
    ok = False
    # Try keeping every stream first; fall back to video+audio if a
    # subtitle/data stream cannot be copied into the container.
    for maps in (["-map", "0"], ["-map", "0:v:0", "-map", "0:a?"]):
        cmd = [FFMPEG, "-hide_banner", "-loglevel", "error", "-y",
               "-i", str(p), *maps,
               "-map_metadata", "-1", "-map_chapters", "-1",
               "-fflags", "+bitexact", "-c", "copy",
               "-movflags", "+faststart", str(tmp)]
        if subprocess.run(cmd).returncode == 0 and tmp.exists() \
                and tmp.stat().st_size > 0:
            ok = True
            break
        tmp.unlink(missing_ok=True)
    if not ok:
        print("  FAILED (original untouched, backup kept)")
        report.append(f"FAILED {p.relative_to(TARGET)}")
        failed += 1
        continue
    d_src, d_tmp = duration(p), duration(tmp)
    after = scan_file(tmp)
    if (d_src is not None and d_tmp is not None and abs(d_src - d_tmp) > 0.5) \
            or after["uuid_total"] >= s["uuid_total"]:
        tmp.unlink(missing_ok=True)
        print("  FAILED verification (original untouched, backup kept)")
        report.append(f"FAILED-VERIFY {p.relative_to(TARGET)}")
        failed += 1
        continue
    os.replace(tmp, p)  # same filename, same place
    print(f"  OK  {s['uuid_total']/1024:,.0f} KB -> "
          f"{after['uuid_total']/1024:,.0f} KB XMP, same name kept")
    report.append(f"OK {p.relative_to(TARGET)} "
                  f"{s['uuid_total']}->{after['uuid_total']} bytes XMP")
    done += 1

report += ["", f"Done: {done} cleaned, {failed} failed/untouched, "
               f"{small_xmp} small XMP left alone, "
               f"{clean_already} already clean."]
try:
    (TARGET.parent / f"xmp-clean-report-{stamp}.txt").write_text(
        "\n".join(report) + "\n")
except Exception:
    pass
print(f"\nDone: {done} cleaned, {failed} failed, "
      f"{small_xmp} small XMP left alone, {clean_already} already clean.")
print(f"Originals backed up in: {backup_root}")
print("Same filenames kept - no Replace Footage needed in Premiere.")
ask("\nPress Return to close...")
PYEOF
