#!/bin/sh
# sh compare-mac.sh BINDIR: on a Mac, the same questions to Apple's tools and to ours, outputs diffed.
# Needs Apple's mkbom, lsbom, pkgbuild, pkgutil and installer (/usr/bin, /usr/sbin).  BINDIR has our mkbom, lsbom, installer.
set -u
B="$(cd "$1" && pwd)"; T="$(mktemp -d)"; fail=0
mkdir -p "$T/t/d" "$T/t/e" "$T/t/empty"; echo hello > "$T/t/d/f"; chmod 755 "$T/t/d/f"; ln -s d/f "$T/t/l"; ln -s /nowhere "$T/t/dangling"
i=0; while [ $i -lt 700 ]; do echo $i > "$T/t/e/file$i"; i=$((i+1)); done
check() { # name, apple-output-file, our-output-file
	if diff "$2" "$3" > "$T/diff"; then echo "same: $1"; else echo "DIFFERENT: $1"; head -20 "$T/diff"; fail=1; fi
}
# 1. our lsbom reads the bom of Apple's mkbom, as Apple's lsbom does
/usr/bin/mkbom "$T/t" "$T/apple.bom"
/usr/bin/lsbom "$T/apple.bom" | sort > "$T/a1"; "$B/lsbom" "$T/apple.bom" | sort > "$T/o1"; check "lsbom of Apple's bom" "$T/a1" "$T/o1"
/usr/bin/lsbom -s "$T/apple.bom" > "$T/a1"; "$B/lsbom" -s "$T/apple.bom" > "$T/o1"; check "lsbom -s of Apple's bom (order too)" "$T/a1" "$T/o1"
for o in -f -d -l; do /usr/bin/lsbom $o "$T/apple.bom" | sort > "$T/a1"; "$B/lsbom" $o "$T/apple.bom" | sort > "$T/o1"; check "lsbom $o" "$T/a1" "$T/o1"; done
# 2. Apple's lsbom reads the bom of our mkbom
"$B/mkbom" "$T/t" "$T/our.bom"
/usr/bin/lsbom "$T/our.bom" | sort > "$T/a2"; /usr/bin/lsbom "$T/apple.bom" | sort > "$T/a1"; check "Apple's lsbom: our bom against Apple's bom" "$T/a1" "$T/a2"
/usr/bin/lsbom -s "$T/our.bom" | sort > "$T/a2"; /usr/bin/lsbom -s "$T/apple.bom" | sort > "$T/a1"; check "Apple's lsbom -s: our bom against Apple's bom" "$T/a1" "$T/a2"
# 3. a package made by Apple's pkgbuild: Apple's pkgutil and ours read the same bom
mkdir -p "$T/root/usr/local/pearcheck" && cp -R "$T/t/." "$T/root/usr/local/pearcheck/"
/usr/bin/pkgbuild --root "$T/root" --identifier org.pearos.check --version 1.0 "$T/check.pkg" > /dev/null 2>&1
/usr/sbin/pkgutil --expand "$T/check.pkg" "$T/x" > /dev/null 2>&1 && {
	/usr/bin/lsbom "$T/x/Bom" | sort > "$T/a3"; "$B/lsbom" "$T/x/Bom" | sort > "$T/o3"; check "lsbom of the Bom of a pkgbuild package" "$T/a3" "$T/o3"
}
# 3b. lsbom -p, one parameter at a time and a few together
for s in m M u g U G s S t T c L; do echo "Apple -p $s:"; /usr/bin/lsbom -p $s "$T/apple.bom" | sed -n '1,4p;6,7p;$p' | cat -et | cut -c1-80; done
/usr/bin/lsbom -p fmug "$T/apple.bom" | sed -n '1,4p' | cat -et
for s in f F m M u g U G s S t T c l L fm fMUGs fsc; do /usr/bin/lsbom -p $s "$T/apple.bom" > "$T/a3"; "$B/lsbom" -p $s "$T/apple.bom" > "$T/o3"; check "lsbom -p $s" "$T/a3" "$T/o3"; done
# 3c. pkgutil --expand (same tree, same bytes), --payload-files
rm -rf "$T/xa" "$T/xo"; /usr/sbin/pkgutil --expand "$T/check.pkg" "$T/xa" >/dev/null 2>&1; "$B/pkgutil" --expand "$T/check.pkg" "$T/xo"
(cd "$T/xa" && find . | sort) > "$T/a3"; (cd "$T/xo" && find . | sort) > "$T/o3"; check "pkgutil --expand: files" "$T/a3" "$T/o3"
diff -r "$T/xa" "$T/xo" > "$T/a3" 2>&1; echo "expand tree bytes: $(wc -l < "$T/a3") differing lines"; head -5 "$T/a3"
/usr/sbin/pkgutil --payload-files "$T/check.pkg" > "$T/a3" 2>&1; "$B/pkgutil" --payload-files "$T/check.pkg" > "$T/o3" 2>&1; check "pkgutil --payload-files" "$T/a3" "$T/o3"
/usr/sbin/pkgutil --check-signature "$T/check.pkg" > "$T/a3" 2>&1; "$B/pkgutil" --check-signature "$T/check.pkg" > "$T/o3" 2>&1; check "pkgutil --check-signature (unsigned)" "$T/a3" "$T/o3"
# 4. our installer into a folder, then the files must be those Apple's pkgutil lists for the package
mkdir -p "$T/vol"
"$B/installer" -pkg "$T/check.pkg" -target "$T/vol" > "$T/inst.out" 2>&1; cat "$T/inst.out"
[ "$(cat "$T/vol/usr/local/pearcheck/d/f")" = hello ] || { echo "DIFFERENT: installed file"; fail=1; }
/usr/bin/lsbom -s "$T/x/Bom" | sed 's|^\./||' | sort > "$T/a4"
/usr/bin/lsbom -s "$T/vol/var/db/receipts/org.pearos.check.bom" 2>/dev/null | sed 's|^\./||' | sort | sed 's|^|usr/local/pearcheck/|;s|/\.$||' > "$T/o4"
cmp "$T/x/Bom" "$T/vol/var/db/receipts/org.pearos.check.bom" && echo "same: receipt bom is the package's own Bom" || { echo "DIFFERENT: receipt bom is not the package's Bom"; fail=1; }
echo "receipt bom as read by Apple's lsbom:"; /usr/bin/lsbom "$T/vol/var/db/receipts/org.pearos.check.bom" | head -5
# 5. Apple's installer installs the package on this Mac (runner: passwordless sudo); Apple's pkgutil and ours read the receipt it wrote
if sudo -n true 2>/dev/null; then
	sudo /usr/sbin/installer -pkg "$T/check.pkg" -target / > "$T/ainst.out" 2>&1; tail -2 "$T/ainst.out"
	/usr/sbin/pkgutil --pkgs=org.pearos.check > "$T/a5"; "$B/pkgutil" --pkgs=org.pearos.check > "$T/o5"; check "pkgutil --pkgs=REGEX" "$T/a5" "$T/o5"
	/usr/sbin/pkgutil --pkg-info org.pearos.check | grep -v '^install-time' > "$T/a5"; "$B/pkgutil" --pkg-info org.pearos.check | grep -v '^install-time' > "$T/o5"; check "pkgutil --pkg-info" "$T/a5" "$T/o5"
	/usr/sbin/pkgutil --files org.pearos.check | sort > "$T/a5"; "$B/pkgutil" --files org.pearos.check | sort > "$T/o5"; check "pkgutil --files" "$T/a5" "$T/o5"
	/usr/sbin/pkgutil --files org.pearos.check --only-dirs | sort > "$T/a5"; "$B/pkgutil" --files org.pearos.check --only-dirs | sort > "$T/o5"; check "pkgutil --files --only-dirs" "$T/a5" "$T/o5"
	/usr/sbin/pkgutil --files org.pearos.check --only-files | sort > "$T/a5"; "$B/pkgutil" --files org.pearos.check --only-files | sort > "$T/o5"; check "pkgutil --files --only-files" "$T/a5" "$T/o5"
	/usr/sbin/pkgutil --file-info /usr/local/pearcheck/d/f | grep -v install-time > "$T/a5"; "$B/pkgutil" --file-info /usr/local/pearcheck/d/f | grep -v install-time > "$T/o5"; check "pkgutil --file-info" "$T/a5" "$T/o5"
	echo "Apple's receipt plist keys:"; plutil -p /var/db/receipts/org.pearos.check.plist; echo "ours (installed into a folder):"; plutil -p "$T/vol/var/db/receipts/org.pearos.check.plist"
	echo "== Apple probe: installed receipt =="; /usr/sbin/pkgutil --pkg-groups org.pearos.check 2>&1 | head -3; /usr/sbin/pkgutil --export-plist org.pearos.check 2>&1 | head -40; /usr/sbin/pkgutil --pkg-info-plist org.pearos.check 2>&1 | head -20; /usr/sbin/pkgutil --groups 2>&1 | head -3
	sudo /usr/sbin/pkgutil --forget org.pearos.check; sudo rm -rf /usr/local/pearcheck
