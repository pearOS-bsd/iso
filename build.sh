#!/bin/sh
# Builds the ISO. Run as root on FreeBSD (CI: vmactions/freebsd-vm), from the repository:  sh wsbsd/iso/build.sh
#   OUT=dir               where the ISO goes (default wsbsd/iso-out)
#   PLOADER_DIR=dir       the Ploader build (ploader_x64.efi, theme/, drivers_x64/): from the `ploader` job of .github/workflows/iso.yml
#   SKIP_SOFTWARE=1       the software (GNUstep stack, WindowServer, apps) is already built and installed under /usr/local
#   Glass path (Liquid Glass of AppKit), ON by default since 2026-12-07: dyld is built with the extended version map (DYLD_VERSIONMAP_EXTRA=0 builds the old table), the Finder is linked with SDK 26.0
#   (FC_SDK=14.0 links the classic Finder), the boot script macdesktop touches /tmp/ca-defer (macdesktop_ca_defer="NO" in pearos.conf turns that off).  Which programs it reaches: docs/development/FINDER-PIXEL-DIFF.md 'Glass path in the ISO'
#   PEAR_BASE=freebsd     build on FreeBSD's release tarballs instead of pearOS's own base and kernel (default pearos: github.com/pearOS-bsd/base; docs development/BASE.md)
# The result: pearOS-UltraC0re-<arch>-<YY.MM>.iso (the year and month of the build; PEAROS_VERSION overrides), UEFI, Ploader first, FreeBSD's loader without screens, then the window server.
set -e
HERE="$(cd "$(dirname "$0")" && pwd)"
ARCH="$(uname -p)"; case "$ARCH" in amd64) EFINAME=BOOTX64.EFI; PLNAME=ploader_x64.efi; RELDIR=amd64 ;; aarch64) EFINAME=BOOTAA64.EFI; PLNAME=ploader_aa64.efi; RELDIR=arm64/aarch64 ;; *) echo "unsupported $ARCH"; exit 1 ;; esac
# the base of the image: a newer 14.x than the build machine is fine (what is built here runs on later 14.x); override with FREEBSD_RELEASE
REL="${FREEBSD_RELEASE:-14.5-RELEASE}"
WORK="${WORK:-/tmp/isowork}"; ROOT="$WORK/root"; OUT="${OUT:-$HERE/iso-out}"
export IGNORE_OSVERSION=yes
mkdir -p "$WORK" "$OUT"; [ -d "$ROOT" ] && chflags -R noschg,nouchg "$ROOT" 2>/dev/null; rm -rf "$ROOT"; mkdir -p "$ROOT"
pear_fetch() {   # repo ref dir
	rm -rf "$3"; mkdir -p "$3"
	fetch -q -o "$WORK/$1.tgz" "https://github.com/pearOS-bsd/$1/archive/$2.tar.gz" 2>/dev/null && tar -xzf "$WORK/$1.tgz" -C "$3" --strip-components=1 2>/dev/null; rm -f "$WORK/$1.tgz"
	[ -n "$(ls -A "$3" 2>/dev/null)" ]
}
pear_repo() {    # NAME [CHECKOUT]: the directory of a repository: the checkout given in the variable (D_DIR=..., SKYLIGHT_DIR=...), else fetched (PEAR_REF: the branch, default main; PEAR_REF_<repo>, e.g. PEAR_REF_glyphs=glass/all, overrides it for one repository: the glass branches exist in a few repositories only)
	if [ -n "$2" ] && [ -d "$2" ]; then echo "$2"; return 0; fi
	d="$WORK/repos/$1"; [ -n "$PEAR_FRESH" ] && [ -z "$(eval echo \$PEAR_FRESHED_$1)" ] && { rm -rf "$d"; eval "PEAR_FRESHED_$1=1"; }	# PEAR_FRESH=1: fetch again (a WORK of an earlier build keeps its copies, which may be old)
	[ -n "$(ls -A "$d" 2>/dev/null)" ] || pear_fetch "$1" "$(eval echo "\${PEAR_REF_$1:-${PEAR_REF:-main}}")" "$d" || { echo "pearOS-bsd/$1 could not be fetched" >&2; return 1; }
	echo "$d"
}
# every repository pearOS is made of (github.com/pearOS-bsd): the daemons, the protocol, the window server, AppKit and the launcher, the frameworks, the programs
# GLYPHS (default: own, owner decision 2026-12-05): the symbol glyphs of pearOS-bsd/glyphs (GPL-3.0, shapes of Mayonnaise; the image carries only the generated
# data file, the licence text and a pointer to the source).  GLYPHS=apple is the opt-out for debugging only (Apple's catalogues, taken from the build tree / the Mac cache disk, never from a repository).
# GLYPHS_CAR=/path/CoreGlyphs.car and GLYPHS_ICONS=/dir (the icns files of gen_icons.py) use files that are already built.
GLYPHS="${GLYPHS:-own}"
if [ "$GLYPHS" != apple ] && { [ -z "$GLYPHS_CAR" ] || [ -z "$GLYPHS_ICONS" ]; }; then GLYPHS_DIR=$(pear_repo glyphs "$GLYPHS_DIR") || exit 1; fi
D_DIR=$(pear_repo d "$D_DIR") || exit 1;                                  SKYLIGHT_DIR=$(pear_repo SkyLight "$SKYLIGHT_DIR") || exit 1
WSRV_DIR=$(pear_repo WindowServer "$WINDOWSERVER_DIR") || exit 1;         APPKIT_DIR=$(pear_repo AppKit "$APPKIT_DIR") || exit 1
OPEN_DIR=$(pear_repo open "$OPEN_DIR") || exit 1;                         SDK_DIR=$(pear_repo SDK "$SDK_DIR") || exit 1
QC_DIR=$(pear_repo QuartzCore "$QUARTZCORE_DIR") || exit 1;               COREUI_DIR=$(pear_repo CoreUI "$COREUI_DIR") || exit 1
LS_DIR=$(pear_repo LaunchServices "$LAUNCHSERVICES_DIR") || exit 1;       APPS_DIR=$(pear_repo apps "$APPS_DIR") || exit 1
IS_DIR=$(pear_repo IconServices "$ICONSERVICES_DIR") || exit 1
METAL_DIR=$(pear_repo Metal "$METAL_DIR") || exit 1                 # client/pmwc.c: WindowServer draws the glass with QuartzCore's shaders through the Metal helper
# pear-metal-helper: the GPL fork github.com/pearOS-bsd/metal2vulkan (branch pearos), its own repository; a separate program in the image (licence and source below)
M2V_DIR=$(_r="$PEAR_REF"; PEAR_REF=pearos; pear_repo metal2vulkan "$METAL2VULKAN_DIR"; PEAR_REF="$_r") || M2V_DIR=""
export SKYLIGHT_DIR D_DIR; export WINDOWSERVER_DIR="$WSRV_DIR"
# the workspace: the layout the build scripts were written for (wsbsd/<module>, the programs next to it), made of links to the repositories
W="$WORK/ws"; rm -rf "$W"; mkdir -p "$W/wsbsd"; WS="$W/wsbsd"; export GITHUB_WORKSPACE="$W"
ln -s "$WSRV_DIR" "$W/WindowServer"; ln -s "$SKYLIGHT_DIR" "$W/SkyLight"; ln -s "$D_DIR" "$W/d"
# copies, not links: the scripts reach their neighbours with "$D/../sdk" and the kernel resolves ".." through a link into the repository, not into this tree
put() { mkdir -p "$2"; (cd "$1" && tar cf - --exclude .git .) | (cd "$2" && tar xf -); }
for l in "$SDK_DIR:sdk" "$SDK_DIR/defaults:defaults" "$QC_DIR:quartzcore" "$COREUI_DIR:coreui" "$APPKIT_DIR:appkit" "$OPEN_DIR:open" \
	"$LS_DIR:launchservices" "$LS_DIR/desktop-pictures:desktop-pictures" "$HERE:iso" "$HERE/ci:ci" "$HERE/ports:ports" "$HERE/dmg:dmg" "$HERE/pkg:pkg" \
	"$APPS_DIR/finder-cocoa:finder-cocoa" "$APPS_DIR/topbar:topbar" "$APPS_DIR/loginwindow:loginwindow"; do put "${l%%:*}" "$WS/${l##*:}"; done
for p in terminal ksa uitest; do put "$APPS_DIR/$p" "$W/$p"; done

echo "== 1. the software"
pkg info -e zsh >/dev/null 2>&1 || pkg install -y zsh >/dev/null 2>&1 || true
pkg info -e sudo >/dev/null 2>&1 || pkg install -y sudo >/dev/null 2>&1 || true
pkg info -e zsh-autosuggestions >/dev/null 2>&1 || pkg install -y zsh-autosuggestions >/dev/null 2>&1 || true
pkg info -e mDNSResponder >/dev/null 2>&1 || pkg install -y mDNSResponder >/dev/null 2>&1 || true   # Bonjour (Apple's mDNSResponder, open source): boot/wsbsd_mdns; github.com/pearOS-bsd/d bsd/mdnsd
pkg info -e lsof >/dev/null 2>&1 || pkg install -y lsof >/dev/null 2>&1 || true       # Sloth (a test application) runs /usr/sbin/lsof, which the Mac has and FreeBSD does not
if [ -z "$SKIP_SOFTWARE" ]; then
	pkg install -y python3 gmake pkgconf git >/dev/null 2>&1 || true
pkg info -e perl5 >/dev/null 2>&1 || pkg install -y perl5 >/dev/null 2>&1 || true   # dyld: xnu's system call stubs and Libc's features header are generated by perl scripts
pkg info -e llvm21 >/dev/null 2>&1 || pkg install -y llvm21 >/dev/null 2>&1 || true   # clang + ld64.lld: launchd and /open (Mach-O programs built on FreeBSD)
	sh "$WS/ci/gnustep-setup.sh" > "$WORK/gnustep.log" 2>&1 || { tail -30 "$WORK/gnustep.log"; exit 1; }
	# the display server back-end of the gui must be ours (back-wsd): the one of the package (X11) makes every program die with "Unable to connect to X Server"
	BACK=/usr/local/GNUstep/Local/Library/Bundles/libgnustep-back-032.bundle/libgnustep-back-032      # libs-back installs into the Local domain, which GNUstep searches before System
	if ! strings "$BACK" 2>/dev/null | grep -q WsdServer; then
		echo "ERROR: the installed libgnustep-back has no WindowServer server (the libs-back build or install failed); logs follow"
		echo "--- gnustep-setup.sh output (errors)"; grep -n -i -E "error|fatal|undefined|No such file|Stop\." "$WORK/gnustep.log" | head -40
		echo "--- libs-back build log (tail)"; tail -40 /tmp/back-build.log 2>/dev/null
		echo "--- gnustep-setup.sh output (tail)"; tail -30 "$WORK/gnustep.log"
		ls -la "$BACK" 2>&1; exit 1
	fi
	sh "$WS/ci/opal-build.sh" > "$WORK/opal.log" 2>&1 || true      # the script ends with a demo that is not needed here; the libraries are checked below
fi
. /usr/local/GNUstep/System/Library/Makefiles/GNUstep.sh
for need in /usr/local/GNUstep/System/Library/Libraries/libgnustep-gui.so.0.32 /usr/local/GNUstep/System/Library/Libraries/libgnustep-base.so.1.31 /usr/local/GNUstep/Local/Library/Libraries/libgnustep-corebase.so.0 /usr/local/GNUstep/Local/Library/Libraries/libopal.so.0; do
	[ -f "$need" ] || { echo "missing after the software build: $need"; ls /usr/local/GNUstep/System/Library/Libraries /usr/local/GNUstep/Local/Library/Libraries 2>&1 | head -20; tail -20 "$WORK/gnustep.log" "$WORK/opal.log" 2>/dev/null; exit 1; }
done
# the window server twice: WindowServer = DRM/KMS display + OpenGL ES compositor (Mesa; used when a GPU driver is loaded), wsd-fb = the console framebuffer + software compositor (no GPU driver: EFI GOP, VMs, NVIDIA).
# The boot script macdesktop starts WindowServer first and falls back to wsd-fb when it cannot get a display; WindowServer itself falls back to the software compositor when EGL / GLES2 cannot be initialised.
pkg info -e mesa-libs >/dev/null 2>&1 || pkg install -y mesa-libs mesa-dri libdrm >/dev/null 2>&1 || true
# Metal: pear-metal-helper (Rust, the stable Rust of the packages) and the Vulkan loader; Mesa's Vulkan drivers (lavapipe, Intel, AMD) come with mesa-dri
pkg info -e vulkan-loader >/dev/null 2>&1 || pkg install -y vulkan-loader >/dev/null 2>&1 || true
pkg info -e rust >/dev/null 2>&1 || pkg install -y rust >/dev/null 2>&1 || true
if [ -n "$M2V_DIR" ] && [ -f "$M2V_DIR/scripts/pearos-helper-build.sh" ]; then
	install -d /usr/local/libexec
	TMPDIR="$WORK" sh "$M2V_DIR/scripts/pearos-helper-build.sh" /usr/local/libexec >"$WORK/m2v.log" 2>&1 && echo "pear-metal-helper built" || { echo "NOTE: pear-metal-helper did not build (see $WORK/m2v.log)"; tail -5 "$WORK/m2v.log"; }
else echo "NOTE: pearOS-bsd/metal2vulkan not fetched: no Metal in the image"; fi
# pear-msl: the Metal Shading Language compiler of newLibraryWithSource: (Metal repo, compiler/), run by pear-metal-helper; clang from the llvm19 package is linked in,
# libLLVM.so.19.1 is the one Mesa needs.  BSD (compiler/ 2-clause, upstream/reef-msl 3-clause: its notice goes with it).
if [ -f "$METAL_DIR/compiler/build-bsd.sh" ]; then
	pkg info -e llvm19 >/dev/null 2>&1 || pkg install -y llvm19 >/dev/null 2>&1 || true
	install -d /usr/local/libexec
	sh "$METAL_DIR/compiler/build-bsd.sh" "$WORK/msl" >"$WORK/msl.log" 2>&1 && install -m 755 "$WORK/msl/pear-msl" /usr/local/libexec/pear-msl && echo "pear-msl built" || { echo "NOTE: pear-msl did not build (see $WORK/msl.log): no newLibraryWithSource:"; tail -5 "$WORK/msl.log"; }
