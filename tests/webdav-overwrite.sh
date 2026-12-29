#!/bin/bash
# Does overwriting files over a real macOS WebDAV mount reach the server intact?
# Uses a throwaway WebDAV server on this Mac (wsgidav via uvx) and the real
# olatTransfer.sh; no OLAT, Keychain or Finder. Takes a few seconds.
#   /bin/bash tests/webdav-overwrite.sh
# The "plain rsync" line shows whether macOS still has the bug that
# empty_changed_files in olatTransfer.sh works around (it does in 27.3).

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
T="$(mktemp -d)" || exit 1
PORT=$((20000 + RANDOM % 20000))
mkdir -p "$T/home/Library/Logs/OLATTransfer" "$T/root" "$T/mnt" "$T/src"
uvx --with cheroot wsgidav --host 127.0.0.1 --port $PORT --root "$T/root" --auth anonymous > "$T/server.log" 2>&1 &
SERVER=$!
cleanup() {
    /sbin/umount "$T/mnt" 2>/dev/null || /usr/sbin/diskutil unmount force "$T/mnt" >/dev/null 2>&1
    kill "$SERVER" 2>/dev/null
    /sbin/mount | grep -qF "$T/mnt" || rm -rf "$T"
}
trap cleanup EXIT
for _ in $(seq 60); do curl -s -o /dev/null "http://127.0.0.1:$PORT/" && break; sleep 0.5; done

# name old-size new-size
CASES="longer 16543 16544
shorter 60000 40000
same 50000 50000
grow 5000 3000000
new 0 60000"
fill() { head -c "$2" /dev/zero | tr '\0' "$1"; }
while read -r n old new; do
    for k in plain tool size; do
        mkdir -p "$T/root/$k" "$T/src/$k"
        [[ $old -gt 0 ]] && fill O "$old" > "$T/root/$k/$n.bin"
        fill N "$new" > "$T/src/$k/$n.bin"
    done
done <<< "$CASES"
rm "$T/src/size/same.bin" "$T/root/size/same.bin"   # skipped by --size-only on purpose
/sbin/mount_webdav -S "http://127.0.0.1:$PORT/" "$T/mnt" || { echo "cannot mount"; exit 2; }

cat > "$T/stubs.sh" <<STUBS
WEBDAV_PREFIX="$T/mnt"
mount_table() { echo "https://lms.uzh.ch/webdav/ on $T/mnt (webdav, x)"; }
ensure_finder_helper() { :; }
ensure_idle_agent() { :; }
STUBS
sed "s|source \"\$SCRIPT_DIR/olat-common.sh\"|source \"$REPO/olat-common.sh\"; source \"$T/stubs.sh\"|" "$REPO/olatTransfer.sh" > "$T/tool.sh"
export HOME="$T/home"
/usr/bin/rsync -rlvi --inplace --checksum "$T/src/plain/" "$T/mnt/plain/" >/dev/null
/bin/bash "$T/tool.sh" -c -m "*" "$T/src/tool" "$T/mnt/tool" > "$T/tool.log" 2>&1 || cat "$T/tool.log"
/bin/bash "$T/tool.sh" "$T/src/size" "$T/mnt/size" > "$T/size.log" 2>&1 || cat "$T/size.log"
sleep 3
compare() { diff -rq -x '._*' "$T/src/$1" "$T/root/$1"; }
FAIL=0
compare tool && echo "ok    olatTransfer.sh -c: server has the new content" || { echo "FAIL  olatTransfer.sh -c"; FAIL=1; }
compare size && echo "ok    olatTransfer.sh (size only): server has the new content" || { echo "FAIL  olatTransfer.sh (size only)"; FAIL=1; }
compare plain >/dev/null && echo "info  plain rsync --checksum works: the macOS bug is gone" || echo "info  plain rsync --checksum still corrupts files (macOS bug present)"
exit $FAIL
