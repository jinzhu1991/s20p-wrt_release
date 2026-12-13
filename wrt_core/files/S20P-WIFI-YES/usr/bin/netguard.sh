#!/bin/sh
# 网络守护 v8
#   本地检查   每 5 分钟（零网络，cron */5）
#   探测周期   健康 10 分钟 / 故障 5 分钟（= 每个 tick）
#   高温报警   每 5 分钟检查，超阈值才写（原 20 分钟 CSV 记录已取消）
#   WAN IP / IPv6 变化 -> 触发 DDNS
#   USB 端口卡死（开机 15 分钟内无 sd 设备）-> 复位 xHCI
#   SSD 健康   每 6 小时读一次 SMART，异常才推送（平时只写一行日志）
#   日志写 USB（自动探测任意 /dev/sdX 挂载点），无 USB 则 /tmp，绝不写 eMMC
PROBE_IV=600
PROBE_FAST=300
TEMP_IV=300
DOM_URL="http://connect.rom.miui.com/generate_204"
EXT_URL="http://www.gstatic.com/generate_204"

DIAGLIB=/usr/bin/wan_diag.sh
[ -f "$DIAGLIB" ] && . "$DIAGLIB"

STATE=/tmp/netguard.state
LOG=/tmp/netguard.log
LOGDIR=/tmp
for m in $(awk '$1 ~ /^\/dev\/sd/ {print $2}' /proc/mounts 2>/dev/null); do
    if mkdir -p "$m/logs" 2>/dev/null && [ -w "$m/logs" ]; then
        LOG="$m/logs/netguard.log"; LOGDIR="$m/logs"; break
    fi
done
log() { echo "$(date '+%F %T') $*" >> "$LOG"; }

# One netguard at a time: probes/remedies can take longer than the 5m cron.
mkdir -p /var/run
exec 9>/var/run/netguard.lock
flock -n 9 || exit 0

WANF=0; NETQF=0; CLASHF=0; MODE=OK; NEXTP=0; NEXTT=0; STOPPED=0; RETRY=0; WRST=0; CRST=0; DDF=0; DDRST=0
PFAIL=0   # 链路健康但出网失败的连续轮数（fail-open 判据）
LASTWAN=""; LASTWAN6=""; XHRST=0; NOUSB=0; PFAIL=0
NEXTS=0; REALLOC_LAST=0; CRC_LAST=0   # SSD SMART 巡检周期与基线
[ -f "$STATE" ] && . "$STATE"
T=$(date +%s)
setmode() {
    [ "$1" = "$MODE" ] && return
    log "STATE $MODE -> $1  $2"
    # 状态切换推送（恢复也推，让用户知道自动修复生效）
    /usr/bin/notify.sh WARN NETSTATE "网络状态 $MODE -> $1：$2"
    MODE=$1
}
COUNTED=0

# ---- DDNS 记录与实际 IP 不一致 -> 补触发（开机竞态兜底）----
# DDNS 兜底：判据改为"updater 进程是否存活"
# 原实现比对 /var/run/ddns/*.ip 与真实地址，但该文件在更新成功后并不总会重写，
# 导致长期误判 stale、DDRST 两次用尽后永久空转（2026-11-29 实测 DDF=12/DDRST=2）。
# IP 变化的可靠触发由下方 LASTWAN 比对负责，这里只兜"进程死了"。
# Only watchdog DDNS when at least one DDNS section is enabled.
DDNS_ENABLED=$(uci -q show ddns 2>/dev/null | grep -c "enabled='1'")
[ -z "$DDNS_ENABLED" ] && DDNS_ENABLED=0
if [ "$DDNS_ENABLED" -gt 0 ]; then
    DDNS_N=$(pgrep -f "[d]ynamic_dns_updater" 2>/dev/null | wc -l)
    [ -z "$DDNS_N" ] && DDNS_N=0
    if [ "$DDNS_N" -lt "$DDNS_ENABLED" ]; then
        DDF=$((DDF+1))
        if [ "$DDF" -ge 2 ] && [ "$DDRST" -lt 3 ]; then
            log "DDNS updater 存活数=$DDNS_N(<2) 连续 ${DDF} 次, restart ddns (#$((DDRST+1)))"
            /usr/bin/notify.sh WARN DDNS "DDNS 更新进程异常，自动重启 (#$((DDRST+1)))"
            /etc/init.d/ddns restart >/dev/null 2>&1
            DDF=0; DDRST=$((DDRST+1))
        fi
    else
        DDF=0; DDRST=0
    fi
