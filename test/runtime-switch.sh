#!/bin/sh
# wsbsd_runtime (pearOS' libobjc, libdispatch and libc++ in place of the cache's): the ELF stand-ins at the frameworks' paths leave the copy of /System/Library (hide_elf of
# rc.d/wsbsd_macdeps), Mach-O files and links stay; rc.conf and both rc scripts default to "own".
# wsbsd_libxpc (pearOS' libxpc): the same list, its own switch, default "own".
set -e
H="$(cd "$(dirname "$0")/.." && pwd)"; T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
F=$T/sl/Frameworks/Foundation.framework/Versions/C; P=$T/sl/PrivateFrameworks/SkyLight.framework; mkdir -p "$F" "$P"
printf '\177ELF....' > "$F/Foundation"; printf '\317\372\355\376....' > "$P/Mach"; printf '\177ELF....' > "$P/SkyLight"; chmod +x "$F/Foundation" "$P/Mach" "$P/SkyLight"; ln -s Mach "$P/Link"
eval "$(sed -n '/^hide_elf()$/,/^}$/p' "$H/overlay/etc-rc.d-wsbsd_macdeps")"
hide_elf "$T/sl" "$T/elf"
[ ! -e "$F/Foundation" ] && [ ! -e "$P/SkyLight" ] && [ -f "$T/elf/Foundation" ] && [ -f "$T/elf/SkyLight" ] || { echo "FAIL: ELF stand-ins were not moved"; exit 1; }
[ -f "$P/Mach" ] && [ -L "$P/Link" ] || { echo "FAIL: a Mach-O file or a link was moved"; exit 1; }
grep -q '^wsbsd_runtime="own"' "$H/overlay/etc-rc.conf"
grep -qF ': ${wsbsd_runtime:=own}' "$H/overlay/etc-rc.d-wsbsd_macdeps"
grep -q '^wsbsd_libxpc="own"' "$H/overlay/etc-rc.conf"
grep -qF ': ${wsbsd_libxpc:=own}' "$H/overlay/etc-rc.d-wsbsd_macdeps"
grep -qF ': ${wsbsd_cachelibs:=own}' "$H/overlay/etc-rc.d-wsbsd_macdeps"
grep -q '^wsbsd_cachelibs="own"' "$H/overlay/etc-rc.conf"
grep -qF 'CL=$XP${CL:+:$CL}' "$H/overlay/etc-rc.d-wsbsd_macdeps"
grep -qF '> /tmp/big/dyld-library-path' "$H/overlay/etc-rc.d-wsbsd_macdeps"
# every script that starts a launchd or a program of the desktop takes the list from that file
for s in wsbsd_launchd wsbsd_macstack macdesktop; do
	grep -qF 'cat /tmp/big/dyld-library-path' "$H/overlay/etc-rc.d-$s"; grep -qF 'DYLD_LIBRARY_PATH' "$H/overlay/etc-rc.d-$s"
done
echo ok
