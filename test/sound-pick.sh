#!/bin/sh
# the choice of the default sound card (overlay/etc-rc.d-wsbsd_sound) on copies of /dev/sndstat: sh test/sound-pick.sh
S="$(cd "$(dirname "$0")/.." && pwd)/overlay/etc-rc.d-wsbsd_sound"; T="$(mktemp)"; fail=0
check() { # expected unit (empty: leave the default), name, sndstat lines
	printf 'Installed devices:\n%b' "$3" > "$T"; got="$(sh "$S" pick "$T")"
	if [ "$got" = "$1" ]; then echo "ok   $2"; else echo "FAIL $2: got '$got', expected '$1'"; fail=1; fi
}
check 1 "HDMI default, rear analog there" 'pcm0: <NVIDIA (0x0080) (HDMI/DP 8ch)> (play) default\npcm1: <Realtek ALC892 (Rear Analog 5.1/2.0)> (play/rec)\npcm2: <Realtek ALC892 (Front Analog)> (play/rec)\n'
check "" "analog is already the default" 'pcm0: <Realtek ALC269 (Internal Analog)> (play/rec) default\npcm1: <Intel Tiger Lake (HDMI/DP 8ch)> (play)\n'
check 2 "speaker before rear analog" 'pcm0: <AMD (HDMI/DP 8ch)> (play) default\npcm1: <ALC (Rear Analog)> (play)\npcm2: <ALC (Speaker)> (play)\n'
check "" "only HDMI" 'pcm0: <AMD (HDMI/DP 8ch)> (play) default\n'
check "" "a USB card is the default" 'pcm0: <Realtek (Analog)> (play)\npcm1: <USB audio> (play/rec) default\n'
rm -f "$T"; exit $fail
