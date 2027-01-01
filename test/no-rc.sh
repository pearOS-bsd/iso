#!/bin/sh
# launchd/no-rc.sh on a small root: rc goes away, a file that still calls it stops the build.  sh test/no-rc.sh
set -u
H=$(cd "$(dirname "$0")/.." && pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
mkdir -p "$T/sbin" "$T/usr/sbin" "$T/private/etc/rc.d" "$T/private/etc/defaults" "$T/private/etc/devd" "$T/usr/local/etc/rc.d" "$T/usr/libexec/pearos/boot"
for f in private/etc/rc private/etc/rc.subr private/etc/rc.conf private/etc/rc.d/netif private/etc/defaults/rc.conf usr/local/etc/rc.d/vmware-guestd sbin/init usr/sbin/service usr/sbin/sysrc; do echo '. /etc/rc.subr' > "$T/$f"; done
ln -s private/etc "$T/etc"
cp "$H/launchd/devd.conf" "$T/private/etc/devd.conf"; cp "$H"/launchd/devd/*.conf "$T/private/etc/devd/"; cp "$H"/launchd/libexec/* "$T/usr/libexec/pearos/boot/"
fail() { echo "FAIL: $*"; exit 1; }
sh "$H/launchd/no-rc.sh" "$T" || fail "a root with our own boot files was refused"
for f in etc/rc etc/rc.d etc/rc.conf etc/defaults/rc.conf sbin/init usr/sbin/service usr/sbin/sysrc usr/local/etc/rc.d; do [ ! -e "$T/$f" ] || fail "$f is still there"; done
mkdir -p "$T/private/etc/periodic/daily" "$T/private/etc/cron.d" "$T/usr/sbin"; echo '*/5 * * * * root x' > "$T/private/etc/cron.d/at"
: > "$T/private/etc/crontab"; : > "$T/private/etc/periodic/daily/100.x"; : > "$T/usr/sbin/periodic"
sh "$H/launchd/no-rc.sh" "$T" >/dev/null || fail "a root with periodic was refused"
for f in etc/crontab etc/periodic etc/cron.d/at usr/sbin/periodic; do [ ! -e "$T/$f" ] || fail "$f is still there"; done
echo 'action "service bluetooth quietstart $device-name";' > "$T/private/etc/devd/bad.conf"
sh "$H/launchd/no-rc.sh" "$T" >/dev/null && fail "a devd action with service(8) was accepted"
rm "$T/private/etc/devd/bad.conf"
F="$T/usr/libexec/pearos/apple-cmds/usr/share/zsh/5.9/functions"; mkdir -p "$F"; printf '  /etc/rc.d/foo start\n' > "$F/_init_d"
sh "$H/launchd/no-rc.sh" "$T" >/dev/null || fail "a zsh completion function was refused"
printf '#!/bin/sh\n. /etc/rc.subr\n' > "$T/usr/sbin/old"
sh "$H/launchd/no-rc.sh" "$T" >/dev/null && fail "a script that sources rc.subr was accepted"
echo ok
