#!/bin/sh
# Launching applications (regression 2027-01-01: `open` answered -10822 and Dock clicks started nothing).
#   sh test/open-launch.sh            checks of the repository (CI)
#   sh test/open-launch.sh guest      on a running pearOS desktop, as root: `open -a` starts the application
set -e
H="$(cd "$(dirname "$0")/.." && pwd)"
if [ "$1" != guest ]; then
	# CoreServicesUIAgent takes the opens of other programs; Launch Services performs them only for a program with this entitlement
	grep -q '<key>com.apple.private.iscsuia</key>' "$H/entitlements/coreservices.uiagent.plist" || { echo "FAIL: CoreServicesUIAgent lacks com.apple.private.iscsuia"; exit 1; }
	echo ok; exit 0
fi
U=$(cat /var/run/wsbsd.user 2>/dev/null || echo alex)
pkill -x Notes 2>/dev/null || true; sleep 2
su -m "$U" -c "env HOME=/Users/$U timeout 90 /usr/bin/open -a Notes" || { echo "FAIL: open -a Notes"; exit 1; }
i=0; until pgrep -x Notes >/dev/null; do i=$((i+1)); [ $i -lt 30 ] || { echo "FAIL: Notes did not start"; exit 1; }; sleep 1; done
echo ok
