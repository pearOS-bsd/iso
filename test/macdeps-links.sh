#!/bin/sh
# link_files of rc.d/wsbsd_macdeps: files at the top of a folder and below it both become links to files (not a folder with the link inside)
H="$(cd "$(dirname "$0")/.." && pwd)"; T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
eval "$(sed -n '/^link_files()$/,/^}$/p' "$H/overlay/etc-rc.d-wsbsd_macdeps")"
mkdir -p "$T/src/a.component/Contents" "$T/dst"
echo top > "$T/src/Glass.aiff"; echo deep > "$T/src/a.component/Contents/Info.plist"; echo space > "$T/src/a.component/Contents/two words"
link_files "$T/src" "$T/dst"; link_files "$T/src" "$T/dst"	# twice: the second time changes nothing
bad=0
for f in Glass.aiff a.component/Contents/Info.plist "a.component/Contents/two words"; do
	[ -L "$T/dst/$f" ] && cmp -s "$T/dst/$f" "$T/src/$f" || { echo "FAIL: $f"; bad=1; }
done
[ "$(find "$T/dst" -type l | wc -l)" -eq 3 ] || { echo "FAIL: number of links"; bad=1; }
[ $bad = 0 ] && echo "macdeps links: ok"
exit $bad
