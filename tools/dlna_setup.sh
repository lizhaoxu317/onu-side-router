#!/bin/sh
# DLNA (miniDLNA) 自启 / U 盘挂载变化时重建索引
ROOT=/var/tmp/ftproot
MEDIA="$ROOT/media"
LOG=/var/tmp/minidlna.log
MAXLOG=1048576
MINMEM=61440

mkdir -p "$MEDIA" 2>/dev/null

# U 盘换了设备：重建索引
cur=$(mount | awk '$3 == "/var/tmp/ftproot" { print $1; exit }')
old=$(cat /var/tmp/dlna_dev 2>/dev/null)
if [ "$cur" != "$old" ]; then
  killall minidlna 2>/dev/null
  rm -rf /var/tmp/minidlna
  mkdir -p /var/tmp/minidlna
  echo "$cur" > /var/tmp/dlna_dev
fi

# 日志异常增长（索引异常或目录成环）时截断并重启，避免占满内存盘
sz=$(wc -c < "$LOG" 2>/dev/null)
[ -n "$sz" ] || sz=0
if [ "$sz" -gt "$MAXLOG" ]; then
  killall -9 minidlna 2>/dev/null
  sleep 2
  : > "$LOG"
fi

# 内存保护：可用内存不足时暂停 DLNA
avail=$(awk '/^MemAvailable:/{print $2}' /proc/meminfo 2>/dev/null)
case "$avail" in ''|*[!0-9]*) avail=999999 ;; esac
if [ "$avail" -lt "$MINMEM" ]; then
  pidof minidlna >/dev/null 2>&1 && killall minidlna 2>/dev/null
  echo "$(date '+%F %T') low mem ${avail}kB, dlna paused" >> /var/config/dlna.log
  exit 0
fi

pidof minidlna >/dev/null 2>&1 && exit 0
[ -d "$ROOT" ] || exit 0
mkdir -p /var/tmp/minidlna
(minidlna -d -f /var/config/minidlna.conf -w http://192.168.1.250:8200/ \
  > "$LOG" 2>&1 &)