else
    DDF=0; DDRST=0
fi

# ---- 有 sd 设备但未挂载 -> 自动挂载（USB 重新枚举后设备名会变）----
if ls /dev/sd? >/dev/null 2>&1 && ! mount | grep -qE " /mnt/(sd|sda1) "; then
    block mount >/dev/null 2>&1
    sleep 2
    mount | grep -qE " /mnt/(sd|sda1) " && log "sd 设备存在但未挂载，已自动 block mount"
fi

# ---- USB 端口卡死自愈：连续 2 次无 sd 设备即复位 xHCI（每轮最多 2 次）----
# Only do this when /mnt/sd is actually configured; otherwise a router with
# no USB disk would reset xHCI pointlessly.
if grep -qE "target '(/mnt/sd|/mnt/sda1)'" /etc/config/fstab 2>/dev/null; then
    if ls /dev/sd? >/dev/null 2>&1; then
        NOUSB=0
    else
        NOUSB=$((NOUSB+1))
        if [ "$NOUSB" -ge 2 ] && [ "$XHRST" -lt 2 ]; then
            log "USB: no device for ${NOUSB} checks, reset xhci (#$((XHRST+1)))"
            /usr/bin/notify.sh CRIT USBRESET "USB 设备丢失，复位 xHCI (#$((XHRST+1)))"
            echo 11200000.usb > /sys/bus/platform/drivers/xhci-mtk/unbind 2>/dev/null
            sleep 3
            echo 11200000.usb > /sys/bus/platform/drivers/xhci-mtk/bind 2>/dev/null
            sleep 10
            /sbin/block mount >/dev/null 2>&1
            [ -x /usr/bin/usb-mode ] && /usr/bin/usb-mode apply >/dev/null 2>&1
            XHRST=$((XHRST+1)); NOUSB=0
            log "USB: after reset dev=$(ls /dev/sd? 2>/dev/null | tr "\n" " ")"
        fi
    fi
else
    NOUSB=0
fi
# ---- 本地检查 ----
WAN_L=0
ip -4 addr show pppoe-wan 2>/dev/null | grep -q "inet " \
  && ip route show default 2>/dev/null | grep -q "dev pppoe-wan" && WAN_L=1

