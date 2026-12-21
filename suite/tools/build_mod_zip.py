#!/usr/bin/env python3
"""Packs suite/game-mod into perfsuite.zip, ready to drop into BeamNG's mods folder.

Usage: python3 suite/tools/build_mod_zip.py [output.zip]
"""
import os
import sys
import zipfile

HERE = os.path.dirname(os.path.abspath(__file__))
SRC = os.path.normpath(os.path.join(HERE, '..', 'game-mod'))


def main():
    out = sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.getcwd(), 'perfsuite.zip')
    count = 0
    with zipfile.ZipFile(out, 'w', zipfile.ZIP_DEFLATED) as z:
        for root, _dirs, files in os.walk(SRC):
            for name in sorted(files):
                full = os.path.join(root, name)
                rel = os.path.relpath(full, SRC).replace(os.sep, '/')
                z.write(full, rel)
                count += 1
    print(f'Wrote {out} with {count} files')


if __name__ == '__main__':
    main()
