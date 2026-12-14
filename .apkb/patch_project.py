#!/usr/bin/env python3
"""Ganti nama dan ikon aplikasi pada project Flutter atau Native (best effort).
Pemakaian: patch_project.py ROOT JOBDIR [NAMA]
- NAMA kosong  : nama tidak diubah
- JOBDIR/icons/<dpi>.png atau JOBDIR/icon.png ada : ikon diganti"""
import glob
import os
import re
import sys

DENS = ["mdpi", "hdpi", "xhdpi", "xxhdpi", "xxxhdpi"]


def rd(p):
    with open(p, encoding="utf-8") as f:
        return f.read()


def wr(p, s):
    with open(p, "w", encoding="utf-8") as f:
        f.write(s)


def esc(v):
    return v.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;").replace('"', "&quot;")


def pick_manifest(root):
    best = None
    for m in glob.glob(os.path.join(root, "**", "src", "main", "AndroidManifest.xml"), recursive=True):
        rel = os.path.relpath(m, root)
        if any(x in rel.split(os.sep) for x in ("build", ".dart_tool", ".pub-cache", "node_modules")):
            continue
        s = rd(m)
        if "<application" in s and "android.intent.category.LAUNCHER" in s:
            if best is None or len(rel) < len(os.path.relpath(best, root)):
                best = m
    return best


def main():
    root, jobdir = sys.argv[1], sys.argv[2]
    name = sys.argv[3] if len(sys.argv) > 3 else ""
    man = pick_manifest(root)
    if not man:
        print("PERINGATAN: manifest launcher tidak ditemukan, nama dan ikon tidak diubah")
        return
    s = rd(man)
    if name:
        if re.search(r'android:label="[^"]*"', s):
            s = re.sub(r'android:label="[^"]*"', lambda m: 'android:label="%s"' % esc(name), s)
        else:
            s = s.replace("<application", '<application android:label="%s"' % esc(name), 1)
        print("nama aplikasi ->", name)

    res = os.path.join(os.path.dirname(man), "res")
    have = False
    for d in DENS:
        src = os.path.join(jobdir, "icons", d + ".png")
        if not os.path.exists(src):
            src = os.path.join(jobdir, "icon.png")
        if not os.path.exists(src):
            continue
        out = os.path.join(res, "mipmap-" + d)
        os.makedirs(out, exist_ok=True)
        with open(src, "rb") as a, open(os.path.join(out, "apkb_icon.png"), "wb") as b:
            b.write(a.read())
        have = True
    if have:
        s = re.sub(r'\s+android:roundIcon="[^"]*"', "", s)
        if re.search(r'android:icon="[^"]*"', s):
            s = re.sub(r'android:icon="[^"]*"', 'android:icon="@mipmap/apkb_icon"', s)
        else:
            s = s.replace("<application", '<application android:icon="@mipmap/apkb_icon"', 1)
        print("ikon aplikasi diganti di", os.path.relpath(res, root))
    wr(man, s)


if __name__ == "__main__":
    main()