CLASH_L=0
pgrep -f "openclash/clash" >/dev/null 2>&1 && CLASH_L=1
# 维护模式：/etc/.no_openclash 存在时不判定 clash 故障、不自动重启
if [ -f /etc/.no_openclash ]; then CLASH_L=1; fi
API=$(curl -s -m 2 -o /dev/null -w "%{http_code}" http://127.0.0.1:9090/version 2>/dev/null)
[ "$API" = "000" ] && CLASH_L=0
[ -f /etc/.no_openclash ] && CLASH_L=1
# 开机宽限期：启动后 8 分钟内 WAN 未就绪属正常，不计数（避免误重拨打断 IPTV）
UP_SEC=$(cut -d. -f1 /proc/uptime 2>/dev/null || echo 99999)
GRACE=480
if [ "$UP_SEC" -lt "$GRACE" ]; then
    [ "$WAN_L" -eq 0 ] && log "开机宽限期(${UP_SEC}s<${GRACE}s): WAN 未就绪，暂不计数"
else
    [ "$WAN_L" -eq 0 ] && { WANF=$((WANF+1)); COUNTED=1; setmode WAN "no pppoe/route count=$WANF"; }
fi

# ---- WAN IP / IPv6 变化 -> 触发 DDNS ----
WANIP=$(ip -4 addr show pppoe-wan 2>/dev/null | awk '/inet /{print $2; exit}')
WAN6=$(ip -6 addr show pppoe-wan scope global 2>/dev/null | awk '/inet6/{print $2; exit}')
if [ -n "$WANIP" ] || [ -n "$WAN6" ]; then
    if [ "$WANIP" != "$LASTWAN" ] || [ "$WAN6" != "$LASTWAN6" ]; then
        if [ -n "$LASTWAN" ] || [ -n "$LASTWAN6" ]; then
            log "WAN IP changed: ${LASTWAN:-?} -> $WANIP / ${LASTWAN6:-?} -> $WAN6, 触发 DDNS"
            /usr/bin/notify.sh WARN WANIP "WAN IP 变化：${LASTWAN:-?} -> $WANIP，已触发 DDNS"
            /etc/init.d/ddns restart >/dev/null 2>&1
        fi
        LASTWAN=$WANIP; LASTWAN6=$WAN6
    fi
fi

# ---- tailscale 子网规则自愈 ----
# tailscaled 启动/重启、network reload、hotplug 事件都可能清空 table 52 的子网路由，
# 或冲掉 pref 900/905 规则；一旦缺失，PEER_LAN_SUBNET 会落到 pppoe-wan 默认路由发往公网。
# 这里只做一次极轻的计数比对（规则数 vs 子网数+1），缺了就跑 ts-route-fix 补齐。
if ip link show tailscale0 >/dev/null 2>&1; then
    SUBNETS=$(ip -4 route show table 52 2>/dev/null | awk '$1 ~ /\// && $1 != "100.64.0.0/10"' | wc -l)
    R905=$(ip -4 rule show 2>/dev/null | grep -c 'to .* lookup 52')
    if [ "${R905:-0}" -lt $((SUBNETS + 1)) ]; then
        log "ts 子网规则缺失（规则 $R905 < 子网 $SUBNETS +1），重跑 ts-route-fix"
        /usr/bin/notify.sh WARN TSROUTE "Tailscale 子网规则被冲掉，已自动修复"
        /usr/bin/ts-route-fix >/dev/null 2>&1
    fi
fi

# ---- 到点才探测（三级状态：success / warning / fail）----
if [ "$T" -ge "$NEXTP" ] && [ "$WAN_L" -eq 1 ] && [ "$UP_SEC" -ge "$GRACE" ]; then

    DIAG_OUT=$(wan_diag); DIAG_RC=$?
    if wan_http_probe "$DOM_URL"; then HTTP_RC=0; else HTTP_RC=1; fi
    VERDICT=$(wan_verdict "$DIAG_RC" "$HTTP_RC"); VRC=$?

    case "$VRC" in
        0)
            WANF=0; NETQF=0; PFAIL=0
            [ "$MODE" != "OK" ] && setmode OK "$VERDICT"
            if [ -f /etc/.no_openclash ]; then
                NEXTP=$((T+PROBE_IV))
            elif [ "$STOPPED" -eq 0 ]; then
                EXT=$(curl -s -m 8 -o /dev/null -w "%{http_code}" "$EXT_URL" 2>/dev/null)
                if [ "$EXT" != "204" ]; then
                    NEXTP=$((T+PROBE_FAST)); CLASHF=$((CLASHF+1)); COUNTED=1
                    setmode CLASH "foreign=$EXT count=$CLASHF (下次 5 分钟)"
                else
                    CLASHF=0; CRST=0; NEXTP=$((T+PROBE_IV))
                fi
            else
                NEXTP=$((T+PROBE_IV))
            fi
            ;;
        1)
            NEXTP=$((T+PROBE_FAST)); COUNTED=1; WANF=0
            NETQF=$((NETQF+1))
            # 只有"链路层完全健康(_rc=0)且出网失败"才算代理故障候选。
            # _rc=1 的链路可疑不该走 fail-open，那是 W3/重拨的职责。
            case "$VERDICT" in
                warning:transient_ok*) PFAIL=0 ;;
                *)
                    case "$DIAG_OUT" in success:*) PFAIL=$((PFAIL+1)) ;; *) PFAIL=0 ;; esac
                    ;;
            esac
            setmode WARN "$VERDICT (不重拨)"
            log "[WARN] $VERDICT | diag=$DIAG_OUT | PFAIL=$PFAIL"
            ;;
        2)
            NEXTP=$((T+PROBE_FAST)); COUNTED=1
            WANF=$((WANF+3))
            setmode WAN "fail: $VERDICT"
            log "[FAIL] $VERDICT | diag=$DIAG_OUT"
            ;;
        *)
            NEXTP=$((T+PROBE_FAST)); COUNTED=1
            setmode WAN "unknown=$VRC"
            ;;
    esac
