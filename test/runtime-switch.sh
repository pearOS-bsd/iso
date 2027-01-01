#!/bin/sh
# wsbsd_runtime (pearOS' libobjc, libdispatch and libc++ in place of the cache's): the ELF stand-ins at the frameworks' paths leave the copy of /System/Library (hide_elf of
# boot/wsbsd_macdeps), Mach-O files and links stay; pearos.conf and both boot scripts default to "own".
# wsbsd_libxpc (pearOS' libxpc): the same list, its own switch, default "own".
set -e
H="$(cd "$(dirname "$0")/.." && pwd)"; T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
F=$T/sl/Frameworks/Foundation.framework/Versions/C; P=$T/sl/PrivateFrameworks/SkyLight.framework; mkdir -p "$F" "$P"
printf '\177ELF....' > "$F/Foundation"; printf '\317\372\355\376....' > "$P/Mach"; printf '\177ELF....' > "$P/SkyLight"; chmod +x "$F/Foundation" "$P/Mach" "$P/SkyLight"; ln -s Mach "$P/Link"
# an ELF program under Resources is no stand-in: components.json puts pearOS' WindowServer at the Mac's path
mkdir -p "$P/Versions/A/Resources"; printf '\177ELF....' > "$P/Versions/A/Resources/WindowServer"; chmod +x "$P/Versions/A/Resources/WindowServer"
eval "$(sed -n '/^hide_elf()$/,/^}$/p' "$H/launchd/libexec/wsbsd_macdeps")"
hide_elf "$T/sl" "$T/elf"
[ ! -e "$F/Foundation" ] && [ ! -e "$P/SkyLight" ] && [ -f "$T/elf/Foundation" ] && [ -f "$T/elf/SkyLight" ] || { echo "FAIL: ELF stand-ins were not moved"; exit 1; }
[ -f "$P/Mach" ] && [ -L "$P/Link" ] || { echo "FAIL: a Mach-O file or a link was moved"; exit 1; }
[ -f "$P/Versions/A/Resources/WindowServer" ] || { echo "FAIL: WindowServer left the framework's Resources"; exit 1; }
grep -q '^wsbsd_runtime="own"' "$H/launchd/pearos.conf"
grep -qF ': ${wsbsd_runtime:=own}' "$H/launchd/libexec/wsbsd_macdeps"
grep -q '^wsbsd_libxpc="own"' "$H/launchd/pearos.conf"
grep -qF ': ${wsbsd_libxpc:=own}' "$H/launchd/libexec/wsbsd_macdeps"
grep -qF ': ${wsbsd_cachelibs:=own}' "$H/launchd/libexec/wsbsd_macdeps"
grep -q '^wsbsd_cachelibs="own"' "$H/launchd/pearos.conf"
grep -qF 'CL=$XP${CL:+:$CL}' "$H/launchd/libexec/wsbsd_macdeps"
grep -qF '> /tmp/big/dyld-library-path' "$H/launchd/libexec/wsbsd_macdeps"
# every script that starts a launchd or a program of the desktop takes the list from that file
for s in wsbsd_launchd wsbsd_macstack macdesktop; do
	grep -qF 'cat /tmp/big/dyld-library-path' "$H/launchd/libexec/$s"; grep -qF 'DYLD_LIBRARY_PATH' "$H/launchd/libexec/$s"
done
grep -q '^wsbsd_security="own"' "$H/launchd/pearos.conf"
grep -qF ': ${wsbsd_security:=own}' "$H/launchd/libexec/wsbsd_macdeps"
grep -qF '> /tmp/big/dyld-framework-path' "$H/launchd/libexec/wsbsd_macdeps"
for s in wsbsd_launchd wsbsd_macstack macdesktop; do
	grep -qF 'cat /tmp/big/dyld-framework-path' "$H/launchd/libexec/$s"; grep -qF 'export DYLD_FRAMEWORK_PATH' "$H/launchd/libexec/$s"
done
grep -q '^wsbsd_systemconfiguration="own"' "$H/launchd/pearos.conf"
grep -qF ': ${wsbsd_systemconfiguration:=own}' "$H/launchd/libexec/wsbsd_macdeps"
grep -qF 'own_framework /usr/local/lib/pear-systemconfiguration SystemConfiguration' "$H/launchd/libexec/wsbsd_macdeps"
grep -q '^wsbsd_corefoundation="own"' "$H/launchd/pearos.conf"
grep -qF ': ${wsbsd_corefoundation:=own}' "$H/launchd/libexec/wsbsd_macdeps"
grep -qF 'own_framework /usr/local/lib/pear-corefoundation CoreFoundation' "$H/launchd/libexec/wsbsd_macdeps"
grep -q '^wsbsd_cfnetwork="own"' "$H/launchd/pearos.conf"
grep -qF ': ${wsbsd_cfnetwork:=own}' "$H/launchd/libexec/wsbsd_macdeps"
grep -qF 'own_framework /usr/local/lib/pear-cfnetwork CFNetwork' "$H/launchd/libexec/wsbsd_macdeps"
echo ok
