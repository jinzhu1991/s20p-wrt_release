#!/bin/sh
# IPTV 守护 v2
# 修复 v1 的三个缺陷：
#   1. 冷却机制失效 —— state 里 LVL 没真正参与阻断判断
#   2. 开机空跑 —— rc.local 触发时 WAN 还没拿到 IP，直接 exit 后无人再管
#   3. WAN 抖动误判 —— netguard 重拨期间 iptv 必然无 IP，此时不该升级修复级别
#
# 分级修复：
#   L1  ifup iptv
#   L2  强删 eth1.43 -> ubus network reload -> ifup iptv
#   L3  network restart -> ifup iptv
#
# 触发方式：
#   cron 每 2 分钟（奇数分）、rc.local 开机（--boot 带重试等 WAN）、netguard restart 后 FORCE

LOG=/tmp/iptvguard.log
STATE=/tmp/iptvguard.state
COOLDOWN=300
LOCK=/var/run/iptvguard.lock

# Serialize cron and the --boot/FORCE callers; a repair can take >2 minutes.
mkdir -p /var/run
exec 9>"$LOCK"
flock -n 9 || exit 0

log() { echo "$(date '+%F %T') $*" >> "$LOG"; }

# 日志限长
if [ -f "$LOG" ]; then
    SZ=$(wc -c < "$LOG" 2>/dev/null || echo 0)
    [ "$SZ" -gt 262144 ] && { tail -c 131072 "$LOG" > "$LOG.t"; mv "$LOG.t" "$LOG"; }
fi

# ---------- 开机模式：等待 WAN 就绪 ----------
if [ "$1" = "--boot" ]; then
    log "boot: 等待 WAN 就绪（最多 400s）"
    for i in $(seq 1 40); do
        if ip -4 addr show pppoe-wan 2>/dev/null | grep -q "inet " \
           && ip route show default 2>/dev/null | grep -q "dev pppoe-wan"; then
            log "boot: WAN 已就绪（约 $((i*10))s）"
            break
        fi
        sleep 10
    done
fi

# ---------- WAN 未就绪则不动手 ----------
if ! ip -4 addr show pppoe-wan 2>/dev/null | grep -q "inet "; then
    log "跳过: WAN 无 IP"
    exit 0
fi
if ! ip route show default 2>/dev/null | grep -q "dev pppoe-wan"; then
    log "跳过: 无默认路由"
    exit 0
fi
if ! uci -q get network.iptv >/dev/null 2>&1 && ! uci -q get network.pppoe-iptv >/dev/null 2>&1; then
    log "跳过: 未配置 IPTV 接口"
    exit 0
fi

iptv_ip() { ip -4 addr show pppoe-iptv 2>/dev/null | awk '/inet /{print $2; exit}' | cut -d/ -f1; }
iptv_up() { ubus call network.interface.iptv status 2>/dev/null | grep -q '"up": *true'; }

# ---------- 对齐 udpxy / 路由 / IGMP ----------
align_all() {
    IPX="$1"
    [ -z "$IPX" ] && return
    NEED_RESTART=0
    SRC=$(uci -q get udpxy.@udpxy[0].source 2>/dev/null)
    if [ "$SRC" != "$IPX" ]; then
        log "udpxy 源对齐: ${SRC:-空} -> $IPX"
        uci set udpxy.@udpxy[0].source="$IPX"
        uci commit udpxy
        NEED_RESTART=1
    fi
    ip route show 2>/dev/null | grep -q "^239.0.0.0/8 dev pppoe-iptv" || {
        ip route replace 239.0.0.0/8 dev pppoe-iptv 2>/dev/null
        log "补 239.0.0.0/8 路由"
    }
    [ "$(cat /proc/sys/net/ipv4/conf/pppoe-iptv/force_igmp_version 2>/dev/null)" = "2" ] || {
        echo 2 > /proc/sys/net/ipv4/conf/pppoe-iptv/force_igmp_version 2>/dev/null
        log "设置 IGMPv2"
    }
    pgrep -f "udpxy" >/dev/null 2>&1 || NEED_RESTART=1
    if [ "$NEED_RESTART" -eq 1 ]; then
        /etc/init.d/udpxy restart >/dev/null 2>&1
        sleep 2
        pgrep -f "udpxy" >/dev/null 2>&1 \
            && { log "udpxy 已重启（源=$IPX）"; /usr/bin/notify.sh INFO IPTVUDPXY "udpxy 已重启（源=$IPX）"; } \
            || { log "!! udpxy 重启失败"; /usr/bin/notify.sh CRIT IPTVUDPXY "!! udpxy 重启失败"; }
    fi
}

IP=$(iptv_ip)
UP=0
iptv_up && UP=1

if [ -n "$IP" ] && [ "$UP" -eq 1 ]; then
    align_all "$IP"
    rm -f "$STATE"
    exit 0
fi

log "检测异常: ip=${IP:-无} up=$UP"
/usr/bin/notify.sh WARN IPTVDOWN "IPTV 异常：ip=${IP:-无} up=$UP，开始分级修复"

