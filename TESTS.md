# Manual test plan

There is no automated test suite (see `CLAUDE.md`). This is the manual
procedure used to validate `olatTransfer.sh` and the idle auto-disconnect
feature, and the one to re-run after touching either.

**Run all of this in your own interactive Terminal window**, not through an
agent's own sandboxed shell tool. Mounting/ejecting the WebDAV volume goes
through `osascript`/Finder Automation, and macOS grants that permission per
calling process — an agent's own sandboxed shell is a different process
than your Terminal and will fail with `-1743 Not authorized to send Apple
events to Finder` even though the real thing works fine for you.

## 0. Automated offline suite

```bash
/bin/bash tests/pattern-offline.sh
```

Covers pattern mode (`-m`), dry run (`-n`) and the plain/`-q` regressions
against scratch trees, plus mount detection, old-path translation, eject and
the idle checker, with the mount table, Keychain and Finder replaced by stubs. Needs no WebDAV or Terminal permissions. Run
it first after any change to `olatTransfer.sh`/`olat-common.sh`. The checks
that do need the real mount are in `docs-dev/webdav-test-plan.md`.

## 1. Quick push (`-q`) folder selection

No WebDAV mount needed — this only exercises the local folder-scanning
logic.

1. Create a scratch source tree with a couple of subfolders, one with an
   old file and one with a fresh one:
   ```bash
   mkdir -p /tmp/qp-test/{old-topic,new-topic,dest}
   touch -t 202001010000 /tmp/qp-test/old-topic/handout.pdf
   touch /tmp/qp-test/new-topic/slides.pdf
   ```
2. Copy just the selection loop out of `olatTransfer.sh` (the
   `for dir in "$SRC"/*/; do ... done` block) into a throwaway script
   pointed at `/tmp/qp-test/{old-topic,new-topic}` → `/tmp/qp-test/dest`,
   or read through the loop by eye against these two folders.
3. Expect: only `new-topic` is selected/copied; `old-topic` and any hidden
   folders are skipped.

## 2. Transferred-files summary

No WebDAV mount needed — this only exercises the rsync-output parsing, and
can be checked against plain local directories.

1. Create a scratch tree with two subfolders that happen to share a
   filename, so the summary's per-folder disambiguation can be checked too:
   ```bash
   mkdir -p /tmp/sum-test/{src/folderA,src/folderB,dst}
   echo hello > /tmp/sum-test/src/folderA/notes.txt
   echo world > /tmp/sum-test/src/folderB/notes.txt
   ```
