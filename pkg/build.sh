#!/bin/sh
# sh build.sh OUTDIR -> OUTDIR/installer (installs .pkg packages with the command line of the Mac's).  FreeBSD or Linux; libxml2, zlib, liblzma.
set -e
H="$(cd "$(dirname "$0")" && pwd)"; O="${1:-$H/out}"; mkdir -p "$O"
"${CXX:-c++}" -std=c++20 -O2 $(pkg-config --cflags libxml-2.0) -I"$H/src" -o "$O/installer" "$H/src/installer.cpp" "$H/src/package.cpp" $(pkg-config --libs libxml-2.0) -lz -llzma
