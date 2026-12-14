#!/usr/bin/env python3
"""Patch project Flutter hasil `flutter create` untuk bungkus HTML/URL.
Pemakaian: patch_flutter.py APPDIR VARS.json MINSDK"""
import json
import os
import re
import sys


def esc_xml(v):
    return (v.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")
            .replace('"', "&quot;"))


def read(p):
    with open(p, encoding="utf-8") as f:
        return f.read()


def write(p, s):
    with open(p, "w", encoding="utf-8") as f:
        f.write(s)


def main():
    app, vars_path, min_sdk = sys.argv[1], sys.argv[2], sys.argv[3]
    with open(vars_path, encoding="utf-8") as f:
        v = json.load(f)

    # --- AndroidManifest: izin internet, cleartext, label
    man = os.path.join(app, "android/app/src/main/AndroidManifest.xml")
    s = read(man)
    if "android.permission.INTERNET" not in s:
        s = s.replace("<application", '<uses-permission android:name="android.permission.INTERNET"/>\n    <application', 1)
    extra = v.get("PERMISSIONS_RAW", "").strip("\n")
    if extra:
        s = s.replace("<application", extra.lstrip() + "\n    <application", 1)
    if "usesCleartextTraffic" not in s:
        s = s.replace("<application", '<application android:usesCleartextTraffic="true"', 1)
    s = re.sub(r'android:label="[^"]*"', lambda m: 'android:label="%s"' % esc_xml(v["APP_NAME"]), s, count=1)
    write(man, s)

    # --- Gradle: applicationId dan minSdk
    for name in ("build.gradle.kts", "build.gradle"):
        g = os.path.join(app, "android/app", name)
        if not os.path.exists(g):
            continue
        s = read(g)
        s = re.sub(r'(applicationId\s*=?\s*)"[^"]*"', lambda m: '%s"%s"' % (m.group(1), v["PKG"]), s, count=1)
        s = re.sub(r"(minSdk(?:Version)?)(\s*=\s*|\s+)flutter\.minSdkVersion",
                   lambda m: "%s%s%s" % (m.group(1), m.group(2), min_sdk), s)
        write(g, s)
        break

    # --- pubspec: daftar folder assets/www (tiap subfolder harus ditulis)
    www = os.path.join(app, "assets/www")
    if os.path.isdir(www):
        dirs = []
        for base, _d, _f in os.walk(www):
            rel = os.path.relpath(base, app).replace(os.sep, "/")
            dirs.append("    - %s/" % rel)
        pub = os.path.join(app, "pubspec.yaml")
        s = read(pub)
        block = "flutter:\n  assets:\n" + "\n".join(sorted(dirs)) + "\n"
        s = re.sub(r"^flutter:\s*\n", lambda m: block, s, count=1, flags=re.M)
        write(pub, s)


if __name__ == "__main__":
    main()
