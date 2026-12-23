# iso

Builds the installer image of pearOS BSD.  `build.sh` (run as root on FreeBSD) fetches every repository it needs (`pear_fetch`: darwinator, d, SkyLight, WindowServer, AppKit, open, SDK, QuartzCore, CoreUI, LaunchServices, apps) into one workspace, builds them and writes the ISO.

`overlay/`, `esp/`, `manifest/` — what goes into the image;  `ci/` — build and test scripts;  `ports/` — ports;  `dmg/` — dmgtool.

## The Mach stack and the new Control Center (2026-11-19)
`build.sh` builds the Mach-O side that the programs of the Mac need (d/darwin: notifyd, wsbridge, carender-stub, lsd-stub, svc-stub) and our Control Center (apps/controlcenter-cocoa, built with clang + ld64.lld on the open SDK) into `/usr/libexec/pearos`.  `overlay/etc-rc.d-wsbsd_macstack` starts them when the owner's Mac frameworks are mounted (`kern.darwinator.dyld=1`): launchd again with the stand-ins, then the panel of Control Center as the signed-in account (`CC_NO_SYSTEM_SERVICES=1 CC_LISTEN_ONLY=1 CC_NO_STATUSBAR=1`: the Mac's SystemUIServer already draws the items of the bar, a second set was the double Control Center icon and clock); without the cache nothing changes and the Control Center of TopBar stays.  The layout is read from and written to the real file of Control Center (`~/Library/Preferences/ByHost/com.apple.controlcenter.bentoboxes.*.plist`); the list of the controls of Edit Controls comes from chronod's database when the machine has one.

## A VM with a window
`sh tools/run-vm.sh pearOS.iso [cache.img]` starts the image in QEMU/KVM with a window (see the header of the script for the options): without the cache disk (the owner's Mac frameworks, made by `macdeps` from the owner's own Mac) it boots the GNUstep desktop, with it the Mac programs and the new Control Center.

## A local build (minutes, not an hour)
On a FreeBSD machine that already has the software installed (the GNUstep stack under /usr/local: any machine that built the image once): `git clone https://github.com/pearOS-bsd/iso && SKIP_SOFTWARE=1 WORK=/tmp/isowork OUT=$HOME/iso-out sh iso/build.sh` makes the ISO in about 7 minutes (add `PEAR_FRESH=1` when the WORK directory is from an earlier build: its copies of the repositories are reused otherwise, however old) (the CI builds everything from scratch, about an hour).  `tools/run-vm.sh` runs it; `monitor.sock` in its work directory is the QEMU monitor (`screendump`, `mouse_move`, `mouse_button`).

## Findings of 2026-11-20 (VM with a window)
* `-vga std` has no DRM driver and never resizes; `virtio-vga` gets the `virtio_gpu` driver (KMS, the OpenGL ES compositor on llvmpipe) and the window server follows the QEMU window (`WindowServer: display changed: WxH`).
* On that machine the boot froze at "Feeding entropy" when the screen was the only console and `boot_mute` was on; with the serial port as a console too it boots.  Debugging aids: `tools/run-vm.sh` with `SERIAL=file:...` / the serial socket, `SSH_KEY` (a disk with `ssh.enable`: only on the AHCI controller, the image has no USB mass storage driver), the QEMU monitor socket.
* The pear boot logo of the kernel: `tools/patch_vt_logo.py` looked for the picture in the old `wsbsd` layout; fixed.