fi
(cd "$WSRV_DIR" && gmake SKYLIGHT="$SKYLIGHT_DIR" METAL="$METAL_DIR" fb >/dev/null && install -d /usr/local/sbin && install -m 755 WindowServer /usr/local/sbin/wsd-fb && { gmake SKYLIGHT="$SKYLIGHT_DIR" METAL="$METAL_DIR" full >"$WORK/wsd-full.log" 2>&1 && install -m 755 WindowServer /usr/local/sbin/WindowServer || { echo "NOTE: gmake full failed (no Mesa / libdrm?), WindowServer is the framebuffer build"; tail -5 "$WORK/wsd-full.log"; install -m 755 wsd-fb /usr/local/sbin/WindowServer 2>/dev/null || cp /usr/local/sbin/wsd-fb /usr/local/sbin/WindowServer; }; } && gmake wsspace wsshot wsclick wskey wsdrag wswins wsfps wsmove wscursor >/dev/null && install -d /usr/local/bin && install -m 755 wsspace wsshot wsclick wskey wsdrag wswins wsfps wsmove wscursor /usr/local/bin/)
(install -d /usr/local/bin; sh "$WS/dmg/build.sh" "$WORK/dmg" >"$WORK/dmgtool.log" 2>&1 && install -m 755 "$WORK/dmg/dmgtool" "$WORK/dmg/hdiutil" "$WORK/dmg/hdiutil-core" /usr/local/bin/ || echo "NOTE: dmgtool / hdiutil did not build (see $WORK/dmgtool.log)"; cd "$WSRV_DIR/src" && for f in client compositor_sw region ipc evrec buffer; do cc -O2 -fPIC -std=c99 -D_DEFAULT_SOURCE -I"$WSRV_DIR/include" -I"$SKYLIGHT_DIR/include" -c $f.c -o "$WORK/ws_$f.o"; done; cc -shared -o /usr/local/lib/libwsclient.so "$WORK"/ws_*.o -lm)
# installer (pkg/): installs .pkg packages with the command line of the Mac's /usr/sbin/installer, at the Mac's path
sh "$WS/pkg/build.sh" "$WORK/pkg" >"$WORK/pkg.log" 2>&1 || echo "NOTE: installer did not build (see $WORK/pkg.log)"
sh "$WS/sdk/build-compat.sh" "$WORK/compat" > "$WORK/compat.log" 2>&1; install -m 755 "$WORK/compat/libwsbsdcompat.so" /usr/local/lib/libwsbsdcompat.so; install -m 755 "$WORK/compat/libQuartzCore.so" /usr/local/lib/libQuartzCore.so
# Wi-Fi: CoreWLAN, CoreWiFi and airportd, laid out as on the Mac (installed below under /System and /usr/libexec)
sh "$WS/sdk/build-corewlan.sh" "$WORK/cw" > "$WORK/corewlan.log" 2>&1; WSBSD="$WS" sh "$D_DIR/bsd/airportd/build.sh" "$WORK/cw" >> "$WORK/corewlan.log" 2>&1; [ -x "$WORK/cw/usr/libexec/airportd" ] || { echo "airportd did not build"; tail -20 "$WORK/corewlan.log"; exit 1; }
# notifications: usernoted (the daemon) and wsnotify (a command line client), laid out like airportd; this build must not stop the image
WSBSD="$WS" sh "$D_DIR/bsd/usernoted/build.sh" "$WORK/cw" "$WORK/compat" > "$WORK/usernoted.log" 2>&1 || tail -5 "$WORK/usernoted.log"
# launchd and the launch agents of the desktop (Dock, SystemUIServer, Finder, Terminal): without them the boot script starts the programs by hand
# the Open and Save Panel Service (as on the Mac, under AppKit.framework/Versions/C/XPCServices; the programs start it on the first panel)
WSBSD="$WS" COMPAT="$WORK/compat" sh "$D_DIR/bsd/xpcservices/build.sh" "$WORK/cw/System/Library/Frameworks/AppKit.framework/Versions/C/XPCServices" > "$WORK/xpcservice.log" 2>&1 || tail -5 "$WORK/xpcservice.log"
sh "$D_DIR/bsd/launchd/build.sh" "$WORK/cw" > "$WORK/launchd.log" 2>&1 || tail -5 "$WORK/launchd.log"
install -d /usr/local/bin /usr/local/libexec
install -d /usr/local/share/wsbsd/icons && install -m 644 "$HERE"/icons/*.icns /usr/local/share/wsbsd/icons/
# the asset catalogues of the Mac that the legacy GNUstep file panels read (coreui): none is in a repository any more (2026-12-05); GLYPHS=apple copies them from a build tree that has them (coreui/assets)
install -d /usr/local/share/wsbsd/coreui
# GLYPHS=own (the default, see "the glyphs of pearOS" below): none of Apple's asset catalogues is copied into the image; only GLYPHS=apple (debugging) copies them from the build tree
if [ "$GLYPHS" = apple ]; then for c in CoreTypes-Info.plist name_aliases.strings DesktopServicesPriv.car; do [ -f "$WS/coreui/assets/$c" ] && install -m 644 "$WS/coreui/assets/$c" /usr/local/share/wsbsd/coreui/ || true; done; fi
if [ "$GLYPHS" = apple ]; then for c in CoreTypes; do [ -f "$WS/coreui/assets/$c.car" ] && install -m 644 "$WS/coreui/assets/$c.car" /usr/local/share/wsbsd/coreui/$c.car; [ -f /usr/local/share/wsbsd/coreui/$c.car ] || echo "NOTE: $c.car (legacy wsbsd copy for the GNUstep file panels) is not in the build tree; the Cocoa stack does not need it: CoreTypes.bundle (Assets.car, Info.plist, icns) and CoreGlyphs.bundle come from the Mac cache disk at run time (macdeps system-resources.sh / framework-resources.sh), never from this repository"; done; fi
# the status area of the menu bar (it talks to WindowServer through the client library: a static archive of the objects above)
ar rcs "$WORK/libwsclient.a" "$WORK"/ws_*.o
COMPAT="$WORK/compat" WSCLIENT="$WORK/libwsclient.a" sh "$WS/topbar/build.sh" "$WORK/topbar" > "$WORK/topbar.log" 2>&1; install -m 755 "$WORK/topbar/TopBar" /usr/local/bin/TopBar-gnustep || { cat "$WORK/topbar.log"; exit 1; }
COMPAT="$WORK/compat" sh "$WS/loginwindow/build.sh" "$WORK/loginwindow" > "$WORK/loginwindow.log" 2>&1; install -m 755 "$WORK/loginwindow/loginwindow" /usr/local/bin/loginwindow-gnustep || { cat "$WORK/loginwindow.log"; exit 1; }
# the Finder is the Cocoa one (apps/finder-cocoa, built in the CCW section below and installed over this placeholder directory, which only lets the layout step map /System/Library/CoreServices/Finder.app)
rm -rf /usr/local/share/wsbsd/Finder.app; install -d /usr/local/share/wsbsd/Finder.app
for a in terminal:Terminal-gnustep uitest:UITest-gnustep; do d="${a%%:*}"; b="${a##*:}"; (cd "$WS/../$d" && make gnustep $( [ "$d" = uitest ] || echo COMPAT="$WORK/compat" ) WS="$WS" > "$WORK/$d.log" 2>&1 && install -m 755 "$b" /usr/local/bin/"$b") || { echo "== $d did not build"; grep -m12 "error" "$WORK/$d.log"; [ "$d" = uitest ] || exit 1; }; done
cc -O2 -o /usr/local/libexec/dyld "$HERE/src/dyld.c"
cc -O2 -I"$WS/sdk/include" -o /usr/local/bin/xattr "$HERE/src/xattr.c" "$WS/sdk/src/xattr.c"
cc -O2 -I/usr/local/include/libdrm -I/usr/local/include -o /usr/local/bin/i915probe "$HERE/src/i915probe.c" 2>"$WORK/i915probe.log" || echo "NOTE: i915probe did not build"
cc -O2 -I/usr/local/include -o /usr/local/bin/gbmprobe "$HERE/src/gbmprobe.c" -L/usr/local/lib -lgbm -lEGL 2>"$WORK/gbmprobe.log" || { echo "NOTE: gbmprobe did not build"; cat "$WORK/gbmprobe.log"; }
cc -O2 -o /usr/local/bin/evdevprobe "$HERE/src/evdevprobe.c" 2>"$WORK/evdevprobe.log" || { echo "NOTE: evdevprobe did not build"; cat "$WORK/evdevprobe.log"; }
install -d /usr/local/sbin; cc -O2 -I"$WS/sdk/include" -o /usr/local/sbin/spctl "$HERE/src/spctl.c" "$WS/sdk/src/xattr.c"

echo "== 2. FreeBSD $REL base and kernel"
# PEAR_BASE=pearos (the default): base.txz and kernel.txz that pearOS builds from FreeBSD source (github.com/pearOS-bsd/base: our src.conf, kernel PEAROS and
# boot logo), from that repository's release, checked against data/base.sha256.  PEAR_BASE=freebsd: FreeBSD's release tarballs, the logo patched into the
# kernel binary.  data/base.tag names the release.  PEAR_BASE_DIR=dir takes the tarballs from a directory (checked the same way).
PEAR_BASE="${PEAR_BASE:-pearos}"
case "$ARCH" in amd64) BASEARCH=amd64 ;; *) BASEARCH=arm64 ;; esac
case "$PEAR_BASE" in
pearos)
	BASE_TAG="$(cat "$HERE/data/base.tag")"; OWN="$WORK/base-own/$BASE_TAG"; mkdir -p "$OWN"
	for s in base kernel src; do
		f="$s-$BASEARCH.txz"
		sum="$(awk -v f="$f" '$2 == f {print $1}' "$HERE/data/base.sha256")"
		[ -n "$sum" ] || { echo "data/base.sha256 has no $f (PEAR_BASE=freebsd builds on FreeBSD's release)"; exit 1; }
		if [ -n "$PEAR_BASE_DIR" ]; then cp "$PEAR_BASE_DIR/$f" "$OWN/$f"
		elif [ ! -f "$OWN/$f" ]; then fetch -q -o "$OWN/$f" "https://github.com/pearOS-bsd/base/releases/download/$BASE_TAG/$f" || { echo "pearOS base $BASE_TAG: $f could not be fetched"; exit 1; }; fi
		[ "$(sha256 -q "$OWN/$f")" = "$sum" ] || { echo "image check failed: $f of pearOS base $BASE_TAG is not the pinned file"; rm -f "$OWN/$f"; exit 1; }
	done
	for s in base kernel; do tar -xpf "$OWN/$s-$BASEARCH.txz" --no-fflags -C "$ROOT"; done
	;;
freebsd)
	for s in base kernel; do
		[ -f "$WORK/$s.txz" ] || fetch -q -o "$WORK/$s.txz" "https://download.freebsd.org/releases/$RELDIR/$REL/$s.txz" || fetch -q -o "$WORK/$s.txz" "https://ftp-archive.freebsd.org/pub/FreeBSD-Archive/old-releases/$RELDIR/$REL/$s.txz"
		tar -xpf "$WORK/$s.txz" --no-fflags -C "$ROOT"
	done
	python3 "$HERE/tools/patch_vt_logo.py" "$ROOT/boot/kernel/kernel" "$ROOT/boot/kernel/kernel" "$WSRV_DIR/src/splash_pear.inc" || echo "NOTE: the boot logo of the kernel was not changed"
	;;
*) echo "PEAR_BASE must be pearos or freebsd"; exit 1 ;;
esac
rm -rf "$ROOT/usr/lib32" "$ROOT/usr/tests" "$ROOT/usr/share/doc" "$ROOT/usr/share/examples" "$ROOT/usr/share/games" "$ROOT/usr/share/man" "$ROOT/usr/share/info" "$ROOT/usr/include" "$ROOT/usr/lib/clang" "$ROOT/usr/share/dtrace" "$ROOT/usr/share/sendmail" "$ROOT/usr/share/openssl"
# the glyphs of pearOS (GLYPHS=own, the default): the catalogue (data), the licence text and the pointer to the source; wsbsd_macdeps links it in place of Apple's Assets.car at boot
if [ "$GLYPHS" != apple ]; then
	if [ -n "$GLYPHS_CAR" ] && [ -f "$GLYPHS_CAR" ]; then cp "$GLYPHS_CAR" "$WORK/CoreGlyphs.car"; else ( cd "$GLYPHS_DIR" && python3 gen.py -o "$WORK/CoreGlyphs.car" ) || { echo "glyphs: gen.py failed"; exit 1; }; fi
	install -d "$ROOT/usr/share/pearos/glyphs" "$ROOT/usr/share/doc/pearos"
	install -m 644 "$WORK/CoreGlyphs.car" "$ROOT/usr/share/pearos/glyphs/CoreGlyphs.car"
	# the pictures of pearOS (folders, documents, the trash ... as icns under the file names of CoreTypes.bundle; pearOS-bsd/glyphs artwork/): GLYPHS_ICONS=dir uses icons that are already made.
	# wsbsd_macdeps puts them over the same names of the Mac's CoreTypes.bundle at boot.  Needs pycairo + numpy on the build machine; without them the image keeps the Mac's pictures (NOTE).
	install -d "$ROOT/usr/share/pearos/icons/CoreTypes"
	if [ -n "$GLYPHS_ICONS" ] && [ -d "$GLYPHS_ICONS" ]; then rm -rf "$WORK/pearicons"; mkdir -p "$WORK/pearicons"; cp "$GLYPHS_ICONS"/*.icns "$WORK/pearicons/"
	else
		PYV=$(python3 -c 'import sys; print("py%d%d" % sys.version_info[:2])')
		python3 -c 'import cairo, numpy' 2>/dev/null || pkg install -y ${PYV}-pycairo ${PYV}-numpy >/dev/null 2>&1 || true
		rm -rf "$WORK/pearicons"; ( cd "$GLYPHS_DIR" && python3 gen_icons.py -o "$WORK/pearicons" ) || echo "NOTE: glyphs gen_icons.py failed: the image keeps the Mac's file pictures"
	fi
	[ -n "$(ls "$WORK/pearicons"/*.icns 2>/dev/null)" ] && install -m 644 "$WORK/pearicons"/*.icns "$ROOT/usr/share/pearos/icons/CoreTypes/"
	{ echo "pearOS symbol glyphs: /usr/share/pearos/glyphs/CoreGlyphs.car"; echo "Source (open, GPL-3.0): https://github.com/pearOS-bsd/glyphs"; echo
	  echo "The file is data generated from the shapes of Mayonnaise (https://github.com/egely1337/mayonnaise, GPL-3.0) and from our own drawings."
	  echo "The pictures /usr/share/pearos/icons/CoreTypes/*.icns are our own drawings from the same repository (data files read by IconServices)."
	  echo "They are read at run time; no program of this image is linked with that code.  No Apple artwork is in them."; echo
	  if [ -n "$GLYPHS_DIR" ] && [ -f "$GLYPHS_DIR/NOTICE" ]; then cat "$GLYPHS_DIR/NOTICE"; echo; fi
	  if [ -n "$GLYPHS_DIR" ] && [ -f "$GLYPHS_DIR/LICENSE" ]; then cat "$GLYPHS_DIR/LICENSE"; fi; } > "$ROOT/usr/share/doc/pearos/GLYPHS-LICENSE.txt"
fi
rm -f "$ROOT"/usr/lib/*.a "$ROOT"/usr/lib/*_p.a "$ROOT"/usr/bin/clang* "$ROOT"/usr/bin/ld.lld "$ROOT"/usr/bin/lld* "$ROOT"/usr/bin/lldb* "$ROOT"/usr/bin/llvm-* "$ROOT"/usr/bin/c++ "$ROOT"/usr/bin/cc "$ROOT"/usr/bin/c89 "$ROOT"/usr/bin/c99 "$ROOT"/usr/bin/cpp "$ROOT"/usr/bin/CC "$ROOT"/usr/bin/ld "$ROOT"/usr/bin/ld.bfd "$ROOT"/usr/bin/ar "$ROOT"/usr/bin/ranlib

echo "== 3. what we built, with the libraries it needs"
mkdir -p "$ROOT/usr/local"
PDFLIBS="$(cd / && ls usr/local/lib/libpoppler-glib.so* usr/local/lib/libEGL_mesa.so* usr/local/lib/libGLX_mesa.so* 2>/dev/null)"   # libEGL_mesa / libGLX_mesa: the Mesa vendor libraries libglvnd dlopens (without them eglGetPlatformDisplay fails with EGL_BAD_PARAMETER and no GL compositor starts)
echo "$PDFLIBS" | grep -q libEGL_mesa || echo "NOTE: libEGL_mesa.so is not installed, the GL compositor cannot start"
true   # dlopen'ed by PDFImage.m: the dependency scan below follows them
tar -C / -cf - $PDFLIBS $(cd / && ls -d usr/local/sbin/mdnsd usr/local/lib/libdns_sd.so* usr/local/share/licenses/mDNSResponder-* 2>/dev/null) usr/local/GNUstep usr/local/sbin/lsof usr/local/sbin/WindowServer usr/local/sbin/wsd-fb usr/local/lib/dri usr/local/lib/gbm usr/local/share/glvnd usr/local/share/drirc.d usr/local/sbin/spctl $(cd / && ls -d usr/local/libexec/pear-metal-helper usr/local/libexec/pear-msl usr/local/lib/libvulkan.so* usr/local/lib/libvulkan_*.so usr/local/share/vulkan 2>/dev/null) usr/local/bin usr/local/libexec/dyld usr/local/lib/libwsclient.so usr/local/lib/libwsbsdcompat.so usr/local/lib/libQuartzCore.so usr/local/share/fonts usr/local/etc/fonts usr/local/share/wsbsd usr/local/bin/zsh usr/local/bin/sudo usr/local/libexec/sudo usr/local/lib/sudo usr/local/share/zsh usr/local/share/zsh-autosuggestions usr/local/lib/zsh usr/local/share/icu usr/local/lib/libicudata.so usr/local/lib/libicudata.so.76 usr/local/lib/libicudata.so.76.1 2>/dev/null | tar -C "$ROOT" -xpf -
rm -f "$ROOT/usr/local/bin/TextEdit-gnustep" "$ROOT/usr/local/bin/KeyboardSetupAssistant-gnustep"       # the whole of the build machine's /usr/local/bin is copied above: a TextEdit-gnustep left there by an older build must not reach the image (TextEdit is the Mach-O at /System/Applications/TextEdit.app)
mkdir -p "$ROOT/usr/sbin"; ln -sf /usr/local/sbin/lsof "$ROOT/usr/sbin/lsof"       # where the Mac's applications look for it
[ -x /usr/local/bin/hdiutil ] && mkdir -p "$ROOT/usr/bin" && ln -sf /usr/local/bin/hdiutil "$ROOT/usr/bin/hdiutil"       # the Mac's path
[ -x "$WORK/pkg/installer" ] && install -d "$ROOT/usr/local/sbin" && install -m 755 "$WORK/pkg/installer" "$ROOT/usr/local/sbin/installer" && ln -sf /usr/local/sbin/installer "$ROOT/usr/sbin/installer"
[ -x "$WORK/pkg/pkgutil" ] && install -m 755 "$WORK/pkg/pkgutil" "$ROOT/usr/local/sbin/pkgutil" && ln -sf /usr/local/sbin/pkgutil "$ROOT/usr/sbin/pkgutil" && install -d "$ROOT/usr/bin" && install -m 755 "$WORK/pkg/lsbom" "$WORK/pkg/mkbom" "$ROOT/usr/bin/"	# the Mac's paths of pkgutil, lsbom, mkbom
# guest tools of VMware and VirtualBox (before the library scan, which then follows their dependencies)
sh "$HERE/tools/guesttools.sh" "$ROOT" || echo "NOTE: guest tools failed"
# Wi-Fi / Bluetooth firmware, usbmuxd + libimobiledevice (iPhone tethering)
sh "$HERE/tools/drivers.sh" "$ROOT" || echo "NOTE: driver firmware failed"
# the modules of the ports (drm-kmod, firmware) need their own linker.hints: without it i915kms cannot find the module it depends on (drmn, provided by drm.ko) and kldload fails
[ -d "$ROOT/boot/modules" ] && kldxref "$ROOT/boot/modules" && echo "kldxref: $(ls -l "$ROOT/boot/modules/linker.hints" | awk '{print $5}') bytes of hints for /boot/modules" || echo "NOTE: kldxref failed, the drm-kmod modules will not load"
# every shared library below /usr/local that these programs need (ldd closure)
find "$ROOT/usr/local" -type f \( -name '*.so*' -o -perm -u+x \) 2>/dev/null | sed "s|^$ROOT||" > "$WORK/elf.list"
: > "$WORK/needed.list"
for round in 1 2 3 4 5 6; do
	cat "$WORK/elf.list" "$WORK/needed.list" | sort -u | while read -r f; do [ -f "$f" ] && ldd "$f" 2>/dev/null | awk '/=>/ {print $3}'; done | grep '^/usr/local/' | sort -u > "$WORK/n2.list" || true
	cmp -s "$WORK/n2.list" "$WORK/needed.list" && break
	cp "$WORK/n2.list" "$WORK/needed.list"
done
while read -r l; do [ -f "$l" ] && { mkdir -p "$ROOT$(dirname "$l")"; cp -L "$l" "$ROOT$l"; }; done < "$WORK/needed.list"
mkdir -p "$ROOT/usr/local/etc"; [ -d /usr/local/etc/fonts ] && cp -R /usr/local/etc/fonts "$ROOT/usr/local/etc/" 2>/dev/null || true

echo "== 4. the macOS layout"
python3 "$HERE/tools/macfs.py" desymlink "$ROOT"
python3 "$HERE/tools/macfs.py" skeleton "$ROOT" "$HERE/manifest"
# /Applications/Utilities of a Mac (root:wheel 755, macOS 26.7.2): empty but for .localized; Finder shows /System/Applications/Utilities merged into it
mkdir -p "$ROOT/Applications/Utilities" && : > "$ROOT/Applications/Utilities/.localized"
python3 "$HERE/tools/macfs.py" install "$ROOT" "$HERE/manifest" "$HERE/components.json"
# the demo account: a few folders and files on the Desktop and a folder with many mixed files (the boot script copies this into the home of the session)
rm -rf "$ROOT/Library/User Template"; python3 "$HERE/tools/mkdemo.py" "$ROOT/Library/User Template" || echo "NOTE: the demo content was not made"; : > "$ROOT/Library/User Template/.zshrc"
# /private/{etc,var,tmp} next to /etc /var /tmp while the image is put together; near the end macfs.py private merges them and leaves the Mac's links
mkdir -p "$ROOT/private/etc" "$ROOT/private/var" "$ROOT/private/tmp" "$ROOT/Users/Shared" "$ROOT/Users/root"
mkdir -p "$ROOT/Library/Caches"		# a memory file system at boot (boot/wsbsd_overlay): the Mac services write there
cp -R "$ROOT/etc/." "$ROOT/private/etc/"

echo "== 5. configuration: silent boot, desktop on start"
cp "$HERE/overlay/boot/loader.conf" "$ROOT/boot/loader.conf"
for d in etc private/etc; do
	cp "$HERE/overlay/etc-fstab" "$ROOT/$d/fstab"; cp "$HERE/overlay/etc-syslog.conf" "$ROOT/$d/syslog.conf"
	# the home of root is /Users/root (the session's home, with the Desktop): GNUstep's NSHomeDirectory() takes the home from the password database, not from $HOME, and looked in /root
	if [ -f "$ROOT/$d/master.passwd" ]; then sed -i '' 's|:/root:|:/Users/root:|' "$ROOT/$d/master.passwd"; pwd_mkdb -p -d "$ROOT/$d" "$ROOT/$d/master.passwd" 2>/dev/null || echo "NOTE: pwd_mkdb failed in $d"; fi
done
mkdir -p "$ROOT/System/Library/LaunchDaemons"
(cd "$WORK/cw" && find System usr -type l -name Current 2>/dev/null | while read -r l; do rm -rf "$ROOT/$l"; done)       # the desymlinked copies give way to the links
(cd "$WORK/cw" && tar -cf - System usr 2>/dev/null) | tar -C "$ROOT" -xpf - || true
install -d "$ROOT/System/Library/Desktop Pictures" && install -m 644 "$WS/desktop-pictures/dark-mode.jpg" "$WS/desktop-pictures/light-mode.jpg" "$ROOT/System/Library/Desktop Pictures/"; cp "$WS/desktop-pictures/README.md" "$ROOT/System/Library/Desktop Pictures/README.md"
install -d "$ROOT/System/Library/CoreServices/CoreTypes.bundle/Contents/Resources" && install -m 644 "$WS/launchservices/uti_table.json" "$ROOT/System/Library/CoreServices/CoreTypes.bundle/Contents/Resources/uti_table.json"
# the keyboard backlight driver (needs the kernel sources of the build machine; without them the image simply has no such module)
# the kernel module of the Clevo keyboard backlight (clevo_dchu, the DCHU ACPI device CLV0001): built against the kernel sources of the image's release (src.txz, only usr/src/sys is unpacked), the build machine need not have /usr/src
# the kernel modules written for pearOS live in their own repositories (github.com/pearOS-bsd/virtio, github.com/pearOS-bsd/clevo_wmi): fetched here, at the branch or tag in PEAR_VIRTIO_REF / PEAR_CLEVO_REF (default main)
SYSDIR=/usr/src/sys
if [ "$PEAR_BASE" = pearos ]; then	# the sources of exactly the kernel in the image
	SYSDIR="$OWN/sys/usr/src/sys"; rm -rf "$OWN/sys"; mkdir -p "$OWN/sys"; tar -xf "$OWN/src-$BASEARCH.txz" -C "$OWN/sys"
elif [ ! -d "$SYSDIR/dev/acpica" ]; then
	SYSDIR="$WORK/src/usr/src/sys"
	if [ ! -d "$SYSDIR/dev/acpica" ]; then
		mkdir -p "$WORK/src"; [ -f "$WORK/src.txz" ] || fetch -q -o "$WORK/src.txz" "https://download.freebsd.org/releases/$RELDIR/$REL/src.txz" || fetch -q -o "$WORK/src.txz" "https://ftp-archive.freebsd.org/pub/FreeBSD-Archive/old-releases/$RELDIR/$REL/src.txz" || true
		[ -f "$WORK/src.txz" ] && tar -xf "$WORK/src.txz" -C "$WORK/src" usr/src/sys 2>/dev/null; rm -f "$WORK/src.txz"
	fi
fi
if [ -d "$SYSDIR/dev/acpica" ] && pear_fetch clevo_wmi "${PEAR_CLEVO_REF:-main}" "$WORK/clevo_dchu"; then (cd "$WORK/clevo_dchu" && make SYSDIR="$SYSDIR" clean >/dev/null 2>&1; make SYSDIR="$SYSDIR" >"$WORK/clevo_dchu.log" 2>&1 && install -d "$ROOT/boot/modules" && install -m 555 clevo_dchu.ko "$ROOT/boot/modules/clevo_dchu.ko" && echo "clevo_dchu built against $SYSDIR") || { echo "NOTE: clevo_dchu did not build (see $WORK/clevo_dchu.log)"; tail -8 "$WORK/clevo_dchu.log"; }; else echo "NOTE: no kernel sources or pearOS-bsd/clevo_wmi could not be fetched: no keyboard backlight module in this image"; fi

# virtio_gpu: the DRM driver of the virtio GPU of QEMU / KVM (virgl 3D), a port of Linux 6.1's virtio_gpu over drm-kmod (github.com/pearOS-bsd/virtio); built against the sources of drm-kmod 6.1-lts, the drm.ko of the image is the drm-61-kmod package
DRMKMOD="$WORK/drm-kmod"
if [ ! -f "$DRMKMOD/kconfig.mk" ]; then
	mkdir -p "$DRMKMOD"; [ -f "$WORK/drm-kmod.tgz" ] || fetch -q -o "$WORK/drm-kmod.tgz" "https://github.com/freebsd/drm-kmod/archive/refs/heads/6.1-lts.tar.gz" || true
	[ -f "$WORK/drm-kmod.tgz" ] && tar -xzf "$WORK/drm-kmod.tgz" -C "$DRMKMOD" --strip-components=1 2>/dev/null
fi
if [ -d "$SYSDIR/dev/acpica" ] && [ -f "$DRMKMOD/kconfig.mk" ] && pear_fetch virtio "${PEAR_VIRTIO_REF:-main}" "$WORK/virtio_gpu_src"; then
	rm -rf "$DRMKMOD/virtio_gpu"; cp -R "$WORK/virtio_gpu_src" "$DRMKMOD/virtio_gpu"
	(cd "$DRMKMOD/virtio_gpu" && make SYSDIR="$SYSDIR" clean >/dev/null 2>&1; make SYSDIR="$SYSDIR" >"$WORK/virtio_gpu.log" 2>&1 && install -d "$ROOT/boot/modules" && install -m 555 virtio_gpu.ko "$ROOT/boot/modules/virtio_gpu.ko" && echo "virtio_gpu built against $SYSDIR") || { echo "NOTE: virtio_gpu did not build (see $WORK/virtio_gpu.log)"; tail -8 "$WORK/virtio_gpu.log"; }
else echo "NOTE: virtio_gpu not built (no kernel sources, no drm-kmod sources, or pearOS-bsd/virtio could not be fetched)"; fi
# the name neofetch, pciconf -lv and About This Mac show for the virtio GPU (PCI 1af4:1050) comes from FreeBSD's PCI database
if [ -f "$ROOT/usr/share/misc/pci_vendors" ]; then
	sed 's/^\t1050  Virtio 1\.0 GPU$/\t1050  pearOS Generic GPU (virtio)/' "$ROOT/usr/share/misc/pci_vendors" > "$WORK/pci_vendors.new" && cat "$WORK/pci_vendors.new" > "$ROOT/usr/share/misc/pci_vendors"; rm -f "$WORK/pci_vendors.new"
fi
[ -d "$ROOT/boot/modules" ] && kldxref "$ROOT/boot/modules"
# Mac programs (github.com/pearOS-bsd/dyld, the kernel module in github.com/pearOS-bsd/darwinator): machrun, a dyld for FreeBSD that runs Mach-O executables and applications (Objective-C 2 metadata turned into GNU runtime classes, Foundation and AppKit from GNUstep),
# its helpers (libmachcompat.so: fixes of GNUstep that Apple's programs trip over; libexctrace.so: stack traces for debugging), `macapp APP.app`, and the kernel module darwinator.ko (static Mach-O programs, not loaded by default).
# Built here, on the build machine (it has the compiler and GNUstep's headers); at boot the boot script wsbsd_machrun tells the kernel to hand Mach-O files to machrun (imgact_binmisc).
DYLD_DIR=$(pear_repo dyld "$DYLD_DIR") || DYLD_DIR=""
# the aliases of the frameworks laid out by the manifest (Foo.framework/Foo, Versions/Current): their binaries are in the dyld cache, and dlopen() of an alias path needs them (AppKit soft-links ViewBridge)
[ -n "$DYLD_DIR" ] && python3 "$DYLD_DIR/tools/fwskel.py" --tree "$ROOT"
if pear_fetch darwinator "${PEAR_DARWINATOR_REF:-main}" "$WORK/darwinator"; then
	if [ -n "$DYLD_DIR" ] && (cd "$DYLD_DIR/machrun" && make clean >/dev/null 2>&1; make CFLAGS="-fPIE -fPIC -I$DYLD_DIR/src -I$WORK/darwinator/src -O1 -Wall -Wno-unused-parameter" >"$WORK/darwinator.log" 2>&1); then
		install -d "$ROOT/usr/local/bin" "$ROOT/usr/local/lib" "$ROOT/usr/local/libexec"
		install -m 755 "$DYLD_DIR/machrun/machrun" "$ROOT/usr/local/bin/machrun"
		[ -f "$OPEN_DIR/open" ] && { install -m 755 "$OPEN_DIR/open" "$ROOT/usr/local/bin/open"; install -m 755 "$OPEN_DIR/open-patch.py" "$ROOT/usr/local/libexec/open-patch.py"; }     # the launcher; /open/AppKit and the libraries it needs are built below (build-open-sdk.sh)
		install -m 755 "$DYLD_DIR/machrun/libmachcompat.so" "$DYLD_DIR/machrun/libexctrace.so" "$ROOT/usr/local/lib/"
		install -m 755 "$DYLD_DIR/tools/wrapapp.sh" "$ROOT/usr/local/libexec/wrapapp.sh"; install -m 755 "$DYLD_DIR/tools/macapp" "$ROOT/usr/local/bin/macapp"; install -m 755 "$DYLD_DIR/tools/macapp-install" "$ROOT/usr/local/bin/macapp-install"
		ldd "$DYLD_DIR/machrun/machrun" | awk '/=>/ { print $3 }' | while read -r lib; do [ -e "$ROOT$lib" ] || echo "NOTE: machrun needs $lib and the image does not have it"; done
		for need in "$ROOT/usr/local/lib/libobjc.so.4.6" "$ROOT/usr/local/lib/libdispatch.so.1" "$ROOT/usr/lib/libBlocksRuntime.so.0"; do [ -e "$need" ] || echo "NOTE: Mac applications load $need at run time and the image does not have it"; done
		echo "machrun built (darwinator $(cd "$WORK/darwinator" && ls -d .git >/dev/null 2>&1 && git rev-parse --short HEAD || echo "archive"))"
	else echo "NOTE: machrun did not build (see $WORK/darwinator.log)"; grep -E "undefined symbol|cannot find|error:" "$WORK/darwinator.log" | sort | uniq -c | sort -rn | head -25; tail -4 "$WORK/darwinator.log"; ls -la /usr/local/lib/libobjc* /usr/local/GNUstep/System/Library/Libraries/libobjc* 2>&1 | head -6; fi
	if [ -d "$SYSDIR/dev/acpica" ] && (cd "$WORK/darwinator" && make SYSDIR="$SYSDIR" clean >/dev/null 2>&1; make SYSDIR="$SYSDIR" >"$WORK/darwinator_ko.log" 2>&1); then
		install -d "$ROOT/boot/modules" && install -m 555 "$WORK/darwinator/darwinator.ko" "$ROOT/boot/modules/darwinator.ko" && echo "darwinator.ko built against $SYSDIR"
		# ioregd (darwinator/ioregd): the disks, USB devices, battery and displays of the machine in the I/O Kit registry; boot/wsbsd_macstack starts it
		if [ -d "$WORK/darwinator/ioregd" ]; then
			if (cd "$WORK/darwinator/ioregd" && make clean >/dev/null 2>&1; make >"$WORK/ioregd.log" 2>&1) && B=$(cd "$WORK/darwinator/ioregd" && make -V .OBJDIR)/ioregd && [ -x "$B" ]; then
				install -d "$ROOT/usr/libexec/pearos" && install -m 755 "$B" "$ROOT/usr/libexec/pearos/ioregd" && echo "ioregd built"
			else echo "ERROR: ioregd did not build (see $WORK/ioregd.log)"; tail -5 "$WORK/ioregd.log"; exit 1; fi
		fi
	else echo "NOTE: darwinator.ko not built (no kernel sources or it did not compile: see $WORK/darwinator_ko.log): only machrun runs Mach-O files"
		# ISO 35 shipped without the module (a compile error with the 14.5 sources) and every Mac program ran through machrun: the Cocoa Finder crashed in a loop.  With kernel sources present a failed module build stops the image (PEAR_ALLOW_NO_KO=1 overrides).
		if [ -d "$SYSDIR/dev/acpica" ] && [ "${PEAR_ALLOW_NO_KO:-0}" != 1 ]; then echo "ERROR: darwinator.ko did not compile against $SYSDIR (see $WORK/darwinator_ko.log): the image would not run the Mac programs"; grep -E "error:" "$WORK/darwinator_ko.log" | head -10; exit 1; fi
	fi
	# System Integrity Protection (darwinator/rootless, docs/development/SIP.md), OFF by default: PEAR_SIP=1 puts the policy module, csrutil, mkrootless and rootless.conf in the image.  Nothing is loaded
	# and nothing is marked: the image's boot configuration is not touched.  The owner turns it on from the recovery system ("csrutil enable [volume]": marks the files, writes the loader setting).
	# Needs the sip-milestone branch of darwinator until it is merged: PEAR_DARWINATOR_REF=sip-milestone-2
	if [ "${PEAR_SIP:-0}" = 1 ]; then
		if [ -d "$WORK/darwinator/rootless" ] && [ -d "$SYSDIR/dev/acpica" ] && (cd "$WORK/darwinator/rootless" && make SYSDIR="$SYSDIR" clean >/dev/null 2>&1; make -C tools clean >/dev/null 2>&1; make SYSDIR="$SYSDIR" >"$WORK/rootless_ko.log" 2>&1 && make -C tools >>"$WORK/rootless_ko.log" 2>&1); then
			R="$WORK/darwinator/rootless"
			install -d "$ROOT/boot/modules" "$ROOT/usr/bin" "$ROOT/usr/libexec" "$ROOT/System/Library/Sandbox"
			install -m 555 "$R/mac_rootless.ko" "$ROOT/boot/modules/mac_rootless.ko"
			install -m 555 "$R/tools/csrutil" "$ROOT/usr/bin/csrutil"
			install -m 555 "$R/tools/mkrootless" "$ROOT/usr/libexec/mkrootless"
			install -m 444 "$R/rootless.conf" "$ROOT/System/Library/Sandbox/rootless.conf"
			# the entitlements of the programs that need them (an attribute of the protected executable; best effort: the file system of the image must have extended attributes)
			setextattr system com.apple.rootless.entitlements com.apple.rootless.install "$ROOT/usr/libexec/mkrootless" 2>/dev/null || echo "NOTE: could not give mkrootless its install entitlement (no extended attributes on the image's file system): the first boot must do it before csrutil enable"
			# the camera daemon (d/bsd/cameracaptured), if the d repository is checked out with it
			if [ -f "$WORK/d/bsd/cameracaptured/main.c" ]; then
				C="$WORK/d/bsd/cameracaptured"
				if cc -static -O2 -std=gnu99 -o "$ROOT/usr/libexec/cameracaptured" "$C/main.c" "$C/backends.c" "$C/camcore.c" 2>/dev/null; then
					chmod 555 "$ROOT/usr/libexec/cameracaptured"
					setextattr system com.apple.rootless.entitlements com.apple.private.camera "$ROOT/usr/libexec/cameracaptured" 2>/dev/null || echo "NOTE: cameracaptured has no camera entitlement (no extended attributes)"
				else echo "NOTE: cameracaptured did not build"; fi
			fi
			echo "System Integrity Protection built in (off: csrutil enable from the recovery system turns it on)"
		else echo "NOTE: PEAR_SIP=1 but rootless did not build (needs PEAR_DARWINATOR_REF with rootless/ and the kernel sources: see $WORK/rootless_ko.log)"; [ -n "${PEAR_SIP_STRICT:-}" ] && exit 1; fi
	fi
else echo "NOTE: pearOS-bsd/darwinator could not be fetched: this image does not run Mac programs"; fi
# /open: our AppKit, Cocoa and the stand-in libraries, built here with clang + ld64.lld from the open sources (dyld/tools/sdk/build-open-sdk.sh): no Mac, no file of Apple's. The programs run through the real dyld of the owner's Mac (macdeps puts it
# and the cache on the machine); the files of this directory are ours.  UIFOUNDATION=own (default): /open/AppKit is built over pearOS' UIFoundation (repository UIFoundation, /open/UIFoundation);
# UIFOUNDATION=mac: over the one of the Mac's shared cache.
OPENLD=$(ls /usr/local/llvm*/bin/ld64.lld 2>/dev/null | tail -1)
if [ -n "$OPENLD" ] && [ -n "$DYLD_DIR" ] && [ -d "$WORK/darwinator/src" ]; then
	OT="$WORK/opentree"; rm -rf "$OT"; mkdir -p "$OT"
	FOUNDATION_DIR=$(pear_repo Foundation "$FOUNDATION_DIR") && COREGRAPHICS_DIR=$(pear_repo CoreGraphics "$COREGRAPHICS_DIR") || true
	for r in "AppKit:$APPKIT_DIR" "WindowServer:$WSRV_DIR" "SkyLight:$SKYLIGHT_DIR" "CoreUI:$COREUI_DIR" "dyld:$DYLD_DIR" "darwinator:$WORK/darwinator" "open:$OPEN_DIR" "Foundation:$FOUNDATION_DIR" "CoreGraphics:$COREGRAPHICS_DIR"; do ln -s "${r#*:}" "$OT/${r%%:*}"; done
	if [ "${UIFOUNDATION:-own}" = own ]; then
		if UIF_DIR=$(pear_repo UIFoundation "${UIFOUNDATION_DIR:-}"); then ln -s "$UIF_DIR" "$OT/UIFoundation"; else echo "NOTE: pearOS-bsd/UIFoundation could not be fetched: /open/AppKit uses the Mac's"; fi
	fi
	if sh "$DYLD_DIR/tools/sdk/build-open-sdk.sh" "$WORK/oss" "$OT" "$WORK/open-out" >"$WORK/open-sdk.log" 2>&1 && [ -f "$WORK/open-out/AppKit" ]; then
		install -d "$ROOT/open"; for f in AppKit Cocoa UIFoundation stub-*; do [ -f "$WORK/open-out/$f" ] && install -m 755 "$WORK/open-out/$f" "$ROOT/open/$f"; done
		echo "/open built: $(ls "$ROOT/open" | tr '\n' ' ')"
	else echo "NOTE: /open did not build (see $WORK/open-sdk.log)"; tail -5 "$WORK/open-sdk.log"; fi
