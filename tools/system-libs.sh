#!/bin/sh
# SPDX-License-Identifier: BSD-2-Clause
# Makes pearOS' own /usr/lib (libsystem tools/full.sh, staged by build.sh in /usr/share/pearos/system-root) the system libraries of an image root:
#   sh tools/system-libs.sh ROOT
# Every library goes to its Mac path (/usr/lib, /usr/lib/system), our dyld to /usr/lib/dyld, and the frameworks of the system root to
# /System/Library/Frameworks where the image has no file of that name.  What was added is listed in /usr/share/pearos/system-libs.list:
# boot/wsbsd_macdeps takes these files out again when the Mac's cache disk is attached, so that path is unchanged.
# The ELF launcher that was /usr/lib/dyld stays at /usr/local/libexec/dyld; the property lists that named it are changed.
# docs: development/USR-LIB-SYSTEM.md ("The system libraries by default").
set -e
R="${1:?usage: system-libs.sh ROOT}"; S="$R/usr/share/pearos/system-root"; L="$R/usr/share/pearos/system-libs.list"
[ -f "$S/usr/lib/libSystem.B.dylib" ] && [ -f "$S/usr/lib/dyld" ] || { echo "system-libs: no system root in $R"; exit 1; }
: > "$L"
# $1: a path below the system root; installed unless the image already has a file (not a directory) of that name
add()
{
	if [ -e "$R/$1" ] || [ -L "$R/$1" ]; then echo "system-libs: the image keeps its own /$1"; return 0; fi
	mkdir -p "$R/$(dirname "$1")"
	cp -P "$S/$1" "$R/$1"
	echo "/$1" >> "$L"
}
for f in $(cd "$S" && find usr/lib -name '*.dylib' \( -type f -o -type l \) | sort); do add "$f"; done
if [ -d "$S/System/Library/Frameworks" ]; then
	for f in $(cd "$S" && find System/Library/Frameworks \( -type f -o -type l \) | sort); do add "$f"; done
fi
# /usr/lib/dyld is the Mach-O dyld, as on a Mac
for f in "$R"/System/Library/LaunchAgents/*.plist "$R"/System/Library/LaunchDaemons/*.plist; do
	[ -f "$f" ] && [ ! -L "$f" ] || continue
	grep -q '<string>/usr/lib/dyld</string>' "$f" || continue
	sed 's#<string>/usr/lib/dyld</string>#<string>/usr/local/libexec/dyld</string>#' "$f" > "$f.new" && cat "$f.new" > "$f"; rm -f "$f.new"
done
rm -f "$R/usr/lib/dyld"; install -m 755 "$S/usr/lib/dyld" "$R/usr/lib/dyld"
echo "system-libs: $(wc -l < "$L" | tr -d ' ') files of pearOS' system libraries are the image's own"
