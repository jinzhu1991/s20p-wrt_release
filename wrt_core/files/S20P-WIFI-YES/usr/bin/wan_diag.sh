#!/bin/sh
# WAN 出口诊断 lib v3
#
# ============================================================
# 三级状态（每种状态都有对应处置，不存在"只记录不做事"）
# ============================================================
#   success  链路 L1-L5 健康 + 出网正常
#            处置：无（清零计数）
#
#   warning  链路 L1-L3 健康，但出网异常（上游 ICMP/TCP/HTTP 有问题）
#            这类问题"可能"只是抖动，也可能真的是故障
#            处置：分级递进 —— 每轮做一次无害自愈动作，同时继续取证
#              W1  刷新 conntrack + 重启 dnsmasq（不动 PPPoE）
#              W2  重启 openclash（如果它在跑且是嫌疑）
#              W3  仍未恢复 → 升级 fail，重拨 PPPoE
#            无害动作的成本远低于重拨，所以值得先试
#
#   fail     链路 L1-L3 已断，或 warning 递进到 W3 仍不通
#            处置：立即重拨 PPPoE
#
# ============================================================
# 五层递进诊断
# ============================================================
#   L1 物理层  eth1 carrier
#   L2 会话层  pppoe-wan 设备 + pppd 进程 + ubus up
#   L3 地址层  IPv4 + 默认路由
#   L4 网关层  ping ISP BRAS
#   L5 上游层  ping 公共 DNS（绑 pppoe-wan，绕代理）

WANDIAG_STATE=/tmp/wanwatch.state
W_SUSPECT_LIMIT=3      # warning 连续几轮后升级 fail
REBOOT_COOLDOWN=600    # 两次重拨最小间隔 10 分钟

wan_gw() {
    ip route show default 2>/dev/null | awk '/dev pppoe-wan/{print $3; exit}'
}

wan_ip4() {
    ip -4 addr show pppoe-wan 2>/dev/null | awk '/inet /{print $2; exit}' | cut -d/ -f1
}

# ---------- L1-L5 链路诊断 ----------
# stdout: "<state>:<detail>"   返回: 0=success 1=warning 2=fail
wan_diag() {
    if [ ! -e /sys/class/net/eth1 ]; then
        echo "fail:eth1_missing"; return 2
    fi
    if [ "$(cat /sys/class/net/eth1/carrier 2>/dev/null)" != "1" ]; then
        echo "fail:eth1_no_carrier"; return 2
    fi
    if ! ip link show pppoe-wan >/dev/null 2>&1; then
        echo "fail:pppoe_wan_missing"; return 2
    fi
    if ! pgrep -f "[p]ppd.*pppoe-wan" >/dev/null 2>&1; then
        echo "fail:pppd_not_running"; return 2
    fi
    if ! ubus call network.interface.wan status 2>/dev/null | grep -q '"up": *true'; then
        echo "fail:ppp_session_down"; return 2
    fi

    _ip4=$(wan_ip4)
    if [ -z "$_ip4" ]; then
        echo "fail:no_ipv4"; return 2
    fi
    _gw=$(wan_gw)
    if [ -z "$_gw" ]; then
        echo "fail:no_default_route"; return 2
    fi

    _gw_ok=0
    ping -c 2 -W 2 -I pppoe-wan "$_gw" >/dev/null 2>&1 && _gw_ok=1

    _up_ok=0
    for _t in 223.5.5.5 119.29.29.29 114.114.114.114; do
        if ping -c 2 -W 2 -I pppoe-wan "$_t" >/dev/null 2>&1; then
            _up_ok=1
            break
        fi
    done

    if [ "$_gw_ok" -eq 0 ] && [ "$_up_ok" -eq 0 ]; then
        echo "warning:gw_and_upstream_icmp_blocked($_ip4 via $_gw)"; return 1
    fi
    if [ "$_up_ok" -eq 0 ]; then
        echo "warning:upstream_icmp_blocked(gw_ok)"; return 1
    fi

    echo "success:link_ok($_ip4 via $_gw)"; return 0
}

# ---------- TCP 出口测试（比 ping 可信）----------
wan_egress_test() {
    _sip=$(wan_ip4)
    [ -z "$_sip" ] && return 1
    for _h in 223.5.5.5 119.29.29.29; do
        if nc -w 3 -s "$_sip" "$_h" 53 </dev/null >/dev/null 2>&1; then
            return 0
        fi
    done
    for _h in 223.5.5.5 119.29.29.29; do
        _code=$(curl -s -m 5 --interface pppoe-wan -o /dev/null -w "%{http_code}" "http://$_h/" 2>/dev/null)
        if [ -n "$_code" ] && [ "$_code" != "000" ]; then
            return 0
        fi
    done
    return 1
}

# ---------- 多目标 HTTP 复检（避免单站点误判）----------
# 返回 0=至少一个通  1=全不通
wan_http_multi() {
    _ok=0
    for _u in "http://connect.rom.miui.com/generate_204" \
              "http://www.gstatic.com/generate_204" \
              "http://cp.cloudflare.com/generate_204"; do
        _c=$(curl -s -m 4 --interface pppoe-wan -o /dev/null -w "%{http_code}" "$_u" 2>/dev/null)
        if [ "$_c" = "204" ] || [ "$_c" = "200" ]; then
            _ok=1
            break
        fi
    done
    [ "$_ok" -eq 1 ]
}

