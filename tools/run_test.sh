#!/bin/sh
# de-carrier + bypass watchdog + auto blocklist update

# 超时执行：BusyBox 无 timeout，后台运行并在超时后 kill -9。
# 防止 U 盘 FUSE 阻塞时单个 setup 脚本长时间占住看门狗循环。
# 返回 137 表示进程被超时终止。
run_limited() {
  rl_limit=$1
  shift
  "$@" >/dev/null 2>&1 &
  rl_pid=$!
  ( sleep "$rl_limit"; kill -9 "$rl_pid" 2>/dev/null ) &
  rl_wd=$!
  wait "$rl_pid" 2>/dev/null
  rl_rc=$?
  kill "$rl_wd" 2>/dev/null
  wait "$rl_wd" 2>/dev/null
  return $rl_rc
}

# 上次 U 盘相关步骤超时后，5 分钟内跳过这些步骤，
# 避免每 30 秒重复产生阻塞在 D 状态的进程。
usb_backoff() {
  bf=/var/tmp/wd.usb_backoff
  [ -f "$bf" ] || return 1
  last=$(cat "$bf" 2>/dev/null)
  case "$last" in ''|*[!0-9]*) return 1 ;; esac
  now=$(date +%s)
  [ $((now - last)) -lt 300 ] 2>/dev/null
}

mark_backoff() {
  date +%s > /var/tmp/wd.usb_backoff 2>/dev/null
  echo "$(date '+%F %T') timeout in $1, skip usb tasks for 300s" >> /var/config/watchdog.log
}

(
sleep 35
killall monitord 2>/dev/null
killall cwmpClient osgiManage osgiApp java spppd igmpproxy mldproxy pondetect usbupgrade rsniffer omci_app rtkbosa tr142_app autoSimu 2>/dev/null
killall lanNetInfo p0f nmbd 2>/dev/null
killall smbd 2>/dev/null
run_limited 30 /var/config/smb_setup.sh
sntpd -n 203.107.6.88 >/dev/null 2>&1 &
while true; do
killall cwmpClient osgiManage osgiApp java spppd igmpproxy mldproxy pondetect usbupgrade rsniffer omci_app rtkbosa tr142_app autoSimu 2>/dev/null
killall lanNetInfo p0f nmbd 2>/dev/null
killall udhcpd dhcpd radvd 2>/dev/null
for i in nas0 nas0_0 nas0_1 nas0_2 ppp0; do ifconfig $i down 2>/dev/null; done
run_limited 30 /var/config/bypass.sh
if usb_backoff; then
  echo "$(date '+%F %T') usb backoff active, skip ftp/panel/dlna" >> /var/config/watchdog.log
else
  run_limited 90 /var/config/ftp_setup.sh
  [ $? -eq 137 ] && mark_backoff ftp_setup
  run_limited 90 /var/config/panel_setup.sh
  [ $? -eq 137 ] && mark_backoff panel_setup
  run_limited 60 /var/config/dlna_setup.sh
  [ $? -eq 137 ] && mark_backoff dlna_setup
fi
run_limited 60 /var/config/aria2_setup.sh
run_limited 30 /var/config/smb_setup.sh
run_limited 180 /var/config/gh_hosts.sh
ps | grep -q '[d]lqd.sh' || ( /var/config/dlqd.sh & )
pidof dnsmasq >/dev/null || /bin/dnsmasq -C /var/dnsmasq.conf -r /var/resolv.conf --log-facility=/var/tmp/dnsq.log
pidof inetd >/dev/null || /bin/inetd
pidof boa >/dev/null || /bin/boa
sleep 30
done
) &
(
sleep 120
while true; do
sh /var/config/auto_update.sh
sleep 86400
done
) &
