#!/bin/sh
# EPG 三源合并更新 v6 —— 有界下载、流式裁剪和覆盖前校验
#   v4 问题：epg.pw 用「北京时间 +0000」，播放器按 UTC 解析整体偏 8 小时；
#            peterh 用「北京时间 +0800」正确，laobai 用「UTC +0000」正确。
#            三源混合导致同一节目出现两个时间，"节目对不上"。
#   v5 方案：读取每个源时按源特性归一化到 +0800 北京时间数字：
#            epg.pw   : 数字即北京时间，直接改写标签 +0000 -> +0800
#            peterh   : 已是 +0800，不动
#            laobai   : 数字是 UTC，需 +8 小时并改标签 -> +0800
# 策略：按播单 tvg-id 精确裁剪；任一源失败不影响其他；结果不达标不覆盖

MAX_BYTES=67108864
MAX_OUTPUT_BYTES=134217728
TMPROOT=
OUT_TMP=

if [ -f /opt/share/iptv/iptv.template.m3u ]; then
	TPL=/opt/share/iptv/iptv.template.m3u
else
	TPL=/root/iptv.template.m3u
fi
OUT=/www/iptv/epg.xml
LOGDIR=$(/usr/bin/logdir 2>/dev/null)
[ -n "$LOGDIR" ] || LOGDIR=/tmp/logs
LOG="$LOGDIR/epg.log"
mkdir -p "$LOGDIR" 2>/dev/null

cleanup() {
	[ -z "$TMPROOT" ] || rm -rf "$TMPROOT"
	[ -z "$OUT_TMP" ] || rm -f "$OUT_TMP"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

log() {
	echo "$(date '+%F %T') $*" >>"$LOG"
	if [ -f "$LOG" ] && [ "$(wc -c <"$LOG")" -gt 131072 ]; then
		_log_tmp=$(mktemp "$LOG.XXXXXX" 2>/dev/null)
		if [ -n "$_log_tmp" ]; then
			tail -c 65536 "$LOG" >"$_log_tmp" && mv "$_log_tmp" "$LOG"
			[ -f "$_log_tmp" ] && rm -f "$_log_tmp"
		fi
	fi
}

free_kb() {
	df -Pk "$1" 2>/dev/null | awk 'NR==2{print $4}'
}

check_space() {
	_dir="$1"; _need="$2"; _free=$(free_kb "$_dir")
	case "$_free" in ''|*[!0-9]*) return 1 ;; esac
	[ "$_free" -gt "$_need" ]
}

fetch() {
	_u="$1"; _o="$2"; _min="$3"
	check_space "$TMPROOT" "$(((MAX_BYTES + 1023) / 1024 + 4096))" || return 1
	_code=$(curl -q -sS --fail --noproxy '*' --proto '=http,https' \
		--max-time 120 --max-filesize "$MAX_BYTES" \
		-o "$_o" -w '%{http_code}' "$_u" 2>/dev/null)
	_rc=$?
	[ "$_rc" -eq 0 ] && [ "$_code" = "200" ] || { rm -f "$_o"; return 1; }
	[ -s "$_o" ] || return 1
	_s=$(wc -c <"$_o")
	[ "$_s" -ge "$_min" ] && [ "$_s" -le "$MAX_BYTES" ] || { rm -f "$_o"; return 1; }
	grep -q '<tv' "$_o" || { rm -f "$_o"; return 1; }
	return 0
}

mkdir -p /var/run
exec 9>/var/run/epg_update.lock
flock -n 9 || { log "另一个 EPG 更新正在运行，保留旧 EPG"; exit 1; }

TMPROOT=$(mktemp -d /tmp/epg_update.XXXXXX) || { log "无法创建临时目录，保留旧 EPG"; exit 1; }
RAW1="$TMPROOT/epg_pw.xml"
RAW2="$TMPROOT/epg_ph.xml"
RAW3="$TMPROOT/epg_lb.xml"

