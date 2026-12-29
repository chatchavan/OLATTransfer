# OLATTransfer
Script for macOS to transfer files to UZH OLAT

## Usage
```
olatTransfer.sh [-d] [-q] [-n] [-s] [-m <pattern>]... <source> <destination>
  One of source or destination must begin with /Volumes/webdav
  (= https://lms.uzh.ch/webdav/; the older /Volumes/lms.uzh.ch/webdav also works)
  -d   Execute the final eject and disconnect steps after transfer.
  -q   Quick push (upload only): only sync top-level source folders that
       contain a file changed within the lookback window (see config.yml).
       Never deletes remote files/folders; run a normal upload for that.
  -m   Pattern mode (upload or download): transfer only paths matching the
       rsync-wildcard pattern, relative to the source folder. Repeatable.
       Never deletes anything. Cannot be combined with -q.
  -n   Dry run: show what would be transferred, change nothing.
  -s   After an upload, delete the hidden ._name sidecar files the macOS
       WebDAV client may have created for the items just uploaded. Off by default.
  -b   Batch (unattended) run: no Finder dialog when mounting fails; the error
       is printed and the script exits non-zero.
  -c   Compare by checksum instead of size, so an edit that keeps a file's size
       is still sent (each matched remote file is read once).
  Upload example: olatTransfer.sh "/local/path" "/Volumes/webdav/remote/path"
  Download example: olatTransfer.sh "/Volumes/webdav/remote/path" "/local/path"
  Quick upload example: olatTransfer.sh -q "/local/path" "/Volumes/webdav/remote/path"
  Pattern download example: olatTransfer.sh -m "*/Participant Drop Box/a1.1" "/Volumes/webdav/.../Hand in" "/local/path"
```
*If you omit `-d`, the WebDAV volume remains mounted after the transfer.*

Exit status: 0 on success (rsync code 23, a partial transfer, also counts as success, as
before); rsync's own code when rsync fails; 1 for a bad command line, a Keychain or mount
failure, or a missing source or destination. Watcher Runner uses `-b -c -m <file>` to
upload one built page (`~/local_git/lecture-timeline-transformer/landing-page-updater/wr/`).

## Quick push (`-q`)

