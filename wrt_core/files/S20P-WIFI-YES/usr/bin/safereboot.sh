#!/bin/sh
# 安全重启：显式 sync + 停写入服务 + 卸载外置盘，再 reboot
# 2026-12-05 —— 原 autoreboot 直接 reboot，日志显示 eMMC 每次开机 recovery complete
LOG="$(/usr/bin/logdir)/reboot.log"
mkdir -p "$(dirname "$LOG")" 2>/dev/null
log() { echo "$(date '+%F %T') $*" >> "$LOG"; }

log "SAFE REBOOT begin: sync + stop writers + umount"
/usr/bin/notify.sh INFO REBOOT "路由器开始安全重启（每日计划任务）"

# 1) 先把脏页落盘（两次 sync 是惯例，第二次等第一次完成）
sync; sync

# 2) 停掉会持续写盘的服务，避免 umount 时 busy
for svc in openclash aria2 samba4; do
    [ -x "/etc/init.d/$svc" ] && /etc/init.d/"$svc" stop >/dev/null 2>&1
done
sleep 2

# 3) 卸载外置盘（正常卸载；失败则 lazy 卸载，避免卡住重启）
if mountpoint -q /mnt/sd 2>/dev/null; then
    if umount /mnt/sd 2>/dev/null; then
        log "umount /mnt/sd OK"
    else
        umount -l /mnt/sd 2>/dev/null && log "umount -l /mnt/sd (lazy)" || log "!! umount /mnt/sd FAILED"
    fi
fi

sync
log "SAFE REBOOT: calling reboot"
exec /sbin/reboot
