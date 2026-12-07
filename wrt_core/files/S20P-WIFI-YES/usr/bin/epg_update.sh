#!/bin/sh
# EPG 三源合并更新 v5 —— 修复时区错乱
#   v4 问题：epg.pw 用「北京时间 +0000」，播放器按 UTC 解析整体偏 8 小时；
#            peterh 用「北京时间 +0800」正确，laobai 用「UTC +0000」正确。
#            三源混合导致同一节目出现两个时间，"节目对不上"。
#   v5 方案：读取每个源时按源特性归一化到 +0800 北京时间数字：
#            epg.pw   : 数字即北京时间，直接改写标签 +0000 -> +0800
#            peterh   : 已是 +0800，不动
#            laobai   : 数字是 UTC，需 +8 小时并改标签 -> +0800
# 策略：按播单 tvg-id 精确裁剪；任一源失败不影响其他；结果不达标不覆盖

RAW1="/tmp/epg_pw.xml"; RAW2="/tmp/epg_ph.xml"; RAW3="/tmp/epg_lb.xml"
if [ -f /opt/share/iptv/iptv.template.m3u ]; then TPL=/opt/share/iptv/iptv.template.m3u; else TPL=/root/iptv.template.m3u; fi
OUT="/www/iptv/epg.xml"
LOG="$(/usr/bin/logdir)/epg.log"

log(){ echo "$(date '+%F %T') $*" >> "$LOG"; }
[ -f "$LOG" ] && [ "$(wc -c < "$LOG")" -gt 131072 ] && { tail -c 65536 "$LOG" > "$LOG.t"; mv "$LOG.t" "$LOG"; }

fetch(){
    _u="$1"; _o="$2"; _min="$3"
    curl -sL --noproxy '*' -m 90 -o "$_o" "$_u" 2>/dev/null
    [ -s "$_o" ] || return 1
    grep -q '<tv' "$_o" || return 1
    _s=$(wc -c < "$_o")
    [ "$_s" -gt "$_min" ] || return 1
    return 0
}

OK=0
fetch "https://epg.pw/xmltv/epg_CN.xml" "$RAW1" 500000 && OK=$((OK+1))
fetch "https://peterhchina.github.io/iptv/EPG.xml" "$RAW2" 100000 && OK=$((OK+1))
fetch "https://laobaiepg.laobaitv.net/guide_mainland.xml" "$RAW3" 100000 && OK=$((OK+1))
[ "$OK" -eq 0 ] && { log "三源全部失败，保留旧 EPG"; exit 1; }

mkdir -p "$(dirname "$OUT")"
IDS=$(grep -oE 'tvg-id="[^"]+"' "$TPL" 2>/dev/null | sed 's/tvg-id="//;s/"//' | sort -u)
CNT=$(echo "$IDS" | grep -c .)
[ "$CNT" -lt 20 ] && { log "播单有效 id 仅 $CNT，放弃"; exit 1; }
printf '%s\n' "$IDS" > /tmp/epg_ids.txt

python3 - "$OUT.new" <<'PY'
import sys,re,os,datetime
out=sys.argv[1]
ids=set(x.strip() for x in open('/tmp/epg_ids.txt') if x.strip())
# (文件, 时区处理模式)
#   pw  : 数字是北京时间但标 +0000 -> 只改标签
#   ph  : 正确 +0800，不动
#   lb  : 数字是 UTC -> +8 小时后改标签
SRC=[('/tmp/epg_pw.xml','relabel'),('/tmp/epg_ph.xml','keep'),('/tmp/epg_lb.xml','shift8')]
have=set(); chans=[]; progs=[]; fixed=0; shifted=0

def norm_time(tag, mode):
    global fixed, shifted
    def repl(m):
        global fixed, shifted
        dt=m.group(1); tz=m.group(2)
        if mode=='relabel':
            if tz=='+0000': fixed+=1
            return 'start="'+dt+' +0800"'
        if mode=='shift8':
            # 数字是 UTC，转北京时间
            try:
                d=datetime.datetime.strptime(dt,'%Y%m%d%H%M%S')+datetime.timedelta(hours=8)
                shifted+=1
                return 'start="'+d.strftime('%Y%m%d%H%M%S')+' +0800"'
            except ValueError:
                return 'start="'+dt+' +0800"'
        return m.group(0)  # keep
    tag=re.sub(r'start="(\d{14})\s*([+\-]\d{4})"',repl,tag)
    def repl2(m):
        global fixed, shifted
        dt=m.group(1); tz=m.group(2)
        if mode=='relabel':
            return 'stop="'+dt+' +0800"'
        if mode=='shift8':
            try:
                d=datetime.datetime.strptime(dt,'%Y%m%d%H%M%S')+datetime.timedelta(hours=8)
                return 'stop="'+d.strftime('%Y%m%d%H%M%S')+' +0800"'
            except ValueError:
                return 'stop="'+dt+' +0800"'
        return m.group(0)
    return re.sub(r'stop="(\d{14})\s*([+\-]\d{4})"',repl2,tag)

for f,mode in SRC:
    if not (os.path.exists(f) and os.path.getsize(f)>1000): continue
    data=open(f,encoding='utf-8',errors='replace').read()
    for m in re.finditer(r'<channel id="([^"]+)">.*?</channel>',data,re.S):
        cid=m.group(1)
        if cid in ids and cid not in have:
            chans.append(m.group(0)); have.add(cid)
    for m in re.finditer(r'<programme.*?</programme>',data,re.S):
        c=re.search(r'channel="([^"]+)"',m.group(0))
        if c and c.group(1) in ids and c.group(1) in have:
            progs.append(norm_time(m.group(0),mode))
open(out,'w',encoding='utf-8').write('<?xml version="1.0" encoding="utf-8"?>\n<tv>\n'+'\n'.join(chans)+'\n'+'\n'.join(progs)+'\n</tv>\n')
print(len(chans),len(progs),'relabel',fixed,'shift8',shifted)
PY

PS=$(grep -c '<programme ' "$OUT.new" 2>/dev/null)
CS=$(grep -c '<channel ' "$OUT.new" 2>/dev/null)
if [ "$PS" -lt 1000 ] || [ "$CS" -lt 20 ]; then
    log "结果异常 channel=$CS programme=$PS，放弃"; rm -f "$OUT.new"; exit 1
fi
mv "$OUT.new" "$OUT"
log "更新成功 v5 时区归一化 源数=$OK channel=$CS programme=$PS size=$(wc -c < "$OUT")B"