## The Mac side of the image needs the owner's cache disk (2026-11-20)
The programs of the Mac (our Control Center, Terminal ...) run on the Mac's own dyld, shared cache, `cfprefsd` and fonts, which never are in the image.  Attach the disk labelled `MACCACHE` (made by `macdeps` from the owner's Mac: `Preboot/Cryptexes/OS/System/Library/dyld/` (the cache), `dyld` (thin x86_64 slice of /usr/lib/dyld), `cfprefsd`, `Fonts/`): the rc script `wsbsd_macdeps` mounts it and puts the files in place, `wsbsd_macstack` then starts the Mach stack and our Control Center when an account is on the screen.  Without the disk the top bar's own (GNUstep) Control Center is the only one (it has no Edit Controls).
* Control Center (apps/controlcenter-cocoa, Mac side) answers the click on the bar's item through an event tap; the top bar has no Control Center of its own (the GNUstep one was removed 2026-11-28).
* Testing without a window: `DISPLAY_OPT=none RES=1920x1080 sh tools/run-vm.sh ...` gives a screen of exactly that size (a GTK window forces its own size); `screendump` through the monitor socket, keys with `sendkey`, serial login on the socket.  Log in: Return on the account, `pear`, Return.
* The window server uses its software compositor when EGL's renderer is llvmpipe (CPU): faster than GL on the CPU.

**dyld (2026-12-01):** the image carries pearOS' own `dyld` (built by `build.sh` from Apple's open source, github.com/pearOS-bsd/dyld) in `/usr/libexec/pearos/`.  `rc.d/wsbsd_macdeps` puts it in place of the Mac's `/usr/lib/dyld` (the copy in memory) when `dyldcheck` runs with it, else keeps the Mac's; `wsbsd_pear_dyld_enable="NO"` turns it off.  The cache disk is still needed (shared cache, fonts).

## End-to-end run of 2026-12-01 (QEMU, owner's cache disk, image 26.12)
Passed: our dyld in use (`dyldcheck`); Dock, Spotlight (Cmd-Space), Control Center (panel opens); one menu bar (SystemUIServer's, the cache disk of the test has no SF Symbols); Bonjour for a Mac program (`d/bsd/mdnsd/check`); our CoreFoundation passes `cfcheck` (it is in `/usr/local/lib/pearos-cf`, the system uses Apple's); Metal compute and render (`wsbsd_metal` started by hand, it is off by default).
Open: 4 Dock icons broken in 1 of 2 boots (intermittent, cause unknown); `lsd` crashes in some boots (seen with the Mac's dyld too); a click on the Spotlight icon of the bar did not open it.


## Sound
`coreaudiod` (`d/darwin/coreaudiod`) is built with the other daemons and installed as `/usr/sbin/coreaudiod`, with its launchd job in `/usr/libexec/pearos/jobs` (started when a Mac program asks for `com.apple.audio.audiohald`, as the user `_coreaudiod`).  The drivers come from `boot/loader.conf` (`snd_hda`, `snd_uaudio`) and devmatch; `rc.d/wsbsd_sound` makes the analog card the default when FreeBSD chose an HDMI output.  The Mac's `AudioComponentRegistrar` (AudioQueue, AVAudioPlayer) and `systemsoundserverd` (system sounds) run from the cache disk as two more jobs (`macdeps/system-resources.sh` brings them with the components and alert sounds).  The volume and mute keys are handled by `d/darwin/bezelservices`, a job of the console user (WindowServer sends the keys as `NSSystemDefined` events).  The client is the `CoreAudio.framework` of the owner's cache disk: without the disk the Mac programs, and so their sound, do not run.

`trustd` (Apple's trust daemon, `Security/build.sh`, unmodified upstream source) is built with the other daemons: `/usr/libexec/trustd`, the system anchors in `/System/Library/Security/Certificates.bundle` and its two jobs (`com.apple.trustd`, `com.apple.trustd.agent`) in `/usr/libexec/pearos/jobs`.  The Mac's `Security.framework` (cache disk) asks for it in `SecTrustEvaluateWithError`.  It runs as the account `_trustd` (282) with its data vault in `/private/var/protected/trustd` (made by Security's `install.sh`, checked by `tests/install-check.sh` during the build); `trustdFileHelper` is not built.  Until Security's `feat/trustd-iso` is merged build with `PEAR_REF_Security=feat/trustd-iso`.
