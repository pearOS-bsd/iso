#!/usr/bin/env python3
# BSD-2-Clause.  The feature flags of the image: our own files, written from a table of observed facts.
#
#   featureflags.py dump SRC DATADIR   read a /System/Library/FeatureFlags tree (taken from a Mac you own, macdeps/feature-flags.sh)
#                                      and write DATADIR/flags.tsv and DATADIR/sources.tsv (the facts: names and states)
#   featureflags.py gen DATADIR DEST   write the property list files of DEST (= $ROOT/System/Library/FeatureFlags) from flags.tsv
#   featureflags.py verify DATADIR SRC compare what gen would write with the tree SRC, value by value (not byte by byte)
#
# What os_feature_enabled() and the Mac's feature flag library read (observed with ktrace on the lab VM, docs/development/CACHE-FREE.md):
# Global.plist and GlobalDisclosures.plist, Domain/<domain>.plist and Unified/Domain/<domain>.plist under /System/Library/FeatureFlags.
# A flag is <domain>/<flag>/<Enabled: bool | DevelopmentPhase: string>; the tables hold every leaf of every file, so a file with no flag is a row of type dict.
# flags.tsv columns: file, path (keys joined by "/"), type (bool|str|dict), value.  The Apple files themselves are never stored.
import os, sys, hashlib, plistlib

HEAD = ("# Feature flags of macOS 26.7.2 (25G332), observed values: file<TAB>path<TAB>type<TAB>value.\n"
        "# Written by tools/featureflags.py dump.  Names and states are facts; Apple's files are not stored.  Evidence per file: sources.tsv.\n")
SHEAD = ("# sha256 and size of the Apple file each group of rows was observed in (macOS 26.7.2, 25G332): file<TAB>sha256<TAB>bytes<TAB>rows\n")


def leaves(o, path, out):
    if isinstance(o, dict):
        if not o:
            out.append((path, "dict", ""))
        for k, v in o.items():
            if any(c in k for c in "/\t\n"):
                raise SystemExit("key not representable: %r" % k)
            leaves(v, path + [k], out)
    elif isinstance(o, bool):
        out.append((path, "bool", "true" if o else "false"))
    elif isinstance(o, str):
        if any(c in o for c in "\t\n"):
            raise SystemExit("value not representable: %r" % o)
        out.append((path, "str", o))
    else:
        raise SystemExit("unsupported value %r at %s" % (o, "/".join(path)))


def tree_files(src):
    for d, _, fs in os.walk(src):
        for f in sorted(fs):
            if f.endswith(".plist"):
                p = os.path.join(d, f)
                yield os.path.relpath(p, src), p


def set_leaf(root, path, typ, val):
    d = root
    for k in path[:-1]:
        d = d.setdefault(k, {})
    if typ == "dict":
        d.setdefault(path[-1], {})
    elif typ == "bool":
        d[path[-1]] = (val == "true")
    else:
        d[path[-1]] = val


def read_table(datadir):
    files = {}
    with open(os.path.join(datadir, "flags.tsv")) as fh:
        for line in fh:
            if line.startswith("#") or not line.strip("\n"):
                continue
            f, p, t, v = line.rstrip("\n").split("\t")
            files.setdefault(f, {})
            if p == "":
                if t != "dict":
                    raise SystemExit("row without a path must be an empty dict: " + line)
            else:
                set_leaf(files[f], p.split("/"), t, v)
    return files


def cmd_dump(src, datadir):
    rows, srows = [], []
    for rel, p in sorted(tree_files(src)):
        raw = open(p, "rb").read()
        out = []
        leaves(plistlib.loads(raw), [], out)
        for path, t, v in out:
            rows.append("%s\t%s\t%s\t%s\n" % (rel, "/".join(path), t, v))
        srows.append("%s\t%s\t%d\t%d\n" % (rel, hashlib.sha256(raw).hexdigest(), len(raw), len(out)))
    os.makedirs(datadir, exist_ok=True)
    open(os.path.join(datadir, "flags.tsv"), "w").write(HEAD + "".join(rows))
    open(os.path.join(datadir, "sources.tsv"), "w").write(SHEAD + "".join(srows))
    print("%d files, %d rows" % (len(srows), len(rows)))


def cmd_gen(datadir, dest):
    files = read_table(datadir)
    for rel, tree in files.items():
        p = os.path.join(dest, rel)
        os.makedirs(os.path.dirname(p), exist_ok=True)
        with open(p, "wb") as fh:
            plistlib.dump(tree, fh, fmt=plistlib.FMT_XML, sort_keys=False)
        os.chmod(p, 0o644)
    print("%d files written to %s" % (len(files), dest))


def cmd_verify(datadir, src):
    files = read_table(datadir)
    seen = {}
    for rel, p in tree_files(src):
        seen[rel] = plistlib.loads(open(p, "rb").read())
    bad = 0
    for rel in sorted(set(files) | set(seen)):
        if rel not in files:
            print("only in the Mac tree:", rel); bad += 1
        elif rel not in seen:
            print("only in our table:", rel); bad += 1
        elif files[rel] != seen[rel]:
            print("differs:", rel); bad += 1
    print("%d files compared, %d differ" % (len(set(files) | set(seen)), bad))
    return 1 if bad else 0


if __name__ == "__main__":
    a = sys.argv[1:]
    if len(a) == 3 and a[0] == "dump":
        cmd_dump(a[1], a[2])
    elif len(a) == 3 and a[0] == "gen":
        cmd_gen(a[1], a[2])
    elif len(a) == 3 and a[0] == "verify":
        sys.exit(cmd_verify(a[1], a[2]))
    else:
        sys.exit(__doc__)
