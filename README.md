# c7ltechn-cnb — 三星 Galaxy C7 (SM-C7000) LineageOS 16.0 的 CNB 云编译配置

本仓库是 [source-lineage/cnb-aosp-build](https://cnb.cool/source-lineage/cnb-aosp-build) 的定制副本，把
`AwdndWindowsServer/c7ltechn-los16` 的 GitHub Actions 编译流程搬到了 CNB（国内源、32/64 核、约半小时出一包）。

## 用法（CNB 网页）

1. 在 CNB 新建仓库：**导入 git 仓库** → 填 `https://github.com/AwdndWindowsServer/c7ltechn-cnb`（公开仓库，无需凭证）。
   也可以在 CNB 里直接 fork `source-lineage/cnb-aosp-build`，再把本仓库的文件覆盖进去。
2. 进入仓库 → 点 **打包android镜像(预设)** 按钮：
   - AOSP分支：`lineage-16.0`（默认已是）
   - 编译变体：`c7ltechn(Samsung Galaxy C7 SM-C7000)`（默认已是）
   - CPU核数：32 或 64；sync 并发保持 4；上传类型：`release`
3. 等待流水线跑完（首次下载 AOSP 约 10–30 分钟，编译约 30–60 分钟；之后有缓存会快很多）。
4. 流水线结束会创建一个标签 `lineage-16.0-v<日期_时间>`，附件里有：
   - `lineage-16.0-2026…-UNOFFICIAL-c7ltechn.zip` —— TWRP 卡刷包（内含已追加 SEANDROIDENFORCE 的 boot.img）
   - `boot.img`、`system.img`、`build.log`、`SHA256SUMS`
   在 CNB 仓库的「发行版 / Release」里下载即可。

## 本仓库相对上游 cnb-aosp-build 的改动

| 文件 | 作用 |
| --- | --- |
| `device/c7ltechn.xml` | 本地清单：`device/samsung/c7ltechn` ← `AwdndWindowsServer/c7ltechn-los16`；`vendor/samsung/c7ltechn` ← `tunasahinn/vendor_samsung_c7ltechn`（Oreo 厂商包） |
| `build.sh` | 完整构建脚本（见下） |
| `cnb-scripts/add-camera-blobs.sh` | 把原厂 Oreo 相机 HAL blobs 装进 vendor 树并注册进 `c7ltechn-vendor.mk` |
| `cnb-scripts/fix-seandroid.py` | 给 `boot.img` 末尾追加 `SEANDROIDENFORCE`，并替换 OTA zip 里的 boot.img |
| `prebuilt/Image.gz-dtb` | 预编译内核（AI94IQ/android_kernel_c7lte oreo，sha256 `60a4c415…`，来自 GitHub Actions 内核构建） |
| `prebuilt/py27/*.deb` | Ubuntu 22.04 的 python2.7 五个 deb（24.04 镜像没有 python2，Pie 构建系统需要） |
| `.cnb/web_trigger.yml` | 预设默认值改为 lineage-16.0 / c7ltechn |
| `.cnb.yml` | Release 附件多了 `boot.img`、`system.img`、`build.log`、`SHA256SUMS` |

## build.sh 做了什么

1. 解压 `prebuilt/py27/*.deb`，把 `python`/`python2` 指向 python2.7。
2. 下载 `ai94iq/android_kernel_c7lte`（oreo）到 `aosp/khdr`，供 soong 生成内核头文件；给 `msm_vidc.h` 补
   `MSM_VIDC_TRANSFER_SMPTE_ST2084/ST428_1/HLG`，并把 `vendor/lineage/build/soong/Android.bp` 的
   `-C $(TARGET_KERNEL_SOURCE)` 改成 `-C khdr`。
3. 修 vendor blobs（`libchromaflash.so` 补到 32 位目录、XML 注释里的 `--`、Bluetooth jni `compile_multilib: both`）。
4. 从 `build/make/target/product/core_minimal.mk` 删掉 `webview`（仓库里缺少预编译 webview）。
5. 修 `packages/apps/Nfc` 的 `%x`→`%lx` 格式串；补 `frameworks/base/services/robotests/AndroidManifest.xml`。
6. 安装原厂相机 HAL blobs（`cnb-scripts/add-camera-blobs.sh`）。
7. 把 `prebuilt/Image.gz-dtb` 拷到 `device/samsung/c7ltechn/`。
8. `lunch lineage_c7ltechn-userdebug` → `mka bacon`（带 420 秒无日志看门狗、内存不足时自动加 8G swap）。
9. `fix-seandroid.py` 给 boot.img 追加 `SEANDROIDENFORCE` 并重打 OTA zip；生成 `SHA256SUMS`。

## 已知限制

- 相机 HAL 目前会 `exit 1`（`vendor.camera-provider-2-4` 一直挂），要等 HWC/相机后续修；本脚本只保证编译出包。
- 需要能访问 `github.com`（拉设备树、vendor、内核源码）与 `codeload.github.com`（内核 tarball）。
- 如果拉 GitHub 太慢，可以把这几个仓库导入到 CNB，再改 `device/c7ltechn.xml` 的 remote。