# ---------- 读取状态（LVL 必须从 state 恢复，这是 v1 的 bug）----------
LVL=0
LAST=0
FAILS=0
NEXT=0
if [ -f "$STATE" ]; then
    . "$STATE" 2>/dev/null
    LVL=${LVL:-0}
    LAST=${LAST:-0}
    FAILS=${FAILS:-0}
    NEXT=${NEXT:-0}
fi
NOW=$(date +%s)

# 统一大写 FORCE 判断。FORCE 只做轻量 L1，避免 netguard 刚重启网络后又立刻 L3。
FORCE_V=$(echo "${FORCE:-0}" | tr 'a-z' 'A-Z')
if [ "$NOW" -lt "${NEXT:-0}" ]; then
    log "退避中: 剩 $((NEXT - NOW))s，不执行网络重启"
    exit 0
fi
if [ "$FORCE_V" != "1" ]; then
    ELAPSED=$((NOW - LAST))
    if [ "$ELAPSED" -lt "$COOLDOWN" ]; then
        log "冷却中: 剩 $((COOLDOWN - ELAPSED))s，当前 L$LVL（不重复动作）"
        exit 0
    fi
fi
log "执行修复: L$LVL（COOLDOWN=${COOLDOWN}s FORCE=${FORCE_V}）"

# ---------- 清理野进程 ----------
for P in /proc/[0-9]*; do
    [ -r "$P/cmdline" ] || continue
    C=$(tr '\0' ' ' < "$P/cmdline" 2>/dev/null)
    case "$C" in
        *ipparam*iptvtest*|*ifname*pppoe-iptvtest*)
            PID=${P#/proc/}
            kill -9 "$PID" 2>/dev/null
            log "清理野进程 $PID"
            ;;
    esac
done

# ---------- 单次运行内级联修复：L1 -> L2 -> L3，成功即停 ----------
check_ok() {
    IP=$(iptv_ip)
    UP=0
    iptv_up && UP=1
    [ -n "$IP" ] && [ "$UP" -eq 1 ]
}

START_LVL=$LVL
MAX_LVL=2
[ "$FORCE_V" = "1" ] && MAX_LVL=0
DONE=0

# L1: 仅 ifup（最常见，10 秒内见效）
if [ "$START_LVL" -le 0 ] && [ "$DONE" -eq 0 ]; then
    log "L1: ifup iptv"
    ifup iptv >/dev/null 2>&1
    sleep 12
    check_ok && { log "修复成功（L1）ip=$IP"; /usr/bin/notify.sh WARN IPTVOK "IPTV 已恢复（L1 ifup）ip=$IP"; DONE=1; }
fi

# L2: 重建 eth1.43（解决 DEVICE_CLAIM_FAILED）
if [ "$START_LVL" -le 1 ] && [ "$MAX_LVL" -ge 1 ] && [ "$DONE" -eq 0 ]; then
    log "L2: 重建 eth1.43 + network reload + ifup iptv"
    ip link del eth1.43 2>/dev/null
    sleep 2
    ubus call network reload >/dev/null 2>&1
    sleep 8
    ifup iptv >/dev/null 2>&1
    sleep 15
    check_ok && { log "修复成功（L2）ip=$IP"; /usr/bin/notify.sh WARN IPTVOK "IPTV 已恢复（L2 重建 eth1.43）ip=$IP"; DONE=1; }
fi

# L3: network restart 兜底
if [ "$START_LVL" -le 2 ] && [ "$MAX_LVL" -ge 2 ] && [ "$DONE" -eq 0 ]; then
    log "L3: network restart + ifup iptv（兜底）"
    /etc/init.d/network restart >/dev/null 2>&1
    sleep 25
    ifup iptv >/dev/null 2>&1
    sleep 15
    check_ok && { log "修复成功（L3）ip=$IP"; /usr/bin/notify.sh WARN IPTVOK "IPTV 已恢复（L3 network restart）ip=$IP"; DONE=1; }
fi

if [ "$DONE" -eq 1 ]; then
    align_all "$IP"
    rm -f "$STATE"
    exit 0
fi

# 全部失败：短冷却后逐级重试；连续失败 3 轮后退避 1 小时，避免反复重启全网。
FAILS=$((FAILS + 1))
if [ "$FAILS" -ge 3 ]; then
    NEXT=$((NOW + 3600))
    LVL=0
    FAILS=0
    log "IPTV 连续失败，进入 1 小时退避；期间不再重启网络"
else
    NEXT=0
    LVL=2
fi
echo "LVL=$LVL LAST=$NOW FAILS=$FAILS NEXT=$NEXT" > "$STATE"
log "修复失败（ip=${IP:-无} up=$UP），失败计数=$FAILS，下次退避至=${NEXT:-无}"
/usr/bin/notify.sh CRIT IPTVFAIL "IPTV 修复失败，已限制自动重启频率——需人工检查"
exit 0
