#!/usr/bin/env python3
# SPDX-License-Identifier: BSD-2-Clause
# Copyright (c) 2026 Alexandru Balan
"""pcodesign.py: ad-hoc code signatures with entitlements for Mach-O programs, made without a Mac and without Apple's codesign.

  pcodesign.py [-i IDENTIFIER] [-e ENTITLEMENTS.plist] [-o OUT] PROGRAM...
  pcodesign.py --show PROGRAM...        print what the signature of a program holds (identifier, flags, special slots, entitlements)

darwinator answers csops(CS_OPS_ENTITLEMENTS_BLOB / CS_OPS_DER_ENTITLEMENTS_BLOB / CS_OPS_IDENTITY) from the signature of the program's file, and
the daemons that check a peer (trustd, secd, securityd, containermanagerd ...) ask for those entitlements, so the programs that pearOS builds carry the
signature that macOS's `codesign -s - --entitlements ...` makes: one SuperBlob (magic 0xfade0cc0) at the end of __LINKEDIT, pointed at by LC_CODE_SIGNATURE:
  slot 0        CodeDirectory v0x20400 (SHA-256, 4 KiB pages, ad-hoc flag 0x2, special slots -1 Info.plist, -2 requirements, -5 entitlements, -7 DER entitlements)
  slot 2        the empty internal requirements (0xfade0c01, 12 bytes)
  slot 5        the entitlements, the XML plist as given (0xfade7171)
  slot 7        the entitlements as DER (0xfade7172): [APPLICATION 16] { INTEGER 1, [0] { SEQUENCE { UTF8String key, value } ... sorted by key } }
  slot 0x10000  the empty CMS signature (0xfade0b01, 8 bytes), and room for a real one: the signature is padded to the size Apple's codesign reserves (18000 bytes).
Every layout fact was measured on macOS 26.7.2 (docs development/SECINITD.md, section 'Code signatures'; the open source is libsecurity_codesigning in
Security/upstream/apple-Security) and the output is checked byte for byte against the Mac's own codesign (iso/tests/pcodesign-check.sh).
Python 3 standard library only (plistlib, hashlib, struct).
"""
import argparse, hashlib, plistlib, struct, sys, os

MH_MAGIC_64 = 0xfeedfacf
LC_SEGMENT_64, LC_CODE_SIGNATURE, LC_UUID = 0x19, 0x1d, 0x1b
MH_EXECUTE = 2
PAGE = 4096
CMS_RESERVE = 18000				# SecCodeSigner's default size estimate for the CMS blob (CodeSigner.cpp: state.mCMSSize)
CD_VERSION, CD_VERSION_RUNTIME = 0x20400, 0x20500
CS_ADHOC, CS_RUNTIME = 0x2, 0x10000
EXECSEG_MAIN_BINARY = 0x1
# entitlements that set bits of execSegFlags (measured: get-task-allow 0x10, com.apple.private.skip-library-validation 0x80; the two cdhash ones are xnu's CS_EXECSEG_CAN_LOAD_CDHASH / CAN_EXEC_CDHASH, not measured)
EXECSEG_ENT = {'get-task-allow': 0x10, 'com.apple.private.skip-library-validation': 0x80, 'com.apple.private.amfi.can-load-cdhash': 0x100, 'com.apple.private.amfi.can-execute-cdhash': 0x200}


def align(n, a):
    return (n + a - 1) // a * a


def sha256(b):
    return hashlib.sha256(b).digest()


# ---- DER entitlements (CoreEntitlements) ----

