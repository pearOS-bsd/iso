#!/bin/sh
# tools/tzdata.sh makes a tree with the names macOS has in /var/db/timezone/zoneinfo, and rc.d/wsbsd_overlay links it there.
cd "$(dirname "$0")/.." || exit 1
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
sh tools/tzdata.sh "$T/z" || exit 1
for f in +VERSION zone.tab iso3166.tab leapseconds tzdata.zi posixrules UTC GMT Europe/Bucharest America/New_York Asia/Tokyo; do
	[ -s "$T/z/$f" ] || { echo "FAIL: $f is missing"; exit 1; }
done
TZ="$T/z/Europe/Bucharest" date -u -d @1800000000 >/dev/null 2>&1 || TZ="$T/z/Europe/Bucharest" date -r 1800000000 >/dev/null || exit 1
[ "$(TZ="$T/z/Europe/Bucharest" date -d @1800000000 +%z 2>/dev/null || TZ="$T/z/Europe/Bucharest" date -r 1800000000 +%z)" = "+0200" ] || { echo "FAIL: Europe/Bucharest offset"; exit 1; }
grep -q 'db/timezone' overlay/etc-rc.d-wsbsd_overlay || { echo "FAIL: wsbsd_overlay does not make /var/db/timezone"; exit 1; }
echo "ok: tzdata $(cat "$T/z/+VERSION")"
