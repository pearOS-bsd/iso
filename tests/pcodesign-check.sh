#!/bin/sh
# Signs the programs of tests/pcodesign with tools/pcodesign.py and compares the result byte for byte with what the Mac's own codesign made of the same
# unsigned programs (expect-*; probe.c is the test program, built on a Mac with `clang -Wl,-sectcreate,__TEXT,__info_plist,probe.plist` and `codesign --remove-signature`;
# the expectations come from `codesign --force -s - [-i ID] [--entitlements FILE]`, macOS 26.7.2).  Exit 1 on the first difference.   sh tests/pcodesign-check.sh
set -e
H="$(cd "$(dirname "$0")/.." && pwd)"; T="$H/tests/pcodesign"; O="${TMPDIR:-/tmp}/pcodesign-check.$$"; mkdir -p "$O"
fail=0
check() { # name input expected [pcodesign args]
	n=$1; in=$2; ex=$3; shift 3
	python3 "$H/tools/pcodesign.py" -o "$O/$n" "$@" "$T/$in" >/dev/null
	if cmp -s "$O/$n" "$T/$ex"; then echo "ok   $n"; else echo "FAIL $n: differs from the Mac's codesign"; fail=1; fi
}
check ident     plain.unsigned    expect-ident   -i my.ident.x
check plist     withplist.unsigned expect-plist
check sandbox   withplist.unsigned expect-sandbox -e "$T/sandbox.ent"
check rich      withplist.unsigned expect-rich    -e "$T/rich.ent"
check groups    withplist.unsigned expect-groups  -e "$T/groups.ent"
check flags     withplist.unsigned expect-flags   -e "$T/flags.ent"
rm -rf "$O"
exit $fail