else echo "NOTE: /open not built (needs the llvm package with ld64.lld, dyld and darwinator)"; fi
# dyld of our own (github.com/pearOS-bsd/dyld: Apple's open source dyld-1378 built here, no Mac): /usr/libexec/pearos/dyld, with the check program boot/wsbsd_macdeps
# runs before it keeps this one in place of the Mac's
if [ -n "$OPENLD" ] && [ -n "$DYLD_DIR" ] && [ -f "$DYLD_DIR/tools/sdk/build-dyld.sh" ]; then
	if sh "$DYLD_DIR/tools/sdk/build-dyld.sh" "$WORK/oss" "$WORK/dyld.pear" >"$WORK/dyld.log" 2>&1 && sh "$DYLD_DIR/tools/dyldcheck/build.sh" "$WORK/dyldcheck-out" >>"$WORK/dyld.log" 2>&1; then
		install -d "$ROOT/usr/libexec/pearos"; install -m 755 "$WORK/dyld.pear" "$ROOT/usr/libexec/pearos/dyld"; install -m 755 "$WORK/dyldcheck-out/dyldcheck" "$ROOT/usr/libexec/pearos/dyldcheck"
		echo "dyld built"; grep -q "rows added" "$WORK/dyld.log" && echo "dyld: extended version map (SDK 14.4+ programs get the fall 2025 version set: Liquid Glass in AppKit)" || echo "NOTE: dyld has the OLD version map (DYLD_VERSIONMAP_EXTRA=0): SDK 26 programs stay in the classic look"
	else echo "NOTE: dyld did not build (see $WORK/dyld.log): the image uses the Mac's"; tail -5 "$WORK/dyld.log"; fi
