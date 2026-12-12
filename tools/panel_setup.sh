#!/bin/sh
# 统计面板 + dnsmasq 查询日志（幂等，开机及每 30 秒执行）

# ---------- 1) inetd 增加 stats 服务（8088） ----------
reload=0
if ! grep -q '^stats[[:space:]]' /etc/services 2>/dev/null; then
  echo 'stats           8088/tcp' >> /etc/services
  reload=1
fi
if ! grep -q '^stats[[:space:]]' /etc/inetd.conf 2>/dev/null; then
  echo 'stats   stream  tcp     nowait  root    /bin/sh /var/config/stats_http.sh' >> /etc/inetd.conf
  reload=1
fi
if [ "$reload" = "1" ]; then
  killall inetd 2>/dev/null
  sleep 1
fi
pidof inetd >/dev/null 2>&1 || /bin/inetd

# ---------- 2) dnsmasq 查询日志 ----------
CFG=/var/dnsmasq.conf
LOG=/var/tmp/dnsq.log
if ! grep -q '^log-queries' "$CFG" 2>/dev/null; then
  echo 'log-queries' >> "$CFG"
fi
if ! grep -q '^log-facility=' "$CFG" 2>/dev/null; then
  echo 'log-facility=/var/tmp/dnsq.log' >> "$CFG"
fi
touch "$LOG" 2>/dev/null

DP=$(pidof dnsmasq 2>/dev/null)
D1=${DP%% *}
if [ -n "$D1" ]; then
  # 如果当前 dnsmasq 还在写 /dev/null，重启一次让它写日志
  if ! tr '\0' ' ' < /proc/$D1/cmdline 2>/dev/null | grep -q 'log-facility=/var/tmp/dnsq.log'; then
    killall dnsmasq 2>/dev/null
    sleep 1
    DP=""
  fi
fi
if [ -z "$DP" ]; then
  /bin/dnsmasq -C "$CFG" -r /var/resolv.conf --log-facility="$LOG"
fi

# ---------- 3) 日志轮转（2MB） ----------
# 历史遗留的大文件先清掉（旧版本轮转后 dnsmasq 仍写旧 inode）
if [ -f "$LOG.1" ]; then
  SZ1=$(wc -c < "$LOG.1" 2>/dev/null)
  [ -n "$SZ1" ] || SZ1=0
  [ "$SZ1" -gt 4194304 ] && rm -f "$LOG.1"
fi
SZ=$(wc -c < "$LOG" 2>/dev/null)
[ -n "$SZ" ] || SZ=0
if [ "$SZ" -gt 2097152 ]; then
  # dnsmasq 2.45 收到 HUP 不会重新打开日志文件，必须重启才能切换
  killall dnsmasq 2>/dev/null
  sleep 1
  mv -f "$LOG" "$LOG.1"
  : > "$LOG"
  /bin/dnsmasq -C "$CFG" -r /var/resolv.conf --log-facility="$LOG"
fi

# ---------- 4) 下载队列目录 ----------
mkdir -p /var/tmp/dlq
touch /var/tmp/dlq/queue /var/tmp/dlq/history

# ---------- 5) CPU / 内存 / U 盘历史采样 ----------
if [ -f /var/config/history_sampler.sh ]; then
  sh /var/config/history_sampler.sh >/dev/null 2>&1
fi

# ---------- 6) 仪表盘统计缓存 ----------
if [ -f /var/config/statsd.sh ]; then
  sh /var/config/statsd.sh >/dev/null 2>&1
fi
