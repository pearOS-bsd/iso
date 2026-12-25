#!/bin/sh
# tools/swift-runtime.sh: complete libraries go to /usr/lib/swift, incomplete ones aside; the boot switch wsbsd_swift="mac"
# takes ours out of the boot's copy of /usr/lib and leaves every other file.
set -e
H="$(cd "$(dirname "$0")/.." && pwd)"; T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
mkdir -p "$T/a/usr/lib/swift" "$T/a/usr/share/pearos" "$T/a/usr/local/share/licenses/swift-runtime" "$T/root/usr/lib/swift" "$T/work"
for n in libswiftCore libswiftDarwin libswiftos libswiftRemoteMirror; do echo $n > "$T/a/usr/lib/swift/$n.dylib"; done
echo libswiftos.dylib > "$T/a/usr/share/pearos/swift-incomplete.txt"
echo x > "$T/a/usr/local/share/licenses/swift-runtime/LICENSE"
tar -C "$T/a" -czf "$T/s.tgz" usr
SWIFT= SWIFT_TARBALL=$T/s.tgz sh "$H/tools/swift-runtime.sh" "$T/root" "$T/work" amd64 >/dev/null
[ -f "$T/root/usr/lib/swift/libswiftCore.dylib" ] && [ -f "$T/root/usr/lib/swift/libswiftDarwin.dylib" ] || { echo "FAIL: not installed"; exit 1; }
[ ! -e "$T/root/usr/lib/swift/libswiftos.dylib" ] && [ -f "$T/root/usr/local/lib/pear-swift/libswiftos.dylib" ] || { echo "FAIL: an incomplete library is in /usr/lib/swift"; exit 1; }
grep -q RemoteMirror "$T/root/usr/share/pearos/swift-installed.txt" && { echo "FAIL: RemoteMirror would be removed by the switch"; exit 1; }
# the switch, with the paths of the test
echo other > "$T/root/usr/lib/swift/libswiftOther.dylib"
eval "$(sed -n '/^swift_runtime_off()$/,/^}$/p' "$H/launchd/libexec/wsbsd_macdeps")"
swift_runtime_off "$T/root/usr/share/pearos/swift-installed.txt" "$T/root/usr/lib/swift"
[ ! -e "$T/root/usr/lib/swift/libswiftCore.dylib" ] && [ -f "$T/root/usr/lib/swift/libswiftOther.dylib" ] || { echo "FAIL: switch"; exit 1; }
grep -q '^wsbsd_swift="own"' "$H/launchd/pearos.conf"
grep -qF ': ${wsbsd_swift:=own}' "$H/launchd/libexec/wsbsd_macdeps"
grep -qF 'CL=$SW${CL:+:$CL}' "$H/launchd/libexec/wsbsd_macdeps"
grep -qF 'tools/swift-runtime.sh" "$ROOT" "$WORK" "$ARCH"' "$H/build.sh"

# Only amd64 has a pearOS Swift runtime. Overrides must never install the x86_64 archive in arm64.
SWIFT= SWIFT_TARBALL=$T/s.tgz sh "$H/tools/swift-runtime.sh" "$T/arm" "$T/work" aarch64
SWIFT=mac SWIFT_TARBALL=$T/s.tgz sh "$H/tools/swift-runtime.sh" "$T/mac" "$T/work" amd64
[ ! -e "$T/arm/usr/lib/swift" ] && [ ! -e "$T/mac/usr/lib/swift" ] || { echo "FAIL: skipped runtime was installed"; exit 1; }
if SWIFT=own SWIFT_TARBALL=$T/s.tgz sh "$H/tools/swift-runtime.sh" "$T/arm" "$T/work" aarch64 2> "$T/err"; then
	echo "FAIL: SWIFT=own was accepted for arm64"
	exit 1
fi
grep -qF 'SWIFT=own requires an x86_64 image' "$T/err"
echo ok
