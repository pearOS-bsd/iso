#!/usr/bin/env python3
"""Every entitlements/*.plist parses and encodes as DER with tools/pcodesign.py (what macOS's AMFI accepts: bool, int, string, array, dict)."""
import glob, importlib.util, plistlib, sys
spec = importlib.util.spec_from_file_location('pcodesign', 'tools/pcodesign.py')
m = importlib.util.module_from_spec(spec)
spec.loader.exec_module(m)
n = 0
for f in sorted(glob.glob('entitlements/*.plist')):
    m.der_entitlements(plistlib.load(open(f, 'rb')))
    n += 1
print('%d entitlements files encode as DER' % n)
sys.exit(0 if n else 1)