OK=0
fetch "https://epg.pw/xmltv/epg_CN.xml" "$RAW1" 500000 && OK=$((OK + 1))
fetch "https://peterhchina.github.io/iptv/EPG.xml" "$RAW2" 100000 && OK=$((OK + 1))
fetch "https://laobaiepg.laobaitv.net/guide_mainland.xml" "$RAW3" 100000 && OK=$((OK + 1))
[ "$OK" -eq 0 ] && { log "三源全部失败，保留旧 EPG"; exit 1; }

IDS_FILE="$TMPROOT/epg_ids.txt"
IDS=$(grep -oE 'tvg-id="[^"]+"' "$TPL" 2>/dev/null | sed 's/tvg-id="//;s/"//' | sort -u)
CNT=$(printf '%s\n' "$IDS" | grep -c .)
[ "$CNT" -ge 20 ] || { log "播单有效 id 仅 $CNT，放弃"; exit 1; }
printf '%s\n' "$IDS" >"$IDS_FILE"

OUT_DIR=$(dirname "$OUT")
mkdir -p "$OUT_DIR" || { log "无法创建 EPG 输出目录，保留旧 EPG"; exit 1; }
SOURCE_KB=0
for _f in "$RAW1" "$RAW2" "$RAW3"; do
	[ -f "$_f" ] || continue
	_s=$(wc -c <"$_f")
	SOURCE_KB=$((SOURCE_KB + (_s + 1023) / 1024))
done
OUT_KB=0
[ -f "$OUT" ] && OUT_KB=$(( $(wc -c <"$OUT") / 1024 + 1 ))
check_space "$OUT_DIR" "$((SOURCE_KB * 2 + OUT_KB + 4096))" || { log "EPG 输出目录空闲空间不足，保留旧 EPG"; exit 1; }
OUT_TMP=$(mktemp "$OUT_DIR/.epg.xml.XXXXXX") || { log "无法创建 EPG 临时文件，保留旧 EPG"; exit 1; }

