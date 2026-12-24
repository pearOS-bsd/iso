#!/usr/bin/env python3
"""The macOS file layout on a FreeBSD root, real files only.

  macfs.py skeleton  ROOT MANIFEST   create every directory of the reference Mac (modes included) and a minimal Info.plist in every framework / application bundle that has a Resources or Contents directory
  macfs.py install   ROOT MANIFEST COMPONENTS   put what we built where the Mac has it (frameworks: Versions/<letter>/<Name>; applications; tools), then turn every symlink entry of the manifest into a real copy
  macfs.py desymlink ROOT   replace every symlink below ROOT (FreeBSD base has some) by a copy of its target; dangling ones are removed
  macfs.py private   ROOT            the Mac's /etc, /var, /tmp: move what is in them into /private/{etc,var,tmp} and leave links (run after the last desymlink)
  macfs.py verify    ROOT MANIFEST   exit 1 if there is a symlink, or a directory of the manifest is missing; prints the coverage

Only names, types and modes come from the Mac (iso/manifest, made by tools/mac-manifest.sh); the contents are ours."""
import functools, json, os, shutil, stat, sys

def read(manifest, name):
    out = []
    with open(os.path.join(manifest, name), errors="replace") as f:
        for line in f:
            if line.startswith("#") or not line.strip(): continue
            t, mode, rest = line.rstrip("\n").split(" ", 2)
            target = None
            if t == "l" and " -> " in rest: rest, target = rest.split(" -> ", 1)
            out.append((t, int(mode, 8), rest, target))
    return out

TREE_FILES = ["layout.txt", "system.txt", "frameworks.txt", "privateframeworks.txt", "coreservices.txt", "system-applications.txt", "usr-lib.txt"]

@functools.lru_cache(maxsize=None)
def all_entries(manifest):
    seen, res = set(), []
    for n in TREE_FILES:
        for e in read(manifest, n):
            if e[2] in seen: continue
            seen.add(e[2]); res.append(e)
    return tuple(res)

def dest(root, p): return os.path.join(root, p.lstrip("/"))

def skeleton(root, manifest):
    n = 0
    for t, mode, path, target in all_entries(manifest):
        if t == "d" and path != "/":
            d = dest(root, path); os.makedirs(d, exist_ok=True)
            try: os.chmod(d, mode or 0o755)
            except OSError: pass
            n += 1
    # an Info.plist in every bundle that the manifest lists as a framework / app directory
    entries = all_entries(manifest); vmap = {}
    for tt, _, p, _ in entries:
        if tt == "d" and os.path.basename(os.path.dirname(p)) == "Versions": vmap.setdefault(os.path.dirname(os.path.dirname(p)), []).append(os.path.basename(p))
    for t, mode, path, target in entries:
        if t != "d": continue
        for ext, sub in ((".framework", "Versions"), (".app", "Contents")):
            if path.endswith(ext):
                base = os.path.basename(path)[:-len(ext)]
                if ext == ".framework":
                    vers = vmap.get(path, [])
                    for v in vers:
                        rd = dest(root, path + "/Versions/" + v + "/Resources"); os.makedirs(rd, exist_ok=True)
                        write_plist(os.path.join(rd, "Info.plist"), base, "FMWK", v)
                else:
                    cd = dest(root, path + "/Contents"); os.makedirs(cd, exist_ok=True)
                    write_plist(os.path.join(cd, "Info.plist"), base, "APPL", "1.0")
    print("skeleton: %d directories" % n)

def write_plist(path, name, kind, version):
    if os.path.exists(path): return
    ident = "com.apple." + name.replace(" ", "")
    # the bundles whose program components.json puts in: they need to name it (the Mac's bundle executable is the bundle name without spaces) and their icon
    extra = ""
    if kind == "APPL" and name in ("KeyboardSetupAssistant",): extra = '\t<key>CFBundleExecutable</key>\n\t<string>%s</string>\n\t<key>CFBundleIconFile</key>\n\t<string>%s</string>\n' % (name, name)
    with open(path, "w") as f:
        f.write('<?xml version="1.0" encoding="UTF-8"?>\n<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">\n<plist version="1.0">\n<dict>\n'
                '\t<key>CFBundleIdentifier</key>\n\t<string>%s</string>\n\t<key>CFBundleName</key>\n\t<string>%s</string>\n\t<key>CFBundlePackageType</key>\n\t<string>%s</string>\n'
                '%s\t<key>CFBundleVersion</key>\n\t<string>%s</string>\n</dict>\n</plist>\n' % (ident, name, kind, extra, version))

def copy_real(src, dst):
    if os.path.isdir(src) and not os.path.islink(src):
        shutil.copytree(src, dst, symlinks=False, dirs_exist_ok=True)
    else:
        os.makedirs(os.path.dirname(dst), exist_ok=True); shutil.copy2(src, dst)

