#!/bin/sh
# sh test.sh BINDIR: a folder into an image of every compression hdiutil writes, read back by dmgtool, compared byte for byte.
# Images made by the Mac's hdiutil are read the same way:  sh test.sh BINDIR IMAGE.dmg SHA256SUMS  (the list of `shasum -a 256` run in the source folder)
set -e
B="$(cd "$1" && pwd)"; T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
sums() { (cd "$1" && find . -type f -exec sh -c 'for f; do if command -v sha256 >/dev/null; then echo "$(sha256 -q "$f")  $f"; else sha256sum "$f"; fi; done' sh {} + | LC_ALL=C sort -k2); }
if [ -n "$2" ]; then
	"$B/dmgtool" extract "$2" "$T/x" >/dev/null
	sums "$T/x" | grep -v -e '\./\.fseventsd/' -e '\./\.Trashes' >"$T/got"
	LC_ALL=C sort -k2 "$3" | diff - "$T/got" && echo "ok $(basename "$2")"
	exit
fi
mkdir -p "$T/src/sub"
seq 1 200000 > "$T/src/numbers.txt"; dd if=/dev/urandom of="$T/src/sub/rand.bin" bs=1024 count=300 2>/dev/null
dd if=/dev/zero of="$T/src/sub/zero.bin" bs=1024 count=3000 2>/dev/null; printf 'hello\n' > "$T/src/sub/h llo.txt"; ln -s numbers.txt "$T/src/link"
sums "$T/src" > "$T/want"
for f in UDZO UDBZ ULFO ULMO UDRO; do
	"$B/hdiutil" create -quiet -srcfolder "$T/src" -volname "Pear $f" -format $f "$T/$f" >/dev/null
	"$B/hdiutil" verify -quiet "$T/$f.dmg"
	"$B/dmgtool" info "$T/$f.dmg" | grep -q "^volume: Pear $f\$"
	rm -rf "$T/x"; "$B/dmgtool" extract "$T/$f.dmg" "$T/x" >/dev/null 2>&1
	sums "$T/x" | diff "$T/want" -
	[ "$(readlink "$T/x/link")" = numbers.txt ]
	echo "ok $f"
done
# attach / detach (the volume is opened by extraction): the files appear at the mount point, info lists it, detach removes it
export HDIUTIL_STATE="$T/state"
out="$("$B/hdiutil" attach -nobrowse -mountpoint "$T/mnt" "$T/UDZO.dmg")"
[ "$out" = "/dev/disk4s1	Apple_HFS	$T/mnt" ]
sums "$T/mnt" | diff "$T/want" -
"$B/hdiutil" info | grep -q "$T/mnt"
"$B/hdiutil" attach -plist -mountpoint "$T/mnt2" "$T/ULFO.dmg" | grep -q "<string>$T/mnt2</string>"
[ "$("$B/hdiutil" detach "$T/mnt")" = '"disk4" ejected.' ] && [ ! -e "$T/mnt" ] && [ -d "$T/mnt2" ]
"$B/hdiutil" detach disk5 >/dev/null && [ ! -e "$T/mnt2" ]
! "$B/hdiutil" detach disk9 2>/dev/null
"$B/hdiutil" verify -quiet "$T/UDZO.dmg"     # other verbs reach hdiutil-core
echo "ok attach, info, detach"
