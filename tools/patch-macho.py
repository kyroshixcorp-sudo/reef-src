#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Alexandru Balan
# SPDX-License-Identifier: BSD-2-Clause
"""Applies a binary patch (macho/patches/*.txt) to an original Mach-O file of the package.

usage: patch-macho.py PATCH ROOT        patch ROOT/<file of the patch> in place (ROOT: the lib/cutefish-reef folder)
       patch-macho.py PATCH IN OUT      write the patched IN to OUT
The patch names the file, the sha256 of the original and lines "offset old-bytes new-bytes". A file that already has
the new bytes is left alone; any other content is an error (nothing is written).
"""
import hashlib
import os
import sys


def load(path):
    target, digest, edits = None, None, []
    for line in open(path):
        line = line.split('#', 1)[0].strip()
        if not line:
            continue
        key, *rest = line.split()
        if key == 'file':
            target = rest[0]
        elif key == 'sha256':
            digest = rest[0]
        else:
            edits.append((int(key, 16), bytes.fromhex(rest[0]), bytes.fromhex(rest[1])))
    return target, digest, edits


def apply(data, digest, edits, name):
    if all(data[o:o + len(new)] == new for o, _, new in edits):
        return None   # already patched
    if hashlib.sha256(data).hexdigest() != digest:
        sys.exit('patch-macho.py: %s is not the expected original (sha256 %s)' % (name, hashlib.sha256(data).hexdigest()))
    out = bytearray(data)
    for offset, old, new in edits:
        if out[offset:offset + len(old)] != old or len(old) != len(new):
            sys.exit('patch-macho.py: %s: unexpected bytes at 0x%x' % (name, offset))
        out[offset:offset + len(new)] = new
    return bytes(out)


def main():
    target, digest, edits = load(sys.argv[1])
    if len(sys.argv) == 3:
        src = dst = os.path.join(sys.argv[2], target)
    else:
        src, dst = sys.argv[2], sys.argv[3]
    data = open(src, 'rb').read()
    out = apply(data, digest, edits, src)
    if out is None:
        print('%s: already patched' % src)
        if dst != src:
            open(dst, 'wb').write(data)
        return
    tmp = dst + '.patching'
    with open(tmp, 'wb') as f:
        f.write(out)
    os.chmod(tmp, os.stat(src).st_mode & 0o7777)
    os.replace(tmp, dst)   # a new file: running processes keep the old one
    print('%s: patched (%d edits, %s)' % (dst, len(edits), os.path.basename(sys.argv[1])))


if __name__ == '__main__':
    main()
