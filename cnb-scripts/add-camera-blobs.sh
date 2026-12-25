#!/usr/bin/env bash
# Install the stock Samsung Oreo camera HAL (32-bit) into the vendor tree and
# register the new files in c7ltechn-vendor.mk so they land in /system/vendor
# and /system. Adapted for CNB: AOSP root is /workspace/aosp (no src/ prefix).
set -euo pipefail
AOSP_DIR="${AOSP_DIR:-/workspace/aosp}"
WS="${WS:-/workspace}"
cd "$AOSP_DIR"
TARBALL="$WS/camera-hal.tar.gz"
if [ ! -f "$TARBALL" ]; then
  curl -fsSL --retry 3 -o "$TARBALL" \
    https://github.com/AwdndWindowsServer/c7ltechn-los16/releases/download/stock-camhal/camera-hal.tar.gz
fi
rm -rf /tmp/camhal && mkdir -p /tmp/camhal && tar xzf "$TARBALL" -C /tmp/camhal
S=/tmp/camhal/cam/mnt
P=vendor/samsung/c7ltechn/proprietary
mkdir -p "$P/vendor/lib" "$P/vendor/lib/hw" "$P/vendor/bin" "$P/vendor/etc/camera" "$P/lib" "$P/etc/permissions"
[ -d "$S/vendor/lib" ] && cp -a "$S/vendor/lib/." "$P/vendor/lib/" 2>/dev/null || true
[ -d "$S/vendor/lib/hw" ] && cp -a "$S/vendor/lib/hw/." "$P/vendor/lib/hw/" 2>/dev/null || true
[ -f "$S/lib/hw/camera.msm8953.so" ] && cp -f "$S/lib/hw/camera.msm8953.so" "$P/vendor/lib/hw/" || true
[ -f "$S/vendor/bin/mm-qcamera-daemon" ] && cp -f "$S/vendor/bin/mm-qcamera-daemon" "$P/vendor/bin/" || true
[ -d "$S/vendor/etc/camera" ] && cp -a "$S/vendor/etc/camera/." "$P/vendor/etc/camera/" 2>/dev/null || true
[ -d "$S/etc/permissions" ] && cp -a "$S/etc/permissions/." "$P/etc/permissions/" 2>/dev/null || true
for f in libmmparser_lite.so libseccameracore.so libmmosal.so libdualcameraddm.so \
         libcamerahardwareinterface.so libmm-qcamera.so libmmrtpdecoder.so libmmparser.so \
         libjni_dualcamera.so libqvrcamera_client.so libSisoCameraDistortionEffects.so \
         libarcsoft_wideselfie.so libmmrtpencoder.so libmmjpeg_interface.so \
         libarcsoft_panorama_burstcapture.so libmmcamera_interface.so; do
  [ -f "$S/lib/$f" ] && cp -f "$S/lib/$f" "$P/lib/$f" || true
done
python3 - <<'PY'
import os
root = 'vendor/samsung/c7ltechn'
mk = os.path.join(root, 'c7ltechn-vendor.mk')
text = open(mk).read()
have = set()
for line in text.splitlines():
    line = line.rstrip().rstrip('\\').strip()
    if ':' in line and ' ' not in line.split(':')[0]:
        have.add(line.split(':', 1)[1])
P = 'vendor/samsung/c7ltechn/proprietary'
add = []
def reg(src_rel, dest):
    if dest in have:
        return
    add.append('    %s:%s \\' % (src_rel, dest))
    have.add(dest)
for base, prefix in ((P + '/vendor', '$(TARGET_COPY_OUT_VENDOR)'),
                     (P + '/etc', 'system/etc'),
                     (P + '/lib', 'system/lib')):
    for dp, dn, fn in os.walk(base):
        for f in sorted(fn):
            if f.endswith('.apk'):
                continue
            full = os.path.join(dp, f)
            rel = os.path.relpath(full, P)
            sub = rel.split('/', 1)[1]
            reg(os.path.relpath(full, '.'), prefix + '/' + sub)
if add:
    add[-1] = add[-1][:-2]
    with open(mk, 'a') as fh:
        fh.write('\nPRODUCT_COPY_FILES += \\\n')
        fh.write('\n'.join(add) + '\n')
print('camera blobs: registered', len(add), 'files')
PY
