#!/bin/sh
# plist_key of rc.d/wsbsd_macdeps: the string value of a key, on the same line or the next; nothing for another type; fast on a large plist
H="$(cd "$(dirname "$0")/.." && pwd)"; T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
eval "$(sed -n '/^plist_key()$/,/^}$/p' "$H/overlay/etc-rc.d-wsbsd_macdeps")"
{
	printf '<?xml version="1.0"?>\n<plist version="1.0">\n<dict>\n'
	i=0; while [ $i -lt 3000 ]; do printf '\t<key>Other%s</key>\n\t<string>value %s</string>\n' $i $i; i=$((i+1)); done
	printf '\t<key>Flag</key>\n\t<true/>\n\t<key>CFBundleIconFile</key>\n\t<string>App Icon</string>\n</dict>\n</plist>\n'
} > "$T/next.plist"
printf '<plist><dict><key>CFBundleIconFile</key><string>one</string><key>CFBundleIconName</key> <string>two</string></dict></plist>\n' > "$T/line.plist"
bad=0
check() { [ "$(plist_key "$1" "$2")" = "$3" ] || { echo "FAIL: $2 of ${1##*/}: '$(plist_key "$1" "$2")'"; bad=1; }; }
s=$(date +%s)
check "$T/next.plist" CFBundleIconFile "App Icon"
check "$T/next.plist" Flag ""
check "$T/next.plist" Missing ""
check "$T/line.plist" CFBundleIconFile one
check "$T/line.plist" CFBundleIconName two
[ $(($(date +%s) - s)) -le 3 ] || { echo "FAIL: slow"; bad=1; }
[ $bad = 0 ] && echo "macdeps plist: ok"
exit $bad
