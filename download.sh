#!/bin/bash

# 如果AOSP_BRANCH变量存在且不为空，则使用AOSP_BRANCH变量作为分支，否则使用默认分支android-latest-release
if [ -n "$AOSP_BRANCH" ]; then
    BUILD_BRANCH="$AOSP_BRANCH"
else
    BUILD_BRANCH="android-latest-release"
fi

AOSP_DIR=/workspace/aosp
# 如果AOSP_DIR目录不存在，则创建目录
if [ ! -d "$AOSP_DIR" ]; then
    mkdir -p $AOSP_DIR
fi

echo download branch $BUILD_BRANCH
# 如果 $AOSP_DIR/.repo 存在，则删除
if [ -d "$AOSP_DIR/.repo/manifests" ]; then
    rm -rf $AOSP_DIR/.repo/manifest*
fi
cd $AOSP_DIR && repo init --partial-clone --no-use-superproject -b $BUILD_BRANCH -u https://cnb.cool/source-lineage/LineageOS/android && cd -

# 优先级排序
/workspace/repo_sort.py $AOSP_DIR/.repo/manifests/default.xml $AOSP_DIR/.repo/manifests/default.xml


# 替换manifest中的路径
sed -i 's|"platform/build"|"platform/build/build"|g' $AOSP_DIR/.repo/manifests/default.xml
sed -i 's|"platform/tools/tradefederation"|"platform/tools/tradefederation/tradefederation"|g' $AOSP_DIR/.repo/manifests/default.xml
sed -i 's|"https://android.googlesource.com"|"https://cnb.cool/aosp/source"|g' $AOSP_DIR/.repo/manifests/default.xml
sed -i '/revision="a99b805a56199eeac881d7dd5d0fc1bbd0f19593"/d' $AOSP_DIR/.repo/manifests/default.xml

# 复制设备依赖配置文件
mkdir -p $AOSP_DIR/.repo/local_manifests
cp -f ./device/${AOSP_VARIANT}.xml $AOSP_DIR/.repo/local_manifests/roomservice.xml || true