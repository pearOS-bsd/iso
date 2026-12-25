#!/bin/sh
# Builds every application of the apps repository that is not built by its own section of build.sh, and puts it into the image:
#   sh apps-loop.sh TREE WORK ROOT
#     TREE  a directory with apps/ next to SDK/, QuartzCore/ and darwinator/ (build.sh passes $CCW; the layout the build-bsd.sh scripts of apps expect)
#     WORK  scratch directory (logs in WORK/apps-loop/logs)         ROOT  the root of the image (a work directory is fine: nothing outside ROOT is written)
#     SDK_WORK  where dyld/tools/sdk was run (default WORK/oss)
# For each apps/<name>:
#   * bsd.manifest              built by apps/common/build-bsd-generic.sh (clang -target x86_64-apple-macosx + ld64.lld on the open header tree, no Mac);
#   * build-bsd.sh, no manifest  built by that script (OUT/<name>); a bundle it makes is installed the same way;
#   * the applications that build.sh builds in their own sections (the list below) are only looked up in the image.
# Where it goes: the bundle stands at the Mac's path of the application (MACPATH of the manifest: /System/Applications, /System/Applications/Utilities, /System/Library/CoreServices, ...)
# under our name; the skeleton of a Mac name that ours replaces is removed (as the launcher applications do).  An application with a launchd/*.plist (a helper, an agent) goes to
# /usr/libexec/pearos/<Name>.app and its plists to /usr/libexec/pearos/jobs, where boot/wsbsd_macstack starts them for the console user, as for ControlCenter and SystemUIServer.
# One application that does not build never stops the image: it is a line "failed" in ROOT/usr/share/pearos/apps-built.txt with the first error, and the loop goes on.  Exit status 0.
TREE="${1:?tree with apps/}"; WORK="${2:?work directory}"; ROOT="${3:?image root}"
HERE="$(cd "$(dirname "$0")" && pwd)"
AP="$TREE/apps"; LW="$WORK/apps-loop"; LOGS="$LW/logs"; OUTD="$LW/out"; LIST="$LW/list.txt"
export SDK_WORK="${SDK_WORK:-$WORK/oss}"; export BSD_SHARED="$LW/shared"
mkdir -p "$LOGS" "$OUTD" "$ROOT/usr/share/pearos"; : > "$LIST"; rm -f "$LW/replaced.txt"
[ -d "$AP" ] || { echo "NOTE: apps-loop: no $AP"; exit 0; }
[ -d "$SDK_WORK/sdk" ] || { echo "NOTE: apps-loop: no open SDK at $SDK_WORK (dyld/tools/sdk/build-open-sdk.sh): no application built"; exit 0; }
PEARLIB=/usr/libexec/pearos
# built by their own sections of build.sh: name|where it is in the image
SKIP="controlcenter-cocoa|$PEARLIB/ControlCenter.app
dock-cocoa|/System/Library/CoreServices/Dock.app
finder-cocoa|/System/Library/CoreServices/Finder.app
launchers|/System/Applications/Apps.app
notificationcenter-cocoa|$PEARLIB/NotificationCenter.app
preview-cocoa|/Applications/Preview.app
screencapture|/usr/sbin/screencapture
spotlight-cocoa|$PEARLIB/Spotlight.app
systemuiserver-cocoa|$PEARLIB/SystemUIServer.app
windowmanager-cocoa|$PEARLIB/WindowManager.app
loginwindow|/usr/local/bin/loginwindow-gnustep
topbar|/usr/local/bin/TopBar-gnustep
layouttool|-
uitest|-
common|-"
first_error() {    # LOG: the line that says why it did not build
	e=$(grep -m1 "file not found" "$1" 2>/dev/null); [ -n "$e" ] || e=$(grep "error:" "$1" 2>/dev/null | grep -v "too many errors" | head -1); [ -n "$e" ] || e=$(grep -m1 "ERROR" "$1" 2>/dev/null); [ -n "$e" ] || e=$(tail -1 "$1" 2>/dev/null)
	echo "$e" | sed 's#/[^ :]*/apps/##; s/|/ /g' | cut -c1-200
}
install_bundle() {    # BUNDLE NAME DIR: copy the bundle into ROOT/DIR
	rm -rf "$ROOT$3/$2.app"; mkdir -p "$ROOT$3" && cp -R "$1" "$ROOT$3/$2.app"
}
for d in "$AP"/*/; do
	n=$(basename "$d"); [ -f "$d/build.sh" ] || [ -f "$d/build-bsd.sh" ] || [ -f "$d/bsd.manifest" ] || continue
	s=$(echo "$SKIP" | grep "^$n|" | head -1)
	if [ -n "$s" ]; then
		w=${s#*|}
		if [ "$w" = "-" ]; then echo "skipped|$n|not an application of the image" >> "$LIST"
		elif [ -e "$ROOT$w" ] || { case "$w" in /usr/local/bin/*) [ -e "$w" ] ;; *) false ;; esac; }; then echo "built|$n|$w|by its own section of build.sh" >> "$LIST"
		else echo "absent|$n|$w is made by its own section of build.sh, which has not put it into this root" >> "$LIST"; fi
		continue
	fi
	O="$OUTD/$n"; mkdir -p "$O"; L="$LOGS/$n.log"
	if [ -f "$d/build-bsd.sh" ]; then sh "$d/build-bsd.sh" "$O" > "$L" 2>&1; rc=$?
	elif [ -f "$d/bsd.manifest" ]; then sh "$AP/common/build-bsd-generic.sh" "$d" "$O" > "$L" 2>&1; rc=$?
	else echo "failed|$n|no build-bsd.sh and no bsd.manifest (build.sh needs a Mac)" >> "$LIST"; continue; fi
	NAME=; EXE=; MACPATH=; MACNAME=; ROLE=app; MULTI=; [ -f "$d/bsd.manifest" ] && . "$d/bsd.manifest"
	if [ -z "$NAME" ]; then    # an own build-bsd.sh: the first bundle it made
		B=$(ls -d "$O"/*.app 2>/dev/null | head -1); NAME=$(basename "${B:-x.app}" .app); EXE=$(ls "$B/Contents/MacOS" 2>/dev/null | head -1)
	fi
	B="$O/$NAME.app"
	if [ "$rc" != 0 ] || [ ! -d "$B" ] || [ ! -x "$B/Contents/MacOS/$EXE" ]; then
		echo "failed|$n|$(first_error "$L")" >> "$LIST"; echo "NOTE: $n did not build (see $L)"; continue
	fi
	# helper or agent with a launchd job: /usr/libexec/pearos + the job
	set -- "$d"/launchd/*.plist
	if [ -f "$1" ]; then
		install_bundle "$B" "$NAME" "$PEARLIB"; mkdir -p "$ROOT$PEARLIB/jobs"
		for p in "$d"/launchd/*.plist; do install -m 644 "$p" "$ROOT$PEARLIB/jobs/"; done
		echo "built|$n|$PEARLIB/$NAME.app|launchd job $(cd "$d/launchd" && ls *.plist | tr '\n' ' ')" >> "$LIST"; continue
	fi
	[ -n "$MACPATH" ] || MACPATH=/Applications
	if [ "$MULTI" = 1 ]; then    # one program that makes several bundles (the input method containers)
		# merged into the bundle that is already there: HanjaTool (hanjatool, built first) lives inside KoreanIM.app/Contents/PlugIns, and install_bundle's rm -rf wiped it
		for b in "$O"/*.app; do bn=$(basename "$b" .app); mkdir -p "$ROOT$MACPATH/$bn.app"; cp -R "$b/." "$ROOT$MACPATH/$bn.app/"; done
		echo "built|$n|$MACPATH/*.app|$(ls -d "$O"/*.app | wc -l | tr -d ' ') bundles" >> "$LIST"; continue
	fi
	if [ -n "$MACNAME" ] && [ "$MACNAME" != "$NAME" ]; then rm -rf "$ROOT$MACPATH/$MACNAME.app"; echo "$MACPATH/$MACNAME.app" >> "$LW/replaced-paths.txt"; [ "$MACPATH" = /System/Applications ] && echo "$MACNAME.app" >> "$LW/replaced.txt"; fi    # wsbsd_macdeps must not add the Mac's skeleton of that name again at boot
	install_bundle "$B" "$NAME" "$MACPATH"
	echo "built|$n|$MACPATH/$NAME.app|$ROLE" >> "$LIST"
done
OK=$(grep -c '^built|' "$LIST"); NO=$(grep -c '^failed|' "$LIST")
{ echo "# applications of the apps repository in this image (iso/apps-loop.sh): state|apps directory|where in the image or why it did not build|note"; echo "# built $OK, failed $NO ($(date -u +%Y-%m-%dT%H:%M:%SZ))"; cat "$LIST"; } > "$ROOT/usr/share/pearos/apps-built.txt"
cp "$ROOT/usr/share/pearos/apps-built.txt" "$LW/apps-built.txt"
[ -f "$LW/replaced.txt" ] && sort -u "$LW/replaced.txt" > "$ROOT/usr/share/pearos/apps-replaced.txt"
echo "apps-loop: $OK applications built, $NO did not (the list: /usr/share/pearos/apps-built.txt)"
exit 0