fi
# 6. evidence for the open gaps (printed, not compared): what Apple's tools do, so ours can follow
echo "== Apple probe: mkbom -i =="; printf './\n./d\n./d/f\n' > "$T/list"; /usr/bin/mkbom -i "$T/list" "$T/ilist.bom" 2>&1 | head -3; ls -l "$T/ilist.bom" 2>&1 | cut -c1-60
printf '%s\t%s\n' . 40755 d 40755 d/f 100755 > /dev/null
echo "== Apple probe: mkbom -i fed with lsbom output =="; /usr/bin/lsbom "$T/apple.bom" > "$T/list2"; cat -et "$T/list2" | head -6
/usr/bin/mkbom -i "$T/list2" "$T/ilist2.bom" 2>&1 | head -3; /usr/bin/lsbom "$T/ilist2.bom" 2>&1 | head -8; /usr/bin/lsbom "$T/ilist2.bom" | sort > "$T/a6"; /usr/bin/lsbom "$T/apple.bom" | sort > "$T/b6"; diff "$T/a6" "$T/b6" > /dev/null && echo "mkbom -i of lsbom output == original bom listing"; /usr/bin/lsbom -s "$T/ilist2.bom" | head -3
echo "== Apple probe: pkgutil --pkg-groups =="; /usr/sbin/pkgutil --pkg-groups "$T/check.pkg" 2>&1 | head -5
echo "== Apple probe: pkgutil --check-signature =="; /usr/sbin/pkgutil --check-signature "$T/check.pkg" 2>&1 | head -6
echo "== Apple probe: pkgutil --export-plist =="; /usr/sbin/pkgutil --export-plist org.pearos.check 2>&1 | head -8
echo "== Apple probe: pkgutil --unlink =="; /usr/sbin/pkgutil --unlink org.pearos.check 2>&1 | head -3
echo "== Apple probe: pkgutil --help =="; /usr/sbin/pkgutil --help 2>&1 | head -60
rm -rf "$T"; exit $fail
