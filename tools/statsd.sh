#!/bin/sh
# 仪表盘统计缓存：每 30 秒生成 /var/tmp/stats.json
# 由 panel_setup.sh 每 30 秒调用一次

CACHE=/var/tmp/stats.json
TMP=/var/tmp/stats.json.tmp
STAMP=/var/tmp/statsd.stamp
LOCK=/var/tmp/statsd.lock
L1=/var/tmp/dnsq.log.1
L2=/var/tmp/dnsq.log
HIST=/var/config/history.tsv
ROOT=/var/tmp/ftproot
INTERVAL=${1:-25}

touch "$L2" 2>/dev/null

# 防止重复执行；清理异常退出留下的锁
if ! mkdir "$LOCK" 2>/dev/null; then
  pid=$(cat "$LOCK/pid" 2>/dev/null)
  if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then exit 0; fi
  rm -rf "$LOCK" 2>/dev/null
  mkdir "$LOCK" 2>/dev/null || exit 0
fi
printf '%s\n' "$$" > "$LOCK/pid"
trap 'rm -rf "$LOCK" 2>/dev/null' 0

NOW_TS=$(date +%s 2>/dev/null)
case "$NOW_TS" in ''|*[!0-9]*) exit 0 ;; esac
[ "$NOW_TS" -ge 1700000000 ] 2>/dev/null || exit 0

LAST=0
[ -f "$STAMP" ] && LAST=$(cat "$STAMP" 2>/dev/null)
case "$LAST" in ''|*[!0-9]*) LAST=0 ;; esac
[ "$INTERVAL" -gt 0 ] 2>/dev/null || INTERVAL=25
[ $((NOW_TS - LAST)) -lt "$INTERVAL" ] && exit 0
printf '%s\n' "$NOW_TS" > "$STAMP"

# ---------- DNS 统计 ----------
DNS=$(awk '
  function esc(s){ gsub(/\\/, "\\\\", s); gsub(/"/, "\\\"", s); return s }
  /query\[/ {
    dom=$6; ip=$8
    if (dom != "" && ip != "") { q[ip]++; total++; last[dom]=ip; cl[ip]=1 }
  }
  / (config|\/[^ ]*) [^ ]+ is (0\.0\.0\.0|::)$/ {
    dom=$6; blk[dom]++; btotal++
    cip=(dom in last) ? last[dom] : ""
    if (cip != "") bq[cip]++
    idx=btotal % 12; et[idx]=$3; ed[idx]=dom; eip[idx]=cip
  }
  END {
    rate=0; if (total > 0) rate=btotal*100/total
    printf "{\"dns_total\":%d,\"dns_blocked\":%d,\"dns_rate\":%.1f,\"clients\":%d,", total, btotal, rate, length(cl)
    printf "\"top_blocked\":["
    split("", used); n=0
    for (k=0;k<10;k++) {
      mv=-1; mi=""
      for (i in blk) if (!(i in used) && blk[i] > mv) { mv=blk[i]; mi=i }
      if (mi == "") break
      used[mi]=1
      if (n++) printf ","
      printf "{\"d\":\"%s\",\"n\":%d}", esc(mi), mv
    }
    printf "],\"top_clients\":["
    split("", usedc); n=0
    for (k=0;k<10;k++) {
      mv=-1; mi=""
      for (i in q) if (!(i in usedc) && q[i] > mv) { mv=q[i]; mi=i }
      if (mi == "") break
      usedc[mi]=1
      if (n++) printf ","
      printf "{\"ip\":\"%s\",\"q\":%d,\"b\":%d}", esc(mi), mv, bq[mi]+0
    }
    printf "],\"recent\":["
    n=0; start=btotal-11; if (start < 1) start=1
    for (i=start;i<=btotal;i++) {
      k=i % 12
      if (n++) printf ","
      printf "{\"t\":\"%s\",\"d\":\"%s\",\"ip\":\"%s\"}", esc(et[k]), esc(ed[k]), esc(eip[k])
    }
    printf "]}"
  }' "$L1" "$L2" 2>/dev/null)
[ -n "$DNS" ] || DNS='{"dns_total":0,"dns_blocked":0,"dns_rate":0,"clients":0,"top_blocked":[],"top_clients":[],"recent":[]}'

# ---------- CPU / 内存 / 存储 ----------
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
cores=$(grep -c '^processor' /proc/cpuinfo 2>/dev/null)
[ -n "$cores" ] && [ "$cores" -gt 0 ] || cores=1
load=$(awk '{print $1" "$2" "$3}' /proc/loadavg 2>/dev/null)
[ -n "$load" ] || load="--"
uptime=$(awk '{printf "%d", $1}' /proc/uptime 2>/dev/null)
[ -n "$uptime" ] || uptime=0

memtotal=$(awk '/^MemTotal:/{print $2}' /proc/meminfo 2>/dev/null)
memavail=$(awk '/^MemAvailable:/{print $2}' /proc/meminfo 2>/dev/null)
[ -n "$memavail" ] || memavail=$(awk '/^MemFree:/{print $2}' /proc/meminfo 2>/dev/null)
memtotal=${memtotal:-0}; memavail=${memavail:-0}
memused=$((memtotal - memavail))
[ "$memused" -ge 0 ] 2>/dev/null || memused=0
mempct=0
[ "$memtotal" -gt 0 ] && mempct=$((memused * 100 / memtotal))
memused_mb=$((memused / 1024)); memtotal_mb=$((memtotal / 1024))

set -- $(df -k "$ROOT" 2>/dev/null | tail -n 1)
dtot=${2:-0}; dused=${3:-0}; dpct=${5%\%}; dpct=${dpct:-0}
dused_s="0M"; dtotal_s="0M"; dlabel="存储"
if [ "$dtot" -gt 0 ] 2>/dev/null; then
  if [ "$dtot" -ge 1048576 ]; then dtotal_s="$((dtot / 1048576))G"; else dtotal_s="$((dtot / 1024))M"; fi
  if [ "$dused" -lt 1048576 ]; then dused_s="$((dused / 1024))M"; else dused_s="$((dused / 1048576))G"; fi
  case "${1:-}" in
    /dev/sd*|fuse*) dlabel="U 盘" ;;
    tmpfs|rootfs|/dev/root) dlabel="内存盘" ;;
    *) dlabel="存储" ;;
  esac
