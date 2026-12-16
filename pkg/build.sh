#!/bin/sh
# sh build.sh OUTDIR -> OUTDIR/installer, pkgutil, lsbom, mkbom (installs .pkg packages, asks their receipts, lists and makes bills of materials, with the command lines of the Mac's).  FreeBSD or Linux; libxml2, zlib, liblzma.
set -e
H="$(cd "$(dirname "$0")" && pwd)"; O="${1:-$H/out}"; mkdir -p "$O"
"${CXX:-c++}" -std=c++20 -O2 $(pkg-config --cflags libxml-2.0 liblzma 2>/dev/null || pkg-config --cflags libxml-2.0) -I"$H/src" -o "$O/installer" "$H/src/installer.cpp" "$H/src/package.cpp" "$H/src/bom.cpp" $(pkg-config --libs libxml-2.0) -lz -llzma $(pkg-config --libs-only-L liblzma 2>/dev/null)
for t in mkbom lsbom; do "${CXX:-c++}" -std=c++20 -O2 -I"$H/src" -o "$O/$t" "$H/src/$t.cpp" "$H/src/bom.cpp"; done
"${CXX:-c++}" -std=c++20 -O2 $(pkg-config --cflags libxml-2.0 liblzma 2>/dev/null || pkg-config --cflags libxml-2.0) -I"$H/src" -o "$O/pkgutil" "$H/src/pkgutil.cpp" "$H/src/package.cpp" "$H/src/bom.cpp" $(pkg-config --libs libxml-2.0) -lz -llzma $(pkg-config --libs-only-L liblzma 2>/dev/null)