else echo "NOTE: dyld not built (needs ld64.lld and the dyld repository): the image uses the Mac's"; fi
# The runtime libraries of pearOS (libobjc, libdispatch, libc++ with libc++abi and libunwind) in /usr/local/lib/pear-runtime, and libxpc in /usr/local/lib/pear-xpc (pearos.conf wsbsd_libxpc): pearos.conf wsbsd_runtime="own" (the default) makes the
# programs of the desktop load them in place of the dyld cache's copies (boot/wsbsd_macstack).  RUNTIME=mac leaves them out of the image.  Needs dyld's build.
if [ "${RUNTIME:-own}" = own ] && [ -x "$ROOT/usr/libexec/pearos/dyld" ]; then
	if OBJC_DIR=$(pear_repo libobjc "$LIBOBJC_DIR") && DISP_DIR=$(pear_repo libdispatch "$LIBDISPATCH_DIR") && CXX_DIR=$(pear_repo libcxx "$LIBCXX_DIR") && LSYS_DIR=$(pear_repo libsystem "$LIBSYSTEM_DIR") && XPC_DIR=$(pear_repo libxpc "$LIBXPC_DIR") \
		&& sh "$HERE/tools/runtime-libs.sh" "$DYLD_DIR" "$WORK/oss" "$WORK/runtime-out" "$OBJC_DIR" "$DISP_DIR" "$CXX_DIR" "$LSYS_DIR" "$WORK" "$XPC_DIR" >"$WORK/runtime.log" 2>&1; then
		install -d "$ROOT/usr/local/lib/pear-runtime" "$ROOT/usr/local/share/licenses/pear-runtime"; install -m 755 "$WORK"/runtime-out/*.dylib "$ROOT/usr/local/lib/pear-runtime/"
		install -d "$ROOT/usr/local/lib/pear-xpc"; install -m 755 "$WORK/runtime-out/xpc/libxpc.dylib" "$ROOT/usr/local/lib/pear-xpc/"
		for r in "libobjc:$OBJC_DIR" "libdispatch:$DISP_DIR" "libcxx:$CXX_DIR" "libxpc:$XPC_DIR"; do for f in LICENSE NOTICE; do [ -f "${r#*:}/$f" ] && install -m 644 "${r#*:}/$f" "$ROOT/usr/local/share/licenses/pear-runtime/${r%%:*}-$f"; done; done
		echo "runtime libraries built: $(ls "$ROOT/usr/local/lib/pear-runtime" "$ROOT/usr/local/lib/pear-xpc" | tr '\n' ' ')"
	else echo "NOTE: the runtime libraries did not build (see $WORK/runtime.log): the programs use the cache's"; tail -5 "$WORK/runtime.log"; fi
fi
# Our whole /usr/lib/system (libsystem tools/full.sh: dyld, libSystem.B re-exporting every library we have, libobjc, libc++), staged in
# /usr/share/pearos/system-root and, by default, installed as the image's own /usr/lib further down (tools/system-libs.sh): without the Mac's cache disk the
# Mach-O programs run on it (boot/wsbsd_systemlibs).  SYSTEMLIBS=aside only stages it (nothing loads it), SYSTEMLIBS=none leaves it out.
if [ "${SYSTEMLIBS:-own}" != none ] && [ -f "$WORK/runtime-out/libobjc.A.dylib" ] && [ -f "$LSYS_DIR/tools/full.sh" ]; then
	rm -rf "$WORK/system-root"
	if sh "$LSYS_DIR/tools/full.sh" "$DYLD_DIR" "$WORK/oss" "$WORK/system-root" "$DISP_DIR" "$XPC_DIR" "$CXX_DIR" "${LLVM_DIR:-$WORK/llvm-project}" "$OBJC_DIR" >"$WORK/system-root.log" 2>&1 && [ ! -s "$WORK/system-root/usr/lib/system/imports-missing.txt" ]; then
		install -d "$ROOT/usr/share/pearos/system-root/usr"; cp -R "$WORK/system-root/usr/lib" "$ROOT/usr/share/pearos/system-root/usr/"; echo "system libraries built: $(ls "$WORK/system-root/usr/lib/system/"*.dylib | wc -l | tr -d ' ') under /usr/share/pearos/system-root"
		# the libraries Apple's commands link besides libSystem (libutil, libncurses, libbz2, libmd, libxo ...: thirdparty/cache-libs), at Apple's paths
		clt="${CACHE_LIBS_TARBALL:-$WORK/cache-libs-x86_64.tar.gz}"
		[ -f "$clt" ] || curl -fsSL --retry 3 -o "$clt" https://github.com/pearOS-bsd/thirdparty/releases/download/cache-libs/cache-libs-x86_64.tar.gz || { echo "cache-libs download failed"; exit 1; }
		tar -C "$ROOT/usr/share/pearos/system-root" -xzf "$clt"
		rm -f "$ROOT/usr/share/pearos/system-root/usr/lib/libsqlite3.dylib" "$ROOT/usr/share/pearos/system-root/usr/lib/libmecab.dylib"	# still lack some of Apple's exports
		for l in libutil.dylib libncurses.5.4.dylib libbz2.1.0.dylib libmd.dylib libxo.dylib libiconv.2.dylib; do [ -s "$ROOT/usr/share/pearos/system-root/usr/lib/$l" ] || { echo "image check failed: $l missing in the system root"; exit 1; }; done
	else echo "NOTE: the system libraries did not build or have unresolved imports (see $WORK/system-root.log)"; tail -5 "$WORK/system-root.log"; fi
fi
# CoreFoundation of our own (github.com/pearOS-bsd/CoreFoundation), on the Mac paths, with the header trees dyld's build made.  NOT used by the system (the
# Mac programs load Apple's from the shared cache): installed under /usr/local/lib/pearos-cf with its check, run by hand:  /usr/local/lib/pearos-cf/cfcheck /usr/local/lib/pearos-cf/CoreFoundation
CF_DIR=$(pear_repo CoreFoundation "$COREFOUNDATION_DIR") || CF_DIR=""
# the system root also gets ICU (thirdparty, release icu-78.1) and our CoreFoundation on the Mac's path, naming the libraries it calls (bsdtar, cpio and mtree load it)
S="$ROOT/usr/share/pearos/system-root"
if [ -s "$S/usr/lib/libSystem.B.dylib" ] && [ -n "$CF_DIR" ] && [ -f "$CF_DIR/tools/build.py" ]; then
	icu="${ICU_TARBALL:-$WORK/libicucore-pearos-x86_64.tar.gz}"
	[ -f "$icu" ] || curl -fsSL --retry 3 -o "$icu" https://github.com/pearOS-bsd/thirdparty/releases/download/icu-78.1/libicucore-pearos-x86_64.tar.gz || { echo "libicucore download failed"; exit 1; }
	tar -C "$S" --no-same-owner -xzf "$icu" ./usr/lib ./usr/share ./System
	FW="$S/System/Library/Frameworks/CoreFoundation.framework"
	if CC=/usr/local/llvm21/bin/clang python3 "$CF_DIR/tools/build.py" "$WORK/cf-root" --apple-branches --work "$WORK/oss" --install-name /System/Library/Frameworks/CoreFoundation.framework/Versions/A/CoreFoundation \
		--syslibroot "$S" --needed "$S/usr/lib/libSystem.B.dylib" --needed "$S/usr/lib/libobjc.A.dylib" --needed "$S/usr/lib/libicucore.A.dylib" >"$WORK/cf-root.log" 2>&1; then
		install -d "$FW/Versions/A"; install -m 755 "$WORK/cf-root/CoreFoundation" "$FW/Versions/A/CoreFoundation"
		ln -sfn A "$FW/Versions/Current"; ln -sfn Versions/Current/CoreFoundation "$FW/CoreFoundation"; echo "system root: CoreFoundation built"
		# Info.plist and Error.strings: CFError finds its texts in the bundle com.apple.CoreFoundation
		if [ -d "$WORK/cf-root/Resources" ]; then rm -rf "$FW/Versions/A/Resources"; cp -R "$WORK/cf-root/Resources" "$FW/Versions/A/Resources"; ln -sfn Versions/Current/Resources "$FW/Resources"; fi
		# the two SecTask calls libarchive asks of Security.framework (Security/sectask-only, until the whole framework loads in this root)
		ST="$S/System/Library/Frameworks/Security.framework"
		SD=$(pear_repo Security "$SECURITY_DIR") || SD=""
		if [ -f "$SD/sectask-only/build.sh" ] && sh "$SD/sectask-only/build.sh" "$WORK/sectask" "$S" >"$WORK/sectask.log" 2>&1; then
			install -d "$ST/Versions/A"; install -m 755 "$WORK/sectask/Security" "$ST/Versions/A/Security"; ln -sfn A "$ST/Versions/Current"; ln -sfn Versions/Current/Security "$ST/Security"
		else echo "NOTE: SecTask for the system root did not build (see $WORK/sectask.log): bsdtar and cpio do not load there"; fi
		# OpenDirectory.framework of our own (Security/opendirectory): pam_opendirectory (su) and pwpolicy load it in this root
		if [ -f "$SD/opendirectory/build.sh" ] && sh "$SD/opendirectory/build.sh" "$S" >"$WORK/opendirectory.log" 2>&1; then echo "system root: OpenDirectory built"
		else echo "NOTE: OpenDirectory for the system root did not build (see $WORK/opendirectory.log): su does not load there"; fi
	else echo "NOTE: CoreFoundation for the system root did not build (see $WORK/cf-root.log)"; tail -5 "$WORK/cf-root.log"; fi
fi
if [ -x "$ROOT/usr/libexec/pearos/dyld" ] && [ -n "$CF_DIR" ] && [ -f "$CF_DIR/tools/build.py" ]; then
	if CC=/usr/local/llvm21/bin/clang python3 "$CF_DIR/tools/build.py" "$WORK/cf-out" --apple-branches --work "$WORK/oss" --install-name /usr/local/lib/pearos-cf/CoreFoundation >"$WORK/cf.log" 2>&1 && sh "$CF_DIR/tools/cfcheck/build.sh" "$WORK/cf-out" >>"$WORK/cf.log" 2>&1; then
		install -d "$ROOT/usr/local/lib/pearos-cf"; install -m 755 "$WORK/cf-out/CoreFoundation" "$WORK/cf-out/cfcheck" "$ROOT/usr/local/lib/pearos-cf/"; echo "CoreFoundation built"
	else echo "NOTE: CoreFoundation did not build (see $WORK/cf.log)"; tail -5 "$WORK/cf.log"; fi
else echo "NOTE: CoreFoundation not built (needs dyld's build and the CoreFoundation repository)"; fi
# The same CoreFoundation in the form that runs under Apple's Foundation, on the framework path: wsbsd_corefoundation="own" in pearos.conf makes the desktop and the daemons use it (boot/wsbsd_macdeps)
if [ -x "$ROOT/usr/libexec/pearos/dyld" ] && [ -n "$CF_DIR" ] && [ -f "$CF_DIR/tools/build.py" ]; then
	if CC=/usr/local/llvm21/bin/clang python3 "$CF_DIR/tools/build.py" "$WORK/cf-framework" --apple-branches --work "$WORK/oss" --cflag -DPEAR_APPLE_FOUNDATION >"$WORK/cf-framework.log" 2>&1 \
		&& [ -x "$WORK/cf-framework/CoreFoundation" ] && ! grep -q '^FAILED' "$WORK/cf-framework.log"; then
		F="$ROOT/usr/local/lib/pear-corefoundation/CoreFoundation.framework"; install -d "$F/Versions/A"; install -m 755 "$WORK/cf-framework/CoreFoundation" "$F/Versions/A/CoreFoundation"
		[ -d "$WORK/cf-framework/Resources" ] && cp -R "$WORK/cf-framework/Resources" "$F/Versions/A/Resources" && ln -sfn Versions/Current/Resources "$F/Resources"
		ln -sfn A "$F/Versions/Current"; ln -sfn Versions/Current/CoreFoundation "$F/CoreFoundation"; echo "CoreFoundation.framework built"
	else echo "NOTE: pearOS' CoreFoundation.framework did not build (see $WORK/cf-framework.log): the Mac's is used"; tail -5 "$WORK/cf-framework.log"; fi
fi
# The launchd of pearOS (a Mach-O program from d/darwin/launchd, built with clang and ld64.lld: the llvm package on the build machine): it serves the bootstrap port and the service
# the stand-in for the HID event system (github.com/pearOS-bsd/IOKit hid-stub): without a server every titled AppKit window of a Mac program waits for ever
if IOKIT_DIR=$(pear_repo IOKit "$IOKIT_DIR") && sh "$IOKIT_DIR/hid-stub/build.sh" "$WORK/hid-out" >"$WORK/hid.log" 2>&1; then
	install -d "$ROOT/usr/libexec/pearos"; install -m 755 "$WORK/hid-out/hid-stub" "$ROOT/usr/libexec/pearos/hid-stub"; echo "hid-stub built"
else echo "NOTE: hid-stub did not build (see $WORK/hid.log): titled windows of Mac programs will hang"; fi
# Preview (github.com/pearOS-bsd/apps preview-cocoa): images and PDF documents
if [ -f "$APPS_DIR/preview-cocoa/build-bsd.sh" ] && [ -d "$WORK/oss/sdk" ] && [ -d "$WORK/darwinator" ]; then
	PVW="$WORK/pvw"; rm -rf "$PVW"; mkdir -p "$PVW"; put "$APPS_DIR" "$PVW/apps"; ln -s "$SDK_DIR" "$PVW/SDK"; ln -s "$QC_DIR" "$PVW/QuartzCore"; ln -s "$WORK/darwinator" "$PVW/darwinator"
	if SDK_WORK="$WORK/oss" sh "$PVW/apps/preview-cocoa/build-bsd.sh" "$WORK/pv-out" >"$WORK/pv.log" 2>&1 && [ -x "$WORK/pv-out/Preview.app/Contents/MacOS/Preview" ]; then
		install -d "$ROOT/Applications"; rm -rf "$ROOT/Applications/Preview.app"; cp -R "$WORK/pv-out/Preview.app" "$ROOT/Applications/Preview.app"; echo "Preview built"
	else echo "NOTE: Preview did not build (see $WORK/pv.log)"; tail -5 "$WORK/pv.log"; fi
fi
# diskarbitrationd of our own (github.com/pearOS-bsd/d darwin/diskarbitrationd): Apple's source (IOKit/upstream, APSL 2.0) with the header trees dyld's build made; boot/wsbsd_macstack starts it (wsbsd_pear_diskarbitrationd_enable)
IOKIT_DIR=$(pear_repo IOKit "$IOKIT_DIR") || IOKIT_DIR=""
SC_DIR=$(pear_repo SystemConfiguration "$SYSTEMCONFIGURATION_DIR") || SC_DIR=""
if [ -x "$ROOT/usr/libexec/pearos/dyld" ] && [ -n "$IOKIT_DIR" ] && [ -n "$SC_DIR" ] && [ -f "$D_DIR/darwin/diskarbitrationd/build.sh" ]; then
	if IOKIT="$IOKIT_DIR" SYSCONF="$SC_DIR" sh "$D_DIR/darwin/diskarbitrationd/build.sh" "$WORK/da-out" "$WORK/oss" >"$WORK/da.log" 2>&1; then
		install -d "$ROOT/usr/libexec/pearos/jobs"; install -m 755 "$WORK/da-out/diskarbitrationd" "$WORK/da-out/dacheck" "$ROOT/usr/libexec/pearos/"
		install -m 644 "$D_DIR/darwin/diskarbitrationd/launchd/com.apple.diskarbitrationd.plist" "$ROOT/usr/libexec/pearos/jobs/"; echo "diskarbitrationd built"
	else echo "NOTE: diskarbitrationd did not build (see $WORK/da.log): a stand-in takes its place"; tail -5 "$WORK/da.log"; fi
else echo "NOTE: diskarbitrationd not built (needs dyld's build, IOKit and SystemConfiguration)"; fi
# The window server as a Mac program (wsbsd_windowserver="macho" in /etc/pearos.conf; boot/macdesktop; the default): WindowServer (WindowServer/macho-bsd.sh) with its display
# helpers (FreeBSD programs) in /usr/libexec/pearos/wsmacho, and pear-hid-evdev (IOKit/hid-evdev), the HID drivers of the evdev devices, with its launchd job.  Both
# Mach-O programs are signed with the entitlements of their repositories: Apple's HID clients refuse a server without them.  The FreeBSD server is the fallback.
METAL_DIR=$(pear_repo Metal "${METAL_DIR:-}") || METAL_DIR=""
if [ -x "$ROOT/usr/libexec/pearos/dyld" ] && [ -n "$IOKIT_DIR" ] && [ -n "$METAL_DIR" ] && [ -f "$WSRV_DIR/macho-bsd.sh" ]; then
	M="$WORK/wsmacho-out"
	# the Objective-C of the server's Metal compositor takes the Foundation and CoreGraphics headers that try-appkit.sh puts in the header tree (its own compile test finds no AppKit here: only the headers matter)
	if FND_H=$(pear_repo Foundation "$FOUNDATION_DIR") && CG_H=$(pear_repo CoreGraphics "$COREGRAPHICS_DIR"); then
		env FOUNDATION_HEADERS="$FND_H/upstream/ravynos-Foundation/Headers/Foundation" CG_HEADERS="$CG_H/upstream/ravynos-CoreGraphics" PATH="/usr/local/llvm21/bin:$PATH" \
			sh "$DYLD_DIR/tools/sdk/try-appkit.sh" "$WORK/oss" /nonexistent 0 >"$WORK/wsmacho-headers.log" 2>&1 || true
	fi
	if { IOKIT="$IOKIT_DIR" SKYLIGHT="$SKYLIGHT_DIR" METAL="$METAL_DIR" sh "$WSRV_DIR/macho-bsd.sh" "$M" "$WORK/oss" \
		&& sh "$IOKIT_DIR/hid-evdev/build-bsd.sh" "$M" "$WORK/oss" \
		&& (cd "$WSRV_DIR" && gmake SKYLIGHT="$SKYLIGHT_DIR" METAL="$METAL_DIR" WindowServerDisplay WindowServerDisplay.fb) \
		&& python3 "$HERE/tools/pcodesign.py" -e "$WSRV_DIR/src/WindowServer.entitlements" -i com.apple.WindowServer "$M/WindowServer" \
		&& python3 "$HERE/tools/pcodesign.py" -e "$IOKIT_DIR/hid-evdev/pear-hid-evdev.entitlements" -i com.pearos.hid-evdev "$M/pear-hid-evdev"; } >"$WORK/wsmacho.log" 2>&1; then
		install -d "$ROOT/usr/libexec/pearos/wsmacho" "$ROOT/usr/libexec/pearos/jobs"
		install -m 755 "$M/WindowServer" "$WSRV_DIR/WindowServerDisplay" "$WSRV_DIR/WindowServerDisplay.fb" "$ROOT/usr/libexec/pearos/wsmacho/"
		install -m 644 "$M/compositor.metal" "$ROOT/usr/libexec/pearos/wsmacho/"	# the shaders of the Metal compositor (wsbsd_compositor="metal")
		install -m 755 "$M/pear-hid-evdev" "$ROOT/usr/libexec/pearos/"
		install -m 644 "$IOKIT_DIR/hid-evdev/launchd/com.pearos.hid-evdev.plist" "$ROOT/usr/libexec/pearos/jobs/"
		echo "Mach-O WindowServer built"
	else echo "NOTE: the Mach-O WindowServer did not build (see $WORK/wsmacho.log): the image has the FreeBSD server only"; tail -8 "$WORK/wsmacho.log"; [ -n "${PEAR_ALLOW_PARTIAL:-}" ] || exit 1; fi
else echo "NOTE: Mach-O WindowServer not built (needs dyld's build, IOKit and Metal): the image has the FreeBSD server only"; fi
# configd: Apple's, built from the open source with its plug-ins and IPConfiguration (SystemConfiguration/configd); boot/wsbsd_macstack runs it in place of the stand-in
LSYS_CFG=$(pear_repo libsystem "$LIBSYSTEM_DIR") || LSYS_CFG=""
if [ -x "$ROOT/usr/libexec/pearos/dyld" ] && [ -n "$IOKIT_DIR" ] && [ -n "$LSYS_CFG" ] && [ -n "$SC_DIR" ] && [ -f "$SC_DIR/configd/build.sh" ]; then
	CFW="$WORK/cfgw"; rm -rf "$CFW" "$WORK/configd-out"; mkdir -p "$CFW"; put "$SC_DIR" "$CFW/SystemConfiguration"; ln -s "$SDK_DIR" "$CFW/SDK"; ln -s "$LSYS_CFG" "$CFW/libsystem"
	if IOKIT="$IOKIT_DIR" SDK_WORK="$WORK/oss" sh "$CFW/SystemConfiguration/configd/build.sh" "$WORK/configd-out" >"$WORK/configd.log" 2>&1 && [ -x "$WORK/configd-out/configd" ]; then
		C="$ROOT/usr/libexec/pearos/configd-data"; mkdir -p "$C" "$ROOT/usr/libexec/pearos/jobs" "$ROOT/Library/Preferences/SystemConfiguration"
		install -m 755 "$WORK/configd-out/configd" "$ROOT/usr/libexec/configd"
		cp -R "$WORK/configd-out/SystemConfiguration" "$C/"; cp "$WORK/configd-out/SystemConfiguration.framework-Resources/NetworkConfiguration.plist" "$C/"
		install -m 644 "$CFW/SystemConfiguration/configd/launchd/com.apple.configd.plist" "$ROOT/usr/libexec/pearos/jobs/"; echo "configd built"
	else echo "NOTE: configd did not build (see $WORK/configd.log): a stand-in takes its place"; tail -5 "$WORK/configd.log"; fi
else echo "NOTE: configd not built (needs dyld's build, IOKit, libsystem and SystemConfiguration)"; fi
# pearOS' own SystemConfiguration.framework (SystemConfiguration/framework: Apple's configd source), in /usr/local/lib/pear-systemconfiguration: wsbsd_systemconfiguration="own" in
# pearos.conf makes the desktop use it (boot/wsbsd_macdeps).  Only a complete one goes in (every name the Mac's framework exports).
if [ -d "$WORK/cfgw/SystemConfiguration/framework" ]; then
	rm -rf "$WORK/scfw-out"
	# get-network-info of the framework's Resources is Swift, built from Apple's source by SystemConfiguration's CI on macOS (release get-network-info)
	GNIF="$WORK/get-network-info"; [ -s "$GNIF" ] || curl -fsSL --retry 3 -o "$GNIF" https://github.com/pearOS-bsd/SystemConfiguration/releases/download/get-network-info/get-network-info || { rm -f "$GNIF"; echo "NOTE: get-network-info was not downloaded: the image has none"; }
	if GNI="$([ -s "$GNIF" ] && echo "$GNIF")" IOKIT="$IOKIT_DIR" SDK_WORK="$WORK/oss" sh "$WORK/cfgw/SystemConfiguration/framework/build.sh" "$WORK/scfw-out" >"$WORK/scfw.log" 2>&1 && [ -d "$WORK/scfw-out/SystemConfiguration.framework" ] && [ ! -s "$WORK/scfw-out/missing.txt" ]; then
		install -d "$ROOT/usr/local/lib/pear-systemconfiguration"; cp -R "$WORK/scfw-out/SystemConfiguration.framework" "$ROOT/usr/local/lib/pear-systemconfiguration/"; echo "SystemConfiguration.framework built"
		# its helper for preference writes by programs that may not write them (com.apple.SystemConfiguration.helper, started on demand)
		install -d "$ROOT/usr/libexec/pearos/jobs"; install -m 644 "$WORK/scfw-out/com.apple.SCHelper.plist" "$ROOT/usr/libexec/pearos/jobs/"
	else echo "NOTE: pearOS' SystemConfiguration.framework did not build (see $WORK/scfw.log): the Mac's is used"; tail -5 "$WORK/scfw.log"; fi
fi
# /etc/pam.d is the Mac's (Security/install.sh writes it for the Mach-O programs).  A base whose libpam reads FreeBSD's stacks in a folder of their own (base
# patches/0006) gets them there; an older base leaves them where its libpam looks.
if grep -qa /usr/libexec/pearos/bsd/etc/pam.d/ "$ROOT/usr/lib/libpam.so.6"; then
	B="$ROOT/usr/libexec/pearos/bsd/etc/pam.d"; install -d "$B"
	for d in etc private/etc; do for f in "$ROOT/$d/pam.d"/*; do [ -f "$f" ] || continue; [ -f "$B/${f##*/}" ] || cp -p "$f" "$B/"; rm "$f"; done; done
	[ -f "$B/sshd" ] && [ -f "$B/system" ] && [ -f "$B/su" ] || { echo "image check failed: FreeBSD's PAM stacks"; exit 1; }