def der_len(n):
    if n < 0x80:
        return bytes([n])
    b = n.to_bytes((n.bit_length() + 7) // 8, 'big')
    return bytes([0x80 | len(b)]) + b


def tlv(tag, body):
    return bytes([tag]) + der_len(len(body)) + body


def der_int(v):
    n = max(1, (v.bit_length() + 8) // 8)
    return tlv(0x02, v.to_bytes(n, 'big', signed=True))


def der_value(v):
    if isinstance(v, bool):
        return tlv(0x01, b'\xff' if v else b'\x00')
    if isinstance(v, int):
        return der_int(v)
    if isinstance(v, str):
        return tlv(0x0c, v.encode('utf-8'))
    if isinstance(v, list):
        return tlv(0x30, b''.join(der_value(x) for x in v))
    if isinstance(v, dict):
        return tlv(0xb0, der_dict(v))
    raise SystemExit('entitlement value of type %s cannot be DER encoded (macOS rejects it too)' % type(v).__name__)


def der_dict(d):
    items = sorted(((k.encode('utf-8'), v) for k, v in d.items()), key=lambda kv: kv[0])
    return b''.join(tlv(0x30, tlv(0x0c, k) + der_value(v)) for k, v in items)


def der_entitlements(d):
    return tlv(0x70, der_int(1) + tlv(0xb0, der_dict(d)))


# ---- Mach-O ----

class Macho:
    def __init__(self, data):
        if len(data) < 32 or struct.unpack_from('<I', data, 0)[0] != MH_MAGIC_64:
            raise SystemExit('not a thin 64-bit little-endian Mach-O (fat files: sign each slice first)')
        self.d = bytearray(data)
        self.cputype, self.cpusub, self.filetype, self.ncmds, self.sizeofcmds = struct.unpack_from('<iiIII', self.d, 4)
        self.cmds = []			# (offset, cmd, size)
        off = 32
        for _ in range(self.ncmds):
            cmd, size = struct.unpack_from('<II', self.d, off)
            self.cmds.append((off, cmd, size))
            off += size

    def find(self, cmd):
        return [c for c in self.cmds if c[1] == cmd]

    def segment(self, name):
        for off, cmd, size in self.find(LC_SEGMENT_64):
            if bytes(self.d[off + 8:off + 24]).rstrip(b'\0') == name.encode():
                return off
        return None

    def section(self, seg, sect):
        off = self.segment(seg)
        if off is None:
            return None
        nsects = struct.unpack_from('<I', self.d, off + 64)[0]
        for i in range(nsects):
            s = off + 72 + i * 80
            if bytes(self.d[s:s + 16]).rstrip(b'\0') == sect.encode():
                addr, size, offset = struct.unpack_from('<QQI', self.d, s + 32)
                return offset, size
        return None

    def uuid(self):
        c = self.find(LC_UUID)
        return bytes(self.d[c[0][0] + 8:c[0][0] + 24]) if c else None

    def first_section_offset(self):
        low = len(self.d)
        for off, cmd, size in self.find(LC_SEGMENT_64):
            nsects = struct.unpack_from('<I', self.d, off + 64)[0]
            for i in range(nsects):
                s = off + 72 + i * 80
                o = struct.unpack_from('<I', self.d, s + 48)[0]
                if o:
                    low = min(low, o)
        return low

    def drop_signature(self):
        """removes an existing LC_CODE_SIGNATURE and its data (it must be the last load command and the data must end the file)"""
        c = self.find(LC_CODE_SIGNATURE)
        if not c:
            return
        off, cmd, size = c[0]
        dataoff, datasize = struct.unpack_from('<II', self.d, off + 8)
        if c[0] is not self.cmds[-1] or dataoff + datasize != len(self.d):
            raise SystemExit('the existing signature is not at the end of the file: cannot replace it')
        end = off + size
        del self.d[dataoff:]
        self.d[off:end] = b'\0' * size
        self.cmds.pop()
        self.ncmds -= 1
        self.sizeofcmds -= size
        struct.pack_into('<II', self.d, 16, self.ncmds, self.sizeofcmds)
        le = self.segment('__LINKEDIT')
        fileoff = struct.unpack_from('<Q', self.d, le + 40)[0]
        struct.pack_into('<Q', self.d, le + 48, len(self.d) - fileoff)

    def add_signature_lc(self, sigoff, sigsize):
        end = 32 + self.sizeofcmds
        if end + 16 > self.first_section_offset() or any(self.d[end:end + 16]):
            raise SystemExit('no room for LC_CODE_SIGNATURE after the load commands (link with -headerpad 0x80)')
        struct.pack_into('<IIII', self.d, end, LC_CODE_SIGNATURE, 16, sigoff, sigsize)
        self.cmds.append((end, LC_CODE_SIGNATURE, 16))
        self.ncmds += 1
        self.sizeofcmds += 16
        struct.pack_into('<II', self.d, 16, self.ncmds, self.sizeofcmds)
        le = self.segment('__LINKEDIT')
        fileoff = struct.unpack_from('<Q', self.d, le + 40)[0]
        filesize = sigoff + sigsize - fileoff
        vmsize = struct.unpack_from('<Q', self.d, le + 32)[0]
        struct.pack_into('<Q', self.d, le + 48, filesize)
        struct.pack_into('<Q', self.d, le + 32, max(vmsize, align(filesize, 16384)))


# ---- the signature ----

def blob(magic, payload=b''):
    return struct.pack('>II', magic, 8 + len(payload)) + payload


def code_directory(ident, hashes, specials, codelimit, execbase, execlimit, execflags, runtime):
    nspecial = len(specials)
    version = CD_VERSION_RUNTIME if runtime else CD_VERSION
    flags = CS_ADHOC | (CS_RUNTIME if runtime else 0)
    hdr = 96 if runtime else 88
    identb = ident.encode('utf-8') + b'\0'
    hash_off = hdr + len(identb) + nspecial * 32
    length = hash_off + len(hashes) * 32
    h = struct.pack('>IIIIIIIIIBBBBIIIIQQQQ', 0xfade0c02, length, version, flags, hash_off, hdr, nspecial, len(hashes), codelimit,
                    32, 2, 0, 12, 0, 0, 0, 0, 0, execbase, execlimit, execflags)
    if runtime:
        h += struct.pack('>II', 0, 0)			# runtime version, pre-encrypt offset
    return h + identb + b''.join(specials) + b''.join(hashes)


def read_entitlements(path):
    raw = open(path, 'rb').read()
    return raw, plistlib.loads(raw)


def sign(path, out, ident, ents_path, runtime):
    m = Macho(open(path, 'rb').read())
    m.drop_signature()
    plist = m.section('__TEXT', '__info_plist')
    plist_bytes = bytes(m.d[plist[0]:plist[0] + plist[1]]) if plist else None
    if ident is None:
        if plist_bytes:
            ident = plistlib.loads(plist_bytes).get('CFBundleIdentifier')
        if ident is None:				# what Apple's codesign does: the file name and 'UUID' + the hex of LC_UUID
            ident = os.path.basename(path) + '-55554944' + (m.uuid() or b'').hex()
    ents_xml = ents = None
    if ents_path:
        ents_xml, ents = read_entitlements(ents_path)
    execflags = EXECSEG_MAIN_BINARY if m.filetype == MH_EXECUTE else 0
    for k, bit in EXECSEG_ENT.items():
        if ents and ents.get(k) is True:
            execflags |= bit
    text = m.segment('__TEXT')
    execbase, execlimit = struct.unpack_from('<QQ', m.d, text + 40)
    reqs = blob(0xfade0c01, b'\0\0\0\0')
    # the superblob
    entries = [(0, None), (2, reqs)]
    if ents_xml is not None:
        entries += [(5, blob(0xfade7171, ents_xml)), (7, blob(0xfade7172, der_entitlements(ents)))]
    entries.append((0x10000, blob(0xfade0b01)))
    sigoff = align(len(m.d), 16)
    # the CodeDirectory depends on the code (LC_CODE_SIGNATURE changes the header and __LINKEDIT), so first fix the sizes with a dummy of the right size
    nspecial = 7 if ents_xml is not None else 2
    hashes_n = (sigoff + PAGE - 1) // PAGE
    cd_len = (96 if runtime else 88) + len(ident.encode('utf-8')) + 1 + (nspecial + hashes_n) * 32
    off = 12 + 8 * len(entries) + cd_len
    cms_off = off + sum(len(b) for s, b in entries[1:-1])
    sigsize = align(cms_off + 8 + CMS_RESERVE, 16)
    m.d.extend(b'\0' * (sigoff - len(m.d)))
    m.add_signature_lc(sigoff, sigsize)
    code = bytes(m.d[:sigoff])
    hashes = [sha256(code[i:i + PAGE]) for i in range(0, sigoff, PAGE)]
    specials = [b'\0' * 32] * nspecial
    def slot(n, data):
        specials[nspecial - n] = sha256(data) if data is not None else b'\0' * 32
    slot(1, plist_bytes)
    slot(2, reqs)
    if ents_xml is not None:
        slot(5, entries[2][1])
        slot(7, entries[3][1])
    cd = code_directory(ident, hashes, specials, sigoff, execbase, execlimit, execflags, runtime)
    assert len(cd) == cd_len, (len(cd), cd_len)
    entries[0] = (0, cd)
    body = b''
    offsets = []
    pos = 12 + 8 * len(entries)
    for s, b in entries:
        offsets.append(pos)
        pos += len(b)
        body += b
    sb = struct.pack('>III', 0xfade0cc0, pos, len(entries)) + b''.join(struct.pack('>II', s, o) for (s, b), o in zip(entries, offsets)) + body
    assert offsets[-1] == cms_off
    m.d.extend(sb + b'\0' * (sigsize - len(sb)))
    open(out or path, 'wb').write(bytes(m.d))
    return ident


def show(path):
    d = open(path, 'rb').read()
    m = Macho(d)
    c = m.find(LC_CODE_SIGNATURE)
    if not c:
        print('%s: not signed' % path)
        return
    dataoff, datasize = struct.unpack_from('<II', d, c[0][0] + 8)
    sb = d[dataoff:dataoff + datasize]
    magic, length, count = struct.unpack_from('>III', sb, 0)
    print('%s: SuperBlob %#x, %d bytes (reserved %d), %d blobs' % (path, magic, length, datasize, count))
    for i in range(count):
        t, bo = struct.unpack_from('>II', sb, 12 + i * 8)
        bm, bl = struct.unpack_from('>II', sb, bo)
        print('  slot %#x: magic %#x, %d bytes' % (t, bm, bl))
        if bm == 0xfade0c02:
            f = struct.unpack_from('>IIIIIIIIIBBBBIIIIQQQQ', sb, bo)
            print('    version %#x flags %#x identifier %s hashes %d+%d codeLimit %d execSeg %d/%d flags %#x' % (
                f[2], f[3], sb[bo + f[5]:sb.index(b'\0', bo + f[5])].decode(), f[7], f[6], f[8], f[18], f[19], f[20]))
        if bm == 0xfade7171:
            print('    ' + sb[bo + 8:bo + bl].decode('utf-8', 'replace').replace('\n', ' ')[:300])


def main():
    ap = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    ap.add_argument('programs', nargs='+')
    ap.add_argument('-i', '--identifier')
    ap.add_argument('-e', '--entitlements')
    ap.add_argument('--runtime', action='store_true', help='NOT SUPPORTED yet: the hardened runtime (version 0x20500) is not byte identical with codesign -o runtime')
    ap.add_argument('-o', '--output')
    ap.add_argument('--show', action='store_true')
    a = ap.parse_args()
    if a.runtime:
        raise SystemExit('--runtime is not supported yet (not byte identical with the Mac; see SECINITD.md)')
    for p in a.programs:
        if a.show:
            show(p)
        else:
            print('%s: signed as %s' % (a.output or p, sign(p, a.output, a.identifier, a.entitlements, a.runtime)))


if __name__ == '__main__':
    main()
