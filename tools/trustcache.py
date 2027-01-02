#!/usr/bin/env python3
"""trustcache.py: a trust cache (Apple's format, version 1) of the signed Mach-O files under the given paths.

  trustcache.py -o OUT PATH...     write the cdhashes of every signed slice (files and directories, links not followed)
  trustcache.py --list FILE        print the entries of a trust cache

The kernel (darwinator) takes the programs whose cdhash is in it as platform binaries: they may claim restricted
entitlements.  pearOS' image puts what it builds and signs (and the Apple programs fetched from the user's Mac) in it.
"""
import argparse
import hashlib
import os
import struct
import sys
import uuid

HASHES = {1: (hashlib.sha1, 1), 3: (hashlib.sha256, 2), 2: (hashlib.sha256, 3), 4: (hashlib.sha384, 4)}   # type: (function, rank)


def cdhashes(path):
    """[(cdhash, hash type)] of the signed slices of a file; [] for anything else."""
    try:
        with open(path, 'rb') as f:
            head = f.read(4096)
            if head[:4] == b'\xca\xfe\xba\xbe' and len(head) >= 8 and struct.unpack_from('>I', head, 4)[0] <= 8:
                bases = [struct.unpack_from('>I', head, 16 + i * 20)[0] for i in range(struct.unpack_from('>I', head, 4)[0])]
            elif head[:4] == b'\xcf\xfa\xed\xfe':
                bases = [0]
            else:
                return []
            out = []
            for base in bases:
                f.seek(base)
                h = f.read(32)
                if h[:4] != b'\xcf\xfa\xed\xfe':
                    continue
                ncmds, size = struct.unpack_from('<II', h, 16)
                lc = f.read(size)
                o = 0
                for _ in range(ncmds):
                    cmd, sz = struct.unpack_from('<II', lc, o)
                    if cmd == 0x1d:
                        off, n = struct.unpack_from('<II', lc, o + 8)
                        f.seek(base + off)
                        best = best_directory(f.read(n))
                        if best:
                            out.append(best)
                        break
                    o += sz
            return out
    except (OSError, struct.error, IndexError):
        return []


def best_directory(sig):
    magic, _, count = struct.unpack_from('>III', sig, 0)
    if magic != 0xfade0cc0:
        return None
    best, rank = None, 0
    for i in range(count):
        slot, off = struct.unpack_from('>II', sig, 12 + i * 8)
        if slot != 0 and not 0x1000 <= slot < 0x1005:
            continue
        magic, length = struct.unpack_from('>II', sig, off)
        htype = sig[off + 37]
        if magic == 0xfade0c02 and htype in HASHES and HASHES[htype][1] > rank:
            rank = HASHES[htype][1]
            best = (HASHES[htype][0](sig[off:off + length]).digest()[:20], htype)
    return best


def walk(paths):
    for p in paths:
        if os.path.isdir(p) and not os.path.islink(p):
            for d, _, files in os.walk(p):
                for n in files:
                    f = os.path.join(d, n)
                    if os.path.isfile(f) and not os.path.islink(f):
                        yield f
        else:
            yield p


def write(path, entries):
    """entries: {cdhash: hash type}"""
    blob = struct.pack('<I', 1) + uuid.uuid4().bytes + struct.pack('<I', len(entries))
    blob += b''.join(h + bytes((entries[h], 0)) for h in sorted(entries))
    with open(path, 'wb') as f:
        f.write(blob)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('-o', '--output')
    ap.add_argument('--list', action='store_true')
    ap.add_argument('paths', nargs='+')
    a = ap.parse_args()
    if a.list:
        d = open(a.paths[0], 'rb').read()
        version, n = struct.unpack_from('<I', d, 0)[0], struct.unpack_from('<I', d, 20)[0]
        print('version %d, %d entries' % (version, n))
        for i in range(n):
            e = d[24 + i * 22:46 + i * 22]
            print(e[:20].hex(), e[20], e[21])
        return 0
    if not a.output:
        ap.error('-o is needed')
    entries = {}
    for f in walk(a.paths):
        for h, t in cdhashes(f):
            entries[h] = t
    write(a.output, entries)
    print('%s: %d cdhashes' % (a.output, len(entries)))
    return 0


if __name__ == '__main__':
    sys.exit(main())
