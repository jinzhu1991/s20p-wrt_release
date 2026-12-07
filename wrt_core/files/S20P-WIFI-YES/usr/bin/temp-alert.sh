#!/bin/sh
# 高温报警 v4 - 委托给统一通知链路 notify.sh
# 保留：一小时防抖（netguard 每 5 分钟调用，超阈值只在整点小时内首次推）
# 日志本地记录 + webhook 推送 + 三级回退 全部由 notify.sh 统一处理
CPU=$1; P5=$2; P7=$3
STAMP=$(date '+%F %H')
LAST=$(cat /tmp/temp-alert.lasthour 2>/dev/null)
if [ "$STAMP" = "$LAST" ]; then
    exit 0
fi
echo "$STAMP" > /tmp/temp-alert.lasthour
MSG="路由器告警：高温 cpu=${CPU}C phy05=${P5}C phy07=${P7}C load=$(cut -d' ' -f1 /proc/loadavg)"
/usr/bin/notify.sh CRIT HIGHTEMP "$MSG"