def install(root, manifest, comp_file):
    comp = json.load(open(comp_file)); entries = all_entries(manifest); placed = 0
    def fw_dirs(kind, name):
        base = "/System/Library/%s/%s.framework" % (kind, name)
        vers = sorted(os.path.basename(p) for t, _, p, _ in entries if t == "d" and os.path.dirname(p) == base + "/Versions")
        return base, vers
    for kind, key in (("Frameworks", "frameworks"), ("PrivateFrameworks", "privateframeworks")):
        for name, spec in comp.get(key, {}).items():
            base, vers = fw_dirs(kind, name)
            if not vers: print("no such framework on the Mac: %s" % base); continue
            v = vers[-1]
            for src in spec.get("binary", []) if isinstance(spec.get("binary"), list) else [spec.get("binary")]:
                if src and os.path.exists(os.path.join(root, src.lstrip("/"))):
                    copy_real(os.path.join(root, src.lstrip("/")), dest(root, "%s/Versions/%s/%s" % (base, v, name))); placed += 1; break
            for rsrc, rdst in spec.get("resources", {}).items():
                s = os.path.join(root, rsrc.lstrip("/"))
                if os.path.exists(s): copy_real(s, dest(root, "%s/Versions/%s/Resources/%s" % (base, v, rdst))); placed += 1
    for dst, src in comp.get("files", {}).items():            # arbitrary placements: destination path on the Mac layout <- path in the staging root
        s = os.path.join(root, src.lstrip("/"))
        if os.path.exists(s): copy_real(s, dest(root, dst)); placed += 1
        else: print("missing component source %s" % src)
    for dst, src in comp.get("trees", {}).items():            # whole directories (an application bundle): every file below src is placed below dst
        s = os.path.join(root, src.lstrip("/"))
        if not os.path.isdir(s): print("missing component tree %s" % src); continue
        for dp, dn, fn in os.walk(s):
            for f in fn:
                rel = os.path.relpath(os.path.join(dp, f), s); copy_real(os.path.join(dp, f), dest(root, dst.rstrip("/") + "/" + rel)); placed += 1
    # symlink entries of the manifest become real copies; a link whose target is itself a link (AppKit -> Versions/Current/AppKit, Current -> C) waits until that one exists
    links = [e for e in entries if e[0] == "l"]
    for _ in range(6):
        left = []
        for t, mode, path, target in links:
            d = dest(root, path)
            src = os.path.normpath(os.path.join(os.path.dirname(d), target)) if not target.startswith("/") else dest(root, target)
            if os.path.lexists(d) and not (os.path.isdir(d) and os.path.isdir(src) and not os.path.islink(d)): continue
            if not os.path.exists(src): left.append((t, mode, path, target)); continue
            copy_real(src, d); placed += 1
        if len(left) == len(links) or not left: break
        links = left
    print("install: %d placements" % placed)

def desymlink(root):
    n = 0
    for _ in range(8):                                            # a link may point at a link: repeat until none is left
        links = []
        for dp, dn, fn in os.walk(root):
            for x in dn + fn:
                p = os.path.join(dp, x)
                if os.path.islink(p): links.append(p)
        if not links: break
        for p in links:
            t = os.readlink(p)
            src = os.path.join(root, t.lstrip("/")) if t.startswith("/") else os.path.normpath(os.path.join(os.path.dirname(p), t))
            os.unlink(p)
            if os.path.exists(src) and not os.path.islink(src):
                copy_real(src, p); n += 1
    print("desymlink: %d links replaced by copies" % n)

def unflag(path):    # FreeBSD: /var/empty is schg, which forbids renaming it
    if hasattr(os, "chflags") and os.lstat(path).st_flags: os.chflags(path, 0, follow_symlinks=False)

def merge(src, dst):
    """Move everything of src into dst; where both have a name, src wins (it is the one the system has been using).  Renames keep owners, modes and hard links."""
    for n in os.listdir(src):
        a, b = os.path.join(src, n), os.path.join(dst, n)
        flags = getattr(os.lstat(a), "st_flags", 0); unflag(a)
        real_dir = lambda p: os.path.isdir(p) and not os.path.islink(p)
        if real_dir(a) and real_dir(b):
            unflag(b); merge(a, b); copy_attrs(a, b); os.rmdir(a)
        else:
            if real_dir(b): shutil.rmtree(b)
            elif os.path.lexists(b): unflag(b); os.unlink(b)
            os.rename(a, b)
        if flags: os.chflags(b, flags, follow_symlinks=False)

def copy_attrs(a, b):
    st = os.lstat(a)
    try: os.chown(b, st.st_uid, st.st_gid)
    except PermissionError: pass
    os.chmod(b, stat.S_IMODE(st.st_mode))

