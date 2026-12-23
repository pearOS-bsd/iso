# Feature flags of the image

`/System/Library/FeatureFlags` is written by `build.sh` from `flags.tsv` (`tools/featureflags.py gen`).
It does not come from a Mac any more.

* `flags.tsv`: one row per value of every file: file, path (keys joined by `/`), type, value.
  The names of the flags and their states (`Enabled`, `DevelopmentPhase`) are facts observed on macOS 26.7.2 (25G332);
  the table is our own file (BSD-2-Clause) and Apple's property lists are not stored here.
* `sources.tsv`: which Apple file each group of rows was observed in (SHA-256, size, number of rows).
* 507 files: `Global.plist`, `GlobalDisclosures.plist`, 500 `Domain/*.plist`, 5 `Unified/Domain/*.plist`.
  A real Mac has exactly these files and no others in `/System/Library/FeatureFlags`.
* Refresh for a new macOS: `sh macdeps/feature-flags.sh DEST` on a machine with your own Mac, then
  `python3 tools/featureflags.py dump DEST/System/Library/FeatureFlags data/featureflags`.
* Check against a Mac tree: `python3 tools/featureflags.py verify data/featureflags <tree>` compares value by value.
* Build switch: `FEATUREFLAGS=own` (default) or `FEATUREFLAGS=mac` (the old way: the cache disk gives the files).
  At boot `wsbsd_featureflags` in rc.conf: `AUTO`/`own` keep the image's files, `mac` lays the cache disk's over them.

Evidence and the list of programs that read these files: `docs/development/CACHE-FREE.md`.
