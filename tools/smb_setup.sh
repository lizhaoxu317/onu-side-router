#!/bin/sh
# SMB share on /tmp/ftproot. The vendor Samba 4.2 closes the connection on
# SMB2 negotiate, so this config is limited to SMB1 (NT1).
mkdir -p /var/samba 2>/dev/null

# 只在上游配置变化时覆盖并重启，避免每 30 秒打断已建立的连接
changed=0
apply() {
  src=$1; dst=$2; sigf=$3
  [ -f "$src" ] || return 0
  sig=$(stat -c '%s %Y' "$src" 2>/dev/null)
  last=$(cat "$sigf" 2>/dev/null)
  if [ ! -f "$dst" ] || [ "$sig" != "$last" ]; then
    cp -f "$src" "$dst" 2>/dev/null || return 0
    printf '%s\n' "$sig" > "$sigf" 2>/dev/null
    changed=1
  fi
}
apply /var/config/smb.conf /var/smb.conf /var/tmp/smb.conf.sig
apply /var/config/smbpasswd /var/samba/smbpasswd /var/tmp/smbpasswd.sig

if [ "$changed" = "1" ] && pidof smbd >/dev/null 2>&1; then
  killall smbd 2>/dev/null
  sleep 1
fi

pidof smbd >/dev/null 2>&1 && exit 0
[ -f /var/smb.conf ] || exit 0
/bin/smbd -D -s /var/smb.conf
