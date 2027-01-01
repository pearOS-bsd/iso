#!/bin/sh
# launchd/libexec: a session start gives every home ~/Library/Containers and ~/Library/Group Containers, also a home that already exists (the open panel's view service dies without the first).
set -eu
HERE="$(cd "$(dirname "$0")/.." && pwd)"; T=$(mktemp -d)
sed -n '/^home_library()/,/^}/p' "$HERE/launchd/libexec/common.sh" > "$T/fn.sh"
. "$T/fn.sh"
U=$(id -un)
# a home kept from an older image: a Desktop and a Library with a file, no Containers
mkdir -p "$T/old/Desktop" "$T/old/Library/Preferences"; chmod 755 "$T/old/Library"; echo k > "$T/old/Library/Preferences/a"
home_library "$T/old" "$U"
home_library "$T/old" "$U"
for d in "$T/old/Library/Containers" "$T/old/Library/Group Containers"; do
	[ -n "$(find "$d" -maxdepth 0 -type d -perm 700)" ] || { echo "FAIL: $d"; exit 1; }
done
[ "$(cat "$T/old/Library/Preferences/a")" = k ] || { echo "FAIL: a file is gone"; exit 1; }
[ -n "$(find "$T/old/Library" -maxdepth 0 -perm 755)" ] || { echo "FAIL: the mode of an existing Library changed"; exit 1; }
# a new home
mkdir "$T/new"; home_library "$T/new" "$U"
[ -d "$T/new/Library/Containers" ] || { echo "FAIL: a new home has no Containers"; exit 1; }
# the call is outside the "no Desktop yet" branch of session_start
grep -q '^		home_library "$H" "$U"$' "$HERE/launchd/libexec/macdesktop" || { echo "FAIL: session_start does not call home_library"; exit 1; }
echo "home Library folders: ok"