2. Copy the "PERFORM THE RSYNC" through "SUMMARIZE TRANSFERRED FILES"
   sections out of `olatTransfer.sh` into a throwaway script with
   `SRC=/tmp/sum-test/src`, `DEST=/tmp/sum-test/dst`, `DIRECTION=upload`,
   `RSYNC_EXTRA_FLAGS=""`, `QUICK_MODE=0` (and `QUICK_MODE=1` for a second
   pass, plus a stub `read_config_value() { echo "${2:-14}"; }` since
   `olat-common.sh` isn't sourced) set beforehand, run it, and check:
   - The rsync `-avi --progress` output still streams to the console live
     (itemize codes like `>f+++++++ notes.txt`, plus the `--progress`
     percentage lines) — the point of this feature is to add to that
     output, not replace it.
   - The final block reads `Uploaded 2 file(s):` followed by
     `folderA/notes.txt` and `folderB/notes.txt` on their own lines — not
     bare `notes.txt` twice, which would mean the quick-mode per-folder
     prefixing in `extract_rsync_summary`/the `$name/` argument broke.
3. Re-run the same script a second time with nothing changed. Expect
   `Uploaded 0 file(s):` with no file lines under it.
4. Delete `src/folderB/notes.txt` and re-run with `RSYNC_EXTRA_FLAGS="--delete"`.
   Expect a `Deleted 1 file(s):` section listing `folderB/notes.txt`, in
   addition to the (now empty) `Uploaded 0 file(s):` block.

**Past design note**: an earlier version accumulated all rsync calls (one
per quick-mode subfolder) into a single shared log file before parsing it
at the end. That loses which subfolder each transferred file came from —
two subfolders with same-named files produce indistinguishable summary
lines. Fixed by parsing each subfolder's rsync call into its own temp log
immediately (inside the loop) and prefixing with that folder's name before
appending to the shared `TRANSFERRED_FILES`/`DELETED_FILES` arrays. If you
touch this again, keep the per-iteration parse-and-prefix, don't go back to
one shared log parsed after the loop.

## 3. Idle auto-disconnect

### 3.0 Verify OLATFinderHelper builds, is properly signed, and gets its own permission

`eject_webdav`/`finder_window_open_on_webdav` go through a compiled helper
app (`OLATFinderHelper.app`) instead of calling `osascript` directly, so
that macOS's Automation permission is specific to this project instead of
generic `bash` (see `CLAUDE.md`, "Finder helper app"). Getting a real,
distinct, prompted entry needs three things together (all already built
in, but each is a place this can silently regress if touched):
1. It's a real `NSApplication` (imports `Cocoa`), not a plain
   command-line-style binary.
2. It's launched via `open` (LaunchServices), not a direct exec of
   `Contents/MacOS/OLATFinderHelper`.
3. Info.plist declares `NSAppleEventsUsageDescription`.
On top of that, it must be signed with a **real** (even self-signed)
certificate — **not ad-hoc** — and that certificate must be **trusted for
code signing**, which can't be scripted and needs one manual step.

```bash
ls -la "$HOME/Library/Application Support/OLATTransfer/OLATFinderHelper.app/Contents/MacOS/OLATFinderHelper"
```

If missing, run step 3.1 below once first (it self-builds on any
`olatTransfer.sh` run), or check the log for a `swiftc not found` /
`Failed to compile` line — that means the Xcode Command Line Tools aren't
installed (`xcode-select --install`).

```bash
codesign -dv "$HOME/Library/Application Support/OLATTransfer/OLATFinderHelper.app" 2>&1 | grep Signature
```

If this says `Signature=adhoc`, the one-time trust step hasn't been done
yet (or `openssl` isn't available — check the log for
`can't generate a local code-signing identity`). Do it now:

1. Open **Keychain Access** → **login** keychain → **My Certificates**.
2. Find **OLATFinderHelper Local Signing** (generated automatically by
   `ensure_signing_identity` the first time `olatTransfer.sh` ran).
3. Double-click it → expand **Trust** → set **Code Signing** to
   **Always Trust** → close the panel → enter your password when prompted.
4. Run step 3.1 below again — `ensure_finder_helper` re-signs the already-
   built app with the now-trusted identity on every run, no rebuild needed.
   Re-check the `codesign -dv` command above: it should now say something
   other than `adhoc` (a real signer name), and the log should have a line
   ending in `signed with local identity 'OLATFinderHelper Local Signing'`.

**Do not expect `security add-trusted-cert` to do step 3 for you** — it
hangs waiting for the same interactive dialog when run from a script or
agent shell; it only works run directly by a human in Terminal, and even
then it's the GUI dialog (not the command completing) that grants trust.

Once properly signed, call it the same way `call_finder_helper`
(`olat-common.sh`) does — via `open -W`, with a result file as the third
argument, **not** by executing the binary directly (that's the plain-
CLI-binary approach that was tried and rejected — see CLAUDE.md):

```bash
rm -f /tmp/olat-test-result.txt
open -W -a "$HOME/Library/Application Support/OLATTransfer/OLATFinderHelper.app" --args check-window "/Volumes/webdav/" /tmp/olat-test-result.txt
cat /tmp/olat-test-result.txt
```

The first real Finder-touching call after this should prompt for
Automation permission (a proper dialog naming **OLATFinderHelper**) —
approve it, then check **System Settings → Privacy & Security →
Automation** for that entry. If instead it fails silently with `-1743` and
**no dialog ever appears**, check the Info.plist has
`NSAppleEventsUsageDescription` set (it's a hard requirement — without it
macOS auto-denies without prompting at all, confirmed by testing). If you
instead only ever see it working under a generic **bash** or **Terminal**
entry with no **OLATFinderHelper** line appearing at all, the signature
likely reverted to ad-hoc (check `codesign -dv` again) or the cert's trust
got reset.

### 3.1 Trigger self-install

Run against a source that doesn't exist, so nothing actually transfers —
this only needs to get as far as a successful mount:

```bash
bash /Users/chat/local_git/OLATTransfer/olatTransfer.sh "/tmp/does-not-exist" "/Volumes/webdav"
```

Expect it to fail at `❌ Source directory not found` — that's fine, the
mount (and the stamp-touch + agent-install it triggers) already happened
before that check.

### 3.2 Verify the agent installed and is loaded

```bash
launchctl print "gui/$(id -u)/com.local.olattransfer.idle-eject" | grep -E "run interval|state"
cat ~/Library/LaunchAgents/com.local.olattransfer.idle-eject.plist
stat -f "%Sm  %N" "$HOME/Library/Application Support/OLATTransfer/last_used"
```

Expect a `run interval` matching `idle_poll_minutes * 60` from
`config.yml`, and a recent stamp-file mtime.

### 3.3 Fast end-to-end idle-disconnect test

Temporarily shrink the thresholds so you don't have to wait 10+ minutes:

```bash
cd /Users/chat/local_git/OLATTransfer
sed -i '' -E 's/^idle_disconnect_minutes:.*/idle_disconnect_minutes: 1/; s/^idle_poll_minutes:.*/idle_poll_minutes: 1/' config.yml
```

Re-run step 3.1's command once more so `ensure_idle_agent` picks up the new
poll interval and reinstalls:

```bash
bash /Users/chat/local_git/OLATTransfer/olatTransfer.sh "/tmp/does-not-exist" "/Volumes/webdav"
launchctl print "gui/$(id -u)/com.local.olattransfer.idle-eject" | grep "run interval"
```

Wait ~2–3 minutes without touching the script again, then check:

```bash
mount | grep lms.uzh.ch
cat ~/Library/Logs/OLATTransfer/idle-eject.log
```

Expect `mount` to print nothing (disconnected), and the log to end with
`Idle N min (>= 1 min): disconnected WebDAV.`

### 3.4 Reuse restarts the countdown

Run step 3.1's command again, then run it a second time *before* the
disconnect threshold elapses. Expect (via `mount` and log timestamps) that
disconnect happens ~1 minute after the *second* run, not the first.

### 3.5 Finder-window-open protection

1. With the volume mounted, open a Finder window on it and leave it open.
2. Wait for the idle threshold to pass.
3. Check the log:
   ```bash
   tail -5 ~/Library/Logs/OLATTransfer/idle-eject.log
   ```
   Expect `Idle N min (>= ... min) but a Finder window is open on the
   volume; skipping eject, will retry next poll.` — the volume and window
   should stay put while the window remains open.
4. Close the Finder window and wait one more poll interval. Expect it to
   disconnect normally on the next check.

**If this ever regresses** (the volume gets disconnected/the window closes
despite being open), the fastest way to debug is calling the compiled
helper the same way `call_finder_helper` does, while the window is open:

```bash
rm -f /tmp/olat-test-result.txt
open -W -a "$HOME/Library/Application Support/OLATTransfer/OLATFinderHelper.app" --args check-window "/Volumes/webdav/" /tmp/olat-test-result.txt
cat /tmp/olat-test-result.txt
```

This should print a plain number ≥ 1 if a window is open on the volume (or
an `ERROR: {NSAppleScriptErrorNumber = "-1743"; ...}` if the
**OLATFinderHelper** Automation permission hasn't been granted yet — see
3.0). A past bug in the underlying AppleScript (before it moved into
`olat-finder-helper.swift`): iterating with `repeat with w in windows`
instead of by index made every window throw `Can't make «class fvtg» ...
into type alias`, silently swallowed by a `try`, so the check always
reported "no window open" without ever surfacing an error. If you need to
inspect that more directly, add `log p` / `on error errMsg` lines inside
the AppleScript source string built in `olat-finder-helper.swift`'s
`check-window` case, rebuild (`rm` the compiled app so
`ensure_finder_helper` recompiles it, or just re-run `swiftc` on it
directly), and re-run the command above.

### 3.6 TTL self-uninstall

```bash
cd /Users/chat/local_git/OLATTransfer
sed -i '' -E 's/^idle_agent_ttl_hours:.*/idle_agent_ttl_hours: 0/' config.yml
bash /Users/chat/local_git/OLATTransfer/olatTransfer.sh "/tmp/does-not-exist" "/Volumes/webdav"
```

Wait one poll interval (`idle_poll_minutes` from `config.yml`, currently
still whatever step 3.3 left it at), then check:

```bash
ls ~/Library/LaunchAgents/com.local.olattransfer.idle-eject.plist
launchctl print "gui/$(id -u)/com.local.olattransfer.idle-eject"
tail -3 ~/Library/Logs/OLATTransfer/idle-eject.log
```

Expect: `ls` reports no such file, `launchctl print` reports "could not
find service," and the log ends with `...idle-eject agent uninstalled
itself. It will reinstall on next use.`

Then confirm it reinstalls automatically:

```bash
bash /Users/chat/local_git/OLATTransfer/olatTransfer.sh "/tmp/does-not-exist" "/Volumes/webdav"
launchctl print "gui/$(id -u)/com.local.olattransfer.idle-eject" | grep "run interval"
```

**Past bug here**: the self-uninstall code used to run `launchctl bootout`
*before* deleting its own plist and logging the uninstall. Since this
script is itself that job's running invocation, bootout-ing it terminated
the process immediately, so the plist deletion and final log line silently
never ran (the eject beforehand still succeeded and got logged, making it
look like it worked). If a future edit reintroduces this, symptom is: the
"ejected WebDAV before self-uninstall" log line appears but the plist file
never actually goes away. Fix is to keep file cleanup + logging before
`launchctl bootout`, not after.

### 3.7 Cleanup — restore real config values

```bash
cd /Users/chat/local_git/OLATTransfer
git checkout config.yml
bash /Users/chat/local_git/OLATTransfer/olatTransfer.sh "/tmp/does-not-exist" "/Volumes/webdav"
```

The last run picks up the real `idle_poll_minutes: 5` /
`idle_disconnect_minutes: 10` / `idle_agent_ttl_hours: 12` and reinstalls
the agent with those.

## 4. The `/webdav/` mount on the real server

The offline suite replaces Finder and the mount table, so check these once by
hand after touching the mount or eject code:

1. Eject every OLAT volume, then run any transfer with `-n`. `mount | grep
   lms.uzh.ch` should show `https://lms.uzh.ch/webdav/ on /Volumes/webdav`.
2. Run it again: it should say `WebDAV is already mounted at /Volumes/webdav.`
3. Run a `.command` file that still has a `/Volumes/lms.uzh.ch/webdav/...`
   path (with `-n`): same result as with the new path.
4. Run it with `-d` (no `-n` needed for the eject): the volume should be gone
   from `mount`.
