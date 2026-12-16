#!/bin/sh
# sh test.sh BINDIR: packages made by test/mkpkg.py, installed with `installer` into a folder as the target volume (no root needed), checked file by file.
set -e
H="$(cd "$(dirname "$0")" && pwd)"; B="$(cd "$1" && pwd)"; T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
mkdir "$T/p" "$T/v" "$T/v/usr" "$T/v/usr/local" "$T/v/usr/local/etc"
chmod 700 "$T/v/usr/local/etc"; echo keep > "$T/v/usr/local/etc/other"
python3 "$H/test/mkpkg.py" "$T/p"
mode() { ls -ld "$1" | cut -c1-10; }
[ "$("$B/installer" -pkginfo -pkg "$T/p/good.pkg")" = Good ]
"$B/installer" -pkg "$T/p/good.pkg" -target "$T/v" > "$T/out"
grep -q "installer: The install was successful." "$T/out"
[ "$(cat "$T/v/Applications/A.app/run")" = binary ] && [ -x "$T/v/Applications/A.app/run" ] && [ "$(readlink "$T/v/Applications/A.app/link")" = run ]
[ "$(cat "$T/v/usr/local/bin/tool")" = "tool 2" ] && [ "$(cat "$T/v/usr/local/etc/conf")" = x=1 ] && [ "$(mode "$T/v/usr/local/etc/conf")" = -rw------- ]
[ "$(mode "$T/v/usr/local/etc")" = drwx------ ] && [ "$(cat "$T/v/usr/local/etc/other")" = keep ]
[ "$(cat "$T/v/pre.log")" = "pre $T/v/usr/local $T/v" ] && [ "$(cat "$T/v/post.log")" = "tool 2" ]
python3 -c 'import plistlib,sys; d=plistlib.load(open(sys.argv[1],"rb")); assert d["InstallPrefixPath"]=="usr/local" and d["InstallProcessName"]=="installer" and d["InstallDate"].year>=2026' "$T/v/var/db/receipts/org.example.tool.plist"
head -c 8 "$T/v/var/db/receipts/org.example.tool.plist" | grep -q bplist00
python3 -c 'import plistlib,sys; d=plistlib.load(open(sys.argv[1],"rb")); assert d["PackageIdentifier"]=="org.example.app" and d["PackageVersion"]=="1.2" and d["InstallPrefixPath"]=="/" and d["PackageFileName"]=="good.pkg"' "$T/v/var/db/receipts/org.example.app.plist"
echo "ok install (two components, pbzx and gzip payloads, scripts, receipts, existing folders kept)"
# again over itself
"$B/installer" -pkg "$T/p/good.pkg" -target "$T/v" > /dev/null; echo "ok reinstall"
rm -rf "$T/v/Applications"
! "$B/installer" -pkg "$T/p/fails.pkg" -target "$T/v" > /dev/null 2>&1; [ ! -e "$T/v/Applications" ] && [ ! -e "$T/v/var/db/receipts/org.example.fails.plist" ]
echo "ok a failing preinstall stops the installation"
! "$B/installer" -pkg "$T/p/protected.pkg" -target "$T/v" > /dev/null 2>&1; [ ! -e "$T/v/usr/bin/true" ]
echo "ok the folders of the system are protected"
"$B/installer" -pkg "$T/p/hostile.pkg" -target "$T/v" > /dev/null
[ ! -e "$T/escape" ] && [ ! -e "$T/escape2" ] && [ ! -e "$T/escape3" ] && [ "$(cat "$T/v/fine")" = yes ]
echo "ok nothing leaves the volume"
# receipts: the bill of materials beside the plist, read by lsbom and pkgutil
rm -rf "$T/v/Applications" "$T/v/usr/local/bin"
"$B/installer" -pkg "$T/p/good.pkg" -target "$T/v" > /dev/null
"$B/pkgutil" --volume "$T/v" --pkgs | grep -qx org.example.app
[ "$("$B/pkgutil" --volume "$T/v" --pkgs=tool)" = org.example.tool ]
"$B/pkgutil" --volume "$T/v" --pkg-info org.example.tool | grep -q '^location: usr/local$'
"$B/pkgutil" --volume "$T/v" --pkg-info org.example.app | grep -q '^package-id: org.example.app$'
"$B/pkgutil" --volume "$T/v" --files org.example.app | sort | tr '\n' ' ' | grep -q '^Applications Applications/A.app Applications/A.app/link Applications/A.app/run $'
"$B/pkgutil" --volume "$T/v" --files org.example.tool --only-files | sort | tr '\n' ' ' | grep -q '^bin/tool etc/conf $'
"$B/lsbom" -s "$T/v/var/db/receipts/org.example.tool.bom" | grep -q '^./bin/tool$'
"$B/lsbom" "$T/v/var/db/receipts/org.example.tool.bom" | grep -q "^./etc/conf	100600	.*	3	"
"$B/pkgutil" --volume "$T/v" --forget org.example.tool > /dev/null; [ ! -e "$T/v/var/db/receipts/org.example.tool.bom" ]
echo "ok receipts: .bom, pkgutil --pkgs --pkg-info --files --forget, lsbom"
# mkbom -> lsbom, with a big folder (several leaves) and a link
mkdir -p "$T/b/d" "$T/b/e"; echo hello > "$T/b/d/f"; ln -s d/f "$T/b/l"; i=0; while [ $i -lt 700 ]; do echo $i > "$T/b/e/file$i"; i=$((i+1)); done
"$B/mkbom" "$T/b" "$T/b.bom"
[ "$("$B/lsbom" -s "$T/b.bom" | wc -l)" -eq 705 ]
"$B/lsbom" "$T/b.bom" | grep -q "^./d/f	100[0-7]*	[0-9]*/[0-9]*	6	"
[ "$("$B/lsbom" "$T/b.bom" | grep '^./d/f' | cut -f5)" = "$(cksum "$T/b/d/f" | cut -d' ' -f1)" ]
"$B/lsbom" -l "$T/b.bom" | grep -q '^./l	'
echo "ok mkbom and lsbom (705 paths, checksum = cksum)"
"$B/lsbom" -l "$T/b.bom" | grep -q "^./l	120[0-7][0-7][0-7]	[0-9]*/[0-9]*	3	$(printf d/f | cksum | cut -d' ' -f1)	d/f$"
echo "ok a link lists its target"
# a receipt in the Mac's binary property list
python3 - "$T/v" <<'P'
import plistlib, datetime, sys
plistlib.dump({'InstallDate': datetime.datetime(2026, 12, 15, 10, 58, 10), 'InstallPrefixPath': '/', 'InstallProcessName': 'installer', 'PackageFileName': 'x.pkg',
    'PackageIdentifier': 'org.example.binary', 'PackageVersion': '3.4'}, open(sys.argv[1] + '/var/db/receipts/org.example.binary.plist', 'wb'), fmt=plistlib.FMT_BINARY)
