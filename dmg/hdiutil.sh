#!/bin/sh
# hdiutil of pearOS: `attach`, `detach` (eject), `info` here; everything else (create, convert, verify, makehybrid) is hdiutil-core, installed beside this file.
#
# attach: pearOS has no HFS+ driver, so a UDIF / HFS+ image is *opened by extraction*: its files are copied (dmgtool, which reads every compression of the Mac's
# images) into the mount point (/Volumes/NAME, as on the Mac) and a record is kept; changes made there are not written back and detach deletes the copy.
# A plain ISO 9660 / UDF image (an .iso or .cdr) is mounted for real as a memory disk (needs root and mdconfig, FreeBSD).
# The device column of the output (/dev/diskNs1) names the record, it is not a device node.   SPDX-License-Identifier: BSD-2-Clause
SELF="$(readlink -f "$0" 2>/dev/null || echo "$0")"; D="$(dirname "$SELF")"
CORE="$D/hdiutil-core"; [ -x "$CORE" ] || CORE="$(command -v hdiutil-core)"
DMGTOOL="$D/dmgtool"; [ -x "$DMGTOOL" ] || DMGTOOL="$(command -v dmgtool)"
STATE="${HDIUTIL_STATE:-/var/run/hdiutil}"
verb="$1"
case "$verb" in attach|mount|detach|eject|unmount|info) shift ;; *) exec "$CORE" "$@" ;; esac
die() { echo "hdiutil: $verb: $*" >&2; exit 1; }
quiet=0; plist=0; mp=""; image=""; force=0; readonly=0
while [ $# -gt 0 ]; do
	case "$1" in
	-mountpoint) mp="$2"; shift ;;
	-quiet) quiet=1 ;;
	-plist) plist=1 ;;
	-force) force=1 ;;
	-readonly) readonly=1 ;;
	-mountroot|-section|-encryption|-stdinpass|-shadow|-cacert|-imagekey|-owners) [ "$1" = -mountroot ] && root="$2"; shift ;;
	-*) ;;
	*) image="$1" ;;
	esac
	shift
done
mkdir -p "$STATE" 2>/dev/null || die "$STATE: cannot be made"
case "$verb" in
attach|mount)
	[ -n "$image" ] && [ -f "$image" ] || die "$image: image not recognized"
	n=4; while [ -e "$STATE/disk$n" ]; do n=$((n + 1)); done
	dev="disk$n"
	kind=extract; md=""
	if "$DMGTOOL" info "$image" >/dev/null 2>&1; then
		name="$("$DMGTOOL" info "$image" 2>/dev/null | sed -n 's/^volume: //p')"; [ -n "$name" ] || name="$(basename "$image" | sed 's/\.[^.]*$//')"
		fstype=Apple_HFS
	elif command -v mdconfig >/dev/null && command -v fstyp >/dev/null && [ "$(id -u)" = 0 ]; then
		md="$(mdconfig -a -t vnode -o readonly -f "$image")" || die "$image: cannot be attached"
		fs="$(fstyp "/dev/$md" 2>/dev/null)"
		case "$fs" in cd9660|udf) ;; *) mdconfig -d -u "${md#md}"; die "$image: no file system that can be mounted here (${fs:-unknown})" ;; esac
		name="$(fstyp -l "/dev/$md" 2>/dev/null | sed -n 's/^[^ ]* *//p')"; [ -n "$name" ] || name="$(basename "$image" | sed 's/\.[^.]*$//')"
		kind="mount:$fs"; fstype=Apple_partition_scheme
	else
		die "$image: image not recognized"
	fi
	if [ -z "$mp" ]; then
		base="${root:-/Volumes}/$name"; mp="$base"; k=1
		while [ -e "$mp" ]; do mp="$base $k"; k=$((k + 1)); done
	fi
	mkdir -p "$mp" || die "$mp: cannot be made"
	case "$kind" in
	extract) "$DMGTOOL" extract "$image" "$mp" >/dev/null 2>&1 || { rm -rf "$mp"; die "$image: the volume could not be read"; } ;;
	mount:*) mount -r -t "${kind#mount:}" "/dev/$md" "$mp" || { mdconfig -d -u "${md#md}"; rmdir "$mp"; die "mount failed"; } ;;
	esac
	{ echo "image=$image"; echo "mountpoint=$mp"; echo "kind=$kind"; echo "md=$md"; echo "name=$name"; } > "$STATE/$dev"
	if [ $plist = 1 ]; then
		printf '<?xml version="1.0" encoding="UTF-8"?>\n<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">\n<plist version="1.0">\n<dict>\n\t<key>system-entities</key>\n\t<array>\n\t\t<dict>\n\t\t\t<key>content-hint</key>\n\t\t\t<string>%s</string>\n\t\t\t<key>dev-entry</key>\n\t\t\t<string>/dev/%ss1</string>\n\t\t\t<key>mount-point</key>\n\t\t\t<string>%s</string>\n\t\t\t<key>potentially-mountable</key>\n\t\t\t<true/>\n\t\t\t<key>unmapped-content-hint</key>\n\t\t\t<string>%s</string>\n\t\t\t<key>volume-kind</key>\n\t\t\t<string>hfs</string>\n\t\t</dict>\n\t</array>\n</dict>\n</plist>\n' "$fstype" "$dev" "$mp" "$fstype"
	elif [ $quiet = 0 ]; then
		printf '/dev/%ss1\t%s\t%s\n' "$dev" "$fstype" "$mp"
	fi
	;;
detach|eject|unmount)
	[ -n "$image" ] || die "usage: hdiutil detach <devname> | <mountpoint>"
	found=""
	for r in "$STATE"/disk*; do
		[ -f "$r" ] || continue
		d="$(basename "$r")"; m="$(sed -n 's/^mountpoint=//p' "$r")"
		case "$image" in "$d"|"/dev/$d"|"/dev/${d}s1"|"$m") found="$r"; break ;; esac
	done
	[ -n "$found" ] || die "hdiutil: couldn't eject \"$image\" - no such image or volume"
	m="$(sed -n 's/^mountpoint=//p' "$found")"; k="$(sed -n 's/^kind=//p' "$found")"; md="$(sed -n 's/^md=//p' "$found")"
	case "$k" in
	extract) rm -rf "$m" ;;
	mount:*) umount ${force:+-f} "$m" || die "couldn't unmount \"$m\" - Resource busy"; mdconfig -d -u "${md#md}"; rmdir "$m" 2>/dev/null ;;
	esac
	rm -f "$found"
	[ $quiet = 1 ] || echo "\"$(basename "$found")\" ejected."
	;;
info)
	for r in "$STATE"/disk*; do
		[ -f "$r" ] || continue
		echo "================================================"
		echo "image-path      : $(sed -n 's/^image=//p' "$r")"
		echo "/dev/$(basename "$r")s1	$(sed -n 's/^mountpoint=//p' "$r")"
	done
	;;
esac
