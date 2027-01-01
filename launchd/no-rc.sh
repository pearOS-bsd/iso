#!/bin/sh
# SPDX-License-Identifier: BSD-2-Clause
# Takes FreeBSD's rc(8) out of an image root: nothing starts it (process 1 is launchd) and nothing may bring it back.  sh no-rc.sh ROOT
# FreeBSD's base.txz brings these files (src: libexec/rc, usr.sbin/service, usr.sbin/sysrc, usr.sbin/bsdconfig, usr.sbin/bsdinstall, sbin/init, sbin/nuageinit, libexec/hyperv),
# and the VMware / VirtualBox packages bring /usr/local/etc/rc.d (tools/guesttools.sh).  Run it after the last step that puts files into the root.
# It fails when a file that is left still calls rc.
set -e
export LC_ALL=C
R="${1:?usage: no-rc.sh ROOT}"
[ -d "$R/sbin" ] || { echo "no-rc: $R is not an image root"; exit 1; }
gone() { for p in "$@"; do [ -e "$R/$p" ] || [ -L "$R/$p" ] || continue; chflags -R noschg "$R/$p" 2>/dev/null || true; rm -rf "${R:?}/$p"; done; }
for e in etc private/etc; do
	[ -d "$R/$e" ] && [ ! -L "$R/$e" ] || continue
	for p in rc rc.bsdextended rc.firewall rc.initdiskless rc.resume rc.shutdown rc.subr rc.suspend rc.d rc.conf rc.conf.local rc.conf.d rc.local rc.shutdown.local netstart network.subr pccard_ether defaults/rc.conf; do gone "$e/$p"; done
done
gone usr/local/etc/rc.d usr/local/etc/rc.conf.d usr/local/etc/rc.conf sbin/init rescue/init
# the tools that write or run rc: service and sysrc, the installers and the updaters of a FreeBSD system (they would write /etc/rc* again)
gone usr/sbin/service usr/sbin/sysrc usr/sbin/bsdconfig usr/sbin/bsdinstall usr/sbin/etcupdate usr/sbin/mergemaster usr/sbin/freebsd-update usr/sbin/bluetooth-config usr/sbin/local-unbound-setup
gone usr/libexec/bsdconfig usr/libexec/bsdinstall usr/share/bsdconfig usr/share/bsdinstall usr/libexec/nuageinit
gone usr/libexec/hyperv/hv_get_dhcp_info usr/libexec/hyperv/hv_set_ifconfig usr/libexec/hyperv/hyperv_vfattach usr/libexec/hyperv/hyperv_vfup

# periodic(8) and FreeBSD's crontab: a Mac has neither, the periodic work is launchd jobs (cron stays for the crontabs of users, started by com.vix.cron)
gone etc/crontab private/etc/crontab etc/periodic private/etc/periodic etc/periodic.conf private/etc/periodic.conf etc/defaults/periodic.conf private/etc/defaults/periodic.conf
gone etc/cron.d/at private/etc/cron.d/at usr/local/etc/periodic usr/sbin/periodic

# what is left must not call rc (comments are not calls).  Not looked at: /sbin/resolvconf (openresolv asks service(8) only for a subscriber that wants a
# daemon restarted; none in the image) and save-entropy (reads rc.conf only if it is there).
bad=""
for d in etc private/etc usr/local/etc usr/local/libexec usr/libexec libexec sbin usr/sbin bin usr/bin usr/share/pearos; do
	[ -d "$R/$d" ] && [ ! -L "$R/$d" ] || continue
	for f in $(find "$R/$d" -type f); do
		case "$f" in */sbin/resolvconf|*/libexec/save-entropy) continue ;; */share/zsh/*/functions/*) continue ;; esac	# zsh completion (_services, _init_d of Apple's zsh): read only when a user completes a word
		# only scripts and configuration: a program (NUL bytes) is not read
		[ "$(head -c 4096 "$f" | tr -d '\000' | wc -c)" = "$(head -c 4096 "$f" | wc -c)" ] || continue
		if sed -e 's/^[[:space:]]*#.*//' "$f" | grep -qE '(\.|source)[[:space:]]+/etc/rc\.subr|^[[:space:]]*(exec[[:space:]]+)?/etc/rc\.d/|/usr/sbin/service[[:space:]]|(^|[;&|"][[:space:]]*)service[[:space:]]+[$a-z_]+[[:space:]]+(quiet|one|force)?(start|stop|restart|status)|(^|[;&|][[:space:]]*)sysrc[[:space:]]'; then
			bad="$bad ${f#$R}"
		fi
	done
done
[ -z "$bad" ] || { echo "no-rc: these files still call rc:$bad"; exit 1; }
for p in etc/rc etc/rc.d etc/rc.subr private/etc/rc private/etc/rc.d usr/local/etc/rc.d usr/sbin/service usr/sbin/sysrc sbin/init usr/sbin/periodic etc/crontab etc/periodic; do [ ! -e "$R/$p" ] || { echo "no-rc: $p is still there"; exit 1; }; done
echo "no-rc: rc(8) is not in the image"