fi

# ---------- 服务状态 ----------
svc() { if pidof "$1" >/dev/null 2>&1; then echo true; else echo false; fi; }
s_dns=$(svc dnsmasq); s_inetd=$(svc inetd); s_smbd=$(svc smbd)
s_minidlna=$(svc minidlna); s_aria2=$(svc aria2c); s_boa=$(svc boa)
s_dlqd=false; ps | grep -q '[d]lqd.sh' && s_dlqd=true

# ---------- 下载队列 ----------
QUEUE=$(wc -l < /var/tmp/dlq/queue 2>/dev/null)
case "$QUEUE" in ''|*[!0-9]*) QUEUE=0 ;; esac
CUR=$(cat /var/tmp/dlq/current 2>/dev/null)
CUR=$(printf '%s' "$CUR" | tr -d '\r\n' | sed 's/\\/\\\\/g; s/"/\\"/g')

# ---------- 历史曲线（最近 288 条，约 24 小时） ----------
HISTJSON=$(tail -n 288 "$HIST" 2>/dev/null | awk 'NF>=4 { printf "%s[%s,%s,%s,%s]", (n++?",":""), $1,$2,$3,$4 }')

# ---------- 组装 JSON ----------
NOW=$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null)
printf '{"ready":true,"now":"%s","ts":%s,"uptime":%s,"cpu":%s,"cores":%s,"load":"%s","mem_used_mb":%s,"mem_total_mb":%s,"mem_pct":%s,"disk_used":"%s","disk_total":"%s","disk_pct":%s,"disk_label":"%s","dns":%s,"services":{"dnsmasq":%s,"inetd":%s,"smbd":%s,"minidlna":%s,"aria2":%s,"dlqd":%s,"boa":%s},"dlq":{"current":"%s","queue":%s},"history":[%s]}\n' \
  "$NOW" "$NOW_TS" "$uptime" "$cpu" "$cores" "$load" \
  "$memused_mb" "$memtotal_mb" "$mempct" \
  "$dused_s" "$dtotal_s" "$dpct" "$dlabel" \
  "$DNS" \
  "$s_dns" "$s_inetd" "$s_smbd" "$s_minidlna" "$s_aria2" "$s_dlqd" "$s_boa" \
  "$CUR" "$QUEUE" "$HISTJSON" > "$TMP" 2>/dev/null

[ -s "$TMP" ] && mv -f "$TMP" "$CACHE"
exit 0
