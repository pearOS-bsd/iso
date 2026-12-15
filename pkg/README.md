# installer: `.pkg` packages

`/usr/sbin/installer` of pearOS takes the command line of the Mac's and does what it does for a package from the shell:

    installer -pkg app.pkg -target /            # as root
    installer -pkg app.pkg -target /some/volume
    installer -pkginfo -pkg app.pkg

* every file of every component goes to the component's `install-location` on the volume (owners and modes of the archive when root; folders that exist keep theirs);
* `preinstall` and `postinstall` of the `Scripts` archive run with the Mac's arguments (package, folder, volume, `/`); a failure stops the installation;
* a receipt `var/db/receipts/IDENTIFIER.plist` (XML, the keys of the Mac's) per component;
* `System`, `bin`, `sbin` and `usr` (not `usr/local`) of the volume are protected, as System Integrity Protection does.

The archive is read by `package.cpp` of pearOS-bsd/reef-src (BSD-3-Clause, `upstream/`; the copy in `src/` is modified, the places are marked).  Apple's own `installer` needs `installd` and PackageKit, which do not run here.

    sh build.sh OUT && sh test.sh OUT

## Verified
2026-12-15, FreeBSD 14.5 and Linux: `test.sh`.  GitHub CLI's `gh_2.107.0_macOS_universal.pkg` installed into a folder on the FreeBSD lab VM, and the installed `gh --version` runs on pearOS.

## Not done, not verified
* Not compared side by side with the Mac's `installer` (messages, receipt bytes).
* No `.bom` in the receipt, so `pkgutil --files` has nothing to list; no `pkgutil` of our own.
* The `Distribution` file's choices and its JavaScript checks are ignored: every component is installed.
* Signatures are not checked.  No rollback of a failed installation.  No graphical Installer.app.
* An installation into `/` of a running system has not been tried (the tests use a folder as the volume).