fi

# ---- clash 本地异常（未计数时补计）----
# clash 本地异常必须独立计数：即使本轮 probe 已计入 COUNTED，
# 也不能因为"WAN 探测成功"就放过"clash 本地挂了"的情况。
if [ "$STOPPED" -eq 0 ] && [ "$CLASH_L" -eq 0 ] && [ ! -f /etc/.no_openclash ]; then
    CLASHF=$((CLASHF+1)); COUNTED=1
    [ "$T" -ge "$NEXTP" ] && NEXTP=$((T+PROBE_FAST))
    setmode CLASH "local unhealthy api=$API count=$CLASHF"
fi

# ---- 动作判定 ----
if [ "$STOPPED" -eq 1 ]; then
    RETRY=$((RETRY+1))
    if [ "$PFAIL" -ge 6 ]; then
        log "ALERT fail-open 已持续 6 轮（约 30 分钟），需人工介入检查订阅/节点"
        /usr/bin/notify.sh CRIT FAILOPEN_LONG "ALERT：fail-open 已持续约 30 分钟，需人工介入"
        PFAIL=0
    fi
    if [ "$RETRY" -ge 30 ]; then
        log "ACTION try start openclash (fail-open 恢复尝试)"
        /usr/bin/notify.sh INFO CLASHRECOVER "尝试恢复 OpenClash（fail-open 后重试）"
        /etc/init.d/openclash start >/dev/null 2>&1
        RETRY=0; STOPPED=0; NEXTP=0
    fi
else
    if [ "$WANF" -ge 2 ]; then
        if [ "$WRST" -lt 2 ]; then
            log "ACTION ifup wan (第 $((WRST+1)) 次)"
        /usr/bin/notify.sh WARN WANRESET "WAN 断线，自动重拨 (第 $((WRST+1)) 次)"
            ifup wan >/dev/null 2>&1; WRST=$((WRST+1)); WANF=0
        else
            log "ACTION network restart (多次重拨无效)"
            /usr/bin/notify.sh CRIT NETRST "多次重拨无效，执行 network restart（IPTV 可能短暂中断）"
            /etc/init.d/network restart >/dev/null 2>&1; WRST=0; WANF=0
            # network restart 会重建 eth1.43，可能导致 IPTV 起不来；延迟触发守护重拨
            ( sleep 30; FORCE=1 /usr/bin/iptvguard.sh ) >/dev/null 2>&1 &
        fi
    fi
    # ---- fail-open：链路健康但连续多轮出不去，判定为代理层故障 ----
    # 重拨治不了代理问题（只会打断 IPTV），正确动作是停掉 clash 回退直连。
    # 阈值 3 轮 x 5 分钟 ≈ 15 分钟，由 success 清零，避免间歇故障误停。
    if [ "$PFAIL" -ge 3 ] && [ "$STOPPED" -eq 0 ] && [ ! -f /etc/.no_openclash ]; then
        log "ACTION openclash stop (链路健康但连续 ${PFAIL} 轮出网失败，fail-open 回退直连)"
        /usr/bin/notify.sh CRIT FAILOPEN "OpenClash 出网连续失败，已 fail-open 回退直连（需检查订阅/节点）"
        /etc/init.d/openclash stop >/dev/null 2>&1
        STOPPED=1; RETRY=0; PFAIL=0; CLASHF=0; CRST=0
        NEXTP=$((T+PROBE_IV))
    fi
    if [ "$CLASHF" -ge 2 ]; then
        if [ "$CRST" -lt 3 ]; then
            log "ACTION openclash restart (第 $((CRST+1)) 次)"
            /usr/bin/notify.sh WARN CLASHRESTART "OpenClash 异常，自动重启 (第 $((CRST+1)) 次)"
            /etc/init.d/openclash restart >/dev/null 2>&1
            CRST=$((CRST+1)); CLASHF=0; NEXTP=$((T+PROBE_FAST))
        else
            log "ACTION openclash stop (fail-open，重启 $CRST 次无效)"
            /usr/bin/notify.sh CRIT FAILOPEN "OpenClash 重启 $CRST 次无效，已 fail-open 停掉"
            /etc/init.d/openclash stop >/dev/null 2>&1
            STOPPED=1; CLASHF=0; CRST=0; RETRY=0
        fi
    fi