fi
# The Security repository (github.com/pearOS-bsd/Security: Apple's trust and keychain daemons, upstream/apple-Security, built unmodified) gives three programs, each with its
# launchd job in /usr/libexec/pearos/jobs, which wsbsd_macstack loads into the launchd of d (the Mach Security.framework asks for the services by name):
#   trustd     /usr/libexec/trustd   com.apple.trustd, com.apple.trustd.agent   the system anchors in /System/Library/Security/Certificates.bundle
#   secd       /usr/libexec/secd     com.apple.secd (com.apple.securityd.xpc ...)  the data protection keychain (SecItem*), a job of the console user, started on demand
#   securityd_system /usr/libexec/securityd_system  com.apple.securityd.system (com.apple.securityd.systemkeychain)  the system keychain, root, on demand
#   securityd  /usr/sbin/securityd   com.apple.securityd (com.apple.SecurityServer) the file keychains (SecKeychain*), root, at load; /private/var/db/mds, /Library/Keychains, keybags, SystemKeys
#   authd      /usr/libexec/authd    com.apple.authd  the authorization database (/var/db/auth.db from /System/Library/Security/authorization.plist), root, on demand
#   KeychainStasher /usr/libexec/KeychainStasher  com.apple.security.KeychainStasher, the agent that holds the stashed keychain master key, a job of the console user
#   csparser   Security.framework/Versions/A/PlugIns/csparser.bundle  the parser of code requirements, loaded by Security.framework
# Needs dyld's build tree (header tree in $WORK/oss) and llvm21; securityd also needs the IOKit repository (IOKitUser's power headers) and a few more open source trees (fetch-sources.sh).
SEC_DIR=$(pear_repo Security "$SECURITY_DIR") || SEC_DIR=""
if [ -n "$SEC_DIR" ] && [ -f "$SEC_DIR/build.sh" ] && [ -d "$WORK/oss/sdk" ] && [ -x /usr/local/llvm21/bin/ld64.lld ]; then
	SECENV="SDK_WORK=$WORK/oss PATH=/usr/local/llvm21/bin:$PATH"
	if env $SECENV sh "$SEC_DIR/build.sh" "$WORK/sec-out" >"$WORK/sec.log" 2>&1 && [ -x "$WORK/sec-out/trustd" ]; then
		# secd links against the objects build.sh made; it is optional (an image without it keeps the Mac's -25291 for SecItem*)
		env $SECENV sh "$SEC_DIR/build-secd.sh" "$WORK/sec-out" >"$WORK/secd.log" 2>&1 && [ -x "$WORK/sec-out/secd" ] && echo "secd built" || { echo "NOTE: secd did not build (see $WORK/secd.log): SecItemAdd answers -25291 (no com.apple.securityd.xpc)"; tail -5 "$WORK/secd.log"; }
		# authd (Apple's authorization daemon, com.apple.authd, root, on demand): AuthorizationCreate / CopyRights of Security.framework and secinitd's file operations ask it; without it every client gets -60008
		env $SECENV sh "$SEC_DIR/build-authd.sh" "$WORK/sec-out" >"$WORK/authd.log" 2>&1 && [ -x "$WORK/sec-out/authd" ] && echo "authd built" || { echo "NOTE: authd did not build (see $WORK/authd.log): Authorization* calls fail (no com.apple.authd)"; tail -5 "$WORK/authd.log"; }
		# the password check of authd: Apple's pam_opendirectory and pam_permit (/usr/lib/pam), which ask opendirectoryd (authorizationhost is built by build-authd.sh)
		env $SECENV sh "$SEC_DIR/build-pam.sh" "$WORK/sec-out" >"$WORK/pam.log" 2>&1 && [ -f "$WORK/sec-out/pam_opendirectory.so.2" ] && echo "pam_opendirectory built" || { echo "NOTE: pam_opendirectory did not build (see $WORK/pam.log): no password is accepted by authd"; tail -5 "$WORK/pam.log"; }
		# the same modules once more for the system root, which has no Foundation.framework (installed by tools/system-root-login.sh below)
		rm -rf "$WORK/sec-root"; mkdir -p "$WORK/sec-root" && cp -R "$WORK/sec-out/hdr" "$WORK/sec-out/fw" "$WORK/sec-root/" && env $SECENV NOFOUNDATION=1 sh "$SEC_DIR/build-pam.sh" "$WORK/sec-root" >"$WORK/pam-root.log" 2>&1 || { echo "NOTE: the PAM modules of the system root did not build (see $WORK/pam-root.log): no su there"; rm -rf "$WORK/sec-root"; tail -5 "$WORK/pam-root.log"; }
		env $SECENV SYSTEM=1 sh "$SEC_DIR/build-secd.sh" "$WORK/sec-out" >"$WORK/secd-system.log" 2>&1 && [ -x "$WORK/sec-out/securityd_system" ] && echo "securityd_system built" || { echo "NOTE: securityd_system did not build (see $WORK/secd-system.log): the system keychain has no daemon"; tail -5 "$WORK/secd-system.log"; }
		# the keychain stasher agent (/usr/libexec/KeychainStasher) and Apple's client side for securityd (sec-out/stasher-iface.o, linked by securityd/build.sh when it is there)
		env $SECENV sh "$SEC_DIR/build-stasher.sh" "$WORK/sec-out" >"$WORK/stasher.log" 2>&1 && [ -x "$WORK/sec-out/KeychainStasher" ] && echo "KeychainStasher built" || { echo "NOTE: the keychain stasher did not build (see $WORK/stasher.log): securityd answers -36 for the stash calls"; tail -5 "$WORK/stasher.log"; }
		if [ -n "$IOKIT_DIR" ] && [ -d "$IOKIT_DIR/upstream/IOKitUser" ] && env $SECENV sh "$SEC_DIR/securityd/fetch-sources.sh" "$WORK/oss" >"$WORK/securityd.log" 2>&1 \
			&& env $SECENV IOKITUSER="$IOKIT_DIR/upstream/IOKitUser" sh "$SEC_DIR/securityd/build.sh" "$WORK/sec-out/securityd-out" >>"$WORK/securityd.log" 2>&1 && [ -x "$WORK/sec-out/securityd-out/securityd" ]; then echo "securityd built"
		else echo "NOTE: securityd did not build (see $WORK/securityd.log): the file keychains (SecKeychain*) have no daemon"; tail -5 "$WORK/securityd.log" 2>/dev/null; fi
		# csparser.bundle, the code requirement parser that Security.framework loads (install.sh puts it in Security.framework/Versions/A/PlugIns); without it SecRequirementCreateWithString answers -50
		if [ -f "$SEC_DIR/csparser/build.sh" ] && env $SECENV sh "$SEC_DIR/securityd/fetch-sources.sh" "$WORK/oss" >"$WORK/csparser.log" 2>&1 && env $SECENV sh "$SEC_DIR/csparser/build.sh" "$WORK/sec-out" >>"$WORK/csparser.log" 2>&1 && [ -x "$WORK/sec-out/csparser.bundle/Contents/MacOS/csparser" ]; then echo "csparser.bundle built"
		else echo "NOTE: csparser.bundle did not build (see $WORK/csparser.log): SecRequirementCreateWithString answers -50"; tail -5 "$WORK/csparser.log" 2>/dev/null; fi
		# pearOS' own Security.framework (the client library), in /usr/local/lib/pear-security: wsbsd_security="own" in pearos.conf makes the desktop use it (boot/wsbsd_macdeps).
		# Only a complete one goes in (no name that the Mac's other libraries import is missing).
		# Its Objective-C files need the Foundation and CoreGraphics headers that try-appkit.sh puts in the header tree (the Security repository's CI does the same);
		# without them 83 files fail on <Foundation/Foundation.h> and 293 imported names are missing.
		if FND_H=$(pear_repo Foundation "$FOUNDATION_DIR") && CG_H=$(pear_repo CoreGraphics "$COREGRAPHICS_DIR"); then
			env FOUNDATION_HEADERS="$FND_H/upstream/ravynos-Foundation/Headers/Foundation" CG_HEADERS="$CG_H/upstream/ravynos-CoreGraphics" PATH="/usr/local/llvm21/bin:$PATH" \
				sh "$DYLD_DIR/tools/sdk/try-appkit.sh" "$WORK/oss" /nonexistent 0 >"$WORK/secfw-headers.log" 2>&1 || true	# its own compile test finds no AppKit: only the headers matter
		fi
		if env $SECENV sh "$SEC_DIR/framework/fetch-sources.sh" "$WORK/oss" >"$WORK/secfw.log" 2>&1 && env $SECENV SURVEY=1 IOKITUSER="$IOKIT_DIR/upstream/IOKitUser" sh "$SEC_DIR/framework/build.sh" "$WORK/secfw-out" >>"$WORK/secfw.log" 2>&1 \
			&& env $SECENV sh "$SEC_DIR/framework/link.sh" "$WORK/secfw-out" >>"$WORK/secfw.log" 2>&1 && [ -x "$WORK/secfw-out/Security" ] && [ ! -s "$WORK/secfw-out/missing-imported.txt" ]; then
			F="$ROOT/usr/local/lib/pear-security/Security.framework/Versions/A"; install -d "$F"; install -m 755 "$WORK/secfw-out/Security" "$F/Security"
			for e in MachServices PlugIns Resources XPCServices _CodeSignature; do ln -sfn "/System/Library/Frameworks/Security.framework/Versions/A/$e" "$F/$e"; done
			echo "Security.framework built"
		else echo "NOTE: pearOS' Security.framework did not build (see $WORK/secfw.log): the Mac's is used"; tail -5 "$WORK/secfw.log"; fi
		if sh "$SEC_DIR/install.sh" "$WORK/sec-out" "$ROOT" >>"$WORK/sec.log" 2>&1; then
			echo "trustd built ($(ls "$ROOT/System/Library/Security/Certificates.bundle/Contents/Resources/Anchors" | wc -l | tr -d ' ') anchors)"
		else echo "NOTE: Security/install.sh failed (see $WORK/sec.log)"; tail -5 "$WORK/sec.log"; fi
	else echo "NOTE: trustd did not build (see $WORK/sec.log): the Mac's Security.framework answers -26276 to SecTrustEvaluate"; tail -5 "$WORK/sec.log"; fi
else echo "NOTE: trustd, secd and securityd not built (need the Security repository, dyld's build tree and llvm21)"; fi
# com.apple.bsd.dirhelper; installed below as /sbin/launchd, process 1 (launchd-mach is its other name: `launchd-mach -l` adds services to it).
if [ -x /usr/local/llvm21/bin/ld64.lld ] && [ -d "$D_DIR/darwin/launchd" ]; then
	if (cd "$D_DIR/darwin/launchd" && make clean >/dev/null 2>&1; make >"$WORK/launchd.log" 2>&1); then
		install -d "$ROOT/usr/libexec/pearos" && ln -sfn /sbin/launchd "$ROOT/usr/libexec/pearos/launchd-mach"; install -m 755 "$D_DIR/darwin/launchd/mkfolders.sh" "$ROOT/usr/local/libexec/mkfolders.sh"
		echo "launchd built"
		if (cd "$D_DIR/darwin/notifyd" && make clean >/dev/null 2>&1; make >"$WORK/notifyd.log" 2>&1); then
			install -d "$ROOT/usr/sbin"; install -m 755 "$D_DIR/darwin/notifyd/notifyd" "$ROOT/usr/sbin/notifyd"; echo "notifyd built"
		else echo "NOTE: notifyd did not build (see $WORK/notifyd.log)"; fi
	else echo "NOTE: launchd did not build (see $WORK/launchd.log)"; fi
