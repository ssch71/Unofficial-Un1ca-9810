#!/usr/bin/env python3
# Copyright (c) 2026 ssch71
# SPDX-License-Identifier: GPL-3.0-or-later
"""List what an app from another firmware of the same Android version needs to run on the donor.

usage: plan_donor_apps.py <firmware system dir> <work system dir> <app dir relative to system>...
       (e.g. plan_donor_apps.py fw/SM-S926B_EUX/system/system work/system/system app/VisualCloudCore)

Prints one line per file to copy or package to allow:
  add <path relative to system>
  package <name>
  missing <library>          (in neither firmware)
"""
from pathlib import Path
import re
import struct
import subprocess
import sys
import zipfile


def manifest(data):
    """Yields (element, {attribute: value}) of a binary AndroidManifest.xml."""
    pos, strings = 8, []
    while pos + 8 <= len(data):
        kind, head, size = struct.unpack_from("<HHI", data, pos)
        if size < 8:
            return
        if kind == 0x0001:  # string pool
            count, _, flags, start = struct.unpack_from("<4I", data, pos + 8)
            for off in struct.unpack_from(f"<{count}I", data, pos + head):
                p = pos + start + off
                if flags & 0x100:  # UTF-8: character count, then byte count
                    p += 2 if data[p] & 0x80 else 1
                    length = data[p]
                    p += 1
                    if length & 0x80:
                        length = (length & 0x7f) << 8 | data[p]
                        p += 1
                    strings.append(data[p:p + length].decode("utf-8", "replace"))
                else:
                    length, = struct.unpack_from("<H", data, p)
                    p += 2
                    if length & 0x8000:
                        length = (length & 0x7fff) << 16 | struct.unpack_from("<H", data, p)[0]
                        p += 2
                    strings.append(data[p:p + length * 2].decode("utf-16-le", "replace"))
        elif kind == 0x0102:  # start element
            name, start, asize, count = struct.unpack_from("<IHHH", data, pos + head + 4)
            attrs = {}
            for i in range(count):
                _, key, raw, _, _, dtype, value = struct.unpack_from("<IIIHBBI", data, pos + head + start + i * asize)
                attrs[strings[key]] = strings[value] if dtype == 3 else value
            yield strings[name], attrs
        pos += size


def needed(path):
    out = subprocess.run(["readelf", "-dW", path], capture_output=True, text=True).stdout
    return re.findall(r"\(NEEDED\).*\[(.+)\]", out)


def main():
    if len(sys.argv) < 4:
        sys.exit(__doc__)
    fw, work = Path(sys.argv[1]), Path(sys.argv[2])
    adds, packages, missing = [], [], []

    def add(rel):
        if str(rel) not in adds:
            adds.append(str(rel))

    apks = []
    for app in sys.argv[3:]:
        for path in sorted((fw / app).rglob("*")):
            rel = path.relative_to(fw)
            # The precompiled code only fits the boot image of its own firmware
            if "oat" in rel.parts or (path.is_dir() and not path.is_symlink()):
                continue
            add(rel)
            if path.suffix == ".apk":
                apks.append(path)

    # Native libraries: the ones that only the other firmware has and the app names, then their own needs
    only_fw = {p.name for p in (fw / "lib64").glob("*.so")} - {p.name for p in (work / "lib64").glob("*.so")}
    libs, java_libs = [], set()
    for apk in apks:
        with zipfile.ZipFile(apk) as z:
            dex = b"".join(z.read(n) for n in z.namelist() if re.fullmatch(r"classes\d*\.dex", n))
            for tag, attrs in manifest(z.read("AndroidManifest.xml")):
                if tag == "manifest" and attrs.get("package") not in packages:
                    packages.append(attrs["package"])
                elif tag == "uses-library":
                    java_libs.add(attrs.get("name"))
                elif tag == "uses-native-library" and attrs.get("name") in only_fw:
                    libs.append(attrs["name"])
        for lib in sorted(only_fw):
            # A dex string is its length, the text and a NUL
            for text in (lib, lib[3:-3]):
                if len(text) < 128 and bytes([len(text)]) + text.encode() + b"\0" in dex:
                    libs.append(lib)
                    break
    done = set()
    while libs:
        lib = libs.pop(0)
        if lib in done:
            continue
        done.add(lib)
        add(f"lib64/{lib}")
        for dep in needed(fw / "lib64" / lib):
            if dep in only_fw:
                libs.append(dep)
            elif not (work / "lib64" / dep).exists() and not (fw / "lib64" / dep).is_symlink() \
                    and dep not in ("libc.so", "libm.so", "libdl.so") and dep not in missing:
                missing.append(dep)

    # Permissions and shared Java libraries
    for path in sorted((fw / "etc").glob("*/*.xml")):
        if path.parent.name not in ("permissions", "default-permissions", "sysconfig"):
            continue
        rel = path.relative_to(fw)
        text = path.read_text(errors="replace")
        # Files that are only about these packages have to match the new apps, also when the donor has
        # its own version. The general ones belong to the donor.
        named = set(re.findall(r'\bpackage="([^"]+)"', text))
        if named and named <= set(packages):
            if not (work / rel).exists() or (work / rel).read_bytes() != path.read_bytes():
                add(rel)
            continue
        if (work / rel).exists():
            continue
        for name, jar in re.findall(r'<library\s+name="([^"]+)"\s+file="/system/([^"]+)"', text):
            if name in java_libs and (fw / jar).exists() and not (work / jar).exists():
                add(rel)
                add(jar)

    print("\n".join([f"add {a}" for a in adds] + [f"package {p}" for p in packages]
                    + [f"missing {m}" for m in missing]))


main()