fi

# ---- 高温报警（事件驱动：只在超阈值时写，平时零写入）----
# 2026-12-05 用户要求取消温度 CSV 常驻记录，改为高温才报警。
# 阈值取 CPU 70C / PHY 75C（当前实测 CPU 44C、PHY 60/61C，留出安全余量避免误报）。
# 每轮 netguard（5 分钟）顺带读一次 sysfs，只读不写盘。
if [ "$T" -ge "$NEXTT" ]; then
    NEXTT=$((T+TEMP_IV))
    CPU_C=$(( $(cat /sys/class/thermal/thermal_zone0/temp 2>/dev/null || echo 0)/1000 ))
    PHY5_C=$(( $(cat /sys/class/hwmon/hwmon1/temp1_input 2>/dev/null || echo 0)/1000 ))
    PHY7_C=$(( $(cat /sys/class/hwmon/hwmon2/temp1_input 2>/dev/null || echo 0)/1000 ))
    if [ "$CPU_C" -ge 70 ] || [ "$PHY5_C" -ge 75 ] || [ "$PHY7_C" -ge 75 ]; then
        log "HIGH TEMP cpu=${CPU_C}C phy05=${PHY5_C}C phy07=${PHY7_C}C load=$(cut -d' ' -f1 /proc/loadavg)"
        /usr/bin/temp-alert.sh "$CPU_C" "$PHY5_C" "$PHY7_C" >/dev/null 2>&1
    fi
fi

