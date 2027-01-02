#!/usr/bin/env python3
# SPDX-License-Identifier: BSD-2-Clause
# Copyright (c) 2026 Alexandru Balan
"""signall.py: every Mach-O of a tree signed, and the trust cache of all of them.

  signall.py [-o TRUSTCACHE] ROOT...

Programs, libraries and bundles without a signature get an ad-hoc one (pcodesign.py); a signature that is there stays
(with its entitlements).  The trust cache (Apple's format) holds the cdhash of every signed slice: what is in the system
image is a platform binary, as on a Mac.  Exit 1 if a Mach-O cannot be signed.
"""
import argparse
import os
import struct
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import pcodesign    # noqa: E402
import trustcache   # noqa: E402

LOADABLE = (2, 6, 8)    # MH_EXECUTE, MH_DYLIB, MH_BUNDLE: what exec and dyld map


def unsigned_thin(path):
    """the file is a thin 64-bit Mach-O that is loaded as code and has no signature"""
    try:
        with open(path, 'rb') as f:
            h = f.read(32)
            if len(h) < 32 or h[:4] != b'\xcf\xfa\xed\xfe' or struct.unpack_from('<I', h, 12)[0] not in LOADABLE:
                return False
            ncmds, size = struct.unpack_from('<II', h, 16)
            lc = f.read(size)
    except OSError:
        return False
    o = 0
    for _ in range(ncmds):
        cmd, sz = struct.unpack_from('<II', lc, o)
        if cmd == 0x1d:
            return False
        o += sz
    return True


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('-o', '--output')
    ap.add_argument('roots', nargs='+')
    a = ap.parse_args()
    entries, failed, signed, seen = {}, [], 0, set()
    for f in trustcache.walk(a.roots):
        try:
            st = os.stat(f, follow_symlinks=False)
        except OSError:
            continue
        if (st.st_dev, st.st_ino) in seen:
            continue
        seen.add((st.st_dev, st.st_ino))
        if unsigned_thin(f):
            try:
                if not st.st_mode & 0o200:
                    os.chmod(f, st.st_mode | 0o200)
                pcodesign.sign(f, None, None, None, False)      # in place: owner and mode stay
                os.chmod(f, st.st_mode & 0o7777)
                signed += 1
            except (SystemExit, Exception) as e:
                failed.append('%s: %s' % (f, e))
        for h, t in trustcache.cdhashes(f):
            entries[h] = t
    print('signed %d unsigned Mach-O files' % signed)
    if a.output:
        trustcache.write(a.output, entries)
        print('%s: %d cdhashes' % (a.output, len(entries)))
    for line in failed:
        print('NOT SIGNED: ' + line)
    return 1 if failed else 0


if __name__ == '__main__':
    sys.exit(main())
