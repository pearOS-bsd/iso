#!/bin/sh
# tzdata.sh OUT: the compiled time zone database of the image, from IANA's tzdata (public domain), in the form macOS keeps it in
# /var/db/timezone/zoneinfo: +VERSION, zone.tab, iso3166.tab, leapseconds, tzdata.zi and the TZif files ("rearguard" data, "posix_only", fat
# files).  Observed on macOS 26.7.2 (tzdata 2026f): the same file names, the same zone.tab / iso3166.tab / leapseconds, the same
# transitions 1970-2040 in every zone; older history and encoding differ in some zones.  boot/wsbsd_overlay puts it in /var/db/timezone.
# TZDATA_TARBALL=<file> uses a local copy of the tarball (the SHA-256 is checked either way).  ZIC, MAKE override the tools.
set -e
OUT="${1:?output directory}"
V=2026f
SUM=01b4a91cec5167ed48c11e8ab78f2048cead78ce94b0cafcad0ae8c5a3044d3d
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
tgz="${TZDATA_TARBALL:-$T/tzdata$V.tar.gz}"
[ -f "$tgz" ] || curl -fsSL --retry 3 -o "$tgz" "https://data.iana.org/time-zones/releases/tzdata$V.tar.gz" || fetch -q -o "$tgz" "https://data.iana.org/time-zones/releases/tzdata$V.tar.gz"
have="$(sha256 -q "$tgz" 2>/dev/null || sha256sum "$tgz" | cut -d' ' -f1)"
[ "$have" = "$SUM" ] || { echo "tzdata: $tgz is not the pinned tzdata$V ($have)"; exit 1; }
mkdir -p "$T/src" "$OUT"
tar -C "$T/src" -xzf "$tgz"
echo "$V-rearguard" > "$T/src/version"
# VERSION_DEPS= : the version file is ours, do not ask git for one
${MAKE:-make} -C "$T/src" VERSION_DEPS= DATAFORM=rearguard REDO=posix_only tzdata.zi >/dev/null
${ZIC:-$(command -v zic || echo /usr/sbin/zic)} -b fat -p America/New_York -d "$OUT" "$T/src/tzdata.zi"
cp "$T/src/zone.tab" "$T/src/iso3166.tab" "$T/src/leapseconds" "$T/src/tzdata.zi" "$OUT/"
echo "$V" > "$OUT/+VERSION"
