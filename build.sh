#!/bin/bash
# Build LineageOS 16.0 for Samsung Galaxy C7 (SM-C7000 / c7ltechn) on CNB.
# Mirrors the working GitHub Actions recipe (.github/workflows/build-rom-fast.yml)
# but runs inside the CNB image (ubuntu 24.04 + openjdk-8) with AOSP at /workspace/aosp.
set -euo pipefail

AOSP_DIR=/workspace/aosp
WS=/workspace
cd "$AOSP_DIR"
export LC_ALL=C
export JAVA_HOME=/usr/lib/jvm/java-8-openjdk-amd64

echo "=== C7 LOS16 CNB build $(date -u +%FT%TZ) variant=${AOSP_VARIANT:-c7ltechn} cores=$(nproc) ==="
df -h / /workspace || true
free -m || true

# best-effort: a few 32-bit dev packages the Pie build likes
apt-get update -qq >/dev/null 2>&1 || true
apt-get install -y -qq lib32z1-dev lib32ncurses-dev fontconfig >/dev/null 2>&1 || true
ls /usr/lib32/libz* >/dev/null 2>&1 && echo "lib32 z ok" || echo "lib32 z missing (continuing)"

# ---------------------------------------------------------------------------
# 1) python2.7 (the Pie build system still needs python2; image is 24.04)
#    jammy debs are bundled under prebuilt/py27 and extracted with dpkg-deb -x
# ---------------------------------------------------------------------------
if ! command -v python2.7 >/dev/null 2>&1; then
  echo "--- install python2.7 (bundled jammy debs)"
  for d in "$WS"/prebuilt/py27/*.deb; do
    dpkg-deb -x "$d" /
  done
  /usr/bin/python2.7 -V || true
fi
ln -sf /usr/bin/python2.7 /usr/local/bin/python2.7 || true
ln -sf /usr/bin/python2.7 /usr/local/bin/python2 || true
ln -sf /usr/bin/python2.7 /usr/local/bin/python || true
python --version 2>&1 || true

# ---------------------------------------------------------------------------
# 2) kernel source for kernel headers (soong runs `make headers_install`)
# ---------------------------------------------------------------------------
KSRC="$AOSP_DIR/khdr"
if [ ! -f "$KSRC/Makefile" ]; then
  echo "--- fetch kernel source (ai94iq/android_kernel_c7lte, branch oreo)"
  rm -rf "$KSRC" /tmp/kernel.tar.gz
  ok=0
  for u in \
    "https://codeload.github.com/ai94iq/android_kernel_c7lte/tar.gz/refs/heads/oreo" \
    "https://ghproxy.net/https://github.com/ai94iq/android_kernel_c7lte/archive/refs/heads/oreo.tar.gz" \
    "https://gh-proxy.com/https://github.com/ai94iq/android_kernel_c7lte/archive/refs/heads/oreo.tar.gz"; do
    echo "  try $u"
    if curl -fsSL --retry 2 -m 1800 "$u" -o /tmp/kernel.tar.gz; then ok=1; break; fi
    rm -f /tmp/kernel.tar.gz
  done
  [ "$ok" = 1 ] || { echo "kernel source download FAILED"; exit 1; }
  mkdir -p "$KSRC"
  tar xzf /tmp/kernel.tar.gz -C "$KSRC" --strip-components=1
  rm -f /tmp/kernel.tar.gz
fi
ls "$KSRC/Makefile" >/dev/null

python3 - <<'PYEOF'
import re
p = 'khdr/include/uapi/media/msm_vidc.h'
s = open(p).read()
if 'MSM_VIDC_TRANSFER_SMPTE_ST2084' not in s:
    m = re.search(r'(MSM_VIDC_TRANSFER_BT_2020_12\s*=\s*15)\s*,?', s)
    if m and 'MSM_VIDC_TRANSFER_BT_2020_12' in s:
        add = ',\n\tMSM_VIDC_TRANSFER_SMPTE_ST2084 = 16,\n\tMSM_VIDC_TRANSFER_SMPTE_ST428_1 = 17,\n\tMSM_VIDC_TRANSFER_HLG = 18'
        s = s[:m.start()] + m.group(1) + add + s[m.end():]
    else:
        add = ',\n\tMSM_VIDC_TRANSFER_BT_2020_10 = 14,\n\tMSM_VIDC_TRANSFER_BT_2020_12 = 15,\n\tMSM_VIDC_TRANSFER_SMPTE_ST2084 = 16,\n\tMSM_VIDC_TRANSFER_SMPTE_ST428_1 = 17,\n\tMSM_VIDC_TRANSFER_HLG = 18'
        s = re.sub(r'(MSM_VIDC_TRANSFER_SRGB\s*=\s*13)\s*,?', lambda mm: mm.group(1) + add, s, count=1)
    open(p, 'w').write(s)
    print('patched msm_vidc.h')
else:
    print('msm_vidc.h already patched')

p = 'vendor/lineage/build/soong/Android.bp'
s = open(p).read()
s = s.replace('-C $(TARGET_KERNEL_SOURCE)', '-C khdr')
s = s.replace('dep_root: "$(TARGET_KERNEL_SOURCE)"', 'dep_root: "khdr"')
open(p, 'w').write(s)
print('patched vendor/lineage/build/soong/Android.bp (khdr)')
PYEOF

# ---------------------------------------------------------------------------
# 3) sanity: repo sync must have placed the device + vendor trees
# ---------------------------------------------------------------------------
ls device/samsung/c7ltechn/BoardConfig.mk vendor/samsung/c7ltechn/c7ltechn-vendor.mk \
  || { echo "device/vendor tree missing after repo sync"; exit 1; }

# ---------------------------------------------------------------------------
# 3b) AOSP / vendor blob fixes (same as GitHub workflow)
# ---------------------------------------------------------------------------
f=vendor/samsung/c7ltechn/proprietary/vendor/lib/libchromaflash.so
d=vendor/samsung/c7ltechn/proprietary/lib/libchromaflash.so
mkdir -p "$(dirname "$d")"
if [ -f "$f" ]; then cp -f "$f" "$d"; echo "copied libchromaflash.so"; else echo "source libchromaflash.so missing"; fi

python3 - <<'PYEOF'
import re, glob
for p in glob.glob('vendor/samsung/c7ltechn/proprietary/**/*.xml', recursive=True):
    s = open(p, encoding='utf-8', errors='ignore').read()
    def fix(m):
        return '<!--' + re.sub(r'-{2,}', '-', m.group(1)) + '-->'
    n = re.sub(r'<!--(.*?)-->', fix, s, flags=re.S)
    if n != s:
        open(p, 'w', encoding='utf-8', errors='ignore').write(n)
        print('fixed xml comment:', p)