PRIVATE = ("etc", "var", "tmp")

def private(root):
    for n in PRIVATE:
        src, dst = os.path.join(root, n), os.path.join(root, "private", n)
        if os.path.islink(src): continue
        os.makedirs(dst, exist_ok=True)
        if os.path.isdir(src):
            unflag(src); unflag(dst); merge(src, dst); copy_attrs(src, dst); os.rmdir(src)
        os.symlink("private/" + n, src)
    print("private: /etc /var /tmp are links into /private")

def verify(root, manifest, replaced=None):
    bad = 0
    links = []
    for dp, dn, fn in os.walk(root):
        for x in dn + fn:
            q = os.path.join(dp, x)[len(root):]
            # build.sh makes these links on purpose (the time zone, the resolver, the short names of the cache's libraries)
            if os.path.islink(os.path.join(dp, x)) and not (q.startswith("/usr/local/lib/pear-cache-libs/") or q.replace("/private", "", 1) in ("/etc/localtime", "/etc/resolv.conf") or q.startswith("/usr/bin/md") or q.lstrip("/") in PRIVATE): links.append(q)
    if links:
        print("SYMLINKS (%d), for example:" % len(links)); [print("  " + l) for l in links[:15]]; bad = 1
    dirs = [(p) for t, _, p, _ in all_entries(manifest) if t == "d"]
    # a bundle of the Mac that one of ours replaces under another name (usr/share/pearos/apps-replaced.txt) is not missing
    try:
        with open(dest(root, "/usr/share/pearos/apps-replaced.txt")) as f: gone = tuple("/System/Applications/" + l.strip() for l in f if l.strip())
    except FileNotFoundError: gone = ()
    if replaced and os.path.isfile(replaced):
        with open(replaced) as f: gone += tuple(l.strip() for l in f if l.strip())
    def inside_app(p):    # a directory of an application that is there: our program in its place need not have it (wsbsd_macdeps adds the Mac's at boot)
        i = p.find(".app/")
        return i >= 0 and os.path.isdir(dest(root, p[:i + 4]))
    missing = [p for p in dirs if not os.path.isdir(dest(root, p)) and not (p in gone or p.startswith(tuple(g + "/" for g in gone)) or inside_app(p))]
    incomplete = []
    for dp, dn, fn in os.walk(root):
        if dp.endswith(".framework") and os.path.isdir(os.path.join(dp, "Versions", "Current", "Resources")) and os.path.isdir(os.path.join(dp, "Resources")):
            a = set(os.listdir(os.path.join(dp, "Resources"))); b = set(os.listdir(os.path.join(dp, "Versions", "Current", "Resources")))
            if b - a: incomplete.append("%s: %d files of Versions/Current/Resources missing in Resources (e.g. %s)" % (dp[len(root):], len(b - a), sorted(b - a)[0]))
    if incomplete: print("INCOMPLETE framework Resources (CoreUI looks up Assets.car there, the symlinks of the Mac became copies):"); [print("  " + x) for x in incomplete[:15]]; bad = 1
    print("directories of the Mac manifest: %d, present: %d" % (len(dirs), len(dirs) - len(missing)))
    if missing: print("MISSING directories, for example:"); [print("  " + m) for m in missing[:15]]; bad = 1
    files = [(p) for t, _, p, _ in all_entries(manifest) if t in ("f", "l") and "/Versions/" not in p.replace("/Versions/Current", "") or False]
    fw = [p for t, _, p, _ in all_entries(manifest) if t == "d" and p.startswith("/System/Library/Frameworks/") and p.endswith(".framework")]
    have = [p for p in fw if os.path.exists(os.path.join(dest(root, p), "Versions"))]
    withbin = 0
    for p in fw:
        nm = os.path.basename(p)[:-10]
        if os.path.isfile(os.path.join(dest(root, p), nm)) or any(os.path.isfile(os.path.join(dest(root, p), "Versions", v, nm)) for v in (os.listdir(os.path.join(dest(root, p), "Versions")) if os.path.isdir(os.path.join(dest(root, p), "Versions")) else [])): withbin += 1
    print("frameworks on the Mac: %d, present: %d, with their own library: %d" % (len(fw), len(have), withbin))
    return bad

if __name__ == "__main__":
    c = sys.argv[1] if len(sys.argv) > 1 else ""
    if c == "skeleton": skeleton(sys.argv[2], sys.argv[3])
    elif c == "install": install(sys.argv[2], sys.argv[3], sys.argv[4])
    elif c == "desymlink": desymlink(sys.argv[2])
    elif c == "private": private(sys.argv[2])
    elif c == "verify": sys.exit(verify(sys.argv[2], sys.argv[3], *sys.argv[4:5]))
    else: print(__doc__); sys.exit(2)
