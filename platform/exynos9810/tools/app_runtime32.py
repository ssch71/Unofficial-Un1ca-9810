#!/usr/bin/env python3
# Copyright (c) 2026 ssch71
# SPDX-License-Identifier: GPL-3.0-or-later
"""Prepare and check the 32-bit system libraries for the 32-bit zygote.

usage: app_runtime32.py check <system/lib> <new libui.so> <new libui_shim.so> <fallback lib dir>
       app_runtime32.py aidl <system/lib> <libui.so>
       app_runtime32.py hwui <libhwui.so>
       app_runtime32.py meminfo <libmeminfo.so>

check: the 32-bit zygote restarts the whole system when one of its libraries does not link, so make
sure that the replaced libui.so still has every symbol the donor's libraries take from it, and that
its own dependencies are there. Prints the libraries to copy from the fallback folder.
aidl: link libui.so to the versions of the AIDL libraries that the donor ships.
"""
from pathlib import Path
import re
import struct
import sys


class Elf32:
    def __init__(self, path):
        self.data = Path(path).read_bytes()
        if self.data[:5] != b"\x7fELF\x01":
            raise ValueError(f"{path} is not a 32-bit ELF")
        phoff, shoff = struct.unpack_from("<II", self.data, 28)
        phsize, phnum, shsize, shnum = struct.unpack_from("<4H", self.data, 42)
        self.segments = [struct.unpack_from("<8I", self.data, phoff + i * phsize) for i in range(phnum)]
        sections = [struct.unpack_from("<10I", self.data, shoff + i * shsize) for i in range(shnum)]
        self.needed, self.defined, self.undefined = set(), {}, set()
        for sec in sections:
            if sec[1] not in (6, 11):  # SHT_DYNAMIC, SHT_DYNSYM
                continue
            strtab = sections[sec[6]][4]
            if sec[1] == 6:
                for tag, value in struct.iter_unpack("<II", self.data[sec[4]:sec[4] + sec[5] // 8 * 8]):
                    if tag == 0:
                        break
                    if tag == 1:
                        self.needed.add(self._string(strtab + value))
            else:
                for name, value, _, info, _, shndx in struct.iter_unpack("<IIIBBH", self.data[sec[4]:sec[4] + sec[5]]):
                    name = self._string(strtab + name)
                    if not name:
                        continue
                    if shndx:
                        self.defined[name] = value
                    elif info >> 4 != 2:  # not STB_WEAK
                        self.undefined.add(name)

    def _string(self, off):
        return self.data[off:self.data.index(b"\0", off)].decode()

    def offset(self, vaddr):
        for kind, off, start, _, filesz, *_ in self.segments:
            if kind == 1 and start <= vaddr < start + filesz:
                return vaddr - start + off
        raise ValueError(f"no file offset for {vaddr:#x}")


def donor_name(lib_dir, name):
    """name, or the donor's newer version of the same AIDL library (AIDL versions only add things)."""
    m = re.fullmatch(r"(.+-V)(\d)(-(?:ndk|cpp)\.so)", name)
    if m and not (lib_dir / name).exists():
        for version in range(int(m[2]) + 1, 10):
            if (lib_dir / f"{m[1]}{version}{m[3]}").exists():
                return f"{m[1]}{version}{m[3]}"
    return name


def aidl(lib_dir, path):
    elf = Elf32(path)
    data = elf.data
    for name in sorted(elf.needed):
        new = donor_name(Path(lib_dir), name)
        if new != name:
            data = data.replace(b"\0" + name.encode() + b"\0", b"\0" + new.encode() + b"\0")
            print(f"{name} -> {new}")
    Path(path).write_bytes(data)


def check(lib_dir, new_ui, shim, fallback):
    lib_dir, fallback = Path(lib_dir), Path(fallback)
    donor, ui, shim = Elf32(lib_dir / "libui.so"), Elf32(new_ui), Elf32(shim)
    problems, copies = [], []

    lost = set(donor.defined) - set(ui.defined) - set(shim.defined)
    for path in sorted(lib_dir.rglob("*.so")):
        if path.name == "libui.so" or path.is_symlink():
            continue
        try:
            elf = Elf32(path)
        except (ValueError, struct.error):
            continue
        if "libui.so" in elf.needed:
            problems += [f"{path.name} needs {s}, which the gralloc2 libui.so does not have"
                         for s in sorted(elf.undefined & lost)]

    # Everything libui.so itself links to (bionic is a symlink into the runtime APEX)
    available, bionic = set(shim.defined), {"libc.so", "libm.so", "libdl.so"}
    for name in sorted(ui.needed - {"libui_shim.so"} - bionic):
        path = lib_dir / donor_name(lib_dir, name)
        if not path.exists():
            path = fallback / name
            if not path.exists():
                problems.append(f"libui.so needs {name}, which is not in system/lib")
                continue
            copies.append(name)
        available |= set(Elf32(path).defined)
    # Symbols of bionic are plain C names or liblog/compiler helpers; only check C++ ones
    problems += [f"libui.so needs {s}, which this donor does not have"
                 for s in sorted(ui.undefined - available) if s.startswith("_ZN") or s.startswith("_ZT")]

    if problems:
        sys.exit("\n".join(problems))
    print("\n".join(copies))


def hwui(path):
    """fcntl(fd, F_ADD_SEALS, 0x16): Linux 4.9 has no F_SEAL_FUTURE_WRITE (0x10), use 0x06."""
    data = bytearray(Path(path).read_bytes())
    # movw rX, #1033 (F_ADD_SEALS)
    calls = [m.start() for m in re.finditer(rb"\x40\xf2\x09[\x40-\x4e]", data) if m.start() % 2 == 0]
    found = set()
    for call in calls:
        for off in range(max(call - 24, 0), call + 28, 2):
            if data[off] == 0x16 and 0x20 <= data[off + 1] <= 0x27:  # movs rX, #0x16
                found.add(off)
            elif data[off:off + 3] == b"\x4f\xf0\x16" and data[off + 3] < 0x0f:  # mov.w rX, #0x16
                found.add(off + 2)
    if len(found) != 1:
        sys.exit(f"{len(calls)} F_ADD_SEALS calls, {len(found)} with F_SEAL_FUTURE_WRITE (expected 1)")
    off = found.pop()
    data[off] = 0x06
    Path(path).write_bytes(data)
    print(f"seal flags 0x16 -> 0x06 at {off:#x}")


def meminfo(path):
    """Same as the 64-bit patch: no GPU memory BPF map on Linux 4.9."""
    elf = Elf32(path)
    data = bytearray(elf.data)
    names = [n for n in elf.defined
             if any(k in n for k in ("ReadProcessGpuUsageKb", "ReadPerProcessGpuMem", "ReadGpuTotalUsageKb"))]
    if not names:
        sys.exit("GPU BPF functions not found")
    for name in names:
        value = elf.defined[name]
        # return 0, in Thumb or ARM
        stub = bytes.fromhex("00207047") if value & 1 else bytes.fromhex("0000a0e31eff2fe1")
        off = elf.offset(value & ~1)
        data[off:off + len(stub)] = stub
    Path(path).write_bytes(data)
    print(f"{len(names)} GPU BPF functions")


if __name__ == "__main__":
    commands = {"check": (check, 4), "aidl": (aidl, 2), "hwui": (hwui, 1), "meminfo": (meminfo, 1)}
    command, count = commands.get(sys.argv[1] if len(sys.argv) > 1 else "", (None, 0))
    if not command or len(sys.argv) != count + 2:
        sys.exit(__doc__)
    command(*sys.argv[2:])
