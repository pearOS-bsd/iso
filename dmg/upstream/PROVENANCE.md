# Upstream code of iso/dmg

Taken unchanged; changes, if ever needed, are made in copies outside `upstream/`.

| directory | from | version | licence | used by |
|---|---|---|---|---|
| `lzfse/` | https://github.com/lzfse/lzfse (through pearOS-bsd/reef-src `upstream/lzfse`) | commit `e634ca5`, `src/` without `lzfse_main.c` | BSD-3-Clause, Copyright (c) 2015-2016 Apple Inc., `lzfse/LICENSE` | `dmgtool` (LZFSE chunks), `hdiutil` (ULFO) |
| `reef-hdiutil/` | pearOS-bsd/reef-src `src/hdiutil` | commit `68133acb26b2e57b21c1d0ec68a82c64e6a18f82` | BSD-3-Clause, Copyright 2026 Reion Wong, `reef-hdiutil/LICENSE` | `hdiutil` (create, convert, verify, makehybrid) |
