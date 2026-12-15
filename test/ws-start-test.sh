#!/bin/sh
# The window server start of rc.d/macdesktop, with stand-ins for daemon / pgrep / pkill: a GL server that needs 15 s must not be killed, one that never comes up must be followed by the software compositor on the
# same DRM device (not by wsd-fb, whose console framebuffer is not on the screen any more: ISO 30 stayed on the boot logo).   sh test/ws-start-test.sh
H="$(cd "$(dirname "$0")/.." && pwd)"; T=$(mktemp -d); trap 'rm -rf $T' EXIT; fail=0
# the part of macdesktop_start from ws_up to the console fallback
awk '/^\tws_up\(\)/{on=1} /^\t# what the window server ended up with/{on=0} on' "$H/overlay/etc-rc.d-macdesktop" |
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
run "GL server up at once" 2 gl
run "GL server needs 15 s" 60 gl
run "GL server ends at once" 0 sw
run "GL server never listens" 100000 sw
exit $fail
