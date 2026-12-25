#!/bin/sh
# SPDX-License-Identifier: BSD-2-Clause
# Puts launchd as process 1 and its boot files into an image root:  sh install.sh ROOT [LAUNCHD]
#   ROOT      the root of the image (or / of a test machine)
#   LAUNCHD   the program built from d/darwin/launchd/pid1 (installed as /sbin/launchd); without it only the files are installed
set -e
R="${1:?usage: install.sh ROOT [LAUNCHD]}"; H="$(cd "$(dirname "$0")" && pwd)"
mkdir -p "$R/usr/libexec/pearos/boot" "$R/System/Library/LaunchDaemons" "$R/System/Library/xpc" "$R/sbin"
install -m 755 "$H"/libexec/* "$R/usr/libexec/pearos/boot/"
install -m 644 "$H"/LaunchDaemons/*.plist "$R/System/Library/LaunchDaemons/"
# devd actions without service(8) (they replace FreeBSD's files of the same names) and the settings of periodic(8)
mkdir -p "$R/etc/devd" "$R/usr/local/etc/devd"
for f in "$H"/devd/*.conf; do case $f in */usbmuxd.conf) t=usr/local/etc/devd ;; *) t=etc/devd ;; esac; install -m 644 "$f" "$R/$t/"; done
install -m 644 "$H/devd.conf" "$R/etc/devd.conf"
install -m 644 "$H/periodic.conf" "$R/etc/periodic.conf"
install -m 644 "$H/boot.plist" "$R/System/Library/xpc/launchd.plist"
for d in etc private/etc; do [ -d "$R/$d" ] && [ ! -L "$R/$d" ] && install -m 644 "$H/pearos.conf" "$R/$d/pearos.conf"; done
[ -d "$R/etc" ] && [ -L "$R/etc" ] && install -m 644 "$H/pearos.conf" "$R/private/etc/pearos.conf"
install -m 755 "$H/libexec/wsbsd_rescue" "$R/usr/sbin/pearos-rescue" 2>/dev/null || true
if [ -n "$2" ]; then install -m 555 "$2" "$R/sbin/launchd"; fi
