#!/bin/sh
# CPU / 内存 / U 盘历史采样
# 默认每 300 秒一次，保留最近 2016 条（约 7 天）
LOG=/var/config/history.tsv
STAMP=/var/tmp/history.stamp
LOCK=/var/tmp/history.lock
INTERVAL=${1:-300}

touch "$LOG" 2>/dev/null

# 防止 run_test.sh 每 30 秒重复进入；同时清理上次异常退出留下的锁
if ! mkdir "$LOCK" 2>/dev/null; then
  pid=$(cat "$LOCK/pid" 2>/dev/null)
  if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then exit 0; fi
  rm -rf "$LOCK" 2>/dev/null
  mkdir "$LOCK" 2>/dev/null || exit 0
fi
printf '%s\n' "$$" > "$LOCK/pid"
trap 'rm -rf "$LOCK" 2>/dev/null' 0

NOW=$(date +%s 2>/dev/null)
case "$NOW" in ''|*[!0-9]*) exit 0 ;; esac
# 开机未校时前不记录 1970 年数据
[ "$NOW" -ge 1700000000 ] 2>/dev/null || exit 0

LAST=0
[ -f "$STAMP" ] && LAST=$(cat "$STAMP" 2>/dev/null)
case "$LAST" in ''|*[!0-9]*) LAST=0 ;; esac
[ "$INTERVAL" -gt 0 ] 2>/dev/null || INTERVAL=300
[ $((NOW - LAST)) -lt "$INTERVAL" ] && exit 0

read -r _ u1 n1 s1 i1 w1 ir1 si1 st1 g1 < /proc/stat 2>/dev/null
sleep 1
read -r _ u2 n2 s2 i2 w2 ir2 si2 st2 g2 < /proc/stat 2>/dev/null
du=$(( ${u2:-0} - ${u1:-0} )); dn=$(( ${n2:-0} - ${n1:-0} ))
ds=$(( ${s2:-0} - ${s1:-0} )); di=$(( ${i2:-0} - ${i1:-0} ))
dw=$(( ${w2:-0} - ${w1:-0} )); dir=$(( ${ir2:-0} - ${ir1:-0} ))
dsi=$(( ${si2:-0} - ${si1:-0} )); dst=$(( ${st2:-0} - ${st1:-0} ))
dt=$((du + dn + ds + di + dw + dir + dsi + dst))
cpu=0
[ "$dt" -gt 0 ] && cpu=$(( (dt - di - dw) * 100 / dt ))
[ "$cpu" -ge 0 ] 2>/dev/null || cpu=0

memtotal=$(awk '/^MemTotal:/{print $2}' /proc/meminfo 2>/dev/null)
memavail=$(awk '/^MemAvailable:/{print $2}' /proc/meminfo 2>/dev/null)
[ -n "$memavail" ] || memavail=$(awk '/^MemFree:/{print $2}' /proc/meminfo 2>/dev/null)
memtotal=${memtotal:-0}; memavail=${memavail:-0}
memused=$((memtotal - memavail))
[ "$memused" -ge 0 ] 2>/dev/null || memused=0
mempct=0
[ "$memtotal" -gt 0 ] && mempct=$((memused * 100 / memtotal))

set -- $(df -k /var/tmp/ftproot 2>/dev/null | tail -n 1)
dtot=${2:-0}; dused=${3:-0}
dpct=0
[ "$dtot" -gt 0 ] 2>/dev/null && dpct=$((dused * 100 / dtot))

printf '%s %s %s %s %s %s\n' "$NOW" "$cpu" "$mempct" "$dpct" "$dused" "$dtot" >> "$LOG"
printf '%s\n' "$NOW" > "$STAMP"

lines=$(wc -l < "$LOG" 2>/dev/null)
case "$lines" in ''|*[!0-9]*) lines=0 ;; esac
if [ "$lines" -gt 2016 ]; then
  tail -n 2016 "$LOG" > "$LOG.tmp" 2>/dev/null && mv -f "$LOG.tmp" "$LOG"
fi
exit 0
