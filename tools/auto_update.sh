#!/bin/sh
# 设备端自动更新去广告名单（校时 + 下载 + 合并 + 白名单 + 重载）
export CURL_CA_BUNDLE=/var/config/cacert.pem
LOG=/var/config/update.log
URL="https://gitee.com/nothesong/Ad-set-hosts/raw/master/hosts"
URL2="https://gitee.com/spiswe/AdRules/raw/main/ad-domains.txt"
TMP=/tmp/gitee_hosts
TMP2=/tmp/adrules_domains
WL=/var/config/adhosts_whitelist

# /tmp 为 ramfs，临时文件需清理，否则会持续占用内存
trap 'rm -f "$TMP" "$TMP2" /tmp/ad_dom1 /tmp/ad_dom2 /tmp/adhosts.new' 0

# 1. 时间不对就先校时（证书校验依赖正确时间）
year=$(date +%Y)
if [ "$year" -lt 2020 ]; then
  for s in 203.107.6.88 119.28.183.184 120.25.115.20; do
    sntpd -n "$s" >/dev/null 2>&1 &
    sleep 4
    [ "$(date +%Y)" -ge 2020 ] && break
  done
fi

# 2. 主名单（必需）
curl -4 -L -s -m 300 -o "$TMP" "$URL" || { echo "$(date '+%F %T') ERR download primary" >> $LOG; exit 1; }
size=$(wc -c < "$TMP")
[ "$size" -gt 1000000 ] || { echo "$(date '+%F %T') ERR primary size=$size" >> $LOG; exit 1; }

# 3. 补充名单（可选，失败不影响主名单）
size2=0
if curl -4 -L -s -m 120 -o "$TMP2" "$URL2"; then
  size2=$(wc -c < "$TMP2" 2>/dev/null)
  [ -n "$size2" ] || size2=0
fi
[ "$size2" -gt 10000 ] || : > "$TMP2"

# 4. 提取主名单域名
awk '/^(0\.0\.0\.0|127\.0\.0\.1)[ \t]+/ {print $2}' "$TMP" > /tmp/ad_dom1 || exit 1

# 5. 提取补充名单域名（纯域名列表）
awk '
{
  line=$0
  sub(/\r$/, "", line)
  sub(/^[ \t]+/, "", line)
  sub(/[ \t]+$/, "", line)
  if (line == "" || line ~ /^[!#\[]/) next
  d=line
  if (d ~ /^(0\.0\.0\.0|127\.0\.0\.1)[ \t]+/) {
    d=$2
  } else {
    sub(/^\|\|/, "", d)
    sub(/^\|/, "", d)
    sub(/\^.*$/, "", d)
    sub(/\$.*$/, "", d)
    sub(/\/.*$/, "", d)
    sub(/^[ \t]+/, "", d)
    sub(/[ \t]+$/, "", d)
  }
  sub(/^\*\./, "", d)
  sub(/^\.+/, "", d)
  sub(/\.+$/, "", d)
  d=tolower(d)
  if (d !~ /^[a-z0-9._-]+$/ || d !~ /\./ || d ~ /^[0-9.]+$/) next
  print d
}' "$TMP2" > /tmp/ad_dom2

# 6. 合并去重 + 白名单
awk -v WLFILE="$WL" '
function white(d,  i, L) {
  for (i = 1; i <= wn; i++) {
    L = length(wl[i])
    if (d == wl[i]) return 1
    if (length(d) > L && substr(d, length(d) - L) == "." wl[i]) return 1
  }
  return 0
}
BEGIN {
  wn = 0
  while ((getline x < WLFILE) > 0) {
    sub(/\r$/, "", x)
    sub(/^[ \t]+/, "", x)
    sub(/[ \t]+$/, "", x)
    if (x == "" || x ~ /^#/) continue
    wn++
    wl[wn] = tolower(x)
  }
}
{
  d = $1
  if (d == "" || d in seen) next
  if (white(d)) next
  seen[d] = 1
  print "0.0.0.0 " d
  print ":: " d
}' /tmp/ad_dom1 /tmp/ad_dom2 > /tmp/adhosts.new || exit 1

[ -s /tmp/adhosts.new ] || { echo "$(date '+%F %T') ERR empty" >> $LOG; exit 1; }
lines=$(wc -l < /tmp/adhosts.new 2>/dev/null)
case "$lines" in ''|*[!0-9]*) lines=0 ;; esac
[ "$lines" -ge 20000 ] || { echo "$(date '+%F %T') ERR too few lines=$lines" >> $LOG; exit 1; }

# 7. 生效
mv /tmp/adhosts.new /tmp/adhosts
killall -HUP dnsmasq
echo "$(date '+%F %T') OK $(wc -l < /tmp/adhosts) lines primary=$size adrules=$size2" >> $LOG
