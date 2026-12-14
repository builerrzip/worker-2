#!/usr/bin/env python3
"""Render folder template: python3 render.py SRC DST VARS.json
Semua token @@KEY@@ diganti nilai dari VARS.json, dengan escape sesuai jenis file."""
import json
import os
import shutil
import sys

TEXT_EXT = {".xml", ".java", ".dart", ".gradle", ".properties", ".kt", ".txt", ".yaml", ".yml", ".json", ".md"}


def esc_xml(v):
    return (v.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")
            .replace('"', "&quot;").replace("'", "&apos;"))


def esc_android_string(v):
    v = v.replace("\\", "\\\\").replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")
    v = v.replace('"', '\\"').replace("'", "\\'")
    if v[:1] in ("@", "?"):
        v = "\\" + v
    return v


def esc_dart(v):
    return v.replace("\\", "\\\\").replace("'", "\\'").replace("$", "\\$").replace("\n", " ")


def escape_for(path, v):
    name = os.path.basename(path)
    ext = os.path.splitext(name)[1].lower()
    if name == "strings.xml":
        return esc_android_string(v)
    if ext == ".xml":
        return esc_xml(v)
    if ext == ".dart":
        return esc_dart(v)
    return v


def main():
    if len(sys.argv) != 4:
        sys.exit("pemakaian: render.py SRC DST VARS.json")
    src, dst, vars_path = sys.argv[1:4]
    with open(vars_path, encoding="utf-8") as f:
        values = {k: str(v) for k, v in json.load(f).items()}
    shutil.copytree(src, dst, dirs_exist_ok=True)
    for base, _dirs, files in os.walk(src):
        for name in files:
            rel = os.path.relpath(os.path.join(base, name), src)
            target = os.path.join(dst, rel)
            if os.path.splitext(name)[1].lower() not in TEXT_EXT:
                continue
            with open(target, encoding="utf-8") as f:
                text = f.read()
            for key, val in values.items():
                token = "@@%s@@" % key
                if token in text:
                    # kunci berakhiran _RAW sudah aman (dibuat oleh build.sh dari daftar izin yang divalidasi)
                    text = text.replace(token, val if key.endswith("_RAW") else escape_for(target, val))
            with open(target, "w", encoding="utf-8") as f:
                f.write(text)


if __name__ == "__main__":
    main()
