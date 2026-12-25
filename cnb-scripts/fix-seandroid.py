#!/usr/bin/env python3
"""Append SEANDROIDENFORCE to boot.img and replace it inside the OTA zip.
C7 aboot refuses to boot a kernel without this string (shows KERNEL IS NOT
SEANDROID ENFORCING and drops into Download mode).
Usage: fix-seandroid.py <product_out_dir>
"""
import glob
import os
import sys
import zipfile


def main():
    d = sys.argv[1]
    boot = os.path.join(d, 'boot.img')
    b = open(boot, 'rb').read()
    if not b.endswith(b'SEANDROIDENFORCE'):
        if len(b) % 2048:
            raise SystemExit('boot.img not page aligned: %d' % len(b))
        b += b'SEANDROIDENFORCE'
        open(boot, 'wb').write(b)
    print('boot.img ->', len(b), 'bytes (SEANDROIDENFORCE appended)')
    for z in glob.glob(os.path.join(d, 'lineage-16.0-*.zip')):
        tmp = z + '.new'
        with zipfile.ZipFile(z) as zin, zipfile.ZipFile(tmp, 'w') as zout:
            for it in zin.infolist():
                data = zin.read(it.filename)
                if it.filename == 'boot.img':
                    data = b
                zi = zipfile.ZipInfo(it.filename, it.date_time)
                zi.compress_type = it.compress_type
                zi.external_attr = it.external_attr
                zi.create_system = it.create_system
                zout.writestr(zi, data)
        os.replace(tmp, z)
        print('patched zip:', z)


if __name__ == '__main__':
    main()
