#!/bin/sh
# SPDX-License-Identifier: BSD-2-Clause
# The Swift runtime libraries of /usr/lib/swift (pearOS-bsd/swift-runtime, release swift-6.3.3) into the image root:
#   sh tools/swift-runtime.sh ROOT WORK [ARCH]    SWIFT_TARBALL=<file> uses a local copy of swift-runtime-x86_64.tar.gz
# dyld takes a file of /usr/lib/swift over the shared cache's copy, so what is installed here is what Mac programs run.  A library
# that lacks a name the cache's frameworks import (usr/share/pearos/swift-incomplete.txt, made with the archive) would leave them
# with a poisoned pointer: it is installed only aside, in /usr/local/lib/pear-swift, for a run without Apple's cache.
# boot/wsbsd_macdeps removes ours from the boot's copy of /usr/lib when pearos.conf wsbsd_swift="mac".
set -e
ROOT=$1; W=$2
ARCH=${3:-$(uname -m)}
case "$ARCH" in
	amd64|x86_64) DEFAULT_SWIFT=own ;;
	*) DEFAULT_SWIFT=mac ;;
esac
case "${SWIFT:-$DEFAULT_SWIFT}" in
	mac) exit 0 ;;
	own)
		[ "$DEFAULT_SWIFT" = own ] || { echo "swift-runtime: SWIFT=own requires an x86_64 image ($ARCH requested)" >&2; exit 1; } ;;
	*) echo "SWIFT must be own or mac" >&2; exit 1 ;;
esac
T=${SWIFT_TARBALL:-$W/swift-runtime-x86_64.tar.gz}
[ -f "$T" ] || curl -fsSL --retry 3 -o "$T" https://github.com/pearOS-bsd/swift-runtime/releases/download/swift-6.3.3/swift-runtime-x86_64.tar.gz
rm -rf "$W/swift-runtime"; mkdir -p "$W/swift-runtime"
tar -xzf "$T" -C "$W/swift-runtime"
X=$W/swift-runtime
[ -s "$X/usr/lib/swift/libswiftCore.dylib" ] || { echo "swift-runtime: the archive has no libswiftCore" >&2; exit 1; }
install -d "$ROOT/usr/lib/swift" "$ROOT/usr/share/pearos" "$ROOT/usr/local/lib/pear-swift" "$ROOT/usr/local/share/licenses/swift-runtime"
install -m 644 "$X/usr/share/pearos/swift-incomplete.txt" "$ROOT/usr/share/pearos/swift-incomplete.txt"
cp "$X"/usr/local/share/licenses/swift-runtime/* "$ROOT/usr/local/share/licenses/swift-runtime/"
: > "$ROOT/usr/share/pearos/swift-installed.txt"
for f in "$X"/usr/lib/swift/*.dylib; do
	n=${f##*/}
	if grep -qx "$n" "$X/usr/share/pearos/swift-incomplete.txt"; then
		install -m 755 "$f" "$ROOT/usr/local/lib/pear-swift/$n"
	else
		rm -f "$ROOT/usr/lib/swift/$n"
		install -m 755 "$f" "$ROOT/usr/lib/swift/$n"
		# the shared cache has no libswiftRemoteMirror (on a Mac it is a file only): ours stays with wsbsd_swift="mac" too
		[ "$n" = libswiftRemoteMirror.dylib ] || echo "$n" >> "$ROOT/usr/share/pearos/swift-installed.txt"
	fi
done
echo "swift runtime: $(wc -l < "$ROOT/usr/share/pearos/swift-installed.txt" | tr -d ' ') libraries in /usr/lib/swift, aside: $(ls "$ROOT/usr/local/lib/pear-swift" | tr '\n' ' ')"