else echo "NOTE: launchd not built (no ld64.lld or no darwin/launchd in the d repository)"; fi
# The Mach side of the desktop for the programs of the Mac (d/darwin: notifyd, wsbridge = the front of the window server, carender-stub = the render server, lsd and service stand-ins; all Mach-O programs built with
# clang + ld64.lld) and our Control Center (apps/controlcenter-cocoa, built the same way on the headers of the open SDK): boot/wsbsd_macstack starts them when the Mac's frameworks are there.  Not fatal when a piece does not build.
CS_MD=$(pear_repo CoreServices "$CORESERVICES_DIR") || CS_MD=""   # mds is built with the md03 codec of Metadata.framework (CoreServices/Metadata/mdplist.h)
if [ -x /usr/local/llvm21/bin/ld64.lld ] && [ -d "$D_DIR/darwin" ]; then
	if MDPLIST="$CS_MD/Metadata" SDK="$WORK/oss/sdk/usr/include" sh "$D_DIR/darwin/build.sh" "$WORK/darwin-out" >"$WORK/darwin.log" 2>&1; then	# SDK: the header tree of dyld's build (mdnsresponder)
		install -d "$ROOT/usr/libexec/pearos"
		for f in wsbridge/wsbridge notifyd/notifyd lsd-stub/out/lsd-stub carender-stub/out/carender-stub svc-stub/out/svc-stub tccd/out/tccd opendirectoryd/out/opendirectoryd distnoted/out/distnoted cfprefsd/out/cfprefsd runningboardd/out/runningboardd secinitd/out/secinitd containermanagerd/out/containermanagerd sysmond/out/sysmond; do [ -x "$WORK/darwin-out/$f" ] && install -m 755 "$WORK/darwin-out/$f" "$ROOT/usr/libexec/pearos/$(basename "$f")" || echo "NOTE: $f was not built"; done
		# OpenDirectory.framework reads the arguments of every call from this file and sends nothing without it; ours has the calls opendirectoryd serves, the Mac's own file is kept when there
		OS="$ROOT/System/Library/OpenDirectory/request-schema.plist"
		[ -f "$OS" ] || { [ -f "$D_DIR/darwin/opendirectoryd/request-schema.plist" ] && install -d "${OS%/*}" && install -m 644 "$D_DIR/darwin/opendirectoryd/request-schema.plist" "$OS"; } || echo "NOTE: no OpenDirectory request schema"
		install -d "$ROOT/usr/libexec/pearos/jobs" && install -m 644 "$D_DIR/darwin/pboard/launchd/com.apple.pboard.plist" "$ROOT/usr/libexec/pearos/jobs/"	# the job of the Mac's own pboard (the pasteboard server from the cache disk, see wsbsd_macstack): not used when the disk has no pboard
		[ -x "$ROOT/usr/libexec/pearos/tccd" ] && install -d "$ROOT/usr/libexec/pearos/jobs" && install -m 644 "$D_DIR"/darwin/tccd/launchd/*.plist "$ROOT/usr/libexec/pearos/jobs/"	# tccd (com.apple.tccd.system, com.apple.tccd): jobs of the Mach launchd, started on demand
		for n in opendirectoryd distnoted cfprefsd runningboardd secinitd containermanagerd sysmond; do [ -x "$ROOT/usr/libexec/pearos/$n" ] && install -d "$ROOT/usr/libexec/pearos/jobs" && install -m 644 "$D_DIR"/darwin/$n/launchd/*.plist "$ROOT/usr/libexec/pearos/jobs/"; done	# opendirectoryd (libinfo, membership), distnoted (@Uv3 agent, @1v3/@0v3 daemon), cfprefsd (com.apple.cfprefsd.agent as the user, .daemon as root): jobs of the Mach launchd, started on demand
		# mDNSResponder (d/darwin/mdnsresponder: Apple's source as a Mach-O program) at the Mac's path, its job of the Mach launchd; boot/wsbsd_mdns leaves FreeBSD's package off then
		[ -x "$WORK/darwin-out/mdnsresponder/out/mdnsresponder" ] && install -d "$ROOT/usr/sbin" "$ROOT/usr/libexec/pearos/jobs" && install -m 755 "$WORK/darwin-out/mdnsresponder/out/mdnsresponder" "$ROOT/usr/sbin/mDNSResponder" && install -m 644 "$D_DIR"/darwin/mdnsresponder/launchd/*.plist "$ROOT/usr/libexec/pearos/jobs/" || echo "NOTE: mDNSResponder was not built: FreeBSD's package answers Mac programs"
		# Spotlight (d darwin/fseventsd and darwin/mds): the jobs com.apple.fseventsd and com.apple.metadata.mds as the Mac's launchd plists have them, both root and started at load.  mds indexes the running
		# system in memory (docs/development/MDS.md); Apple's mdfind, mdls, mdutil and mdimport come from the owner's Mac (macdeps) through links made near the end (after desymlink)
		for n in fseventsd mds; do [ -x "$WORK/darwin-out/$n/out/$n" ] && install -m 755 "$WORK/darwin-out/$n/out/$n" "$ROOT/usr/libexec/pearos/$n" && install -d "$ROOT/usr/libexec/pearos/jobs" && install -m 644 "$D_DIR"/darwin/$n/launchd/*.plist "$ROOT/usr/libexec/pearos/jobs/" || echo "NOTE: $n was not built: no Spotlight"; done
		[ -x "$WORK/darwin-out/mds/out/mdworker" ] && install -m 755 "$WORK/darwin-out/mds/out/mdworker" "$ROOT/usr/libexec/pearos/mdworker"	# runs the importers of the owner's Mac (/System/Library/Spotlight, macdeps)
		# cfprefsd has no stand-in: without it every CFPreferences call of a program of the Mac waits, so an image without ours is not made (PEAR_ALLOW_PARTIAL=1 overrides)
		[ -x "$ROOT/usr/libexec/pearos/cfprefsd" ] || [ -n "$PEAR_ALLOW_PARTIAL" ] || { echo "ERROR: cfprefsd was not built (see $WORK/darwin.log)"; exit 1; }
		# secinitd and containermanagerd have no stand-in either: libsecinit of every program with the App Sandbox entitlement (QuickLookUIHelper, TextEdit, ...) aborts in its initialiser without com.apple.secinitd
		for n in secinitd containermanagerd; do [ -x "$ROOT/usr/libexec/pearos/$n" ] || [ -n "$PEAR_ALLOW_PARTIAL" ] || { echo "ERROR: $n was not built (see $WORK/darwin.log)"; exit 1; }; done	# sandbox-daemons-required
		# logd (d/darwin/logd): unified logging, /var/db/diagnostics for `log show`; Apple's libfirehose_server from the libdispatch checkout
		LOGD_DISP=$(pear_repo libdispatch "$LIBDISPATCH_DIR") && sh "$D_DIR/darwin/logd/build.sh" "$WORK/logd-out" "$WORK/oss" "$LOGD_DISP" >"$WORK/logd.log" 2>&1 && [ -x "$WORK/logd-out/logd" ] && install -d "$ROOT/usr/libexec/pearos/jobs" && install -m 755 "$WORK/logd-out/logd" "$ROOT/usr/libexec/pearos/logd" && install -m 644 "$D_DIR"/darwin/logd/launchd/*.plist "$ROOT/usr/libexec/pearos/jobs/" || echo "NOTE: logd was not built: no unified logging (see $WORK/logd.log)"
		# diagnosticd (d/darwin/diagnosticd, built by darwin/build.sh above): the server of `log stream` and Console's streaming, on demand
		[ -x "$WORK/darwin-out/diagnosticd/out/diagnosticd" ] && install -d "$ROOT/usr/libexec/pearos/jobs" "$ROOT/Library/Preferences/Logging" && install -m 755 "$WORK/darwin-out/diagnosticd/out/diagnosticd" "$ROOT/usr/libexec/pearos/diagnosticd" && install -m 644 "$D_DIR"/darwin/diagnosticd/launchd/*.plist "$ROOT/usr/libexec/pearos/jobs/" || echo "NOTE: diagnosticd was not built: log stream does not work"
		for n in usernoted appleeventsd analyticsd filecoordinationd csnameddatad dmd useractivityd uninstalld pbs mediaremoted; do [ -x "$WORK/darwin-out/$n/out/$n" ] && install -m 755 "$WORK/darwin-out/$n/out/$n" "$ROOT/usr/libexec/pearos/$n" && install -d "$ROOT/usr/libexec/pearos/jobs" && install -m 644 "$D_DIR"/darwin/$n/launchd/*.plist "$ROOT/usr/libexec/pearos/jobs/" || echo "NOTE: $n was not built"; done	# the other services the Dock looks up at start (research/docs/DOCK-SERVICES-2.md): jobs of the Mach launchd, started on demand (usernoted at load)
		# coreservicesd of pearOS (d/darwin/coreservicesd, the CarbonCore server): installed with its job kept outside jobs/ (the Mac's job of the same label comes from the LaunchServices repository);
		# boot/wsbsd_macstack picks one by wsbsd_coreservicesd_enable (docs development/CACHE-FREE.md item 4)
		[ -x "$WORK/darwin-out/coreservicesd/out/coreservicesd" ] && install -m 755 "$WORK/darwin-out/coreservicesd/out/coreservicesd" "$ROOT/usr/libexec/pearos/coreservicesd" && install -m 644 "$D_DIR/darwin/coreservicesd/launchd/com.apple.coreservicesd.plist" "$ROOT/usr/libexec/pearos/coreservicesd.plist" || echo "NOTE: coreservicesd was not built"
		# AppKit's NSUpdateDynamicServices runs /System/Library/CoreServices/pbs -update (NSTask launchedTaskWithLaunchPath:); without the file it raises "launch path not accessible" and a program that calls it from applicationDidFinishLaunching (Summary Service) dies: the same program as the daemon (docs/development/PBS.md)
		[ -x "$ROOT/usr/libexec/pearos/pbs" ] && install -d "$ROOT/System/Library/CoreServices" && ln -sf /usr/libexec/pearos/pbs "$ROOT/System/Library/CoreServices/pbs"
		[ -x "$WORK/darwin-out/windowmanager/out/WindowManager" ] && install -m 755 "$WORK/darwin-out/windowmanager/out/WindowManager" "$ROOT/usr/libexec/pearos/WindowManager" && install -d "$ROOT/usr/libexec/pearos/jobs" && install -m 644 "$D_DIR"/darwin/windowmanager/launchd/*.plist "$ROOT/usr/libexec/pearos/jobs/" || echo "NOTE: WindowManager was not built"	# the Dock's NSXPC peer com.apple.windowmanager.external and "click wallpaper to reveal desktop" (docs/development/DESKTOP-REVEAL.md): RunAtLoad, as the user
		# the view-service broker (ViewBridgeAuxiliary) and the Quick Look jobs (QuickLookUIService, quicklookd, ui.helper, ThumbnailsAgent): jobs of the Mach launchd whose programs are Apple's own, from the cache disk (macdeps/framework-resources.sh); on demand, as the user (docs/development/QUICKLOOK.md)
		install -d "$ROOT/usr/libexec/pearos/jobs" && install -m 644 "$D_DIR"/darwin/viewbridge/launchd/*.plist "$D_DIR"/darwin/quicklook/launchd/*.plist "$ROOT/usr/libexec/pearos/jobs/" 2>/dev/null || echo "NOTE: no Quick Look / ViewBridge job plists in d"
		install -d "$ROOT/usr/libexec/pearos/jobs" && install -m 644 "$D_DIR"/darwin/contacts/launchd/*.plist "$ROOT/usr/libexec/pearos/jobs/" 2>/dev/null || echo "NOTE: no Contacts job plists in d (Contacts has no store)"	# contactsd and AddressBookManager: Apple's own programs from the cache disk (macdeps/framework-resources.sh), on demand, as the user
install -m 644 "$D_DIR"/darwin/mail/launchd/*.plist "$ROOT/usr/libexec/pearos/jobs/" 2>/dev/null || echo "NOTE: no Mail job plists in d (Mail has no daemons)"
		# the input method chain (InputMethodKit launch agent, Text Input Switcher, the services a text view asks for): Edit > Emoji & Symbols is TISLaunchCharacterPalette -> imklaunchagent -> Launch Services -> CharacterPalette
		install -d "$ROOT/usr/libexec/pearos/jobs" && install -m 644 "$D_DIR"/darwin/inputmethodkit/launchd/*.plist "$ROOT/usr/libexec/pearos/jobs/" 2>/dev/null || echo "NOTE: no inputmethodkit job plists in d (no input method / Character Palette launch)"
		install -d "$ROOT/usr/libexec/pearos/jobs" && install -m 644 "$D_DIR"/darwin/appkit-xpc/launchd/*.plist "$ROOT/usr/libexec/pearos/jobs/" 2>/dev/null || echo "NOTE: no appkit-xpc job in d (NSOpenPanel has no view service)"	# the open / save panel service (Apple's bundle from the cache disk, copied to /tmp/big/appkit-xpc by boot/wsbsd_macdeps)
		# powerd (d/darwin/powerd): com.apple.PowerManagement.control, the battery of FreeBSD's ACPI for the IOKit.framework of the Mac programs (IOPS, IOPM assertions); boot/wsbsd_macstack then leaves out the stand-in
		if [ -x "$WORK/darwin-out/powerd/out/powerd" ]; then
			install -d "$ROOT/usr/libexec/pearos/jobs" && install -m 755 "$WORK/darwin-out/powerd/out/powerd" "$ROOT/usr/libexec/pearos/powerd" && install -m 644 "$D_DIR"/darwin/powerd/launchd/*.plist "$ROOT/usr/libexec/pearos/jobs/"
		else echo "NOTE: powerd was not built: the Mac programs will see no battery"; fi
		# WebKit (docs/development/WEBKIT.md): the jobs of the three XPC services a WKWebView starts (WebContent, Networking, GPU: Apple's own programs from the cache disk, macdeps/framework-resources.sh, started once per xpc_connection_create by launchd's _MultipleInstances)
		install -d "$ROOT/usr/libexec/pearos/jobs" && install -m 644 "$D_DIR"/darwin/webkit/launchd/*.plist "$ROOT/usr/libexec/pearos/jobs/" 2>/dev/null || echo "NOTE: no WebKit job plists in d: a WKWebView will have no WebContent process"
		# coreaudiod (d/darwin/coreaudiod): the audio daemon of the Mac programs, at the Mac's path, a job of the Mach launchd started when a program asks for com.apple.audio.audiohald; it plays into FreeBSD sound(4).  Its jobs folder also has the Mac's AudioComponentRegistrar and systemsoundserverd (from the cache disk)
		if [ -x "$WORK/darwin-out/coreaudiod/out/coreaudiod" ]; then
			install -d "$ROOT/usr/sbin" "$ROOT/usr/libexec/pearos/jobs" && install -m 755 "$WORK/darwin-out/coreaudiod/out/coreaudiod" "$ROOT/usr/sbin/coreaudiod" && install -m 644 "$D_DIR"/darwin/coreaudiod/launchd/*.plist "$ROOT/usr/libexec/pearos/jobs/"
		else echo "NOTE: coreaudiod was not built: the Mac programs will have no sound"; fi
		# the volume and mute keys (d/darwin/bezelservices; on the Mac a plug-in of loginwindow): a job of the console user
		if [ -x "$WORK/darwin-out/bezelservices/out/bezelservices" ]; then
			install -d "$ROOT/usr/libexec/pearos/jobs" && install -m 755 "$WORK/darwin-out/bezelservices/out/bezelservices" "$ROOT/usr/libexec/pearos/bezelservices" && install -m 644 "$D_DIR"/darwin/bezelservices/launchd/*.plist "$ROOT/usr/libexec/pearos/jobs/"
		else echo "NOTE: bezelservices was not built: the volume keys will do nothing"; fi
		install -m 755 "$D_DIR/darwin/launchd/mkfolders.sh" "$ROOT/usr/libexec/pearos/mkfolders.sh" 2>/dev/null || true
		echo "darwin stack built: $(ls "$ROOT/usr/libexec/pearos" | tr '\n' ' ')"
	else echo "NOTE: the darwin stack did not build (see $WORK/darwin.log)"; tail -5 "$WORK/darwin.log"; fi
fi
CCSRC="$APPS_DIR/controlcenter-cocoa"
if [ -f "$CCSRC/build-bsd.sh" ] && [ -d "$WORK/oss/sdk" ] && [ -d "$WORK/darwinator" ]; then
	CCW="$WORK/ccw"; rm -rf "$CCW"; mkdir -p "$CCW"
	IOKIT_DIR=$(pear_repo IOKit "$IOKIT_DIR") && CORETEXT_DIR=$(pear_repo CoreText "$CORETEXT_DIR") || true
	put "$APPS_DIR" "$CCW/apps"
	SECURITY_DIR=$(pear_repo Security "$SECURITY_DIR") || SECURITY_DIR=""	# its upstream/ headers are the Security framework headers of the Mach-O apps (apps/common/build-bsd-upstream.sh)
	for l in "IOKit:$IOKIT_DIR" "Security:$SECURITY_DIR" "CoreText:$CORETEXT_DIR" "SDK:$SDK_DIR" "QuartzCore:$QC_DIR" "SkyLight:$SKYLIGHT_DIR" "LaunchServices:$LS_DIR" "darwinator:$WORK/darwinator"; do [ -d "${l#*:}" ] && ln -s "${l#*:}" "$CCW/${l%%:*}"; done
	if SDK_WORK="$WORK/oss" sh "$CCW/apps/controlcenter-cocoa/build-bsd.sh" "$WORK/cc-out" >"$WORK/cc.log" 2>&1 && [ -x "$WORK/cc-out/ControlCenter.app/Contents/MacOS/ControlCenter" ]; then
		install -d "$ROOT/usr/libexec/pearos"; rm -rf "$ROOT/usr/libexec/pearos/ControlCenter.app"; cp -R "$WORK/cc-out/ControlCenter.app" "$ROOT/usr/libexec/pearos/ControlCenter.app"; install -d "$ROOT/usr/libexec/pearos/jobs"; install -m 644 "$CCSRC/launchd/com.apple.controlcenter.plist" "$ROOT/usr/libexec/pearos/jobs/";	# the Mach launchd runs it as the job com.apple.controlcenter with its MachServices (the status items of other applications wait in com.apple.controlcenter.statusitems)
		 echo "ControlCenter built"
	else echo "NOTE: ControlCenter did not build (see $WORK/cc.log)"; tail -5 "$WORK/cc.log"; [ -n "$PEAR_ALLOW_PARTIAL" ] || exit 1; fi
	# Spotlight (apps/spotlight-cocoa): the search window of macOS 26, built the same way; the launchd job com.apple.Spotlight starts it for the console user
	if [ -f "$CCW/apps/spotlight-cocoa/build-bsd.sh" ] && SDK_WORK="$WORK/oss" sh "$CCW/apps/spotlight-cocoa/build-bsd.sh" "$WORK/sp-out" >"$WORK/sp.log" 2>&1 && [ -x "$WORK/sp-out/Spotlight.app/Contents/MacOS/Spotlight" ]; then
		rm -rf "$ROOT/usr/libexec/pearos/Spotlight.app"; cp -R "$WORK/sp-out/Spotlight.app" "$ROOT/usr/libexec/pearos/Spotlight.app"; install -d "$ROOT/usr/libexec/pearos/jobs"; install -m 644 "$CCW/apps/spotlight-cocoa/launchd/com.apple.Spotlight.plist" "$ROOT/usr/libexec/pearos/jobs/"
		echo "Spotlight built"
	else echo "NOTE: Spotlight did not build (see $WORK/sp.log)"; tail -3 "$WORK/sp.log" 2>/dev/null; [ -n "$PEAR_ALLOW_PARTIAL" ] || exit 1; fi
	# Notification Center (apps/notificationcenter-cocoa): the desktop widgets (windows at level -2147483601, as on the Mac); the launchd job com.apple.notificationcenterui starts it for the console user
	if [ -f "$CCW/apps/notificationcenter-cocoa/build-bsd.sh" ] && SDK_WORK="$WORK/oss" sh "$CCW/apps/notificationcenter-cocoa/build-bsd.sh" "$WORK/nc-out" >"$WORK/nc.log" 2>&1 && [ -x "$WORK/nc-out/NotificationCenter.app/Contents/MacOS/NotificationCenter" ]; then
		rm -rf "$ROOT/usr/libexec/pearos/NotificationCenter.app"; cp -R "$WORK/nc-out/NotificationCenter.app" "$ROOT/usr/libexec/pearos/NotificationCenter.app"; install -d "$ROOT/usr/libexec/pearos/jobs"; install -m 644 "$CCW/apps/notificationcenter-cocoa/launchd/com.apple.notificationcenterui.plist" "$ROOT/usr/libexec/pearos/jobs/"
		echo "NotificationCenter built"
	else echo "NOTE: NotificationCenter did not build (see $WORK/nc.log)"; tail -3 "$WORK/nc.log" 2>/dev/null; [ -n "$PEAR_ALLOW_PARTIAL" ] || exit 1; fi
	# the session half of loginwindow (apps/loginwindow/session, docs/development/APPLE-MENU.md): the Apple menu's About, Force Quit, Sleep, Restart, Shut Down, Lock Screen and Log Out are Apple
	# events to the system process; without this agent they go nowhere.  The job com.apple.loginwindow.session starts it for the console user
	if [ -f "$CCW/apps/loginwindow/session/bsd.manifest" ] && BSD_ROOT="$CCW" SDK_WORK="$WORK/oss" sh "$CCW/apps/common/build-bsd-generic.sh" "$CCW/apps/loginwindow/session" "$WORK/lws-out" >"$WORK/lws.log" 2>&1 && [ -x "$WORK/lws-out/loginwindow-session.app/Contents/MacOS/loginwindow-session" ]; then
		install -d "$ROOT/usr/libexec/pearos/jobs"; rm -rf "$ROOT/usr/libexec/pearos/loginwindow-session.app"; cp -R "$WORK/lws-out/loginwindow-session.app" "$ROOT/usr/libexec/pearos/loginwindow-session.app"; install -m 644 "$CCW/apps/loginwindow/session/launchd/com.apple.loginwindow.session.plist" "$ROOT/usr/libexec/pearos/jobs/"
		echo "loginwindow session agent built"
	else echo "NOTE: the loginwindow session agent did not build (see $WORK/lws.log): the Apple menu's session items do nothing"; tail -3 "$WORK/lws.log" 2>/dev/null; [ -n "$PEAR_ALLOW_PARTIAL" ] || exit 1; fi
	# the applications of macOS that we write (docs/development/DEFAULT-APPS.md in the docs repository): the launchers (Apps, Mission Control, Siri, Time Machine, About This Mac, the Finder's place openers) at the
	# Mac's paths under our names (the skeleton of an Apple name that ours replaces is removed), screencapture at /usr/sbin, and the SystemUIServer agent that starts it for the screenshot hot keys
	if [ -f "$CCW/apps/launchers/build-bsd.sh" ] && SDK_WORK="$WORK/oss" sh "$CCW/apps/launchers/build-bsd.sh" "$WORK/ln-out" ours >"$WORK/ln.log" 2>&1; then
		while IFS='|' read -r macp ourp; do [ "$macp" != "$ourp" ] && rm -rf "$ROOT/$macp"; done < "$WORK/ln-out/bundles.txt"
		for d in System; do [ -d "$WORK/ln-out/$d" ] && cp -R "$WORK/ln-out/$d" "$ROOT/"; done; echo "launcher applications built"
	else echo "NOTE: the launcher applications did not build (see $WORK/ln.log)"; tail -3 "$WORK/ln.log" 2>/dev/null; fi
	if [ -f "$CCW/apps/screencapture/build-bsd.sh" ] && SDK_WORK="$WORK/oss" sh "$CCW/apps/screencapture/build-bsd.sh" "$WORK/scr-out" >"$WORK/scr.log" 2>&1 && [ -x "$WORK/scr-out/screencapture" ]; then
		install -d "$ROOT/usr/sbin"; install -m 755 "$WORK/scr-out/screencapture" "$ROOT/usr/sbin/screencapture"; echo "screencapture built"
	else echo "NOTE: screencapture did not build (see $WORK/scr.log)"; tail -3 "$WORK/scr.log" 2>/dev/null; fi
	if [ -f "$CCW/apps/systemuiserver-cocoa/build-bsd.sh" ] && SDK_WORK="$WORK/oss" sh "$CCW/apps/systemuiserver-cocoa/build-bsd.sh" "$WORK/sui-out" >"$WORK/sui.log" 2>&1 && [ -x "$WORK/sui-out/SystemUIServer.app/Contents/MacOS/SystemUIServer" ]; then
		rm -rf "$ROOT/usr/libexec/pearos/SystemUIServer.app"; cp -R "$WORK/sui-out/SystemUIServer.app" "$ROOT/usr/libexec/pearos/SystemUIServer.app"; install -d "$ROOT/usr/libexec/pearos/jobs"
		install -m 644 "$CCW/apps/systemuiserver-cocoa/launchd/com.apple.SystemUIServer.agent.plist" "$ROOT/usr/libexec/pearos/jobs/"; echo "SystemUIServer (screenshot hot keys) built"
	else echo "NOTE: the SystemUIServer agent did not build (see $WORK/sui.log)"; tail -3 "$WORK/sui.log" 2>/dev/null; fi
	# window management of AppKit (apps/windowmanager-cocoa, docs/development/WINDOW-SNAPPING.md): the BSXPC server of com.apple.windowmanager.server (the Mac's WindowManager.app answers AppKit's window transactions: tiling
	# from Window > Move & Resize and the green button, minimize / restore, the drag of a window to the screen edge with the tile preview); a launchd job of the console user.  The in-process version
	# (apps/windowmanager-cocoa/inproc, compiled into the Finder) is the fallback when the agent does not build.
	WMC_INPROC=1
	if [ -f "$CCW/apps/windowmanager-cocoa/build-bsd.sh" ] && SDK_WORK="$WORK/oss" sh "$CCW/apps/windowmanager-cocoa/build-bsd.sh" "$WORK/wmc-out" >"$WORK/wmc.log" 2>&1 && [ -x "$WORK/wmc-out/WindowManager.app/Contents/MacOS/WindowManager" ]; then
		rm -rf "$ROOT/usr/libexec/pearos/WindowManager.app"; cp -R "$WORK/wmc-out/WindowManager.app" "$ROOT/usr/libexec/pearos/WindowManager.app"; install -d "$ROOT/usr/libexec/pearos/jobs"; install -m 644 "$CCW/apps/windowmanager-cocoa/launchd/com.apple.WindowManager.tiling.plist" "$ROOT/usr/libexec/pearos/jobs/"
		WMC_INPROC=; echo "WindowManager (window management agent) built"
	else echo "NOTE: the WindowManager agent did not build (see $WORK/wmc.log): the Finder gets the in-process window tiling"; tail -3 "$WORK/wmc.log" 2>/dev/null; fi
	# the Finder (apps/finder-cocoa): the Cocoa one, a Mach-O on the Mac's AppKit (desktop, windows, menus); it is the only Finder (the GNUstep one was removed from the repositories; the build stops when this does not build)
	if [ -f "$CCW/apps/finder-cocoa/build-bsd.sh" ] && SDK_WORK="$WORK/oss" FC_EXTRA_SRC="${WMC_INPROC:+$CCW/apps/windowmanager-cocoa/inproc/WMInProcess.m $CCW/apps/windowmanager-cocoa/WMTiling.c}" sh "$CCW/apps/finder-cocoa/build-bsd.sh" "$WORK/fc-out" >"$WORK/fc.log" 2>&1 && [ -x "$WORK/fc-out/Finder.app/Contents/MacOS/Finder" ]; then
		rm -rf /usr/local/share/wsbsd/Finder.app; install -d /usr/local/share/wsbsd; cp -R "$WORK/fc-out/Finder.app" /usr/local/share/wsbsd/Finder.app
		# the layout step above (macfs.py install) has copied the placeholder directory into the image already: the Cocoa Finder goes over it
		rm -rf "$ROOT/System/Library/CoreServices/Finder.app"; install -d "$ROOT/System/Library/CoreServices"; cp -R "$WORK/fc-out/Finder.app" "$ROOT/System/Library/CoreServices/Finder.app"; echo "Finder (Cocoa) built (SDK ${FC_SDK:-26.0})"
		# the launchers section above put the Finder's place openers (Open-Computer ... at Finder.app/Contents/Applications, as on the Mac) into the old Finder.app: the rm -rf just before took
		# them away (ISO 46 had no Finder.app/Contents/Applications), so they are copied again into the new bundle
		if [ -d "$WORK/ln-out/System/Library/CoreServices/Finder.app/Contents/Applications" ]; then
			cp -R "$WORK/ln-out/System/Library/CoreServices/Finder.app/Contents/Applications" "$ROOT/System/Library/CoreServices/Finder.app/Contents/Applications" && echo "Finder place openers installed"
		else echo "NOTE: no Finder place openers in $WORK/ln-out (the launchers did not build)"; fi
	else echo "ERROR: the Cocoa Finder did not build (see $WORK/fc.log); the image has no other Finder"; tail -15 "$WORK/fc.log" 2>/dev/null; exit 1; fi
else echo "NOTE: ControlCenter not built (needs apps/controlcenter-cocoa, the open SDK and darwinator)"; fi
# /System/Library/CoreServices/SystemVersion.plist: the version of macOS that the programs of the Mac see (the release whose frameworks the owner's cache disk carries).  Without it
# HIServices' _RegisterApplication cannot compare the system with LSMinimumSystemVersion of an application and aborts it (found with the real Dock, 2026-11-27); the values are
# the facts of macOS 26.7.2 (25G332), written here (not copied from a Mac)
install -d "$ROOT/System/Library/CoreServices"
cat > "$ROOT/System/Library/CoreServices/SystemVersion.plist" <<'SVP'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>BuildID</key>
	<string>4F33A3F8-CDFC-11F1-914A-0DD9DDC6AC7B</string>
	<key>ProductBuildVersion</key>
	<string>25G332</string>
	<key>ProductCopyright</key>
	<string>1983-2026 Apple Inc.</string>
	<key>ProductName</key>
	<string>macOS</string>
	<key>ProductUserVisibleVersion</key>
	<string>26.7.2</string>
	<key>ProductVersion</key>
	<string>26.7.2</string>
	<key>iOSSupportVersion</key>
	<string>26.7</string>
</dict>
</plist>
SVP
# the Dock (apps/dock-cocoa): a Mach-O program on the Mac's frameworks, built like the Control Center; it is /System/Library/CoreServices/Dock.app, where the Mac has it, and the session's
# launchd job com.apple.Dock.agent (apps/dock-cocoa/launchd, in the launchd of d with its Mach services) starts it; it runs when the owner's cache disk is attached
if [ -f "$APPS_DIR/dock-cocoa/build-bsd.sh" ] && [ -d "${CCW:-}/apps" ]; then
	if SDK_WORK="$WORK/oss" sh "$CCW/apps/dock-cocoa/build-bsd.sh" "$WORK/dock-out" >"$WORK/dock.log" 2>&1 && [ -x "$WORK/dock-out/Dock.app/Contents/MacOS/Dock" ]; then
		rm -rf "$ROOT/System/Library/CoreServices/Dock.app"; install -d "$ROOT/System/Library/CoreServices"; cp -R "$WORK/dock-out/Dock.app" "$ROOT/System/Library/CoreServices/Dock.app"; echo "Dock built"
		install -d "$ROOT/usr/libexec/pearos/jobs"; install -m 644 "$APPS_DIR/dock-cocoa/launchd/com.apple.Dock.agent.plist" "$ROOT/usr/libexec/pearos/jobs/"	# the Mach launchd starts it as the console user, with its Mach services
	else echo "NOTE: the Dock did not build (see $WORK/dock.log)"; tail -5 "$WORK/dock.log"; [ -n "$PEAR_ALLOW_PARTIAL" ] || exit 1; fi
else echo "NOTE: the Dock not built (needs apps/dock-cocoa and the Control Center's build tree)"; fi
# every other application of the apps repository (about a hundred Mach-O programs of docs/development/DEFAULT-APPS.md): iso/apps-loop.sh builds each one that has a bsd.manifest (apps/common/build-bsd-generic.sh,
# clang + ld64.lld on the open header tree, no Mac) or a build-bsd.sh, puts it at the Mac's path of the application, registers the launchd jobs of helpers, and writes the list of what was built and what was not to
# /usr/share/pearos/apps-built.txt.  One application that does not build is a line of that list, never the end of the image (NOTE as for the others).
if [ -d "${CCW:-}/apps" ] && [ -f "$HERE/apps-loop.sh" ]; then
	sh "$HERE/apps-loop.sh" "$CCW" "$WORK" "$ROOT" 2>&1 | tail -20 || echo "NOTE: apps-loop.sh failed: the applications of the apps repository are not in the image"
else echo "NOTE: the applications of the apps repository are not built (needs apps/ and the Control Center's build tree)"; fi
# lsd (github.com/pearOS-bsd/LaunchServices): the Launch Services database daemon (com.apple.lsd.mapdb), wire-compatible with the Mac's; boot/wsbsd_macstack starts it before every client
if [ -f "$LS_DIR/build-bsd.sh" ] && [ -d "$WORK/oss/sdk" ] && [ -d "$WORK/darwinator" ]; then
	LSW="$WORK/lsw"; rm -rf "$LSW"; mkdir -p "$LSW"; put "$LS_DIR" "$LSW/LaunchServices"; ln -s "$WORK/darwinator" "$LSW/darwinator"
	if SDK_WORK="$WORK/oss" sh "$LSW/LaunchServices/build-bsd.sh" "$WORK/ls-out" >"$WORK/ls.log" 2>&1 && [ -x "$WORK/ls-out/lsd" ]; then
		install -d "$ROOT/usr/libexec/pearos/jobs"; install -m 755 "$WORK/ls-out/lsd" "$ROOT/usr/libexec/pearos/lsd"; install -m 644 "$LS_DIR"/launchd/*.plist "$ROOT/usr/libexec/pearos/jobs/"; echo "lsd built"
		[ -x "$WORK/ls-out/open" ] && install -d "$ROOT/usr/bin" && install -m 755 "$WORK/ls-out/open" "$ROOT/usr/bin/open" && echo "open built (/usr/bin/open, Launch Services client)"	# the Mac's /usr/bin/open: -a, -b, paths, URLs, --args through LSOpen*; not the old GNUstep script at /usr/local/bin/open
		[ -x "$WORK/ls-out/launchservicesd" ] && install -m 755 "$WORK/ls-out/launchservicesd" "$ROOT/usr/libexec/pearos/launchservicesd" && echo "launchservicesd built"	# com.apple.coreservices.launchservicesd (its job plist is among launchd/*.plist; lsd-stub leaves the name to it)
	else echo "NOTE: lsd did not build (see $WORK/ls.log)"; tail -5 "$WORK/ls.log"; fi
fi
# pearOS' own LaunchServices.framework (github.com/pearOS-bsd/CoreServices), installed aside in /usr/local/lib/pear-coreservices: it has
# only the UTType C API and the kUT constants so far, so nothing loads it in place of the Mac's (as with pear-security, a switch comes
# when no imported name is missing)
CS_DIR=$(pear_repo CoreServices "$CORESERVICES_DIR") || CS_DIR=""
if [ -f "$CS_DIR/LaunchServices/build.sh" ] && [ -d "$WORK/oss/sdk" ]; then
	if SDK_WORK="$WORK/oss" sh "$CS_DIR/LaunchServices/build.sh" "$WORK/cs-out" >"$WORK/cs.log" 2>&1 && [ -f "$WORK/cs-out/LaunchServices" ]; then
		F="$ROOT/usr/local/lib/pear-coreservices/LaunchServices.framework/Versions/A"; install -d "$F"; install -m 755 "$WORK/cs-out/LaunchServices" "$F/LaunchServices"
		install -d "$ROOT/usr/local/share/licenses/pear-coreservices" && install -m 644 "$CS_DIR/LICENSE" "$CS_DIR/NOTICE" "$ROOT/usr/local/share/licenses/pear-coreservices/"
		echo "LaunchServices.framework built (aside)"
	else echo "NOTE: LaunchServices.framework did not build (see $WORK/cs.log)"; tail -5 "$WORK/cs.log"; fi
fi
# IconServices (github.com/pearOS-bsd/IconServices): iconservicesagent (com.apple.iconservices) and iconservicesd (com.apple.iconservices.store), wire-compatible with the Mac's; boot/wsbsd_macstack starts them with the stack
if [ -f "$IS_DIR/build-bsd.sh" ] && [ -d "$WORK/oss/sdk" ] && [ -d "$WORK/darwinator" ]; then
	ISW="$WORK/isw"; rm -rf "$ISW"; mkdir -p "$ISW"; put "$IS_DIR" "$ISW/IconServices"; ln -s "$WORK/darwinator" "$ISW/darwinator"
	if SDK_WORK="$WORK/oss" sh "$ISW/IconServices/build-bsd.sh" "$WORK/is-out" >"$WORK/is.log" 2>&1 && [ -x "$WORK/is-out/iconservicesagent" ] && [ -x "$WORK/is-out/iconservicesd" ]; then
		install -d "$ROOT/usr/libexec/pearos"; install -m 755 "$WORK/is-out/iconservicesagent" "$WORK/is-out/iconservicesd" "$ROOT/usr/libexec/pearos/"; install -d "$ROOT/usr/libexec/pearos/jobs"; install -m 644 "$IS_DIR"/launchd/*.plist "$ROOT/usr/libexec/pearos/jobs/"; echo "IconServices built"
	else echo "NOTE: IconServices did not build (see $WORK/is.log)"; tail -5 "$WORK/is.log"; fi
else echo "NOTE: IconServices not built (needs the IconServices repository, the open SDK and darwinator)"; fi
# Metal (github.com/pearOS-bsd/Metal): PearMetalDriver.bundle, the Metal driver Apple's Metal.framework loads (darwinator's IOAccelerator node names it), built here
# without a Mac (driver/build-bsd.sh); it talks to pear-metal-helper (boot/wsbsd_metal).  The helper is GPL-2.0-or-later (pearOS-bsd/metal2vulkan): a separate
# program; its licence texts go with it and the exact source it was built from is written next to the ISO (pear-metal-helper-source.tar.xz) for the release.
if [ -f "$METAL_DIR/driver/build-bsd.sh" ] && [ -d "$WORK/oss/sdk" ] && [ -d "$WORK/darwinator" ]; then
	MTW="$WORK/mtw"; rm -rf "$MTW"; mkdir -p "$MTW"; put "$METAL_DIR" "$MTW/Metal"; put "$APPS_DIR" "$MTW/apps"; ln -s "$SDK_DIR" "$MTW/SDK"; ln -s "$WORK/darwinator" "$MTW/darwinator"
	if SDK_WORK="$WORK/oss" sh "$MTW/Metal/driver/build-bsd.sh" "$WORK/mtl-out" >"$WORK/mtl.log" 2>&1 && [ -f "$WORK/mtl-out/PearMetalDriver.bundle/Contents/MacOS/PearMetalDriver" ]; then
		install -d "$ROOT/System/Library/Extensions"; rm -rf "$ROOT/System/Library/Extensions/PearMetalDriver.bundle"; cp -R "$WORK/mtl-out/PearMetalDriver.bundle" "$ROOT/System/Library/Extensions/"
	else echo "NOTE: PearMetalDriver did not build (see $WORK/mtl.log)"; tail -5 "$WORK/mtl.log"; fi
fi
# reims-vgpu (github.com/pearOS-bsd/pear-metal-reims, GPL-2.0-or-later): in a virtual machine with reims' paravirtual GPU, the kernel module serves the device and
# Apple's Metal.framework loads reims' own bundle from /Library/GPUBundles (its release asset, source beside it).  Without the device the module does nothing.
if [ -d "$SYSDIR/dev/acpica" ] && pear_fetch pear-metal-reims "${PEAR_REIMS_REF:-main}" "$WORK/reims"; then
	RB="https://github.com/pearOS-bsd/pear-metal-reims/releases/download/bundle-8188685/reims-graphics.bundle.tgz"
	if (cd "$WORK/reims/kernel" && make SYSDIR="$SYSDIR" >"$WORK/reims.log" 2>&1) && [ -f "$(cd "$WORK/reims/kernel" && make -V .OBJDIR)/reimsgfx.ko" ] && fetch -q -o "$WORK/reims-bundle.tgz" "$RB"; then
		install -d "$ROOT/boot/modules" "$ROOT/Library/GPUBundles" "$ROOT/usr/local/share/licenses/pear-metal-reims"
		install -m 555 "$(cd "$WORK/reims/kernel" && make -V .OBJDIR)/reimsgfx.ko" "$ROOT/boot/modules/reimsgfx.ko"
		tar -C "$ROOT/Library/GPUBundles" -xzf "$WORK/reims-bundle.tgz"
		install -m 644 "$WORK/reims/LICENSE" "$ROOT/usr/local/share/licenses/pear-metal-reims/"
		echo 'reimsgfx_load="YES"' >> "$ROOT/boot/loader.conf"
		echo "reims GPU driver and bundle installed"
	else echo "NOTE: the reims GPU driver did not build or its bundle was not fetched (see $WORK/reims.log)"; tail -5 "$WORK/reims.log"; fi
fi
# pearOS' own CFNetwork.framework (github.com/pearOS-bsd/CFNetwork framework/), in /usr/local/lib/pear-cfnetwork: wsbsd_cfnetwork="own" in pearos.conf makes the desktop use it
# (boot/wsbsd_macdeps).  Built after everything else: it adds headers to dyld's tree (extend-sdk.sh, try-appkit.sh).
CFN_DIR=$(pear_repo CFNetwork "$CFNETWORK_DIR") || CFN_DIR=""
FND_DIR=$(pear_repo Foundation "$FOUNDATION_DIR") || FND_DIR=""
if [ -x "$ROOT/usr/libexec/pearos/dyld" ] && [ -n "$CFN_DIR" ] && [ -n "$CF_DIR" ] && [ -n "$SC_DIR" ] && [ -n "$SEC_DIR" ] && [ -n "$FND_DIR" ] && [ -d "$WORK/oss/sdk" ] && [ -f "$CFN_DIR/framework/build.sh" ]; then
	CFNO="$WORK/cfnetwork-out.$$"
	if { sh "$DYLD_DIR/tools/sdk/extend-sdk.sh" "$WORK/oss" "$WORK/oss/sdk/usr/include" && { sh "$DYLD_DIR/tools/sdk/try-appkit.sh" "$WORK/oss" /nonexistent 0 || true; } \
		&& SDK_WORK="$WORK/oss" CF="$CF_DIR" SC="$SC_DIR" SECURITY="$SEC_DIR" FOUNDATION="$FND_DIR" sh "$CFN_DIR/framework/build.sh" "$CFNO"; } >"$WORK/cfnetwork.log" 2>&1 \
		&& [ -x "$CFNO/CFNetwork.framework/Versions/A/CFNetwork" ]; then
		install -d "$ROOT/usr/local/lib/pear-cfnetwork"; cp -R "$CFNO/CFNetwork.framework" "$ROOT/usr/local/lib/pear-cfnetwork/"; echo "CFNetwork.framework built"
	else echo "NOTE: pearOS' CFNetwork.framework did not build (see $WORK/cfnetwork.log): the Mac's is used"; tail -5 "$WORK/cfnetwork.log"; fi
fi
if [ -x "$ROOT/usr/local/libexec/pear-msl" ]; then
	install -d "$ROOT/usr/local/share/licenses/pear-msl"; install -m 644 "$METAL_DIR/upstream/reef-msl/LICENSE" "$METAL_DIR/upstream/reef-msl/NOTICE" "$ROOT/usr/local/share/licenses/pear-msl/"
fi
if [ -x "$ROOT/usr/local/libexec/pear-metal-helper" ] && [ -n "$M2V_DIR" ]; then
	L="$ROOT/usr/local/share/licenses/pear-metal-helper"; install -d "$L"
	for f in LICENSE LICENSE-GPL-2.0 LICENSE-GPL-3.0 LICENSE-LGPL-3.0 PEAROS.md; do [ -f "$M2V_DIR/$f" ] && install -m 644 "$M2V_DIR/$f" "$L/"; done
	printf 'pear-metal-helper: GPL-2.0-or-later (a fork of steelbrain/metal2vulkan, GPL-2.0-or-later OR LGPL-3.0-or-later).
Source: https://github.com/pearOS-bsd/metal2vulkan (branch pearos); the exact source of this build: pear-metal-helper-source.tar.xz, published with this ISO.
' > "$L/SOURCE"
	(cd "$M2V_DIR" && tar --exclude=./target --exclude=./.git -cJf "$OUT/pear-metal-helper-source.tar.xz" .) && echo "pear-metal-helper source: $OUT/pear-metal-helper-source.tar.xz"
fi
# Apple's commands, made on macOS by github.com/pearOS-bsd/cmds (tools/stage.py: root/ and root.list): by default the release apple-cmds of that repository.
# APPLE_CMDS=DIR uses a tree of one's own, APPLE_CMDS_TARBALL=<file> a local copy of apple-cmds.tar.gz, APPLE_CMDS=none leaves them out.
# Installed beside FreeBSD's commands, never over them (the boot uses FreeBSD's).  Only with APPLE_CMDS=DIR does boot/wsbsd_applecmds put them first in the PATH
# of login shells; with the release's tree it stays off (pearos.conf below).  su and id also go into the system root, with the Mac's PAM.
APPLE_CMDS_PATH=yes
case "${APPLE_CMDS:-release}" in
none) APPLE_CMDS="" ;;
release)
	APPLE_CMDS_PATH=no; act="${APPLE_CMDS_TARBALL:-$WORK/apple-cmds.tar.gz}"
	if [ -f "$act" ] || curl -fsSL --retry 3 -o "$act" https://github.com/pearOS-bsd/cmds/releases/download/apple-cmds/apple-cmds.tar.gz; then
		APPLE_CMDS="$WORK/apple-cmds"; rm -rf "$APPLE_CMDS"; mkdir -p "$APPLE_CMDS"; tar -C "$APPLE_CMDS" -xzf "$act"
	else echo "NOTE: apple-cmds could not be downloaded: this image has none of Apple's commands and no su in the system root"; rm -f "$act"; APPLE_CMDS=""; fi ;;
esac
if [ -n "$APPLE_CMDS" ]; then
	[ -x "$APPLE_CMDS/root/bin/ls" ] && [ -f "$APPLE_CMDS/root.list" ] || { echo "APPLE_CMDS=$APPLE_CMDS is not a tree of cmds' stage.py (root/, root.list)"; exit 1; }
	install -d "$ROOT/usr/libexec/pearos/apple-cmds" "$ROOT/usr/share/doc/pearos"
	tar -C "$APPLE_CMDS/root" -cf - . | tar -C "$ROOT/usr/libexec/pearos/apple-cmds" -xpf -
	install -m 644 "$APPLE_CMDS/root.list" "$ROOT/usr/share/doc/pearos/apple-cmds.list"
	[ -f "$APPLE_CMDS/COPYING.bash" ] || { echo "APPLE_CMDS: the licence of bash (COPYING.bash) is missing"; exit 1; }	# bash is GPL
	{ echo "bash (/bin/bash, /bin/sh) is under the GNU GPL; source: https://github.com/pearOS-bsd/cmds (upstream/bash)"; cat "$APPLE_CMDS/COPYING.bash"; } > "$ROOT/usr/share/doc/pearos/BASH-LICENSE.txt"
	S="$ROOT/usr/share/pearos/system-root"
	if [ -x "$S/System/Library/Frameworks/OpenDirectory.framework/OpenDirectory" ] && [ -f "$WORK/sec-root/pam_opendirectory.so.2" ] && [ -x "$APPLE_CMDS/root/usr/bin/su" ]; then
		sh "$HERE/tools/system-root-login.sh" "$S" "$APPLE_CMDS/root" "$WORK/sec-root" "$SEC_DIR" || { echo "image check failed: su and PAM of the system root"; exit 1; }
	else echo "NOTE: no su in the system root (needs its OpenDirectory.framework, the PAM modules and su of cmds)"; fi
fi
# pearOS' system libraries become the image's /usr/lib (after everything that fills the system root and the launch agents)
case "${SYSTEMLIBS:-own}" in
own)	if [ -f "$ROOT/usr/share/pearos/system-root/usr/lib/libSystem.B.dylib" ]; then sh "$HERE/tools/system-libs.sh" "$ROOT" || exit 1
	elif [ -z "${PEAR_ALLOW_PARTIAL:-}" ]; then echo "ERROR: pearOS' system libraries are not built (see $WORK/system-root.log and $WORK/runtime.log); SYSTEMLIBS=none or PEAR_ALLOW_PARTIAL=1 goes on without"; exit 1; fi ;;
aside|none) ;;
*)	echo "SYSTEMLIBS must be own, aside or none"; exit 1 ;;
esac
# the rescue watchdog (docs/development/RESCUE.md): base system only, needs no cache disk; the same file is the command pearos-rescue (trigger | status | logs)
install -d "$ROOT/usr/sbin"
# launchd as process 1 (docs development/LAUNCHD-PID1.md): the native /sbin/launchd (d/darwin/launchd/pid1), its boot tasks, daemons and scripts.
# The loader starts it (init_path, overlay/boot/loader.conf); FreeBSD's rc(8) is taken out below (launchd/no-rc.sh).
[ -d "$D_DIR/darwin/launchd/pid1" ] && make -C "$D_DIR/darwin/launchd/pid1" clean launchd >"$WORK/pid1.log" 2>&1 || { echo "launchd (process 1) did not build"; tail -20 "$WORK/pid1.log"; exit 1; }
# process 1 is the one launchd, a Mach-O program on pearOS' dyld and libSystem (tools/system-libs.sh above); the static native program of pid1/ stays as
# /sbin/launchd.fbsd, the next entry of init_path, for a kernel that cannot start the Mach-O one
[ -x "$D_DIR/darwin/launchd/launchd" ] && [ -f "$ROOT/usr/share/pearos/system-libs.list" ] || { echo "launchd (Mach-O) or the system libraries are missing"; tail -20 "$WORK/launchd.log"; exit 1; }
sh "$HERE/launchd/install.sh" "$ROOT" "$D_DIR/darwin/launchd/launchd" || { echo "launchd files not installed"; exit 1; }
install -m 555 "$D_DIR/darwin/launchd/pid1/launchd" "$ROOT/sbin/launchd.fbsd"
[ "$APPLE_CMDS_PATH" = yes ] || for f in "$ROOT/etc/pearos.conf" "$ROOT/private/etc/pearos.conf"; do [ -f "$f" ] && [ ! -L "$f" ] && echo 'wsbsd_applecmds_enable="NO"	# the commands stay out of the PATH (APPLE_CMDS=DIR puts them there)' >> "$f"; done
# no text login on the screen: the window server owns it (the serial console keeps its login)
for d in etc private/etc; do sed -i '' -E 's/^(ttyv[0-9a-f]+[[:space:]].*[[:space:]])(onifexists|on)([[:space:]]|$)/\1off\3/' "$ROOT/$d/ttys"; done
# the shell of root and of the Terminal: zsh, the default shell of macOS (/bin/zsh), with /etc/zprofile and /etc/zshrc taken from the author's Mac configuration, minus what is Mac-only
[ -x "$ROOT/usr/local/bin/zsh" ] || { echo "image check failed: zsh is not in the image"; exit 1; }
install -m 755 "$ROOT/usr/local/bin/zsh" "$ROOT/bin/zsh"
for d in etc private/etc usr/local/etc; do          # FreeBSD's zsh reads its global files from /usr/local/etc, the Mac's from /etc: both
	mkdir -p "$ROOT/$d"; [ $d = usr/local/etc ] || { grep -qx /bin/zsh "$ROOT/$d/shells" 2>/dev/null || echo /bin/zsh >> "$ROOT/$d/shells"; }
	cp "$HERE/overlay/etc-zprofile" "$ROOT/$d/zprofile"; cp "$HERE/overlay/etc-zshrc" "$ROOT/$d/zshrc"
done
pw -R "$ROOT" usermod root -s /bin/zsh
# the group every account belongs to on the Mac (gid 12): chmod +a "everyone deny delete" and ls -le name it through opendirectoryd
pw -R "$ROOT" groupshow everyone >/dev/null 2>&1 || pw -R "$ROOT" groupadd everyone -g 12
# the account coreaudiod runs as, with the Mac's name and ids
pw -R "$ROOT" groupshow _coreaudiod >/dev/null 2>&1 || pw -R "$ROOT" groupadd _coreaudiod -g 202
pw -R "$ROOT" usershow _coreaudiod >/dev/null 2>&1 || pw -R "$ROOT" useradd _coreaudiod -u 202 -g 202 -c "Core Audio Daemon" -d /var/empty -s /usr/sbin/nologin
# the account trustd runs as, with the Mac's name and ids (dscl: _trustd 282, home /var/empty, shell /usr/bin/false); Security/install.sh made its data vault in /private/var/protected/trustd
pw -R "$ROOT" groupshow _trustd >/dev/null 2>&1 || pw -R "$ROOT" groupadd _trustd -g 282
pw -R "$ROOT" usershow _trustd >/dev/null 2>&1 || pw -R "$ROOT" useradd _trustd -u 282 -g 282 -c trustd -d /var/empty -s /usr/bin/false
[ -x "$ROOT/usr/libexec/trustd" ] && [ -f "$SEC_DIR/tests/install-check.sh" ] && { sh "$SEC_DIR/tests/install-check.sh" "$ROOT" | grep -v "^ok" || true; }	# also secd and securityd, when they were built	# prints only what is wrong
# the accounts of Spotlight, with the Mac's names, ids, shells and homes (read on the Mac VM 26.7.2 with id and dscl: _mds_stores 308 "Spotlight File Metadata Index Daemon", _spotlight 89 "Spotlight", home /var/empty, shell /usr/bin/false); docs/development/MDS.md
pw -R "$ROOT" groupshow _mds_stores >/dev/null 2>&1 || pw -R "$ROOT" groupadd _mds_stores -g 308
pw -R "$ROOT" usershow _mds_stores >/dev/null 2>&1 || pw -R "$ROOT" useradd _mds_stores -u 308 -g 308 -c "Spotlight File Metadata Index Daemon" -d /var/empty -s /usr/bin/false
pw -R "$ROOT" groupshow _spotlight >/dev/null 2>&1 || pw -R "$ROOT" groupadd _spotlight -g 89
pw -R "$ROOT" usershow _spotlight >/dev/null 2>&1 || pw -R "$ROOT" useradd _spotlight -u 89 -g 89 -c Spotlight -d /var/empty -s /usr/bin/false
# the account usbmuxd drops to (the FreeBSD package creates it; the image only copies the files of the package)
pw -R "$ROOT" groupshow usbmuxd >/dev/null 2>&1 || pw -R "$ROOT" groupadd usbmuxd -g 274
pw -R "$ROOT" usershow usbmuxd >/dev/null 2>&1 || pw -R "$ROOT" useradd usbmuxd -u 274 -g 274 -c "USB multiplexing daemon" -d /nonexistent -s /usr/sbin/nologin
# Code signatures: darwinator answers csops(CS_OPS_ENTITLEMENTS_BLOB / DER / IDENTITY) from the signature of the program's file, and the daemons that check a peer (trustd, secd,
# securityd, containermanagerd, secinitd ...) ask for the entitlements.  tools/pcodesign.py signs ad hoc with the entitlements that Apple's own program of that name has
# (entitlements/<name>.plist, the values read from macOS 26.7.2) and is byte identical with the Mac's codesign (tests/pcodesign-check.sh).  Programs without a file there stay unsigned.
for n in $(ls "$HERE/entitlements" 2>/dev/null | sed 's/\.plist$//'); do
	for f in "$ROOT/usr/libexec/$n" "$ROOT/usr/sbin/$n" "$ROOT/usr/libexec/pearos/$n"; do
		[ -f "$f" ] && [ ! -L "$f" ] || continue
		python3 "$HERE/tools/pcodesign.py" -e "$HERE/entitlements/$n.plist" -i "com.apple.$n" "$f" >/dev/null 2>"$WORK/pcodesign-$n.log" && echo "signed $f with the entitlements of $n" || echo "NOTE: $f was not signed (see $WORK/pcodesign-$n.log)"
	done
done
# the confirmation window of a change of default handler is an application (built by apps-loop.sh above): lsd takes its change only with the entitlement of the Mac's agent
UIA="$ROOT/usr/libexec/pearos/CoreServicesUIAgent.app/Contents/MacOS/CoreServicesUIAgent"
[ -f "$UIA" ] && { python3 "$HERE/tools/pcodesign.py" -e "$HERE/entitlements/coreservices.uiagent.plist" -i com.apple.coreservices.uiagent "$UIA" >/dev/null 2>"$WORK/pcodesign-uiagent.log" && echo "signed CoreServicesUIAgent" || echo "NOTE: CoreServicesUIAgent was not signed (see $WORK/pcodesign-uiagent.log)"; }
# the account of the image: alex, password "pear", administrator (wheel, sudo / doas without asking again is not given: the password is asked)
pw -R "$ROOT" groupshow alex >/dev/null 2>&1 || pw -R "$ROOT" groupadd alex -g 501
pw -R "$ROOT" usershow alex >/dev/null 2>&1 || { echo pear | pw -R "$ROOT" useradd alex -u 501 -g alex -G wheel,operator,video -c "Alex" -d /Users/alex -s /bin/zsh -h 0; }
mkdir -p "$ROOT/Users/alex"
# the Mac's group of administrators, admin (gid 80): authd's "authenticate-admin" rights ask for a member of it.  FreeBSD's www has the same number, so admin stands before it (getgrgid(80) is admin, as on a Mac)
for d in etc private/etc; do
	[ -f "$ROOT/$d/group" ] && ! grep -q '^admin:' "$ROOT/$d/group" || continue
	awk '/^www:/ && !a { print "admin:*:80:root,alex"; a = 1 } { print } END { if (!a) print "admin:*:80:root,alex" }' "$ROOT/$d/group" > "$ROOT/$d/group.new" && cat "$ROOT/$d/group.new" > "$ROOT/$d/group"; rm -f "$ROOT/$d/group.new"
done
for d in usr/local/etc etc; do mkdir -p "$ROOT/$d"; done
if [ -x "$ROOT/usr/local/bin/sudo" ] || pkg info -e sudo >/dev/null 2>&1; then printf '%%wheel ALL=(ALL:ALL) ALL\n' > "$ROOT/usr/local/etc/sudoers"; chmod 440 "$ROOT/usr/local/etc/sudoers"; fi
printf 'permit persist :wheel\npermit nopass root\n' > "$ROOT/usr/local/etc/doas.conf"; cp "$ROOT/usr/local/etc/doas.conf" "$ROOT/etc/doas.conf" 2>/dev/null
# pkg is real and usable: the static pkg of the build machine is /usr/local/sbin/pkg (/usr/sbin/pkg, the bootstrapper, hands over to it), /usr/local is made writable at boot (wsbsd_overlay: a unionfs
# over the read-only medium), the repository is FreeBSD's own (/etc/pkg/FreeBSD.conf), the database lives in /var/db/pkg (a memory file system on the live image)
if [ -x /usr/local/sbin/pkg-static ]; then install -d "$ROOT/usr/local/sbin" "$ROOT/usr/local/etc"; install -m 755 /usr/local/sbin/pkg-static "$ROOT/usr/local/sbin/pkg"; cp /usr/local/etc/pkg.conf.sample "$ROOT/usr/local/etc/pkg.conf.sample" 2>/dev/null; else echo "NOTE: pkg-static is not on the build machine: pkg stays the bootstrapper"; fi
# the time zone database of the programs of the Mac: IANA's tzdata compiled into the OS copy (/usr/share/zoneinfo.default, as on a Mac); at boot
# boot/wsbsd_overlay copies it to /var/db/timezone.  TZDATA_TARBALL=<file> uses a local copy.
rm -rf "$ROOT/usr/share/zoneinfo.default"; sh "$HERE/tools/tzdata.sh" "$ROOT/usr/share/zoneinfo.default" || { echo "tzdata failed"; exit 1; }
# what the desktop needs at run time and that earlier images lacked: ICU's data (NSDateFormatter crashed without it), a time zone, no getty on the screen's console
for need in "$ROOT/usr/local/share/icu" "$ROOT/usr/local/lib/libicudata.so.76"; do [ -e "$need" ] || { echo "image check failed, missing: $need"; exit 1; }; done
grep -E '^ttyv0' "$ROOT/etc/ttys" | grep -qE '[[:space:]]off([[:space:]]|$)' || { echo "image check failed: ttyv0 still has a getty"; grep -E '^ttyv0' "$ROOT/etc/ttys"; exit 1; }
python3 "$HERE/tools/macfs.py" desymlink "$ROOT"
# the data of /usr/share that the Mac's libraries read: ICU's data (icudt*.dat: break iterators, collation, time zone rules; icutzformat.txt) and CoreNLP's language identifier
# (langid.inv; without it Spotlight aborted in LanguageIdentifier.c and crashed in ubrk_first when text was typed).  Both are ours by default; the =mac switches link to
# the cache disk instead (after the last desymlink, which drops dangling links: the target is on the cache disk, not in the image).
# ICU_DATA=own (the default): ICU's data is ours, a real directory in the image: thirdparty/icu builds it from Apple's open ICU source (release icu-78.1, checked item by item
# against Apple's file in thirdparty/icu/tests/datcompare.py).  ICU_DATA=mac: the owner's Mac file from the cache disk (macdeps/system-resources.sh ICU_FROM_MAC=1), for comparing.
# ICU_DATA_TARBALL=<file> uses a local copy of icu-data-78.1.tar.gz instead of downloading it (the SHA-256 of icudt78l.dat is checked either way: the build is reproducible).
ICU_DATA="${ICU_DATA:-own}"
ICU_DAT_SHA256=c68203a5b6f9403fd986c4ed4ecfbf61b37c278a64e436a46a76982b5e4244a7
case "$ICU_DATA" in
	own|mac) ;;
	*) echo "ICU_DATA must be own or mac"; exit 1 ;;
esac
# LANGID=own (the default) or mac: tools/langid.sh
sh "$HERE/tools/langid.sh" "$ROOT" "$WORK" || { echo "langid data failed"; exit 1; }
rm -rf "$ROOT/usr/share/icu"
if [ "$ICU_DATA" = mac ]; then
	ln -s /System/Volumes/usr/share/icu "$ROOT/usr/share/icu"
else
	icut="${ICU_DATA_TARBALL:-$WORK/icu-data-78.1.tar.gz}"
	[ -f "$icut" ] || curl -fsSL --retry 3 -o "$icut" https://github.com/pearOS-bsd/thirdparty/releases/download/icu-78.1/icu-data-78.1.tar.gz || { echo "ICU data download failed"; exit 1; }
	mkdir -p "$ROOT/usr/share"; tar -C "$ROOT/usr/share" -xzf "$icut" icu
	[ -s "$ROOT/usr/share/icu/icudt78l.dat" ] && [ -s "$ROOT/usr/share/icu/icutzformat.txt" ] || { echo "image check failed: icudt78l.dat or icutzformat.txt missing from the ICU data tarball"; exit 1; }
	icusum="$(sha256 -q "$ROOT/usr/share/icu/icudt78l.dat" 2>/dev/null || sha256sum "$ROOT/usr/share/icu/icudt78l.dat" | cut -d' ' -f1)"
	[ "$icusum" = "$ICU_DAT_SHA256" ] || { echo "image check failed: icudt78l.dat is not the pinned file ($icusum)"; exit 1; }
fi
# Sandbox profiles of our own for the programs that do not start without one (the Mac's pboard): the Mac's files of the cache disk are linked over them at boot
install -d "$ROOT/System/Library/Sandbox/Profiles" && install -m 644 "$HERE"/data/sandbox/*.sb "$ROOT/System/Library/Sandbox/Profiles/" || { echo "sandbox profiles failed"; exit 1; }

# FEATUREFLAGS=own (the default): /System/Library/FeatureFlags is written from data/featureflags/flags.tsv (the observed names and states of macOS 26.7.2, tools/featureflags.py),
# not copied from the cache disk.  FEATUREFLAGS=mac: the image leaves the directory empty and boot/wsbsd_macdeps takes the Mac's files from the disk (wsbsd_featureflags=mac).
FEATUREFLAGS="${FEATUREFLAGS:-own}"
case "$FEATUREFLAGS" in
	own) python3 "$HERE/tools/featureflags.py" gen "$HERE/data/featureflags" "$ROOT/System/Library/FeatureFlags" || { echo "feature flags failed"; exit 1; } ;;
	mac) ;;
	*) echo "FEATUREFLAGS must be own or mac"; exit 1 ;;
esac
# On amd64, SWIFT=own is the default and installs the runtime in /usr/lib/swift. SWIFT=mac skips it and is the arm64 default.
# pearos.conf wsbsd_swift="mac" removes the installed libraries from the boot's copy of /usr/lib.
sh "$HERE/tools/swift-runtime.sh" "$ROOT" "$WORK" "$ARCH" || { echo "swift runtime failed"; exit 1; }
# SWIFTUI=own (the amd64 default): our SwiftUI in /usr/local/lib/pear-swiftui, the only SwiftUI of the image (pearOS' dyld gives it to every program); wsbsd_swiftui="mac" turns it off.
sh "$HERE/tools/swiftui.sh" "$ROOT" "$WORK" "$ARCH" || { echo "swiftui failed"; exit 1; }
# CACHE_LIBS=own: the open-source libraries of the dyld cache built by pearOS (thirdparty/cache-libs, release cache-libs) go to /usr/local/lib/pear-cache-libs; pearos.conf
# wsbsd_cachelibs="own" (the default) makes the Mac programs of the desktop load them instead of the cache's (DYLD_LIBRARY_PATH).  CACHE_LIBS=mac: not in the image.
# CACHE_LIBS_TARBALL=<file> uses a local copy of cache-libs-x86_64.tar.gz.  The libraries that still lack some of Apple's exports (sqlite3, mecab) are left out.
case "${CACHE_LIBS:-own}" in
	mac) ;;
	own)
		clt="${CACHE_LIBS_TARBALL:-$WORK/cache-libs-x86_64.tar.gz}"
		[ -f "$clt" ] || curl -fsSL --retry 3 -o "$clt" https://github.com/pearOS-bsd/thirdparty/releases/download/cache-libs/cache-libs-x86_64.tar.gz || { echo "cache-libs download failed"; exit 1; }
		mkdir -p "$ROOT/usr/local/lib/pear-cache-libs"
		tar -C "$ROOT/usr/local/lib/pear-cache-libs" -xzf "$clt"
		for partial in libsqlite3 libmecab; do rm -f "$ROOT/usr/local/lib/pear-cache-libs/usr/lib/$partial.dylib"; done
		[ -s "$ROOT/usr/local/lib/pear-cache-libs/usr/lib/libz.1.dylib" ] || { echo "image check failed: cache-libs missing"; exit 1; } ;;
	*) echo "CACHE_LIBS must be own or mac"; exit 1 ;;
esac
# FONTS=own (the default): the fonts of pearOS-bsd/fonts (renamed OFL fonts): /System/Library/Fonts gets them under Apple's file and PostScript names (what Apple's CoreText asks for),
# /Library/Fonts the Bucharest family, usr/share/doc/pearos/fonts the licences.  FONTS=none leaves the directories empty (the Mac's fonts from the cache disk are then the only ones).
FONTS="${FONTS:-own}"
case "$FONTS" in
	own)	FONTS_DIR=$(pear_repo fonts "$FONTS_DIR") || exit 1
		PYF=$(python3 -c 'import sys; print("py%d%d" % sys.version_info[:2])')
		python3 -c 'import fontTools' 2>/dev/null || pkg install -y ${PYF}-fonttools >/dev/null 2>&1 || true
		python3 "$FONTS_DIR/scripts/install.py" "$ROOT" || { echo "fonts failed"; exit 1; }
		[ -s "$ROOT/System/Library/Fonts/SFNS.ttf" ] || { echo "image check failed: the system font is missing"; exit 1; } ;;
	none) ;;
	*) echo "FONTS must be own or none"; exit 1 ;;
esac
# the medium is read-only: the resolver file lives in memory (dhclient writes it; wsbsd_overlay gives it the name servers of public DNS when the network does not). After the last desymlink, which drops a link whose target does not exist yet
# Apple's Spotlight tools are on the cache disk: the links dangle in the image, so they are made after desymlink (which removed them)
[ -x "$ROOT/usr/libexec/pearos/mds" ] && install -d "$ROOT/usr/bin" && for n in mdfind mdls mdutil mdimport; do ln -sfn /System/Volumes/usr/bin/$n "$ROOT/usr/bin/$n"; done
# the local time zone: a link into /var/db/timezone as on a Mac (CoreFoundation takes the zone's name from it); UTC until the owner chooses
for d in etc private/etc; do [ -d "$ROOT/$d" ] && ln -sfn /var/db/timezone/zoneinfo/UTC "$ROOT/$d/localtime"; done
for d in etc private/etc; do [ -d "$ROOT/$d" ] || continue; rm -f "$ROOT/$d/resolv.conf"; ln -s /var/run/resolv.conf "$ROOT/$d/resolv.conf"; done
# the Mac's names that our launchers take the place of (Mission Control, Siri, Time Machine ...; apps-loop.sh lists its own): wsbsd_macdeps must not bring
# the Mac's skeleton of them back at boot, and the layout check does not miss them
if [ -f "$WORK/ln-out/bundles.txt" ]; then
	install -d "$ROOT/usr/share/pearos"
	{ cat "$ROOT/usr/share/pearos/apps-replaced.txt" 2>/dev/null
	  while IFS='|' read -r macp ourp; do [ "$macp" != "$ourp" ] && case "$macp" in System/Applications/*.app) echo "${macp#System/Applications/}" ;; esac; done < "$WORK/ln-out/bundles.txt"
	} | sort -u > "$WORK/apps-replaced.txt"
	cp "$WORK/apps-replaced.txt" "$ROOT/usr/share/pearos/apps-replaced.txt"
fi
# /etc, /var and /tmp are links into /private as on a Mac (Foundation assumes it: without it file presenters under /tmp and /var/folders hear nothing).  After
# every step that writes through either path and after the last desymlink.  At boot the boot task private-volumes puts /private/var in memory with the image's content.
python3 "$HERE/tools/macfs.py" private "$ROOT"
# no rc(8): after the last step that puts files of FreeBSD or of its packages into the root (and after /etc became one directory)
sh "$HERE/launchd/no-rc.sh" "$ROOT" || exit 1
python3 "$HERE/tools/macfs.py" verify "$ROOT" "$HERE/manifest" "$WORK/apps-loop/replaced-paths.txt" || { echo "layout check failed"; [ -n "$LAYOUT_STRICT" ] && exit 1; }

# the loader has the role of the Mac's boot.efi: at its path too (development/BOOT.md)
[ "$ARCH" = amd64 ] && install -d "$ROOT/System/Library/CoreServices" && install -m 444 "$ROOT/boot/loader.efi" "$ROOT/System/Library/CoreServices/boot.efi"

# Code signatures (development/CODE-SIGNING.md): every Mach-O of the image is signed (ad hoc; signatures that are there stay) and their cdhashes are the static trust cache,
# which the loader hands to the kernel: what the image has is a platform binary, as what is in a Mac's trust cache.  After every step that puts or changes a program in the root.
python3 "$HERE/tools/signall.py" -o "$ROOT/boot/darwinator.tc" "$ROOT" || { echo "signing the image failed"; [ -n "${PEAR_ALLOW_PARTIAL:-}" ] || exit 1; }
cat >> "$ROOT/boot/loader.conf" <<'TC'
# the static trust cache, and no more of them later
darwinator_tc_load="YES"
darwinator_tc_name="/boot/darwinator.tc"
darwinator_tc_type="darwinator_trustcache"
kern.darwinator.trustcache_lock="1"
TC
# AMFI=report (default): what enforcement would refuse is logged.  AMFI=enforce: it is refused.  Not the default until the boot test of the current image passes with it.
case "${AMFI:-report}" in
	report) ;;
	enforce) echo 'kern.darwinator.amfi="2"' >> "$ROOT/boot/loader.conf" ;;
	*) echo "AMFI must be report or enforce"; exit 1 ;;
esac

# ROOT_ONLY=1: stop at the finished root tree ($WORK/root), no EFI partition and no ISO (to boot the tree from a UFS disk in a VM)
if [ -n "$ROOT_ONLY" ]; then echo "ROOT_ONLY: the root tree is $ROOT"; exit 0; fi

echo "== 6. the EFI system partition: Ploader first, FreeBSD's loader behind it"
ESP="$WORK/esp"; rm -rf "$ESP"; mkdir -p "$ESP/EFI/BOOT" "$ESP/EFI/freebsd" "$ESP/EFI/ploader"
if [ -n "$PLOADER_DIR" ] && [ -f "$PLOADER_DIR/$PLNAME" ]; then
	cp "$PLOADER_DIR/$PLNAME" "$ESP/EFI/BOOT/$EFINAME"; cp "$PLOADER_DIR/$PLNAME" "$ESP/EFI/ploader/$PLNAME"
	[ -d "$PLOADER_DIR/theme" ] && cp -R "$PLOADER_DIR/theme" "$ESP/EFI/BOOT/theme" && cp -R "$PLOADER_DIR/theme" "$ESP/EFI/ploader/theme"
	[ -d "$PLOADER_DIR/drivers" ] && cp -R "$PLOADER_DIR/drivers" "$ESP/EFI/BOOT/drivers_$([ "$ARCH" = amd64 ] && echo x64 || echo aa64)"
	cp "$HERE/esp/ploader.conf" "$ESP/EFI/BOOT/ploader.conf"; cp "$HERE/esp/ploader.conf" "$ESP/EFI/ploader/ploader.conf"
	cp "$ROOT/boot/loader.efi" "$ESP/EFI/freebsd/loader.efi"
	[ -f "$PLOADER_DIR/bootsound.wav" ] && cp "$PLOADER_DIR/bootsound.wav" "$ESP/EFI/BOOT/bootsound.wav" && cp "$PLOADER_DIR/bootsound.wav" "$ESP/EFI/ploader/bootsound.wav"
else
	echo "no Ploader build for $ARCH ($PLNAME): the image boots through FreeBSD's loader directly"
	cp "$ROOT/boot/loader.efi" "$ESP/EFI/BOOT/$EFINAME"
fi
makefs -t msdos -o fat_type=16 -o volume_label=EFISYS -s 64m "$WORK/efiboot.img" "$ESP"

echo "== 7. the ISO"
VERSION="${PEAROS_VERSION:-$(date +%y.%m)}"
ISO="$OUT/pearOS-UltraC0re-$ARCH-$VERSION.iso"
echo "== size of the image root (MB)"; du -sm "$ROOT"/* "$ROOT"/usr/* "$ROOT"/usr/local/* "$ROOT"/boot/* 2>/dev/null | sort -rn | head -14
makefs -t cd9660 -o rockridge -o label=PEAROS -o publisher="wsbsd" -o bootimage="i386;$WORK/efiboot.img" -o no-emul-boot -o platformid=efi "$ISO" "$ROOT"
# the ISO is also a disk image: a GPT over the EFI image inside it, so that a plain write to a USB stick (dd, Etcher) boots on a PC (iso/tools/hybrid.py)
python3 "$HERE/tools/hybrid.py" "$ISO" "$(stat -f %z "$WORK/efiboot.img" 2>/dev/null || stat -c %s "$WORK/efiboot.img")"
ls -l "$ISO"; sha256 "$ISO" > "$ISO.sha256"; cat "$ISO.sha256"

