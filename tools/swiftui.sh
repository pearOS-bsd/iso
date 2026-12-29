#!/bin/sh
# SPDX-License-Identifier: BSD-2-Clause
# Our SwiftUI (pearOS-bsd/SwiftUI, release swiftui-framework) into the image root:
#   sh tools/swiftui.sh ROOT WORK [ARCH]    SWIFTUI_TARBALL=<file> uses a local copy of swiftui-x86_64.tar.gz
# It goes to /usr/local/lib/pear-swiftui, not to Apple's path: pearOS' dyld gives it to a program when it defines every name the program
# imports from SwiftUI, without any DYLD_* variable; other programs keep the shared cache's (dyld repository, docs/SYSTEM-SWIFTUI.md).
# boot/wsbsd_macdeps turns it off when pearos.conf wsbsd_swiftui="mac".
set -e
ROOT=$1; W=$2
ARCH=${3:-$(uname -m)}
case "$ARCH" in
	amd64|x86_64) DEFAULT=own ;;
	*) DEFAULT=mac ;;
esac
case "${SWIFTUI:-$DEFAULT}" in
	mac) exit 0 ;;
	own)
		[ "$DEFAULT" = own ] || { echo "swiftui: SWIFTUI=own requires an x86_64 image ($ARCH requested)" >&2; exit 1; } ;;
	*) echo "SWIFTUI must be own or mac" >&2; exit 1 ;;
esac
T=${SWIFTUI_TARBALL:-$W/swiftui-x86_64.tar.gz}
[ -f "$T" ] || curl -fsSL --retry 3 -o "$T" https://github.com/pearOS-bsd/SwiftUI/releases/download/swiftui-framework/swiftui-x86_64.tar.gz
rm -rf "$W/swiftui"; mkdir -p "$W/swiftui"
tar -xzf "$T" -C "$W/swiftui"
F=$W/swiftui/SwiftUI.framework/Versions/A/SwiftUI
[ -s "$F" ] || { echo "swiftui: the archive has no SwiftUI.framework" >&2; exit 1; }
D=$ROOT/usr/local/lib/pear-swiftui/SwiftUI.framework/Versions/A
install -d "$D" "$ROOT/usr/local/share/licenses/swiftui"
install -m 755 "$F" "$D/SwiftUI"
# the class Apple's SwiftUICore (loaded for AppKit, e.g. for NSAlert) asks ours for
G=${F%/SwiftUI}/libPearAppleGlue.dylib
if [ -f "$G" ]; then install -m 755 "$G" "$D/libPearAppleGlue.dylib"; fi
# the bundle's resources (Info.plist org.pearos.SwiftUI, materials, strings), at the two places CFBundle looks: the image keeps no links
if [ -d "$W/swiftui/SwiftUI.framework/Versions/A/Resources" ]; then
	for r in "$D/Resources" "${D%/A}/Current/Resources"; do install -d "$r"; cp -R "$W/swiftui/SwiftUI.framework/Versions/A/Resources/." "$r/"; done
fi
cp "$W"/swiftui/licenses/* "$ROOT/usr/local/share/licenses/swiftui/"
echo "swiftui: ours in /usr/local/lib/pear-swiftui ($(wc -c < "$D/SwiftUI" | tr -d ' ') bytes)"
