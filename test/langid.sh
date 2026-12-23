#!/bin/sh
# tools/langid.sh: our langid.inv by default (pinned release), the Mac's file with LANGID=mac
set -e
here=$(cd "$(dirname "$0")/.." && pwd)
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
mkdir -p "$t/root/usr/share/langid"
sh "$here/tools/langid.sh" "$t/root" "$t"
[ -d "$t/root/usr/share/langid" ] && [ ! -L "$t/root/usr/share/langid" ] && [ -s "$t/root/usr/share/langid/langid.inv" ] || { echo "own: no file"; exit 1; }
LANGID=mac sh "$here/tools/langid.sh" "$t/root" "$t"
[ "$(readlink "$t/root/usr/share/langid")" = /System/Volumes/usr/share/langid ] || { echo "mac: no link"; exit 1; }
sh "$here/tools/langid.sh" "$t/root" "$t"
[ -s "$t/root/usr/share/langid/langid.inv" ] || { echo "own after mac: no file"; exit 1; }
if LANGID=other sh "$here/tools/langid.sh" "$t/root" "$t" 2>/dev/null; then echo "a bad value passed"; exit 1; fi
echo ok
