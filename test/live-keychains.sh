#!/bin/sh
# rc.d/wsbsd_overlay: on a read-only root the directories securityd and trustd write are put in memory, with their files and modes; a writable root is left alone.
set -e
HERE="$(cd "$(dirname "$0")/.." && pwd)"; T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
F="$HERE/overlay/etc-rc.d-wsbsd_overlay"
sed -n '/^memdir()/,/^}/p' "$F" | sed "s|/var/run/memdir.tar|$T/memdir.tar|g" > "$T/fn.sh"
. "$T/fn.sh"
mkdir -p "$T/db/keys"; chmod 700 "$T/db/keys"; echo k > "$T/db/keys/a"
# the stand-in for mount: a new empty file system hides what was there
mount() { [ $# = 0 ] && return 0; for last; do :; done; rm -rf "${last:?}"/*; }
memdir "$T/db"
[ "$(cat "$T/db/keys/a")" = k ] || { echo "FAIL: the files are gone"; exit 1; }
[ -n "$(find "$T/db/keys" -maxdepth 0 -perm 700)" ] || { echo "FAIL: the mode changed"; exit 1; }
for d in /private/var/db /private/var/protected /Library/Keychains; do grep -q "for d in .*$d" "$F" || { echo "FAIL: $d is not put in memory"; exit 1; }; done
grep -q 'grep -q read-only' "$F" || { echo "FAIL: not limited to a read-only root"; exit 1; }
echo "live keychain directories: ok"
