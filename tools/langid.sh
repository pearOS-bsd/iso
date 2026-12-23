#!/bin/sh
# /usr/share/langid of the image: the data of CoreNLP's language identifier (liblangid: CFStringTokenizerCopyBestStringLanguage,
# NSLinguisticTagger).  usage: langid.sh <image root> [download dir]
# LANGID=own (the default): our own langid.inv, a real directory in the image; thirdparty/langid trains it from open text
# (Tatoeba CC BY 2.0 FR, Common Voice CC0; LICENSE-DATA.txt comes with it) in Apple's file format (release langid-1).
# LANGID=mac: a link to the owner's Mac file on the cache disk (macdeps/system-resources.sh LANGID_FROM_MAC=1), for comparing.
# LANGID_TARBALL=<file> uses a local copy of langid-data-1.tar.gz (the SHA-256 of langid.inv is checked either way).
set -e
ROOT=$1
WORK=${2:-.}
LANGID=${LANGID:-own}
LANGID_SHA256=cef18a4934e065c11043238d731ecffe3f7dac6bac4d414e1a23453ea2c585ce
case "$LANGID" in own|mac) ;; *) echo "LANGID must be own or mac" >&2; exit 1 ;; esac
mkdir -p "$ROOT/usr/share"
# the skeleton's empty directory, or a link of an earlier run
if [ -L "$ROOT/usr/share/langid" ]; then rm -f "$ROOT/usr/share/langid"; else rm -rf "$ROOT/usr/share/langid"; fi
if [ "$LANGID" = mac ]; then
	ln -s /System/Volumes/usr/share/langid "$ROOT/usr/share/langid"
	exit 0
fi
tarball=${LANGID_TARBALL:-$WORK/langid-data-1.tar.gz}
[ -f "$tarball" ] || curl -fsSL --retry 3 -o "$tarball" https://github.com/pearOS-bsd/thirdparty/releases/download/langid-1/langid-data-1.tar.gz || { echo "langid data download failed" >&2; exit 1; }
tar -C "$ROOT/usr/share" -xzf "$tarball" langid
[ -s "$ROOT/usr/share/langid/LICENSE-DATA.txt" ] || { echo "image check failed: the licence of the langid data is missing" >&2; exit 1; }
sum=$(sha256 -q "$ROOT/usr/share/langid/langid.inv" 2>/dev/null || sha256sum "$ROOT/usr/share/langid/langid.inv" | cut -d' ' -f1)
[ "$sum" = "$LANGID_SHA256" ] || { echo "image check failed: langid.inv is not the pinned file ($sum)" >&2; exit 1; }
