#!/bin/sh
# boot/wsbsd_overlay and pearos_private: on a read-only root the directories securityd and trustd write are in memory, with their files and modes; a writable root is left alone.
set -e
HERE="$(cd "$(dirname "$0")/.." && pwd)"; T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
F="$HERE/launchd/libexec/wsbsd_overlay"
sed -n '/^memdir()/,/^}/p' "$F" | sed "s|/var/run/memdir.tar|$T/memdir.tar|g" > "$T/fn.sh"
. "$T/fn.sh"
mkdir -p "$T/db/keys"; chmod 700 "$T/db/keys"; echo k > "$T/db/keys/a"
# the stand-in for mount: a new empty file system hides what was there
mount() { [ $# = 0 ] && return 0; for last; do :; done; rm -rf "${last:?}"/*; }
memdir "$T/db"
[ "$(cat "$T/db/keys/a")" = k ] || { echo "FAIL: the files are gone"; exit 1; }
[ -n "$(find "$T/db/keys" -maxdepth 0 -perm 700)" ] || { echo "FAIL: the mode changed"; exit 1; }
grep -q "memdir /Library/Keychains" "$F" || { echo "FAIL: /Library/Keychains is not put in memory"; exit 1; }
# /private/var as a whole is in memory before (the boot task private-volumes)
grep -q "private/var" "$HERE/launchd/libexec/pearos_private" || { echo "FAIL: /private/var is not put in memory"; exit 1; }
grep -q 'grep -q read-only' "$F" || { echo "FAIL: not limited to a read-only root"; exit 1; }
echo "live keychain directories: ok"
