#!/usr/bin/env python3
# python3 diag-udif.py   (on a Mac) Finds which field makes Apple's hdiutil reject the UDIF images of ours.
# Takes an image Apple wrote (UDRO, -layout NONE), changes one thing at a time to what ours writes (dmg/upstream/reef-hdiutil/udif.cpp),
# and asks Apple's hdiutil (imageinfo, verify) whether it still accepts it. The first variant that is rejected is the culprit.
import os, plistlib, random, struct, subprocess, sys, tempfile

T = tempfile.mkdtemp()
src = os.path.join(T, 'src'); os.makedirs(src)
open(os.path.join(src, 'a.txt'), 'w').write('hello\n' * 5000)
open(os.path.join(src, 'r.bin'), 'wb').write(os.urandom(200000))
base = os.path.join(T, 'n')
subprocess.run(['hdiutil', 'create', '-quiet', '-fs', 'HFS+', '-layout', 'NONE', '-srcfolder', src, '-volname', 'Diag', '-format', 'UDRO', base], check=True)
d = open(base + '.dmg', 'rb').read()
k = bytearray(d[-512:]); xo, xl = struct.unpack('>QQ', k[216:232]); data = d[:xo]; xml = d[xo:xo + xl]
pl = plistlib.loads(xml)
print('Apple koly', bytes(k).hex().rstrip('0'))
print('Apple xml', xml.decode('latin1'))
blkx = pl['resource-fork']['blkx']
for b in blkx:
    m = b['Data']
    n = struct.unpack('>I', m[200:204])[0]
    print('mish hdr', m[:204].hex())
    for c in range(n):
        print('  chunk', struct.unpack('>IIQQQQ', m[204 + 40 * c:244 + 40 * c]))

def run(name, kmut=None, mmut=None, pmut=None, raw_xml=False):
    kk = bytearray(k); p = plistlib.loads(xml)
    for b in p['resource-fork']['blkx']:
        mm = bytearray(b['Data'])
        if mmut: mmut(mm)
        b['Data'] = bytes(mm)
    if pmut: pmut(p)
    x = xml if raw_xml else plistlib.dumps(p, fmt=plistlib.FMT_XML)
    if kmut: kmut(kk)
    kk[216:232] = struct.pack('>QQ', xo, len(x))
    path = os.path.join(T, name + '.dmg')
    open(path, 'wb').write(data + x + bytes(kk))
    r1 = subprocess.run(['hdiutil', 'imageinfo', path], capture_output=True, text=True)
    r2 = subprocess.run(['hdiutil', 'verify', path], capture_output=True, text=True)
    print('%-14s imageinfo rc=%d verify rc=%d  %s' % (name, r1.returncode, r2.returncode, (r2.stderr or r1.stderr).strip()[:90]))
    return r2.returncode == 0

def seg(kk): kk[56:64] = struct.pack('>II', 1, 1); kk[64:80] = bytes(random.getrandbits(8) for _ in range(16))
def uuid(kk): kk[64:80] = bytes(random.getrandbits(8) for _ in range(16))
def buf(m): m[32:40] = struct.pack('>II', 2056, 0)
def zero2(m):
    n = struct.unpack('>I', m[200:204])[0]
    for c in range(n):
        o = 204 + 40 * c
        if m[o:o + 4] == bytes(4): m[o:o + 4] = struct.pack('>I', 2)
def ids(p):
    for i, b in enumerate(p['resource-fork']['blkx']): b['ID'] = str(i)
def noplst(p): p['resource-fork'].pop('plst', None)
def attr(p):
    for b in p['resource-fork']['blkx']: b['Attributes'] = '0x0050'
def master(kk): kk[352:356] = struct.pack('>I', 2); kk[356:360] = struct.pack('>I', 32)
def var1(kk): kk[488:492] = struct.pack('>I', 1)
run('apple')
run('variant1', kmut=var1, raw_xml=True)
run('rexml', raw_xml=False)
run('seg', kmut=seg, raw_xml=True)
run('uuid', kmut=uuid, raw_xml=True)
run('buf', mmut=buf)
run('zero2', mmut=zero2)
run('ids', pmut=ids)
run('noplst', pmut=noplst)
run('attr', pmut=attr)
def allk(kk): seg(kk)
run('all', kmut=allk, mmut=lambda m: (buf(m), zero2(m)), pmut=lambda p: (ids(p), noplst(p), attr(p)))
