#!/usr/bin/env python3
# Copyright (c) 2026 ssch71
# SPDX-License-Identifier: GPL-3.0-or-later
"""List calls to D8/R8 helper classes ($$ExternalSynthetic*) that are not in the same APK/JAR.

The compiler generates these classes, so their names and methods change with every donor build.
A patch made for another donor can apply cleanly and still call one that does not exist here,
which only shows up on the device as NoSuchMethodError/NoClassDefFoundError.

usage: check_smali_refs.py <apktool dir>
"""
from pathlib import Path
import re
import sys

REF = re.compile(r"(L[\w/$-]+\$\$ExternalSynthetic\w+;)->([\w$<>-]+\([^)]*\)\S+)")
CLASS = re.compile(r"^\.class .*?(L\S+;)$", re.M)
METHOD = re.compile(r"^\.method .*?([\w$<>-]+\([^)]*\)\S+)$", re.M)

for apk in sorted(p for p in Path(sys.argv[1]).rglob("*") if p.is_dir() and p.suffix in (".apk", ".jar")):
    have, refs = {}, {}
    for smali in apk.glob("smali*/**/*.smali"):
        text = smali.read_text(errors="replace")
        if "$$ExternalSynthetic" in smali.name:
            have[CLASS.search(text)[1]] = set(METHOD.findall(text))
        for ref in set(REF.findall(text)):
            refs.setdefault(ref, smali.relative_to(apk))
    for (cls, method), user in sorted(refs.items()):
        if method not in have.get(cls, ()):
            print(f"{apk.relative_to(sys.argv[1])}: {cls}->{method} (used by {user})")
