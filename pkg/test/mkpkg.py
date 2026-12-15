#!/usr/bin/env python3
"""Makes installer packages for pkg/test.sh: mkpkg.py OUTDIR.  The writers of xar, cpio (odc, newc) and pbzx are those of pearOS-bsd/reef-src tests/package.py
(BSD-3-Clause, Copyright 2026 Reion Wong, see ../upstream/reef-install-package/LICENSE)."""
import gzip, lzma, os, stat, struct, sys, zlib
from xml.sax.saxutils import escape, quoteattr

def odc(entries, trailer=True):
    out = b''
    for n, (name, mode, data, kw) in enumerate(entries + ([('TRAILER!!!', 0, b'', {})] if trailer else [])):
        b = name.encode('utf-8', 'surrogateescape') + b'\0'
        out += b'070707%06o%06o%06o%06o%06o%06o%06o%011o%06o%011o' % (1, kw.get('inode', n + 1) & 0o777777, mode, 0, 0, kw.get('links', 1), 0,
            kw.get('time', 1600000000 + n), len(b), kw.get('size', len(data)))
        out += b + data
    return out

def newc(entries, trailer=True, magic=b'070701'):
    out = b''
    pad = lambda: b'\0' * (-len(out) % 4)
    for n, (name, mode, data, kw) in enumerate(entries + ([('TRAILER!!!', 0, b'', {})] if trailer else [])):
        b = name.encode('utf-8', 'surrogateescape') + b'\0'
        out += magic + b''.join(b'%08x' % v for v in (kw.get('inode', n + 1), mode, 0, 0, kw.get('links', 1), kw.get('time', 1600000000 + n),
            kw.get('size', len(data)), 0, 0, 0, 0, len(b), 0))
        out += b; out += pad(); out += data; out += pad()
    return out

def pbzx(data, chunk=1 << 16, raw=False):
    out = b'pbzx' + struct.pack('>Q', chunk)
    for i in range(0, max(len(data), 1), chunk):
        part = data[i:i + chunk]
        packed = part if raw else lzma.compress(part, check=lzma.CHECK_CRC32)
        out += struct.pack('>QQ', len(part), len(packed)) + packed
    return out

def xar(files, broken=None):
    heap = b''; xml = ''; n = 0
    def add(tree):
        nonlocal heap, xml, n
        for name, value in tree.items():
            n += 1
            xml += '<file id="%d"><name>%s</name>' % (n, escape(name))
            if isinstance(value, dict):
                xml += '<type>directory</type>'; add(value)
            else:
                data, encoding = value if isinstance(value, tuple) else (value, None)
                packed = zlib.compress(data) if encoding == 'application/x-gzip' else data
                xml += '<type>file</type><data><offset>%d</offset><size>%d</size><length>%d</length>' % (len(heap), len(data), len(packed))
                xml += '<encoding style=%s/>' % quoteattr(encoding) if encoding else ''
                xml += '</data>'; heap += packed
            xml += '</file>'
    add(files)
    toc = ('<?xml version="1.0" encoding="UTF-8"?><xar><toc>%s</toc></xar>' % xml).encode()
    if broken == 'xml': toc = toc[:-20]
    if broken == 'notoc': toc = b'<xar/>'
    packed = zlib.compress(toc)
    size = len(toc) + (7 if broken == 'size' else 0)
    if broken == 'zlib': packed = packed[:-4] + b'abcd'
    header = struct.pack('>4sHHQQI', b'xar!' if broken != 'magic' else b'xarx', 28 if broken != 'header' else 20, 1, len(packed), size, 0)
    out = header + packed + heap
    return out[:len(out) - 40] if broken == 'short' else out

def info(location='/', scripts='', identifier='org.example', version='1.2'):
    return ('<pkg-info identifier=%s version=%s%s>%s</pkg-info>' % (quoteattr(identifier), quoteattr(version),
        ' install-location=%s' % quoteattr(location) if location is not None else '', scripts)).encode()

F, D, L, X = stat.S_IFREG, stat.S_IFDIR, stat.S_IFLNK, stat.S_IFREG | 0o755

def info(identifier, location='/', scripts=''):
    return ('<pkg-info identifier="%s" version="1.2" install-location="%s">%s</pkg-info>' % (identifier, location, scripts)).encode()

def script(text):
    return ('#!/bin/sh\n' + text + '\n').encode()

def write(name, files):
    open(os.path.join(sys.argv[1], name), 'wb').write(xar(files))

app = [('.', D | 0o755, b'', {}), ('./Applications', D | 0o755, b'', {}), ('./Applications/A.app', D | 0o755, b'', {}),
       ('./Applications/A.app/run', X, b'binary', {}), ('./Applications/A.app/link', L | 0o755, b'run', {})]
tool = [('.', D | 0o755, b'', {}), ('./bin', D | 0o755, b'', {}), ('./bin/tool', X, b'tool 2', {}), ('./etc', D | 0o755, b'', {}), ('./etc/conf', F | 0o600, b'x=1', {})]
# two components: files outside Applications, scripts, every packing of a payload
scripts = [('./preinstall', X, script('echo "pre $2 $3" > "$3/pre.log"'), {}), ('./postinstall', X, script('cat "$2/bin/tool" > "$3/post.log"'), {})]
write('good.pkg', {'Distribution': b'<installer-gui-script><title>Good</title></installer-gui-script>',
    'app.pkg': {'PackageInfo': info('org.example.app'), 'Payload': pbzx(odc(app))},
    'tool.pkg': {'PackageInfo': info('org.example.tool', '/usr/local'), 'Payload': gzip.compress(newc(tool)), 'Scripts': gzip.compress(odc(scripts))}})
write('fails.pkg', {'PackageInfo': info('org.example.fails'), 'Payload': odc(app), 'Scripts': gzip.compress(odc([('./preinstall', X, script('exit 1'), {})]))})
write('protected.pkg', {'PackageInfo': info('org.example.sip'), 'Payload': odc([('./usr', D | 0o755, b'', {}), ('./usr/bin', D | 0o755, b'', {}), ('./usr/bin/true', X, b'no', {})])})
write('hostile.pkg', {'PackageInfo': info('org.example.hostile'), 'Payload': odc([('../escape', X, b'no', {}), ('./a/../../escape2', X, b'no', {}),
    ('./out', L | 0o755, b'..', {}), ('./out/escape3', X, b'no', {}), ('./fine', F | 0o644, b'yes', {})])})
