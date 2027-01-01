#!/bin/sh
# The window server start of boot/macdesktop, with stand-ins for daemon / pgrep / pkill: a GL server that needs 15 s must not be killed, one that never comes up must be followed by the software compositor on the
# same DRM device (not by wsd-fb, whose console framebuffer is not on the screen any more: ISO 30 stayed on the boot logo).   sh test/ws-start-test.sh
H="$(cd "$(dirname "$0")/.." && pwd)"; T=$(mktemp -d); trap 'rm -rf $T' EXIT; fail=0
# the part of macdesktop_start from ws_up to the console fallback
awk '/^\tws_up\(\)/{on=1} /^\t# what the window server ended up with/{on=0} on' "$H/launchd/libexec/macdesktop" |
	sed -e "s|/dev/dri/card0 \]|$T/card0 ]|" -e "s|/usr/local/sbin/WindowServer \]|$T/card0 ]|" -e "s|/var/run/WindowServer.pid|$T/pid|g" -e "s|/var/log/WindowServer.log|$T/log|g" -e "s|/var/tmp/mesa_shader_cache|$T/cache|g" -e "s|/dev/console|$T/console|g" > $T/block
[ -s $T/block ] || { echo "FAIL: the block was not found"; exit 1; }
run() {	# $1 name, $2 quarter seconds the GL server needs (0: it ends at once), $3 expected result
	: > $T/card0; chmod +x $T/card0; rm -f $T/sock $T/started
	r=$( WS=WindowServer; WS_SOCKET=$T/sock; FPSOPT=; GLT=$2; TICK=0; ALIVE=; KIND=
		sleep() { [ "$1" = 0.25 ] || return 0; TICK=$((TICK+1)); [ "$ALIVE" = gl ] && [ $TICK -ge $GLT ] && : > $T/sock; [ "$ALIVE" = sw ] && : > $T/sock; }
		daemon() { case "$*" in *"-r gl"*) KIND=gl; [ $GLT = 0 ] || ALIVE=gl ;; *ttyv0*) KIND=fb ;; *) KIND=sw; ALIVE=sw ;; esac; TICK=0; }
		pgrep() { [ -n "$ALIVE" ]; }
		pkill() { ALIVE=; }
		kenv() { echo QEMU; }
		env() { while case "$1" in *=*) true ;; *) false ;; esac; do shift; done; "$@"; }
		# [ -S ] on a plain file
		eval "$(sed 's/\[ ! -S \$WS_SOCKET \]/[ ! -e $WS_SOCKET ]/; s/\[ -S \$WS_SOCKET \]/[ -e $WS_SOCKET ]/' $T/block)" >/dev/null 2>&1
		echo $KIND )
	if [ "$r" = "$3" ]; then echo "ok: $1 -> $r"; else echo "FAIL: $1 -> $r, expected $3"; fail=1; fi
}
# the FreeBSD server's own fallbacks
wsbsd_windowserver=native
run "GL server up at once" 2 gl
run "GL server needs 15 s" 60 gl
run "GL server ends at once" 0 sw
run "GL server never listens" 100000 sw
# the Mach-O server (wsbsd_windowserver="macho") and its way back to the FreeBSD one
macho() {	# $1 name, $2 1: it comes up, $3 the setting, $4 expected
	: > $T/card0; chmod +x $T/card0; : > $T/wsm.up; mkdir -p $T/wsm; : > $T/wsm/WindowServer; chmod +x $T/wsm/WindowServer
	sed -e "s|/usr/libexec/pearos/wsmacho|$T/wsm|" -e "s|/var/run/wsbsd/display.sock|$T/display.sock|g" -e "s|> /var/run/wsbsd/ws.macho|> $T/marker|" \
		-e 's/\[ ! -S $WS_SOCKET \]/[ ! -e $WS_SOCKET ]/' -e 's/\[ -S $WS_SOCKET \]/[ -e $WS_SOCKET ]/' -e 's/\[ ! -S $WSDS \]/false/' $T/block > $T/mblock
	r=$( WS=WindowServer; WS_SOCKET=$T/sock.$2.$3; FPSOPT=; UP=$2; wsbsd_windowserver=$3; ALIVE=; KIND=
		sleep() { :; }
		mkdir() { :; }
		rm() { :; }
		daemon() { case "$*" in *WindowServerDisplay*) : ;; *"-b bridge"*) if [ $UP = 1 ]; then KIND=macho; ALIVE=m; : > $WS_SOCKET; fi ;; *) KIND=native; ALIVE=n; : > $WS_SOCKET ;; esac; }
		pgrep() { [ -n "$ALIVE" ]; }
		pkill() { ALIVE=; }
		kenv() { echo QEMU; }
		sysctl() { echo ${BOOTSTRAP:-700}; }
		env() { while case "$1" in *=*) true ;; *) false ;; esac; do shift; done; "$@"; }
		eval "$(cat $T/mblock)" >/dev/null 2>&1
		echo $KIND )
	if [ "$r" = "$4" ]; then echo "ok: $1 -> $r"; else echo "FAIL: $1 -> $r, expected $4"; fail=1; fi
}
macho "the Mach-O server by default" 1 "" macho
macho "the setting macho" 1 macho macho
macho "the setting native" 1 native native
macho "the Mach-O server does not come up" 0 macho native
BOOTSTRAP=0; macho "no launchd serves the Mach bootstrap" 1 macho native; BOOTSTRAP=
exit $fail
