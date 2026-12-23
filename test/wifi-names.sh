#!/bin/sh
# overlay/etc-rc.d-wsbsd_wifi with stub tools: darwinator is loaded before the first wlan interface is made, one interface per card under the name it gets (en1), no second one on the next turns,
# and wpa_supplicant and dhclient get that name.  No Wi-Fi card is needed.  sh test/wifi-names.sh
set -u
HERE=$(cd "$(dirname "$0")/.." && pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
export T
mkdir -p "$T/bin" "$T/run" "$T/log"
: > "$T/calls"
stub() { { echo '#!/bin/sh'; cat; } > "$T/bin/$1"; chmod +x "$T/bin/$1"; }
stub kldstat <<'X'
[ -f $T/loaded ]
X
stub kldload <<'X'
echo "kldload $*" >> $T/calls; case "$*" in *darwinator*) : > $T/loaded ;; esac
X
stub sysctl <<'X'
echo iwlwifi0
X
# a wired en0, and the clone of iwlwifi0: named en1 when darwinator is loaded, wlan0 when it is not
stub ifconfig <<'X'
name=wlan0; [ -f $T/loaded ] && name=en1
case "$1" in
-l) if [ "${2:-}" = -g ]; then [ -f $T/made ] && cat $T/made; else echo "en0 $(cat $T/made 2>/dev/null) lo0"; fi ;;
wlan) echo "create $*" >> $T/calls; echo $name > $T/made; echo $name ;;
-a) ;;
en0) echo "en0: flags=8843<UP>" ;;
*) [ "$1" = "$(cat $T/made 2>/dev/null)" ] || exit 1; [ $# -gt 1 ] || printf '%s: flags=8843<UP>\n\tstatus: associated\n\tparent interface: iwlwifi0\n' $1 ;;
esac
X
# the report waits 45 s: here it waits long enough for the other loop to have made the interface
stub sleep <<'X'
[ "$1" != 45 ] || /bin/sleep 2
X
stub pgrep <<'X'
exit 1
X
for t in wpa_supplicant dhclient wpa_cli dmesg ln; do stub $t <<'X'
echo "$(basename $0) $*" >> $T/calls
X
done
sed -n '/^wsbsd_wifi_start()$/,/^}$/p' "$HERE/overlay/etc-rc.d-wsbsd_wifi" | sed "s,/var/run/,$T/run/,g; s,/var/log/,$T/log/,g" > "$T/fn.sh"
PATH="$T/bin:$PATH" sh -c '. "$T/fn.sh"; wsbsd_wifi_start; wait'
fail() { echo "FAIL: $*"; cat "$T/calls"; exit 1; }
first() { grep -n -- "$1" "$T/calls" | head -1 | cut -d: -f1; }
[ -n "$(first 'kldload -n darwinator')" ] || fail "darwinator is not loaded"
[ "$(first 'kldload -n darwinator')" -lt "$(first '^create ')" ] || fail "darwinator is loaded after the interface was made"
[ "$(grep -c '^create ' "$T/calls")" = 1 ] || fail "not exactly one interface for the card"
grep -q '^wpa_supplicant .*-i en1 ' "$T/calls" || fail "wpa_supplicant is not on en1"
grep -q '^dhclient en1$' "$T/calls" || fail "dhclient is not on en1"
grep -q '^wlan: en1$' "$T/log/wsbsd_wifi.log" || fail "the report does not list en1"
grep -q '^wlan: en0$' "$T/log/wsbsd_wifi.log" && fail "the report takes the wired en0 for Wi-Fi"
echo ok
