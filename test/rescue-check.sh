#!/bin/sh
# Static check of the rescue watchdog (overlay/etc-rc.d-wsbsd_rescue), runs in CI on any machine with /bin/sh:
# parses, is installed by build.sh (as the rc script and as /usr/sbin/pearos-rescue), carries the documented tunables, never depends on the cache disk,
# and the part that decides what counts as a death line really matches the lines the kernel and darwinator print.
set -u
H="$(cd "$(dirname "$0")/.." && pwd)"; F="$H/overlay/etc-rc.d-wsbsd_rescue"; fail=0
ok() { echo "ok   $1"; }; bad() { echo "FAIL $1"; fail=1; }
sh -n "$F" && ok "parses" || bad "parses"
if command -v shellcheck >/dev/null 2>&1; then shellcheck -s sh -S error "$F" && ok "shellcheck (errors)" || bad "shellcheck"; fi
for t in wsbsd.rescue wsbsd.rescue_grace smbios.system.product 'wsbsd-\*' pearos-rescue.trigger 'wsbsd_rescue_enable'; do grep -q -- "$t" "$F" && ok "mentions $t" || bad "mentions $t"; done
grep -q 'etc-rc.d-wsbsd_rescue' "$H/build.sh" && ok "build.sh installs the rc script" || bad "build.sh installs the rc script"
grep -q 'usr/sbin/pearos-rescue' "$H/build.sh" && ok "build.sh installs pearos-rescue" || bad "build.sh installs pearos-rescue"
# nothing of the cache disk or Apple's files may be needed: no call of those programs
if grep -E '^[^#]*(/tmp/big/[a-zA-Z]+ |/System/Library/Frameworks/.*\.framework/.*/[A-Z][A-Za-z]+ )' "$F" | grep -v 'ls \|mount\|ls -ld' | grep -q .; then bad "runs something of the cache disk"; else ok "runs nothing of the cache disk"; fi
# the death pattern: extract it and try it on sample lines
PAT=$(sed -n "s/^DEATHPAT='\(.*\)'\$/\1/p" "$F")
[ -n "$PAT" ] || bad "death pattern found"
m() { printf '%s\n' "$1" | grep -qE "$PAT"; }
m 'pid 1234 (Dock), jid 0, uid 501: exited on signal 11 (core dumped)' && ok "FreeBSD line, Dock" || bad "FreeBSD line, Dock"
m 'pid 77 (WindowServer), jid 0, uid 0: exited on signal 9' && ok "FreeBSD line, WindowServer" || bad "FreeBSD line, WindowServer"
m 'darwinator: Finder[812] died of signal 4 at 0x7ff8, (stack 0x1, rax 0x0, fault address 0x0)' && ok "darwinator line, Finder" || bad "darwinator line, Finder"
m 'pid 5 (loginwindow), jid 0, uid 0: exited on signal 6' && ok "loginwindow" || bad "loginwindow"
m 'pid 9 (sh), jid 0, uid 0: exited on signal 11' && bad "a shell is not a desktop death" || ok "other programs do not match"
m 'pid 9 (Dock), jid 0, uid 501: exited with status 1' && bad "a normal exit is not a death" || ok "a normal exit does not match"
exit $fail
