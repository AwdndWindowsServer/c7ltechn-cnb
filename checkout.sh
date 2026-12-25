#!/bin/bash
AOSP_DIR=/workspace/aosp
touch $AOSP_DIR/syncing
echo "$(date +%Y-%m-%d-%H:%M:%S) checkout branch $AOSP_BRANCH" | tee -a $AOSP_DIR/syncing
cd $AOSP_DIR

# 添加repo sync重试逻辑，防止网络抖动导致repo sync失败
MAX_RETRY=10
RETRY_COUNT=0
while [ $RETRY_COUNT -lt $MAX_RETRY ]; do
    repo sync -c -j${CPU_CORES_SYNC:-4} --force-sync && break
    RETRY_COUNT=$((RETRY_COUNT + 1))
    echo "$(date +%Y-%m-%d-%H:%M:%S) repo sync failed, retry $RETRY_COUNT/$MAX_RETRY..."
    sleep 10
done
if [ $RETRY_COUNT -eq $MAX_RETRY ]; then
    echo "$(date +%Y-%m-%d-%H:%M:%S) repo sync failed after $MAX_RETRY retries, exiting."
    rm -rf $AOSP_DIR/syncing
    exit 1
fi
echo "$(date +%Y-%m-%d-%H:%M:%S) fetch lfs start" 
repo forall -c 'git lfs pull' 
echo "$(date +%Y-%m-%d-%H:%M:%S) fetch lfs end" | tee -a $AOSP_DIR/syncing
cd -
