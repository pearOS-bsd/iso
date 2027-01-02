#!/bin/sh
# The image has its own sandbox profiles for the programs that cannot start without one, and a cache disk with the Mac's replaces them.
# Without the pboard profile the Mac's pasteboard server exits, and the desktop programs crash in a loop.
H="$(cd "$(dirname "$0")/.." && pwd)"; T="$(mktemp -d)"
fail=0
for n in com.apple.pboard com.apple.securityd; do
	grep -q '^(version 1)$' "$H/data/sandbox/$n.sb" || { echo "FAIL: no profile $n"; fail=1; }
done
grep -q 'data/sandbox' "$H/build.sh" || { echo "FAIL: build.sh does not install data/sandbox"; fail=1; }
eval "$(sed -n '/^link_files()$/,/^}$/p' "$H/launchd/libexec/wsbsd_macdeps")"
mkdir -p "$T/mac" "$T/image"
echo mac > "$T/mac/com.apple.pboard.sb"; cp "$H/data/sandbox/com.apple.pboard.sb" "$H/data/sandbox/com.apple.securityd.sb" "$T/image/"
link_files "$T/mac" "$T/image"
[ "$(cat "$T/image/com.apple.pboard.sb")" = mac ] || { echo "FAIL: the Mac's profile does not replace ours"; fail=1; }
[ -f "$T/image/com.apple.securityd.sb" ] && [ ! -L "$T/image/com.apple.securityd.sb" ] || { echo "FAIL: ours is gone where the Mac has none"; fail=1; }
# the temporary folder is left to the system's cleaner
[ $fail = 0 ] && echo "ok: sandbox profiles"
exit $fail