Uploading a whole course folder with plain rsync is slow because it has to
list every remote file over WebDAV, even when almost nothing changed since
last time (e.g. pushing this week's lecture material). `-q` speeds this up
by skipping the whole-tree comparison: it only looks at the local source,
picks the top-level folders (e.g. `w05-topic`) that contain a file modified
within the last N days, and uploads just those folders.

- The lookback window `N` is configured in [`config.yml`](config.yml)
  (`lookback_days`, default 14) — one setting shared by all courses.
- Quick push never passes `--delete`. If you rename or remove a folder
  locally, run a normal (non-`-q`) upload afterwards to reconcile the
  remote side — see [`example-upload.command`](example-upload.command).
- Loose files sitting directly in the source folder (not inside a
  subfolder) are not picked up by quick push, only files inside top-level
  subfolders are considered.
- See [`example-quick-upload.command`](example-quick-upload.command) for a
  template to copy per course, alongside your existing full-upload
  `.command` file.

## Pattern mode (`-m`)

Transfer only some paths, e.g. one assignment from every student's folder in
OLAT's *Hand in* folder:

```
olatTransfer.sh -m "*/Participant Drop Box/a1.1" \
    "/Volumes/webdav/coursefolders/<course>/_courseelementdata/Hand in" \
    "/Users/me/Desktop/a1.1"
```

- The pattern is relative to the **source** folder, uses rsync wildcards
  (`*` and `?` stay within one folder level, `[abc]` is a character set,
  `**` crosses levels) and `/` between folder levels. Escape a literal
  `* ? [ ] \` in a name with a backslash.
- Each level of the pattern is matched in turn, so only the folders on the
  way to a match are entered. Nothing else is read or transferred. A
  folder that matches at the last level is copied with everything in it.
- Students (or whatever `*` stands for) who lack the path are skipped; no
  empty folder is created for them.
- Works for download and upload. Never deletes anything, even for uploads.
  Repeat `-m` for several patterns. Not combinable with `-q`.
- Use `-n` first to see what would be transferred.
- macOS can make its WebDAV client write a hidden `._name` file next to
  files and folders on OLAT (it is how the client stores a
  `com.apple.provenance` attribute, and it only happens for processes that
  carry that attribute, e.g. runs started from the Claude app; a plain
  Terminal doesn't). Uploads already avoid most of it by not setting
  modification times or permissions (OLAT ignores them anyway). Add **`-s`**
  to also delete, after the upload, the sidecars of the new files and folders
  it just created. Without `-s` nothing is ever deleted. `-s` never touches
  other `._` files, and downloads don't need it.
- Offline tests: `/bin/bash tests/pattern-offline.sh`. The WebDAV-only checks
  are in [`docs-dev/webdav-test-plan.md`](docs-dev/webdav-test-plan.md).

## Rsync pattern maker (GUI)

`Ω run rsync-pattern-maker.command` (double-click) starts a small Electron app that builds
`.command` files for pattern transfers. Pick a source and a destination folder
(type, paste, drop or browse; one side must be on the mounted OLAT volume),
click folders in the source tree to build wildcard patterns (Literal, Any `*`
or Custom per level; right click a folder to set it as the source or destination root), and watch the preview of the destination update as you
type. Then Save the `.command`, or Dry-run / Run it from the app. The app
never transfers anything itself: it always runs `olatTransfer.sh`. The
WebDAV volume must already be mounted (any `olatTransfer.sh` run mounts it).

Needs Node and the shared Electron binary (see `gui/package.json`; first start
runs `npm install --ignore-scripts`). Design and behaviour:
[`docs-dev/rsync-pattern-maker-gui.md`](docs-dev/rsync-pattern-maker-gui.md). Tests:
`cd gui && npm test`.

### Standalone app for other Macs

`Ω build rsync-pattern-maker.command` (double-click), or `cd gui && npm run
package`, builds `gui/dist/Rsync pattern maker.app` and
`gui/dist/Rsync pattern maker-<version>-arm64.zip` (Apple silicon, macOS 26 or
later). The app needs neither this repository nor Node. It carries
`olatTransfer.sh`, its helper scripts, `config.yml` and a prebuilt
`OLATFinderHelper.app`. At each launch it installs them into
`~/Library/Application Support/OLATTransfer/scripts`, replacing changed scripts
but never an existing `config.yml`. Saved `.command` files point at that folder,
so they keep working when the app is moved or updated. To change the
quick-push or idle-disconnect settings for the app, edit the `config.yml` in that folder.

On the other Mac:

1. Unzip the file and move `Rsync pattern maker.app` to `/Applications`.
2. The app is ad-hoc signed, not notarized, so the first open is blocked.
   Open it once, then go to System Settings → Privacy & Security and click
   **Open Anyway**. Alternatively, run
   `xattr -dr com.apple.quarantine "/Applications/Rsync pattern maker.app"`.
3. Create the Keychain entry described under "Preparation".
4. On the first Run, macOS asks to let the app control Finder (to mount the
   volume). Saved `.command` files run in Terminal, which asks for the same
   permission.

## Idle auto-disconnect

Leaving the WebDAV connection mounted (the default when you omit `-d`) is
deliberate — it avoids reconnecting for every transfer, which is what keeps
you under UZH's connection-rate limit (see "Pragmatic choices" below). But a
connection left mounted forever is also not great, so `olatTransfer.sh`
automatically installs a small background helper the first time it runs
that disconnects the WebDAV volume on its own after it's been idle for a
while:

- After `idle_disconnect_minutes` (default 10, [`config.yml`](config.yml))
  with no `olatTransfer.sh` activity, it ejects the volume if still mounted.
  Any transfer — upload, download, or quick push — restarts this countdown.
- It checks every `idle_poll_minutes` (default 5). Change either value in
  `config.yml`; it takes effect the next time you run a transfer.
- Before ejecting, it checks whether any Finder window is currently open on
  the volume, and skips the eject (retrying on the next check) if so — it
  never disconnects out from under you while you're browsing it in Finder.
  This only recognizes Finder; another app with a file open from the volume
  isn't detected. If the eject itself still fails for some other reason
  (e.g. a file genuinely locked/in use), it likewise just logs that and
  quietly retries later — it never force-ejects.
- If `olatTransfer.sh` hasn't run at all for `idle_agent_ttl_hours` (default
  12), the helper disconnects the volume one last time and removes itself,
  rather than polling forever. It reinstalls automatically next time you
  run a transfer.
- This runs as a per-user background job (`com.local.olattransfer.idle-eject`
  in `~/Library/LaunchAgents/`), independent of whether any Terminal window
  is open. Activity is logged to `~/Library/Logs/OLATTransfer/idle-eject.log`
  (capped at 5 MB).
- The eject and Finder-window checks run through a small helper app,
  **OLATFinderHelper**, compiled automatically the first time you run
  `olatTransfer.sh` (from `olat-finder-helper.swift`, into
  `~/Library/Application Support/OLATTransfer/OLATFinderHelper.app`). This
  exists so macOS's Automation permission shows up as its own specific
  entry — **OLATFinderHelper** in
  **System Settings → Privacy & Security → Automation** — rather than as
  generic **bash**, which would otherwise cover every bash script on your
  Mac that happens to call `osascript`.
- **One-time manual step** to make that specific entry actually work:
  macOS only tracks a distinct Automation permission for code signed with
  a real (even self-signed) certificate — an ad-hoc-signed app doesn't
  get its own entry at all; it silently rides on whatever already-granted
  app invoked it (e.g. Terminal), which defeats the point. `olatTransfer.sh`
  auto-generates a local self-signed code-signing certificate ("OLATFinder-
  Helper Local Signing") the first time it runs, but **can't** set its
  trust settings itself — that needs an interactive approval macOS won't
  let a script grant on your behalf. To finish this once:
  1. Open **Keychain Access** → **login** keychain → **My Certificates**.
  2. Find **OLATFinderHelper Local Signing**, double-click it, expand
     **Trust**, set **Code Signing** to **Always Trust**, close the panel,
     and enter your password when prompted.
  3. Run `olatTransfer.sh` again — it re-signs `OLATFinderHelper.app` with
     that now-trusted certificate automatically. Check
     `~/Library/Logs/OLATTransfer/idle-eject.log` for a line ending in
     `signed with local identity 'OLATFinderHelper Local Signing'`.

  Until you do this, the helper still works (ad-hoc signed), it just can't
  get its own separate Automation entry.
- **The next time it actually needs to eject or check a Finder window
  after that**, you'll see a real, new **"OLATFinderHelper" would like to
  control "Finder"** permission dialog — approve it. That's expected and
  only happens once; after that it shows up as its own entry in
  **System Settings → Privacy & Security → Automation**, separate from
  Terminal or bash. If disconnects don't seem to be happening at all,
  check `~/Library/Logs/OLATTransfer/idle-eject.log`.

## Requirements
- Check if your macOS `rsync` supports the argument `--inplace`. This can be done by executing the following in the Terminal: `rsync --help | grep inplace`. It should show a line with `--inplace`.
- The Xcode Command Line Tools (for `swiftc`), to build OLATFinderHelper.app.
  Run `xcode-select --install` if `which swiftc` comes up empty. Without
  this, transfers still work — only the idle-eject Finder checks are
  affected (they log a warning and skip themselves).
- `openssl` (already on macOS, or from Homebrew) to generate the local
  code-signing certificate above. Without it, the helper stays ad-hoc
  signed permanently (logged as a warning) — transfers are unaffected.

## Preparation
- [Enable WebDAV access to OLAT.](https://docs.olat.uzh.ch/en/manual_how-to/webdav/webdav/)

- Add OLAT login information to the Apple Keychain app, in the item named `lms.uzh.ch`. The most transparent way to do this is to connect to OLAT WebDAV in Finder once.
   1. In Finder, use menu **Go** → **Connect to Server…**.
   2. Type the server name `https://lms.uzh.ch/webdav/`
   3. Click **Connect**.
   4. **Check** the "Remember this password in my keychain.", and type in your user name and password. (❗️WebDAV login info differs from the info you'd use when logging in on the OLAT website.)
   5. When successful, you will see a new Finder window open with folders such as `coursefolders`.
   6. You can now disconnect from the WebDAV by clicking ⏏ button on the Finder's side bar. (If you cannot find it, it's OK. Once you restart your computer, it will be disconnected automatically.)

- When you run the script for the first time, there will be several dialog boxes asking for permissions (folder access, Keychain access). In some dialog box, the "Always allow" will let you run this script without being asked for permission in the future.


## Pragmatic choices made in this script
- The script mounts `https://lms.uzh.ch/webdav/` (as `/Volumes/webdav`), not `https://lms.uzh.ch`, because OLAT staff report that the latter is unreliable. Files with the old `/Volumes/lms.uzh.ch/webdav/...` paths keep working: the path is translated. The script checks the server address in `mount`'s output, so another server's volume that is also called "webdav" is never used. An existing mount is reused.

- The script calls `rsync` with the `--size-only` argument. This means that if a file at the destination has the same size as the source, that file is not transferred. We chose this because the OLAT WebDAV server at UZH doesn't preserve modification time.

- By default, calling `olatTransfer.sh` without the option `-d` keeps the connection open. This prevents the client's IP from getting banned by UZH OLAT connection limits.