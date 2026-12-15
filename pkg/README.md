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

## Receipts, bills of materials: `pkgutil`, `lsbom`, `mkbom`
`installer` writes `var/db/receipts/IDENTIFIER.bom` beside the plist (built from the files as installed, paths relative to the install location, as the Mac's).  `bom.cpp` reads and writes the Mac's `BOMStore` format (blocks, the `Paths` tree keyed by (parent, name), `cksum` checksums).

    pkgutil [--volume V] --expand PKG DIR | --payload-files PKG | --file-info PATH | --pkgs[=REGEX] | --pkg-info ID | --files ID [--only-files|--only-dirs] | --forget ID
    lsbom [-fdls] BOM      mkbom DIR BOM

`pkgutil` also reads the binary property list receipts that the Mac's installer writes.  Installed at `/usr/sbin/pkgutil`, `/usr/bin/lsbom`, `/usr/bin/mkbom`.

## Verified
2026-12-15, FreeBSD 14.5 and Linux: `test.sh`.  GitHub CLI's `gh_2.107.0_macOS_universal.pkg` installed into a folder on the FreeBSD lab VM, and the installed `gh --version` runs on pearOS.
**Against the Mac's own tools** (`compare-mac.sh`, job `macos` of `.github/workflows/pkg.yml`, GitHub's macOS runner, output diffed): Apple's `lsbom` and ours print the same for a bom made by Apple's `mkbom` (all, `-s`, `-f`, `-d`, `-l`; 705 paths, links, order) and for the `Bom` of a package made by `pkgbuild`; Apple's `lsbom` prints the same for a bom made by our `mkbom` as for Apple's (so Apple's tools read ours, including a tree of several leaves); after Apple's `installer -pkg ... -target /`, our `pkgutil --pkgs=, --pkg-info, --files, --only-dirs, --only-files` print what Apple's `pkgutil` prints; the keys of Apple's receipt plist are the ones ours writes.  Round 2 (35 cases, 0 different): `lsbom -p` with the letters `f F m M u g U G s S t T c l L` and three combinations; `pkgutil --expand` (same tree, same bytes as Apple's), `--payload-files`, `--file-info`; the receipt `.bom` is the package's own `Bom` byte for byte.

## Not done, not verified
* Our `installer` has not been run next to Apple's with the same package for its messages (the macOS runner has no `installd` check for ours); receipts of ours are XML plists, Apple's are binary (both are read).
* `pkgutil`: `--pkg-groups`, `--check-signature`, `--export-plist`, `--unlink`, `--expand-full` are not there.  `mkbom -i` is not there.  `lsbom -p` letters not compared with Apple: `S` prints the plain size (Apple's output was the same for sizes under 1 KB only).  A package with no `Bom` member gets a `.bom` made from the installed files; receipts are XML plists, not binary like Apple's.
* The `Distribution` file's choices and its JavaScript checks are ignored: every component is installed.
* Signatures are not checked.  No rollback of a failed installation.  No graphical Installer.app.
* An installation into `/` of a running pearOS has not been tried (the tests use a folder as the volume; the macOS runner installed Apple's own into `/`).
