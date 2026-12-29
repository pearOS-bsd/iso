#!/bin/sh
# input_methods of wsbsd_macdeps: the input source cache and the programs of the jobs are copied from the disk, and the launch agent plist is a stub that never starts anything
set -eu
H=$(cd "$(dirname "$0")/.." && pwd)
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
eval "$(sed -n '/^input_methods()$/,/^}$/p' "$H/launchd/libexec/wsbsd_macdeps")"
fail() { echo "input-methods: $*"; exit 1; }
S=$T/disk D=$T/sl
A=Frameworks/InputMethodKit.framework/Versions/A/Resources/imklaunchagent
P=CoreServices/TextInputSwitcher.app/Contents/MacOS/TextInputSwitcher

# a disk without the cache: nothing is made
mkdir -p "$S" "$D"
input_methods "$S" "$D"
[ -z "$(ls -A "$D")" ] || fail "files were made without the input source cache"

mkdir -p "$S/Caches" "$S/${A%/*}" "$S/${P%/*}" "$D/${A%/*}"
echo cache > "$S/Caches/com.apple.IntlDataCache.le"
echo kbdx > "$S/Caches/com.apple.IntlDataCache.le.kbdx"
echo agent > "$S/$A"
echo switcher > "$S/$P"
ln -s "$S/$A" "$D/$A"
input_methods "$S" "$D"
cmp -s "$S/Caches/com.apple.IntlDataCache.le" "$D/Caches/com.apple.IntlDataCache.le" || fail "no IntlDataCache.le"
cmp -s "$S/Caches/com.apple.IntlDataCache.le.kbdx" "$D/Caches/com.apple.IntlDataCache.le.kbdx" || fail "no IntlDataCache.le.kbdx"
for p in "$A" "$P"; do
	[ -f "$D/$p" ] && [ ! -L "$D/$p" ] && [ -x "$D/$p" ] || fail "$p is not a real program"
done
[ "$(cat "$S/$A")" = agent ] || fail "the link into the disk was written through"
L=$D/LaunchAgents/com.apple.imklaunchagent.plist
[ -f "$L" ] || fail "no launch agent plist"
grep -qE 'RunAtLoad|KeepAlive|MachServices' "$L" && fail "the plist of the session launchd must be a stub"
echo ok
