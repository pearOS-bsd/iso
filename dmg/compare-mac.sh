#!/bin/sh
# sh compare-mac.sh BINDIR   (on a Mac, BINDIR = the output of build.sh)
# The same images in both directions, Apple's hdiutil against ours:
#   A) Apple's hdiutil writes an image of every format, ours (dmgtool extract) reads it, the files are compared with the source folder
#   B) ours writes an image of every format, Apple's hdiutil verifies, attaches and detaches it, the files at the mount point are compared with the source folder
# Prints "same" or "DIFFERENT" per case and the counts at the end; exit 1 if any case differs.
B="$(cd "$1" && pwd)"; A=/usr/bin/hdiutil; T="$(mktemp -d)"; same=0; diff_=0
trap 'rm -rf "$T"' EXIT
sums() { (cd "$1" && find . -type f ! -path './.fseventsd/*' ! -path './.Trashes/*' ! -name .DS_Store ! -name '.metadata_never_index' ! -name '.VolumeIcon.icns' -exec shasum -a 256 {} + | LC_ALL=C sort -k2); }
res() { if [ "$1" = 0 ]; then same=$((same + 1)); echo "same       $2"; else diff_=$((diff_ + 1)); echo "DIFFERENT  $2"; fi; }
mkdir -p "$T/src/sub"
seq 1 200000 > "$T/src/numbers.txt"; dd if=/dev/urandom of="$T/src/sub/rand.bin" bs=1024 count=300 2>/dev/null
dd if=/dev/zero of="$T/src/sub/zero.bin" bs=1024 count=3000 2>/dev/null; printf 'hello\n' > "$T/src/sub/h llo.txt"; ln -s numbers.txt "$T/src/link"
sums "$T/src" > "$T/want"
echo "Apple: $($A version 2>/dev/null | head -1)"
for f in UDZO UDBZ ULFO ULMO UDRO UDRW; do
	# A: Apple writes, ours reads
	rm -f "$T/a-$f.dmg"; rm -rf "$T/xa"
	if $A create -quiet -fs HFS+ -srcfolder "$T/src" -volname "Cmp $f" -format $f "$T/a-$f" >"$T/log" 2>&1; then
		"$B/dmgtool" extract "$T/a-$f.dmg" "$T/xa" >"$T/log" 2>&1; rc=$?
		if [ $rc = 0 ] && sums "$T/xa" | diff "$T/want" - >"$T/d" 2>&1 && [ "$(readlink "$T/xa/link")" = numbers.txt ]; then res 0 "A $f: Apple writes, ours reads (files and symlink equal)"
		else res 1 "A $f: Apple writes, ours reads (rc=$rc)"; head -5 "$T/d" "$T/log" 2>/dev/null; fi
		"$B/dmgtool" info "$T/a-$f.dmg" 2>/dev/null | grep -q "^volume: Cmp $f\$" && res 0 "A $f: volume name read by ours" || res 1 "A $f: volume name read by ours"
	else echo "skip       A $f: Apple cannot write it here: $(head -1 "$T/log")"; fi
	# B: ours writes, Apple reads
	rm -f "$T/o-$f.dmg"
	if "$B/hdiutil" create -quiet -srcfolder "$T/src" -volname "Cmp $f" -format $f "$T/o-$f" >"$T/log" 2>&1; then
		if $A verify "$T/o-$f.dmg" >"$T/log" 2>&1; then res 0 "B $f: Apple verifies ours"; else res 1 "B $f: Apple verifies ours"; tail -4 "$T/log"; fi
		rm -rf "$T/m"; mkdir "$T/m"
		if $A attach -nobrowse -readonly -noverify -mountpoint "$T/m" "$T/o-$f.dmg" >"$T/log" 2>&1; then
			if sums "$T/m" | diff "$T/want" - >"$T/d" 2>&1 && [ "$(readlink "$T/m/link")" = numbers.txt ]; then res 0 "B $f: Apple attaches ours, files and symlink equal"
			else res 1 "B $f: Apple attaches ours, files differ"; head -5 "$T/d"; fi
			$A detach "$T/m" -force >/dev/null 2>&1
		else res 1 "B $f: Apple attaches ours"; head -3 "$T/log"; fi
	else res 1 "B $f: ours writes it"; head -3 "$T/log"; fi
done
if [ -n "$DIAG" ]; then
	echo "--- diag: blkx headers and plst; Apple's image without plst; ours with Apple's plst"
	python3 - "$T/a-UDRO.dmg" "$T/o-UDRO.dmg" "$T" <<'PY'
import struct, sys, re, base64
a, o, t = sys.argv[1:4]
def parse(path):
    d = open(path, 'rb').read(); k = d[-512:]
    off, ln = struct.unpack('>QQ', k[216:232])
    x = d[off:off + ln].decode('latin1')
    return d, off, ln, x
def datas(x):
    return [base64.b64decode(re.sub(r'\s', '', m)) for m in re.findall(r'<data>([^<]*)</data>', x)]
def write(name, d, off, x):
    k = bytearray(d[-512:]); body = d[:off] + x.encode('latin1')
    k[216:232] = struct.pack('>QQ', off, len(x))
    open(t + '/v-' + name + '.dmg', 'wb').write(body + bytes(k))
da, offa, lna, xa = parse(a); do, offo, lno, xo = parse(o)
for nm, xx in (('apple', xa), ('ours', xo)):
    ds = datas(xx)
    print(nm, 'blkx count', len(ds))
    for b in ds[:5]:
        print(' ', len(b), b[:204].hex() if len(b) > 100 else b.hex())
print('apple plst', datas(xa)[-1].hex())
print('apple koly', da[-512:][:128].hex()); print('ours koly', do[-512:][:128].hex())
# Apple's without plst
x1 = re.sub(r'\s*<key>plst</key>\s*<array>.*?</array>', '', xa, flags=re.S)
write('apple-noplst', da, offa, x1)
# ours with Apple's plst
plst = xa[xa.index('<key>plst</key>'):xa.index('</array>', xa.index('<key>plst</key>')) + 8]
x2 = xo.replace('\t\t</array>\n\t</dict>', '\t\t</array>\n\t\t' + plst + '\n\t</dict>', 1)
write('ours-plst', do, offo, x2)
PY
	for v in apple-noplst ours-plst; do echo "== $v"; $A imageinfo "$T/v-$v.dmg" 2>&1 | head -3; done
fi
# the output of attach, the same image: Apple's -plist keys against ours (our device is a record, see hdiutil.sh)
rm -rf "$T/m1" "$T/m2"; mkdir "$T/m1" "$T/m2"
$A attach -plist -nobrowse -readonly -mountpoint "$T/m1" "$T/a-UDZO.dmg" 2>/dev/null | grep -o '<key>[^<]*</key>' | sort -u > "$T/k-apple"
HDIUTIL_STATE="$T/state" "$B/hdiutil" attach -plist -nobrowse -mountpoint "$T/m2" "$T/a-UDZO.dmg" 2>/dev/null | grep -o '<key>[^<]*</key>' | sort -u > "$T/k-ours"
$A detach "$T/m1" -force >/dev/null 2>&1; HDIUTIL_STATE="$T/state" "$B/hdiutil" detach "$T/m2" >/dev/null 2>&1
if diff "$T/k-apple" "$T/k-ours" >"$T/d"; then res 0 "attach -plist: same keys"; else res 1 "attach -plist: keys differ (apple < > ours)"; cat "$T/d"; fi
echo "$same same, $diff_ different"
[ "$diff_" = 0 ]