# ---- SSD 健康巡检（每 6 小时读一次 SMART，异常才推送）----
# 2026-12-05 新增（用户确认）。判据与动作：
#   PASSED -> FAIL          : CRIT，硬盘可能即将失效
#   重映射扇区增加            : CRIT，出现新增坏块
#   温度 >= 60C             : WARN，散热/长时间负载
#   CRC 错误增加              : WARN，多为 USB 线缆/接口问题（非盘体）
# 平时每 6 小时只写一行日志，写 USB 不写 eMMC；基线存 STATE，重启不清零。
if [ "$T" -ge "${NEXTS:-0}" ]; then
    NEXTS=$((T+21600))
    SMARTCTL=/usr/sbin/smartctl
    # 基线必须持久化：/tmp 重启即清空，若坏块数 >0 会在每次开机误报 CRIT
    SSD_BASE="$LOGDIR/.ssd_smart"
    REALLOC_LAST=0
    CRC_LAST=0
    if [ -f "$SSD_BASE" ]; then
        value=$(sed -n 's/^REALLOC_LAST=//p' "$SSD_BASE" 2>/dev/null | head -1)
        case "$value" in ''|*[!0-9]*) ;; *) REALLOC_LAST=$value ;; esac
        value=$(sed -n 's/^CRC_LAST=//p' "$SSD_BASE" 2>/dev/null | head -1)
        case "$value" in ''|*[!0-9]*) ;; *) CRC_LAST=$value ;; esac
    fi
    PART=$(awk '$2=="/mnt/sd"||$2=="/mnt/sda1"{print $1; exit}' /proc/mounts 2>/dev/null)
    if [ -x "$SMARTCTL" ] && [ -n "$PART" ] && [ -b "$PART" ]; then
        DISK="/dev/$(basename "$(readlink -f "/sys/class/block/$(basename "$PART")/..")" 2>/dev/null)"
        SM=$("$SMARTCTL" -H -A -d sat "$DISK" 2>/dev/null)
        if [ -n "$SM" ]; then
            echo "$SM" | grep -q "PASSED" && S_HEALTH=OK || S_HEALTH=FAIL
            S_REALLOC=$(echo "$SM" | awk '$2=="Reallocated_Sector_Ct"{print $10; exit}')
            S_TEMP=$(echo "$SM" | awk '$2=="Airflow_Temperature_Cel"||$2=="Temperature_Celsius"{print $10; exit}')
            S_WEAR=$(echo "$SM" | awk '$2=="Wear_Leveling_Count"{print $10; exit}')
            S_CRC=$(echo "$SM" | awk '$2=="UDMA_CRC_Error_Count"{print $10; exit}')
            [ -z "$S_REALLOC" ] && S_REALLOC=0
            [ -z "$S_CRC" ] && S_CRC=0
            [ -z "$S_TEMP" ] && S_TEMP=0
            log "SSD health=$S_HEALTH realloc=$S_REALLOC wear=$S_WEAR temp=${S_TEMP}C crc=$S_CRC disk=$DISK"
            if [ "$S_HEALTH" != "OK" ]; then
                /usr/bin/notify.sh CRIT SSDHEALTH "SSD 健康自检未通过（$DISK），请尽快备份数据"
            elif [ "$S_REALLOC" -gt "$REALLOC_LAST" ]; then
                /usr/bin/notify.sh CRIT SSDHEALTH "SSD 新增坏块：重映射扇区 $REALLOC_LAST -> $S_REALLOC（$DISK）"
            elif [ "$S_TEMP" -ge 60 ]; then
                /usr/bin/notify.sh WARN SSDHEALTH "SSD 温度偏高：${S_TEMP}C（阈值 60C）"
            elif [ "$S_CRC" -gt "$CRC_LAST" ]; then
                /usr/bin/notify.sh WARN SSDCRC "SSD 链路 CRC 错误增加：$CRC_LAST -> $S_CRC（检查 USB 线/接口）"
            fi
            REALLOC_LAST=$S_REALLOC; CRC_LAST=$S_CRC
            ssd_tmp="$SSD_BASE.tmp.$$"
            ( umask 077; printf 'REALLOC_LAST=%s\nCRC_LAST=%s\n' "$REALLOC_LAST" "$CRC_LAST" > "$ssd_tmp" ) && \
                mv -f "$ssd_tmp" "$SSD_BASE" 2>/dev/null || rm -f "$ssd_tmp" 2>/dev/null
        else
            log "SSD SMART 读取失败（$DISK）"
        fi
    fi
fi

echo "WANF=$WANF NETQF=$NETQF CLASHF=$CLASHF MODE=$MODE NEXTP=$NEXTP NEXTT=$NEXTT STOPPED=$STOPPED RETRY=$RETRY WRST=$WRST CRST=$CRST LASTWAN=$LASTWAN LASTWAN6=$LASTWAN6 XHRST=$XHRST NOUSB=$NOUSB DDF=$DDF DDRST=$DDRST PFAIL=$PFAIL NEXTS=$NEXTS" > "$STATE"
[ -f "$LOG" ] && [ "$(wc -c < "$LOG")" -gt 1048576 ] && { tail -c 524288 "$LOG" > "$LOG.t"; mv "$LOG.t" "$LOG"; }
exit 0
