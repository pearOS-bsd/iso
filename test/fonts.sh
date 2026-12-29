#!/bin/sh
# The font switch of boot/wsbsd_macdeps: with "mac" the Mac's fonts replace the image's file by file (and the others stay), with "own" nothing of the Mac's is copied.
H="$(cd "$(dirname "$0")/.." && pwd)"; T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
eval "$(sed -n '/^mac_fonts()/,/^}/p' "$H/launchd/libexec/wsbsd_macdeps")"
bad=0
mkdir -p "$T/mac/Supplemental"; echo apple > "$T/mac/SFNS.ttf"; echo apple > "$T/mac/Supplemental/Charter.ttc"
for mode in mac own; do
	rm -rf "$T/img"; mkdir -p "$T/img/Supplemental"; echo pear > "$T/img/SFNS.ttf"; echo pear > "$T/img/Menlo.ttc"
	mac_fonts "$T/mac" "$T/img" $mode
	want=apple; [ $mode = own ] && want=pear
	[ "$(cat "$T/img/SFNS.ttf")" = $want ] || { echo "FAIL $mode: SFNS.ttf"; bad=1; }
	[ "$(cat "$T/img/Menlo.ttc")" = pear ] || { echo "FAIL $mode: a font the disk does not have was lost"; bad=1; }
done
# a link (the CJK names share one file): the disk's font takes the link's place, the shared file stays; a link the disk has no file for stays
echo cjk > "$T/shared"; rm -rf "$T/img"; mkdir -p "$T/img"; ln -s ../shared "$T/img/SFNS.ttf"; ln -s ../shared "$T/img/Gothic.ttc"
mac_fonts "$T/mac" "$T/img" mac
[ "$(cat "$T/img/SFNS.ttf")" = apple ] && [ "$(cat "$T/shared")" = cjk ] && [ -L "$T/img/Gothic.ttc" ] || { echo "FAIL: a linked font"; bad=1; }
mac_fonts "$T/nothing" "$T/img" mac || { echo "FAIL: a disk without Fonts"; bad=1; }
grep -q 'mac_fonts /System/Volumes/Fonts /tmp/big/sl/Fonts' "$H/launchd/libexec/wsbsd_macdeps" || { echo "FAIL: the boot script does not call mac_fonts"; bad=1; }
[ $bad = 0 ] && echo "font switch: ok"
exit $bad
