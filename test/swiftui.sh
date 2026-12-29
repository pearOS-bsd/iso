#!/bin/sh
# tools/swiftui.sh: our SwiftUI goes to /usr/local/lib/pear-swiftui, never to Apple's path; the boot switch wsbsd_swiftui.
set -e
H="$(cd "$(dirname "$0")/.." && pwd)"; T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
mkdir -p "$T/in/SwiftUI.framework/Versions/A/Resources" "$T/in/licenses" "$T/root" "$T/work"
echo binary > "$T/in/SwiftUI.framework/Versions/A/SwiftUI"; echo plist > "$T/in/SwiftUI.framework/Versions/A/Resources/Info.plist"; echo MIT > "$T/in/licenses/LICENSE"
tar -C "$T/in" -czf "$T/s.tar.gz" SwiftUI.framework licenses
SWIFTUI_TARBALL="$T/s.tar.gz" sh "$H/tools/swiftui.sh" "$T/root" "$T/work" amd64
[ -s "$T/root/usr/local/lib/pear-swiftui/SwiftUI.framework/Versions/A/SwiftUI" ] || { echo "FAIL: not installed"; exit 1; }
[ -s "$T/root/usr/local/lib/pear-swiftui/SwiftUI.framework/Versions/Current/Resources/Info.plist" ] || { echo "FAIL: no resources"; exit 1; }
[ ! -e "$T/root/System" ] || { echo "FAIL: something went to Apple's path"; exit 1; }
[ -f "$T/root/usr/local/share/licenses/swiftui/LICENSE" ] || { echo "FAIL: no licence"; exit 1; }
SWIFTUI_TARBALL="$T/s.tar.gz" sh "$H/tools/swiftui.sh" "$T/arm" "$T/work" arm64
[ ! -e "$T/arm" ] || { echo "FAIL: installed on arm64"; exit 1; }
grep -q '^wsbsd_swiftui="own"' "$H/launchd/pearos.conf"
grep -qF ': ${wsbsd_swiftui:=own}' "$H/launchd/libexec/wsbsd_macdeps"
grep -qF '/var/run/pear-swiftui.off' "$H/launchd/libexec/wsbsd_macdeps"
echo ok
