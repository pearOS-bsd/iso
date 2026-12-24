#!/bin/sh
# The image's preferences daemon is ours (d/darwin/cfprefsd, jobs com.apple.cfprefsd.xpc.{agent,daemon}): the rc scripts must not
# take or start the Mac's cfprefsd, and build.sh must install ours and its jobs.
cd "$(dirname "$0")/.." || exit 1
bad=0
grep -n -E '(Volumes|tmp/big|usr/sbin)/cfprefsd' overlay/etc-rc.d-* launchd/libexec/* && { echo "FAIL: an rc script uses the Mac's cfprefsd"; bad=1; }
grep -q 'cfprefsd/out/cfprefsd' build.sh || { echo "FAIL: build.sh does not install cfprefsd"; bad=1; }
grep -q 'for n in [^;]* cfprefsd ' build.sh || { echo "FAIL: build.sh does not install the jobs of cfprefsd"; bad=1; }
[ $bad = 0 ] && echo "ok: cfprefsd is ours"
exit $bad
