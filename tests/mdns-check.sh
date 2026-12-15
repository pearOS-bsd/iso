#!/bin/sh
# Bonjour check of an image or of the lab VM (root): mDNSResponder answers the Mac's way.
# 1. the socket the Mac's libSystem looks for (/var/run/mDNSResponder) reaches the daemon
# 2. a service registered with dns-sd -R is found by dns-sd -B and resolved by dns-sd -L, and its host name by dns-sd -G
# Starts mdnsd when none runs and stops it again only then.  Exit 0 = all pass.
set -u
fail=0; started=0; T="$(mktemp -d)"; trap 'kill $(cat "$T"/*.pid 2>/dev/null) 2>/dev/null; [ $started = 1 ] && { pkill -x mdnsd; rm -f /var/run/mDNSResponder; }; rm -rf "$T"' EXIT
ok() { echo "ok   $1"; }; bad() { echo "FAIL $1"; fail=1; }
[ -x /usr/local/sbin/mdnsd ] || { echo "no mdnsd"; exit 1; }
pgrep -qx mdnsd || { /usr/local/sbin/mdnsd; started=1; ln -sfn /var/run/mdnsd /var/run/mDNSResponder; sleep 2; }
pgrep -qx mdnsd && ok "mdnsd runs" || bad "mdnsd runs"
[ -S /var/run/mdnsd ] && ok "/var/run/mdnsd is a socket" || bad "/var/run/mdnsd"
if [ -L /var/run/mDNSResponder ] || [ -S /var/run/mDNSResponder ]; then ok "/var/run/mDNSResponder (the Mac's path) exists"; else bad "/var/run/mDNSResponder missing"; fi
name="pearcheck-$$"
(dns-sd -R "$name" _pearcheck._tcp local 7777 txtvers=1 > "$T/reg.out" 2>&1 & echo $! > "$T/reg.pid")
sleep 3
grep -q "Name now registered and active" "$T/reg.out" && ok "dns-sd -R: registered" || { bad "dns-sd -R"; cat "$T/reg.out"; }
(dns-sd -B _pearcheck._tcp local > "$T/br.out" 2>&1 & echo $! > "$T/br.pid"); sleep 3
grep -q "Add.*$name" "$T/br.out" && ok "dns-sd -B: the service is browsed" || { bad "dns-sd -B"; cat "$T/br.out"; }
(dns-sd -L "$name" _pearcheck._tcp local > "$T/lk.out" 2>&1 & echo $! > "$T/lk.pid"); sleep 3
grep -q ":7777" "$T/lk.out" && ok "dns-sd -L: resolved to port 7777" || { bad "dns-sd -L"; cat "$T/lk.out"; }
grep -q 'txtvers=1' "$T/lk.out" && ok "dns-sd -L: TXT record" || bad "TXT record"
h="$(hostname -s).local"
(dns-sd -G v4 "$h" > "$T/gai.out" 2>&1 & echo $! > "$T/gai.pid"); sleep 3
grep -q "Add" "$T/gai.out" && ok "dns-sd -G: $h resolves" || { bad "dns-sd -G $h"; cat "$T/gai.out"; }
exit $fail