p='packages/apps/Bluetooth/jni/Android.bp'
s=open(p).read()
s2=s.replace('compile_multilib: "first",', 'compile_multilib: "both",')
if s2!=s:
    open(p,'w').write(s2); print('patched Bluetooth jni compile_multilib -> both')
else:
    print('Bluetooth jni already ok')

p='build/make/target/product/core_minimal.mk'
s=open(p).read()
s2=re.sub(r'^[ \t]*webview[ \t]*\\\n', '', s, flags=re.M)
if s2!=s:
    open(p,'w').write(s2); print('removed webview package from core_minimal.mk')
else:
    print('webview line not found (already removed?)')

p='packages/apps/Nfc/nxp/jni/com_android_nfc_NativeNfcTag.cpp'
s=open(p).read()
s2=s.replace('phLibNfc_RemoteDev_Disconnect(%x)', 'phLibNfc_RemoteDev_Disconnect(%lx)')
if s2!=s:
    open(p,'w').write(s2); print('patched NFC handle format %x->%lx')
else:
    print('NFC format already ok')
PYEOF

f=frameworks/base/services/robotests/AndroidManifest.xml
if [ ! -f "$f" ]; then
  mkdir -p "$(dirname "$f")"
  cat > "$f" <<'EOF'
<?xml version="1.0" encoding="utf-8"?>
<manifest xmlns:android="http://schemas.android.com/apk/res/android"
          coreApp="true"
          package="com.android.server.robotests">
    <application/>
