#!/bin/sh
# An image without secinitd or containermanagerd is not made: libsecinit of a sandboxed program (QuickLookUIHelper when an application is opened) aborts without com.apple.secinitd.
# Runs the guard line of build.sh against a root with and without the programs.
set -u
cd "$(dirname "$0")/.."
guard="$(grep 'sandbox-daemons-required$' build.sh)"
[ -n "$guard" ] || { echo "FAIL: build.sh has no guard for secinitd and containermanagerd"; exit 1; }
T="$(mktemp -d)"; mkdir -p "$T/usr/libexec/pearos"; fail=0
run() { ( ROOT="$T"; WORK="$T"; PEAR_ALLOW_PARTIAL="${1:-}"; eval "$guard" ) >/dev/null 2>&1; }
run && { echo "FAIL: an image without secinitd was accepted"; fail=1; }
: > "$T/usr/libexec/pearos/secinitd"; chmod +x "$T/usr/libexec/pearos/secinitd"
run && { echo "FAIL: an image without containermanagerd was accepted"; fail=1; }
: > "$T/usr/libexec/pearos/containermanagerd"; chmod +x "$T/usr/libexec/pearos/containermanagerd"
run || { echo "FAIL: an image with both was refused"; fail=1; }
rm -f "$T/usr/libexec/pearos/secinitd" "$T/usr/libexec/pearos/containermanagerd"
run 1 || { echo "FAIL: PEAR_ALLOW_PARTIAL does not override"; fail=1; }
rmdir "$T/usr/libexec/pearos" "$T/usr/libexec" "$T/usr" "$T"
[ $fail = 0 ] && echo "ok: no image without secinitd and containermanagerd"
exit $fail