P
"$B/pkgutil" --volume "$T/v" --pkg-info org.example.binary | tr '\n' ' ' | grep -q "^package-id: org.example.binary version: 3.4 volume: $T/v location: / install-time: 1797332290 $"
echo "ok pkgutil reads a binary property list receipt"
# pkgutil --expand, --payload-files, --file-info; lsbom -p
"$B/pkgutil" --expand "$T/p/good.pkg" "$T/exp"
[ -f "$T/exp/Distribution" ] || [ -f "$T/exp/PackageInfo" ] || [ -n "$(ls "$T/exp")" ]
! "$B/pkgutil" --expand "$T/p/good.pkg" "$T/exp" 2>/dev/null   # an existing folder is refused
"$B/pkgutil" --payload-files "$T/p/good.pkg" | grep -q 'A.app'
"$B/pkgutil" --volume "$T/v" --pkgs | grep -qx org.example.app
"$B/pkgutil" --volume "$T/v" --file-info "$T/v/Applications/A.app/run" | grep -q '^pkgid: org.example.app$'
[ "$("$B/lsbom" -p fs "$T/v/var/db/receipts/org.example.app.bom" | grep 'A.app/run')" = "$(printf './Applications/A.app/run\t')$("$B/lsbom" "$T/v/var/db/receipts/org.example.app.bom" | awk -F'\t' '$1=="./Applications/A.app/run"{print $4}')" ]
"$B/lsbom" -p fM "$T/v/var/db/receipts/org.example.app.bom" | grep -q '^./Applications/A.app/run	-r'
"$B/pkgutil" --check-signature "$T/p/good.pkg" | grep -q "Status: no signature"
echo "ok pkgutil --expand, --payload-files, --file-info, --check-signature, lsbom -p"
