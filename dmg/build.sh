#!/bin/sh
# sh build.sh OUTDIR -> OUTDIR/dmgtool (reads .dmg images) and OUTDIR/hdiutil (attach, detach: hdiutil.sh) and OUTDIR/hdiutil-core (makes, converts and verifies them, with the command line of the Mac's).  FreeBSD or Linux.
# Needs zlib, bzip2, liblzma (in the base system of FreeBSD) and ICU (hdiutil: the names of HFS+ are stored decomposed).
set -e
H="$(cd "$(dirname "$0")" && pwd)"; O="${1:-$H/out}"; mkdir -p "$O/obj"
CC="${CC:-cc}"; CXX="${CXX:-c++}"
[ "$(uname -s)" = FreeBSD ] && { INC="-I/usr/local/include"; LIB="-L/usr/local/lib"; } || { INC=""; LIB=""; }
Z=""
for f in lzfse_decode lzfse_decode_base lzfse_encode lzfse_encode_base lzfse_fse lzvn_decode_base lzvn_encode_base; do
	"$CC" -O2 -c "$H/upstream/lzfse/$f.c" -o "$O/obj/$f.o"; Z="$Z $O/obj/$f.o"
done
"$CC" -O2 -Wall -I"$H" $INC -o "$O/dmgtool" "$H/dmgtool.c" $Z $LIB -lz -lbz2 -llzma
U="$H/upstream/reef-hdiutil"
"$CC" -O2 -c "$H/bzip2-name.c" -o "$O/obj/bzip2-name.o"
# upstream/ stays unchanged: a chunk of zeros is written as ZeroFill (0) like Apple's hdiutil does, not as Ignore (2), which Apple's verify and attach reject (found by diag-udif.py)
sed -e 's/return Ignore;/return ZeroFill;/' -e 's/lzma_alone_encoder(&stream, &options) == LZMA_OK/lzma_easy_encoder(\&stream, level > 0 ? std::min(level, 9) : 6, LZMA_CHECK_CRC64) == LZMA_OK/' -e 's/put32(koly + 488, 1);/put32(koly + 488, partitions.size() > 1 ? 1 : 2);/' "$U/udif.cpp" > "$O/obj/udif-pear.cpp"
"$CXX" -std=c++20 -O2 -Ddlopen=pear_dlopen $INC -I"$U" -c "$O/obj/udif-pear.cpp" -o "$O/obj/udif.o"
"$CXX" -std=c++20 -O2 $INC -o "$O/hdiutil-core" "$U/main.cpp" "$U/tree.cpp" "$U/hfs.cpp" "$U/optical.cpp" "$O/obj/udif.o" "$O/obj/bzip2-name.o" $Z $LIB -licuuc -lz -llzma -lpthread -ldl
rm -rf "$O/obj"
install -m 755 "$H/hdiutil.sh" "$O/hdiutil"
