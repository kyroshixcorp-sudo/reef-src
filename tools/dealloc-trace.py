#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Alexandru Balan
# SPDX-License-Identifier: BSD-2-Clause
"""Reads the REEF_DEALLOC_TRACE table (libobjc wrapper) from a core file.

usage: dealloc-trace.py CORE [ADDRESS...]
  without addresses: the table's size and its last deallocations
  with addresses: what each address was when it was deallocated (class, thread, the frames of the dealloc, as
  file + offset from the core's file mappings, with the nearest symbol of the Mach-O file when llvm-nm knows it)
"""
import mmap
import struct
import subprocess
import sys

FRAMES = 10
ENTRY = struct.Struct('<QQQ40s%dQ' % FRAMES)


def segments(core):
    phoff, = struct.unpack_from('<Q', core, 0x20)
    phentsize, phnum = struct.unpack_from('<HH', core, 0x36)
    loads, notes = [], []
    for i in range(phnum):
        p_type, _, offset, vaddr, _, filesz, memsz, _ = struct.unpack_from('<IIQQQQQQ', core, phoff + i * phentsize)
        if p_type == 1:
            loads.append((vaddr, offset, filesz))
        elif p_type == 4:
            notes.append((offset, filesz))
    return loads, notes


def files(core, notes):
    """NT_FILE: (start, end, file offset, path)."""
    out = []
    for offset, size in notes:
        at = offset
        while at < offset + size:
            namesz, descsz, kind = struct.unpack_from('<III', core, at)
            name_at = at + 12
            desc_at = name_at + ((namesz + 3) & ~3)
            if kind == 0x46494c45:  # NT_FILE
                count, page = struct.unpack_from('<QQ', core, desc_at)
                ranges = [struct.unpack_from('<QQQ', core, desc_at + 16 + 24 * i) for i in range(count)]
                names = core[desc_at + 16 + 24 * count:desc_at + descsz].split(b'\0')
                for (start, end, pgoff), path in zip(ranges, names):
                    out.append((start, end, pgoff * page, path.decode(errors='replace')))
            at = desc_at + ((descsz + 3) & ~3)
    return out


def read(core, loads, address, size):
    for vaddr, offset, filesz in loads:
        if vaddr <= address and address + size <= vaddr + filesz:
            return core[offset + address - vaddr:offset + address - vaddr + size]
    return None


symbol_cache = {}


def symbolize(path, offset):
    if path not in symbol_cache:
        try:
            text = subprocess.run(['llvm-nm', '-n', '--defined-only', path], capture_output=True, text=True).stdout
        except OSError:
            text = ''
        symbols = []
        for line in text.splitlines():
            parts = line.split()
            if len(parts) == 3:
                symbols.append((int(parts[0], 16), parts[2]))
        base = 0x100000000 if any(name == '__mh_execute_header' for _, name in symbols) else 0
        symbol_cache[path] = (symbols, base)
    symbols, base = symbol_cache[path]
    best = None
    for value, name in symbols:
        if value - base <= offset:
            best = (value - base, name)
        else:
            break
    return '%s+0x%x' % (best[1], offset - best[0]) if best else ''


def where(mappings, address):
    for start, end, file_offset, path in mappings:
        if start <= address < end:
            offset = address - start + file_offset
            return '%s +0x%x %s' % (path.rsplit('/', 1)[-1], offset, symbolize(path, offset))
    return ''


def main():
    with open(sys.argv[1], 'rb') as f:
        core = mmap.mmap(f.fileno(), 0, access=mmap.ACCESS_READ)
    loads, notes = segments(core)
    mappings = files(core, notes)
    at = core.find(b'REEFDEALLOCTRACE')
    if at < 0:
        sys.exit('no REEF_DEALLOC_TRACE table in the core')
    slots, entry_size, sequence = struct.unpack_from('<QQQ', core, at + 16)
    assert entry_size == ENTRY.size, entry_size
    base = at + 48
    print('table: %d slots, %d deallocations' % (slots, sequence))
    entries = []
    for i in range(slots):
        e = ENTRY.unpack_from(core, base + i * entry_size)
        if e[0]:
            entries.append(e)
    wanted = [int(a, 16) for a in sys.argv[2:]]
    if not wanted:
        for e in sorted(entries, key=lambda e: e[1])[-20:]:
            print('#%d 0x%x %s thread %d' % (e[1], e[0], e[3].split(b'\0')[0].decode(), e[2]))
        return
    for address in wanted:
        hits = [e for e in entries if e[0] == address]
        if not hits:
            print('0x%x: not in the table' % address)
        for e in hits:
            print('0x%x: deallocated #%d of %d as %s on thread %d' % (address, e[1], sequence, e[3].split(b'\0')[0].decode(), e[2]))
            for frame in e[4:]:
                if frame:
                    print('    0x%x %s' % (frame, where(mappings, frame)))


if __name__ == '__main__':
    main()
