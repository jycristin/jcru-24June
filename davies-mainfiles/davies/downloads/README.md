# Clean XMP — This Folder

Put `Clean-XMP-This-Folder.command` **inside your footage folder**, close
Premiere, and double-click it.

It works in two steps — **scan first, clean only after you approve**:

1. **Scan (read-only, changes nothing):** finds every MP4 / MOV / M4V in
   that folder **and all subfolders**, then shows how many files have
   **big XMP data (over 100 KB)** and lists them biggest first, e.g.
   `478 KB XMP  FINAL_v12.mp4`. Files with small XMP (100 KB or less)
   and already-clean files are counted and left alone.
2. **Approval:** it asks
   `Delete the XMP data from these N file(s)? Type Y for yes, N for no`
   - **N** (or just pressing Return) cancels — **nothing is changed**,
     no backup folder is created, originals stay exactly as they were.
   - **Y** cleans only the listed big-XMP files:
     - originals are backed up first to a sibling folder
       `<footage-folder>-xmp-backup-YYYYMMDD-HHMMSS/` (same
       filenames/paths, hash-verified before anything is changed)
     - XMP is removed **without re-rendering** (stream copy, same quality)
     - each clip is replaced in place with the **same filename**, so
       Premiere links stay valid — no Replace Footage needed

A report (`xmp-clean-report-*.txt`) is saved next to the footage folder
after a Y run. Running it again after cleaning finds no big XMP and
does nothing.

## Notes

- Needs ffmpeg once (free): `brew install ffmpeg`. It is only needed
  after you approve with Y; if it is missing, the script says so and
  changes nothing.
- First double-click may need right-click → Open, or if macOS still
  blocks it: **Settings → Privacy & Security → Open Anyway**, then
  double-click again.
- Close Premiere before running so no clip is locked/open.
- Delete the backup folder once your export works.
