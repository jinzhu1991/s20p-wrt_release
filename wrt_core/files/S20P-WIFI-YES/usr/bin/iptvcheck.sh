#!/bin/sh
# IPTV 频道每日健康检查
LOG="$(/usr/bin/logdir)/iptv-check.log"
STAMP=$(date '+%Y-%m-%d %H:%M')
FAIL=0
TOTAL=0
BAD=""
while IFS='|' read -r N A; do
  [ -z "$A" ] && continue
  TOTAL=$((TOTAL+1))
  R=$(curl -s -m 6 -o /dev/null -w "%{http_code}/%{size_download}" "http://127.0.0.1:4022/udp/$A" 2>/dev/null)
  C=${R%%/*}; B=${R##*/}
  if [ "$C" != "200" ] || [ "${B:-0}" -lt 1000 ] 2>/dev/null; then
    FAIL=$((FAIL+1))
    BAD="$BAD $N"
  fi
done < /etc/iptv-channels.txt
if [ "$FAIL" -eq 0 ]; then
  echo "$STAMP OK $TOTAL/$TOTAL" >> $LOG
else
  echo "$STAMP FAIL $((TOTAL-FAIL))/$TOTAL 失效:$BAD" >> $LOG
fi
# 只保留最近 60 行
tail -60 $LOG > $LOG.tmp 2>/dev/null && mv $LOG.tmp $LOG