wan_http_probe() {
    _u=${1:-http://connect.rom.miui.com/generate_204}
    _c=$(curl -s -m 5 --interface pppoe-wan -o /dev/null -w "%{http_code}" "$_u" 2>/dev/null)
    case "$_c" in 200|204) return 0 ;; esac
    return 1
}

# ---------- warning 级联处置动作 ----------
# 参数: $1 = 当前 warning 轮数（1 起）
# 返回: 0=已处置，继续观察  2=该升级为 fail 重拨了
# 设计原则：从"最无害"到"最有破坏性"递进，每轮只做一级
wan_remedy() {
    _n=${1:-1}
    case "$_n" in
        1)
            # W1 最无害：清 conntrack + 重启 dnsmasq + 多目标复检
            echo "W1: 刷 conntrack + 重启 dnsmasq（不动 PPPoE）"
            if [ -d /proc/net/nf_conntrack ]; then
                :
            fi
            # 清 conntrack（如果工具在）
            if command -v conntrack >/dev/null 2>&1; then
                conntrack -F >/dev/null 2>&1
            else
                # 退路：写 sysctl（部分内核支持）
                [ -w /proc/sys/net/netfilter/nf_conntrack_count ] && \
                    echo 1 > /proc/sys/net/netfilter/nf_conntrack_flush 2>/dev/null
            fi
            /etc/init.d/dnsmasq restart >/dev/null 2>&1
            sleep 3
            # 复检：多目标 + TCP
            if wan_http_multi && wan_egress_test; then
                echo "W1 生效：出网已恢复"
                return 0
            fi
            echo "W1 无效"
            return 0
            ;;
        2)
            # W2 中等：如果 clash 嫌疑，重启它
            echo "W2: 重启 openclash（绕过代理链路）"
            if pgrep -f "openclash/clash" >/dev/null 2>&1; then
                /etc/init.d/openclash restart >/dev/null 2>&1
                sleep 8
            else
                echo "  clash 未运行，跳过"
            fi
            # 复检
            if wan_http_multi && wan_egress_test; then
                echo "W2 生效：出网已恢复"
                return 0
            fi
            echo "W2 无效"
            return 0
            ;;
        *)
            # W3 最后一步：无害手段全试过了，判定需要重拨
            echo "W3: 无害手段已用尽，升级为 fail（重拨 PPPoE）"
            return 2
            ;;
    esac
}

# ---------- 三级状态判定（核心：每级都有处置）----------
# 参数: $1=诊断码(0/1/2)  $2=HTTP探测(0正常/1异常)
# stdout: 一行说明  返回: 0=success 1=warning 2=fail(该重拨)
wan_verdict() {
    _rc=$1
    _http=$2
    _cnt=0; _last_reboot=0
    if [ -f "$WANDIAG_STATE" ]; then
        . "$WANDIAG_STATE" 2>/dev/null
        _cnt=${SUSPECT:-0}
        _last_reboot=${LAST_REBOOT:-0}
    fi
    _now=$(date +%s)

    # ===== fail: 链路层已断 -> 立即重拨，但要过冷却 =====
    if [ "$_rc" -eq 2 ]; then
        _left=$((REBOOT_COOLDOWN - (_now - _last_reboot)))
        echo "SUSPECT=0 LAST_REBOOT=$_last_reboot" > "$WANDIAG_STATE"
        echo "fail:link_dead"
        return 2
    fi

    # ===== success =====
    if [ "$_rc" -eq 0 ] && [ "$_http" -eq 0 ]; then
        if [ "$_cnt" -gt 0 ]; then
            echo "success:recovered(此前warning $_cnt 轮)"
        else
            echo "success:all_ok"
        fi
        echo "SUSPECT=0 LAST_REBOOT=$_last_reboot" > "$WANDIAG_STATE"
        return 0
    fi

    # ===== warning: 链路健康但出网异常 -> 递进处置 =====
    # 先复检：如果多目标 + TCP 都通，说明是瞬时抖动，不处置也不计数
    if wan_egress_test && wan_http_multi; then
        echo "SUSPECT=$_cnt LAST_REBOOT=$_last_reboot" > "$WANDIAG_STATE"
        echo "warning:transient_ok(${_cnt}轮已复检通过,不处置)"
        return 1
    fi

    # 确实出不去 -> 轮次递增并递进处置
    _cnt=$((_cnt + 1))
    echo "SUSPECT=$_cnt LAST_REBOOT=$_last_reboot" > "$WANDIAG_STATE"

    _act=$(wan_remedy "$_cnt")
    _arc=$?

    if [ "$_arc" -eq 2 ]; then
        _left=$((REBOOT_COOLDOWN - (_now - _last_reboot)))
        if [ "$_left" -gt 0 ]; then
            echo "warning:remedy_exhausted_but_cooldown(剩${_left}s)"
            echo "SUSPECT=$_cnt LAST_REBOOT=$_last_reboot" > "$WANDIAG_STATE"
            return 1
        fi
        echo "SUSPECT=0 LAST_REBOOT=$_now" > "$WANDIAG_STATE"
        echo "fail:remedy_exhausted_after_${_cnt}_rounds"
        return 2
    fi

    echo "warning:W${_cnt}_done($_act)"
    return 1
}
