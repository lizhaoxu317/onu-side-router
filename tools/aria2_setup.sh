#!/bin/sh
# Entware + aria2 自启脚本（U 盘 chroot，幂等）
# 由 run_test.sh 每 30 秒调用一次
U=/var/tmp/ftproot
R=$U/entroot
CFG=/var/config/aria2.conf

# U 盘未挂载或 Entware 不存在时直接退出
[ -x "$U/opt/bin/aria2c" ] || exit 0
grep -q " $U fuseblk " /proc/mounts || exit 0

mkdir -p "$R/dev" "$R/proc" "$R/sys" "$R/tmp" "$R/etc" "$R/opt"
grep -q " $R/dev " /proc/mounts || mount --bind /dev "$R/dev"
grep -q " $R/proc " /proc/mounts || mount -t proc proc "$R/proc"
grep -q " $R/sys " /proc/mounts || mount --bind /sys "$R/sys"
grep -q " $R/opt " /proc/mounts || mount --bind "$U/opt" "$R/opt"

printf 'nameserver 192.168.1.1\nnameserver 223.5.5.5\n' > "$R/etc/resolv.conf"

mkdir -p "$U/opt/downloads" "$U/opt/.aria2"
[ -f "$U/opt/aria2.session" ] || : > "$U/opt/aria2.session"

pidof aria2c >/dev/null && exit 0

mkdir -p "$U/opt/media" "$U/opt/scripts"
[ -f /var/config/aria2_on_complete.sh ] && tr -d '\r' < /var/config/aria2_on_complete.sh > "$U/opt/scripts/on_complete.sh"
[ -f "$CFG" ] && cp "$CFG" "$U/opt/etc/aria2.conf"
chroot "$R" /opt/bin/aria2c --conf-path=/opt/etc/aria2.conf --daemon=true
