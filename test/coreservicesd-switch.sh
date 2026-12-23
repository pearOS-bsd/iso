#!/bin/sh
# Checks the choice of the CarbonCore server in overlay/etc-rc.d-wsbsd_macstack (wsbsd_coreservicesd_enable: AUTO, own, mac, NO) for every combination of
# "the Mac's coreservicesd is on the cache disk" and "ours is in the image".  The decision is cut out of the rc script and run with its file tests pointed at a temporary tree.
H="$(cd "$(dirname "$0")/.." && pwd)"; R="$H/overlay/etc-rc.d-wsbsd_macstack"; T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
snip=$(grep -o 'MACOK=no; .*\[ \$CSD = mac \] && \[ \$MACOK = no \]; } && CSD=stub;' "$R") || { echo "FAIL: decision not found in $R"; exit 1; }
snip=$(printf '%s' "$snip" | sed "s|/System/Library/CoreServices/coreservicesd|\$T/macbin|g")
fail=0
for mac in no yes; do for own in no yes; do for mode in AUTO own mac NO; do
	rm -rf "$T/lib" "$T/macbin"; mkdir -p "$T/lib/jobs"
	[ $mac = yes ] && { : > "$T/macbin"; chmod +x "$T/macbin"; : > "$T/lib/jobs/com.apple.coreservicesd.plist"; }
	[ $own = yes ] && { : > "$T/lib/coreservicesd"; chmod +x "$T/lib/coreservicesd"; : > "$T/lib/coreservicesd.plist"; }
	LIBX="$T/lib"; wsbsd_coreservicesd_enable=$mode; CSD=; set --
	eval "$snip"
	case "$mode:$mac:$own" in
		AUTO:yes:*|mac:yes:*) want=mac;;
		AUTO:no:yes|own:*:yes) want=own;;
		*) want=stub;;
	esac
	if [ "$CSD" = "$want" ]; then echo "ok   mode=$mode mac=$mac own=$own -> $CSD"; else echo "FAIL mode=$mode mac=$mac own=$own -> $CSD (want $want)"; fail=1; fi
done; done; done
exit $fail