</manifest>
EOF
  echo "created $f"
fi

# ---------------------------------------------------------------------------
# 4) stock Samsung Oreo camera HAL blobs
# ---------------------------------------------------------------------------
bash "$WS/cnb-scripts/add-camera-blobs.sh"

# ---------------------------------------------------------------------------
# 5) prebuilt kernel (Image.gz-dtb from GitHub Actions kernel run 50509983182)
# ---------------------------------------------------------------------------
if [ ! -f "$WS/prebuilt/Image.gz-dtb" ]; then
  echo "prebuilt Image.gz-dtb missing"; exit 1
fi
cp -f "$WS/prebuilt/Image.gz-dtb" device/samsung/c7ltechn/Image.gz-dtb
ls -la device/samsung/c7ltechn/Image.gz-dtb

# ---------------------------------------------------------------------------
# 6) build
# ---------------------------------------------------------------------------
cd "$AOSP_DIR"
source build/envsetup.sh
lunch lineage_c7ltechn-userdebug

rm -rf .repo
mem_mb=$(awk '/MemTotal/{print int($2/1024)}' /proc/meminfo)
echo "MemTotal=${mem_mb}MB"
if [ "${mem_mb}" -lt 12000 ]; then
  echo "--- low memory: add 8G swap"
  swapoff -a || true
  rm -f /swapfile || true
  ( fallocate -l 8G /swapfile && chmod 600 /swapfile && mkswap /swapfile >/dev/null && swapon /swapfile ) \
    || echo "swap setup failed"
fi
free -h || true
df -h || true

set +e
LOG="$AOSP_DIR/build.log"
: > "$LOG"
( while true; do
    sleep 60
    t=$(stat -c %Y "$LOG" 2>/dev/null || echo 0); now=$(date +%s)
    if [ $((now - t)) -gt 420 ]; then
      echo "=== BUILD STALLED for $((now - t))s ==="
      free -m; cat /proc/loadavg
      ps -eo pid,ppid,etimes,pcpu,pmem,args --sort=-pmem | head -25
      for p in $(ps -eo pid,args | grep -E 'clang|llvm|d8|dx|java|javac|aapt|hidl-gen|protoc|ld\.|ninja' | grep -v grep | awk '{print $1}' | head -8); do
        echo "--- pid $p $(cat /proc/$p/comm 2>/dev/null)"
        cat /proc/$p/stack 2>/dev/null | head -12
        echo "wchan: $(cat /proc/$p/wchan 2>/dev/null)"
      done
      dmesg | tail -20 || true
      pkill -9 -x ninja || true
      pkill -9 -f 'soong_ui' || true
      exit 124
    fi
  done ) &
WATCH=$!
set -o pipefail
mka -j"$(nproc)" bacon 2>&1 | tee "$LOG"
rc=$?
kill $WATCH 2>/dev/null
echo "mka exit=$rc"
grep -nE 'error:|Error [0-9]|FAILED|No such file|not found' "$LOG" 2>/dev/null | head || true
tail -40 "$LOG"
set -e
[ "$rc" = 0 ] || exit "$rc"

# ---------------------------------------------------------------------------
# 7) SEANDROIDENFORCE + checksums
# ---------------------------------------------------------------------------
python3 "$WS/cnb-scripts/fix-seandroid.py" "$AOSP_DIR/out/target/product/c7ltechn"
cd "$AOSP_DIR/out/target/product/c7ltechn"
sha256sum *.zip boot.img system.img "$AOSP_DIR/build.log" 2>/dev/null | tee "$AOSP_DIR/SHA256SUMS" || true
ls -la
echo "=== DONE $(date -u +%FT%TZ) ==="
