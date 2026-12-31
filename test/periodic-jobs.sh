#!/bin/sh
# The periodic work as launchd jobs, as on macOS 26.7.2 (docs development/LAUNCHD-PID1.md): the keys of the lists, and install.sh with no-rc.sh on a small root
# leaves no periodic(8) and FreeBSD's cron with the Mac's folders.  sh test/periodic-jobs.sh
set -u
H=$(cd "$(dirname "$0")/.." && pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
fail() { echo "FAIL: $*"; exit 1; }
python3 - "$H/launchd/LaunchDaemons" <<'PY' || fail "a job differs from the Mac's"
import plistlib, sys
def job(n): return plistlib.load(open('%s/%s.plist' % (sys.argv[1], n), 'rb'))
c = job('com.vix.cron')
assert c['KeepAlive'] == {'PathState': {'/etc/crontab': True}} and c['QueueDirectories'] == ['/usr/lib/cron/tabs']
assert job('com.apple.newsyslog')['StartCalendarInterval'] == {'Minute': 30}
t = job('com.apple.tmp_cleaner')
assert t['StartCalendarInterval'] == {'Hour': 0} and t['Nice'] == 1 and t['LowPriorityIO']
a = job('com.apple.atrun'); assert a['Disabled'] and a['StartInterval'] == 30
l = job('com.apple.locate'); assert l['Disabled'] and l['StartCalendarInterval'] == {'Hour': 3, 'Minute': 15, 'Weekday': 6}
PY
ls "$H"/launchd/LaunchDaemons/*periodic* >/dev/null 2>&1 && fail "a periodic job is there"
mkdir -p "$T/sbin" "$T/usr/sbin" "$T/private/etc/periodic/daily" "$T/private/var/cron/tabs"
ln -s private/etc "$T/etc"; ln -s private/var "$T/var"; : > "$T/private/etc/crontab"; : > "$T/usr/sbin/periodic"
sh "$H/launchd/install.sh" "$T" >/dev/null || fail "install.sh"
sh "$H/launchd/no-rc.sh" "$T" >/dev/null || fail "no-rc.sh"
[ "$(readlink "$T/var/cron/tabs")" = ../at/tabs ] && [ -d "$T/var/at/tabs" ] || fail "/var/cron/tabs does not lead to /var/at/tabs"
[ "$(readlink "$T/usr/lib/cron")" = ../../var/at ] || fail "/usr/lib/cron"
[ -x "$T/usr/libexec/tmp_cleaner" ] || fail "no tmp_cleaner"
[ ! -e "$T/etc/crontab" ] && [ ! -e "$T/etc/periodic" ] && [ ! -e "$T/usr/sbin/periodic" ] || fail "periodic is still there"
echo ok