if ! RESULT=$(python3 - "$OUT_TMP" "$IDS_FILE" "$TMPROOT" "$RAW1" "$RAW2" "$RAW3" 2>&1 <<'PY'
import datetime
import os
import re
import shutil
import sys
import tempfile
import xml.etree.ElementTree as ET

out, ids_file, tmpdir = sys.argv[1:4]
sources = [
    (sys.argv[4], 'relabel'),
    (sys.argv[5], 'keep'),
    (sys.argv[6], 'shift8'),
]
MAX_OUTPUT_BYTES = 134217728
MIN_CHANNELS = 20
MIN_PROGRAMMES = 1000
MIN_TODAY_PROGRAMMES = 100
MIN_TODAY_CHANNELS = 20
BEIJING = datetime.timezone(datetime.timedelta(hours=8))
UTC = datetime.timezone.utc
TIME_RE = re.compile(r'^(\d{14})\s*([+-]\d{4})$')

with open(ids_file, encoding='utf-8') as f:
    ids = {line.strip() for line in f if line.strip()}


def local_name(tag):
    return tag.rsplit('}', 1)[-1]


def iter_elements(path, wanted):
    """Stream one element type and remove completed nodes from the tree."""
    stack = []
    target_depth = None
    with open(path, 'rb') as f:
        try:
            for event, elem in ET.iterparse(f, events=('start', 'end')):
                if event == 'start':
                    if not stack and local_name(elem.tag) != 'tv':
                        raise ValueError('root element is not <tv>')
                    stack.append(elem)
                    if target_depth is None and local_name(elem.tag) == wanted:
                        target_depth = len(stack)
                    continue
                is_target = target_depth == len(stack)
                if is_target:
                    yield elem
                    if len(stack) > 1:
                        stack[-2].remove(elem)
                    elem.clear()
                    target_depth = None
                elif target_depth is None:
                    if len(stack) > 1:
                        stack[-2].remove(elem)
                    elem.clear()
                stack.pop()
        except ET.ParseError as ex:
            raise ValueError(f'malformed XML: {ex}') from ex


def parse_time(value):
    match = TIME_RE.match((value or '').strip())
    if not match:
        raise ValueError('invalid XMLTV time')
    dt = datetime.datetime.strptime(match.group(1), '%Y%m%d%H%M%S')
    tz = match.group(2)
    hours = int(tz[1:3])
    minutes = int(tz[3:5])
    if hours > 23 or minutes > 59:
        raise ValueError('invalid XMLTV offset')
    offset = datetime.timedelta(hours=hours, minutes=minutes)
    if tz[0] == '-':
        offset = -offset
    return dt, dt.replace(tzinfo=datetime.timezone(offset))


def normalized_times(elem, mode):
    start_raw = elem.get('start')
    stop_raw = elem.get('stop')
    start_dt, start_aware = parse_time(start_raw)
    stop_dt, stop_aware = parse_time(stop_raw)
    if mode == 'relabel':
        # epg.pw 的数字已经是北京时间，只修正时区标签。
        start_aware = start_dt.replace(tzinfo=BEIJING)
        stop_aware = stop_dt.replace(tzinfo=BEIJING)
        start_out = start_dt.strftime('%Y%m%d%H%M%S') + ' +0800'
        stop_out = stop_dt.strftime('%Y%m%d%H%M%S') + ' +0800'
    elif mode == 'shift8':
        # laobai 的数字是 UTC，转成北京时间。
        start_aware = start_aware.astimezone(BEIJING)
        stop_aware = stop_aware.astimezone(BEIJING)
        start_out = start_aware.strftime('%Y%m%d%H%M%S') + ' +0800'
        stop_out = stop_aware.strftime('%Y%m%d%H%M%S') + ' +0800'
    else:
        # peterh 已使用正确时间；保留原标签，仅用于校验实际时刻。
        start_aware = start_aware.astimezone(BEIJING)
        stop_aware = stop_aware.astimezone(BEIJING)
        start_out = start_raw.strip()
        stop_out = stop_raw.strip()
    if stop_aware <= start_aware:
        raise ValueError('programme stop is not after start')
    elem.set('start', start_out)
    elem.set('stop', stop_out)
    return start_aware, stop_aware


def new_temp(prefix):
    fd, path = tempfile.mkstemp(prefix=prefix, dir=tmpdir)
    os.close(fd)
    return path


temps = []
try:
    source_bytes = sum(os.path.getsize(path) for path, _mode in sources
                       if os.path.isfile(path))
    if shutil.disk_usage(tmpdir).free < source_bytes * 2 + 4 * 1024 * 1024:
        raise ValueError('insufficient temporary free space for EPG fragments')

    today = datetime.datetime.now(UTC).astimezone(BEIJING).date()
    today_start = datetime.datetime.combine(today, datetime.time.min, tzinfo=BEIJING)
    tomorrow_start = today_start + datetime.timedelta(days=1)
    valid_sources = []

    # Validate each source completely into bounded fragments. A source that is
    # malformed in either pass is discarded rather than partly merged.
    for path, mode in sources:
        if not (os.path.isfile(path) and os.path.getsize(path) > 1000):
            continue
        local_channels = new_temp('epg-channels-source.')
        local_programmes = new_temp('epg-programmes-source.')
        temps.extend((local_channels, local_programmes))
        local_have = set()
        try:
            with open(local_channels, 'w', encoding='utf-8') as output:
                output.write('<tv>\n')
                for elem in iter_elements(path, 'channel'):
                    cid = elem.get('id')
                    if cid in ids and cid not in local_have:
                        output.write(ET.tostring(elem, encoding='unicode') + '\n')
                        local_have.add(cid)
                output.write('</tv>\n')
            with open(local_programmes, 'w', encoding='utf-8') as output:
                output.write('<tv>\n')
                for elem in iter_elements(path, 'programme'):
                    cid = (elem.get('channel') or '').strip()
                    if cid not in ids or cid not in local_have:
                        continue
                    try:
                        normalized_times(elem, mode)
                    except (ValueError, OverflowError):
                        continue
                    output.write(ET.tostring(elem, encoding='unicode') + '\n')
                output.write('</tv>\n')
            valid_sources.append((local_channels, local_programmes))
        except (OSError, ValueError, ET.ParseError):
            continue

    channels_all = new_temp('epg-channels-all.')
    programmes_all = new_temp('epg-programmes-all.')
    temps.extend((channels_all, programmes_all))
    have = set()
    channel_count = 0
    programme_count = 0
    today_programmes = 0
    today_channels = set()

    with open(channels_all, 'w', encoding='utf-8') as channel_output, \
            open(programmes_all, 'w', encoding='utf-8') as programme_output:
        for local_channels, local_programmes in valid_sources:
            for elem in iter_elements(local_channels, 'channel'):
                cid = elem.get('id')
                if cid in have:
                    continue
                channel_output.write(ET.tostring(elem, encoding='unicode') + '\n')
                have.add(cid)
                channel_count += 1
            for elem in iter_elements(local_programmes, 'programme'):
                cid = (elem.get('channel') or '').strip()
                if cid not in have:
                    continue
                try:
                    _start_dt, start = parse_time(elem.get('start'))
                    _stop_dt, stop = parse_time(elem.get('stop'))
                except ValueError:
                    continue
                programme_output.write(ET.tostring(elem, encoding='unicode') + '\n')
                programme_count += 1
                if start < tomorrow_start and stop > today_start:
                    today_programmes += 1
                    today_channels.add(cid)

    if (channel_count < MIN_CHANNELS or programme_count < MIN_PROGRAMMES
            or today_programmes < MIN_TODAY_PROGRAMMES
            or len(today_channels) < MIN_TODAY_CHANNELS):
        raise ValueError(
            f'insufficient coverage channel={channel_count} programme={programme_count} '
            f'today_programme={today_programmes} today_channel={len(today_channels)} '
            f'date={today.isoformat()}')

    with open(out, 'w', encoding='utf-8', newline='\n') as output:
        output.write('<?xml version="1.0" encoding="utf-8"?>\n<tv>\n')
        with open(channels_all, encoding='utf-8') as channels:
            shutil.copyfileobj(channels, output, length=65536)
        with open(programmes_all, encoding='utf-8') as programmes:
            shutil.copyfileobj(programmes, output, length=65536)
        output.write('</tv>\n')
        output.flush()
        os.fsync(output.fileno())
    size = os.path.getsize(out)
    if size <= 0 or size > MAX_OUTPUT_BYTES:
        raise ValueError(f'invalid output size {size}')
    print(f'valid_source={len(valid_sources)} channel={channel_count} '
          f'programme={programme_count} today_programme={today_programmes} '
          f'today_channel={len(today_channels)} date={today.isoformat()} size={size}')
except Exception as ex:
    print(f'EPG validation failed: {ex}', file=sys.stderr)
    raise SystemExit(1)
finally:
    for path in temps:
        try:
            os.unlink(path)
        except OSError:
            pass
PY
); then
	log "EPG 生成或校验失败，保留旧输出: $RESULT"
	exit 1
fi

size=$(wc -c <"$OUT_TMP")
[ "$size" -gt 0 ] && [ "$size" -le "$MAX_OUTPUT_BYTES" ] || { log "EPG 输出大小异常 size=$size，保留旧输出"; exit 1; }
chmod 644 "$OUT_TMP" || { log "无法设置 EPG 输出权限，保留旧输出"; exit 1; }
mv -f "$OUT_TMP" "$OUT" || { log "无法替换 EPG 输出，保留旧输出"; exit 1; }
OUT_TMP=
log "更新成功 v6 时区归一化 下载源数=$OK $RESULT"
