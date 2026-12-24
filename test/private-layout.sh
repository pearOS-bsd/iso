#!/bin/sh
# /etc, /var, /tmp are links into /private (tools/macfs.py private): the merge keeps the content of both, the live one winning; the boot script parses.
set -e
H="$(cd "$(dirname "$0")/.." && pwd)"; T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
mkdir -p "$T/etc/rc.d" "$T/private/etc/pam.d" "$T/var/db" "$T/private/var/db/mds" "$T/tmp"
echo live > "$T/etc/passwd"; echo stale > "$T/private/etc/passwd"; echo only > "$T/private/etc/pam.d/login"; chmod 1777 "$T/tmp"
python3 "$H/tools/macfs.py" private "$T" >/dev/null
python3 "$H/tools/macfs.py" private "$T" >/dev/null	# a second run changes nothing
for d in etc var tmp; do [ "$(readlink "$T/$d")" = "private/$d" ] || { echo "FAIL /$d is not a link into /private"; exit 1; }; done
[ "$(cat "$T/etc/passwd")" = live ] && [ "$(cat "$T/etc/pam.d/login")" = only ] && [ -d "$T/etc/rc.d" ] && [ -d "$T/var/db/mds" ] || { echo "FAIL content lost in the merge"; exit 1; }
[ -k "$T/private/tmp" ] || { echo "FAIL /private/tmp lost its mode"; exit 1; }
sh -n "$H/overlay/etc-rc.d-pearos_private"
echo "ok private layout"
