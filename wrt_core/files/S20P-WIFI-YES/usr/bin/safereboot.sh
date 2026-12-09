#!/bin/sh
# 安全重启：显式 sync + 停写入服务 + 卸载外置盘，再 reboot
# 2026-12-05 —— 原 autoreboot 直接 reboot，日志显示 eMMC 每次开机 recovery complete
LOG="$(/usr/bin/logdir)/reboot.log"
mkdir -p "$(dirname "$LOG")" 2>/dev/null
log() { echo "$(date '+%F %T') $*" >> "$LOG"; }

log "SAFE REBOOT begin: sync + stop writers + umount"
/usr/bin/notify.sh INFO REBOOT "路由器开始安全重启（每日计划任务）"

# 0) 如果定时备份正在跑，最多等 10 分钟；仍占用则放弃本次重启，避免备份损坏。
i=0
while [ -d /var/run/router-backup.lock ] && [ "$i" -lt 60 ]; do
    [ "$i" -eq 0 ] && log "backup lock present; waiting up to 10 minutes"
    sleep 10
    i=$((i + 1))
done
if [ -d /var/run/router-backup.lock ]; then
    log "backup still running after 10 minutes; aborting reboot to protect backup"
    exit 1
fi

# 1) 先把脏页落盘（两次 sync 是惯例，第二次等第一次完成）
sync; sync

# 2) 停掉会持续写盘的服务，避免 umount 时 busy
for svc in openclash aria2 samba4 dockerd ysp-live; do
    [ -x "/etc/init.d/$svc" ] && /etc/init.d/"$svc" stop >/dev/null 2>&1
done
sleep 2

# 3) 卸载外置盘；无法干净卸载时放弃重启，避免 lazy unmount 后仍有写入者。
umount_failed=0
for mnt in /mnt/sd /mnt/sda1; do
    mountpoint -q "$mnt" 2>/dev/null || continue
    if umount "$mnt" 2>/dev/null; then
        log "umount $mnt OK"
    else
        log "!! umount $mnt FAILED; aborting reboot"
        umount_failed=1
    fi
done
if [ "$umount_failed" -ne 0 ]; then
    for svc in openclash aria2 samba4 dockerd ysp-live; do
        [ -x "/etc/init.d/$svc" ] && /etc/init.d/"$svc" start >/dev/null 2>&1
    done
    log "SAFE REBOOT aborted: external storage is still busy"
    exit 1
fi

sync
log "SAFE REBOOT: calling reboot"
exec /sbin/reboot
