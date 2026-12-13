#!/bin/sh
# 维护 GitHub 可用 IP 列表：从 GitHub520 拉候选，逐个验证后写入
# /var/tmp/gh_hosts.txt，供面板 /hosts 接口与电脑端脚本使用。
#
# 两个必须做的校验：
# 1. 列表里混有当前网络不可达的地址，必须逐个测 443；
# 2. 只看状态码不够，github.com 要求响应正文含 GitHub，
#    api.github.com 要求含 current_user_url，避免采信拦截页。

OUT=/var/tmp/gh_hosts.txt
RAW=/var/tmp/gh_raw.txt
RES=/var/tmp/gh_res.txt
STAMP=/var/tmp/gh_hosts.stamp
LOCK=/var/tmp/gh_hosts.lock
LOG=/var/config/gh_hosts.log
SRC1="https://fastly.jsdelivr.net/gh/521xueweihan/GitHub520@main/hosts"
SRC2="https://cdn.jsdelivr.net/gh/521xueweihan/GitHub520@main/hosts"
DOMAINS="github.com api.github.com github.githubassets.com codeload.github.com raw.githubusercontent.com objects.githubusercontent.com avatars.githubusercontent.com user-images.githubusercontent.com gist.github.com"
# 列表候选全部不可用时依次尝试的备用地址
FALLBACK_GH="20.205.243.166 20.207.73.82 20.200.245.247 20.233.83.145 20.27.177.113 140.82.121.4"
FALLBACK_CDN="185.199.109.133 185.199.108.133"

[ -f /var/config/cacert.pem ] && export CURL_CA_BUNDLE=/var/config/cacert.pem

now=$(date +%s)
case "$now" in ''|*[!0-9]*) exit 0 ;; esac
[ "$now" -lt 1700000000 ] && exit 0

# 6 小时节流
if [ -f "$STAMP" ]; then
  last=$(cat "$STAMP" 2>/dev/null)
  case "$last" in ''|*[!0-9]*) last=0 ;; esac
  [ $((now - last)) -lt 21600 ] && exit 0
fi

# 看门狗每 30 秒调用一次，用 lock 防止并发；失败后 5 分钟再试
if [ -f "$LOCK" ]; then
  last=$(cat "$LOCK" 2>/dev/null)
  case "$last" in ''|*[!0-9]*) last=0 ;; esac
  [ $((now - last)) -lt 300 ] && exit 0
fi
printf '%s\n' "$now" > "$LOCK"

ok=0
for u in "$SRC1" "$SRC2"; do
  if curl -4 -L -s -m 25 -o "$RAW" "$u" && [ -s "$RAW" ]; then ok=1; break; fi
done
[ "$ok" = "1" ] || exit 1

: > "$RES"
for d in $DOMAINS; do
  cand="$(awk -v d="$d" '$2 == d && $1 ~ /^[0-9]+\./ { print $1 }' "$RAW" 2>/dev/null)"
  [ "$d" = "github.com" ] && cand="$FALLBACK_GH $cand"
  case "$d" in
    raw.githubusercontent.com|objects.githubusercontent.com|avatars.githubusercontent.com|user-images.githubusercontent.com) cand="$cand $FALLBACK_CDN" ;;
  esac
  for ip in $cand; do
    body=$(curl -s -m 5 --resolve "$d:443:$ip" -w '\n%{http_code} %{time_total}' "https://$d/" 2>/dev/null)
    meta=$(printf '%s' "$body" | tail -n 1)
    code=$(printf '%s' "$meta" | awk '{ print $1 }')
    tm=$(printf '%s' "$meta" | awk '{ print $2 + 0 }')
    [ -n "$tm" ] || tm=99
    case "$code" in
      200|204|206|301|302|303|307|308|400|403|404) ;;
      *) continue ;;
    esac
    case "$d" in
      github.com)
        [ "$code" = "200" ] || continue
        printf '%s' "$body" | grep -qi 'GitHub' || continue
        ;;
      api.github.com)
        [ "$code" = "200" ] || continue
        printf '%s' "$body" | grep -q 'current_user_url' || continue
        ;;
    esac
    printf '%s %s %s\n' "$d" "$ip" "$tm" >> "$RES"
  done
done

NEW=/var/tmp/gh_hosts.new
: > "$NEW"
for d in $DOMAINS; do
  # github.com 与 api.github.com 多给一个候选，电脑端写入前会再试一次
  want=1
  case "$d" in
    github.com|api.github.com) want=2 ;;
  esac
  # 同一域名多个候选时按响应时间排序取前 want 个
  picks=$(awk -v d="$d" -v max="$want" '
    $1 == d {
      t = $3 + 0; ip = $2
      for (i = 1; i <= cnt; i++) if (t < ts[i]) break
      if (i > max) next
      for (j = cnt; j >= i; j--) { ts[j + 1] = ts[j]; ips[j + 1] = ips[j] }
      ts[i] = t; ips[i] = ip
      cnt++
      if (cnt > max) cnt = max
    }
    END { for (i = 1; i <= cnt; i++) print ips[i] }
  ' "$RES" 2>/dev/null)
  # 全部不可用时沿用上一次的结果
  if [ -z "$picks" ] && [ -f "$OUT" ]; then
    picks=$(awk -v d="$d" '$2 == d { print $1 }' "$OUT" 2>/dev/null | head -n "$want")
  fi
  for ip in $picks; do
    printf '%s\t%s\n' "$ip" "$d" >> "$NEW"
  done
done

n=$(grep -c . "$NEW" 2>/dev/null)
[ -n "$n" ] || n=0
if [ "$n" -lt 3 ]; then
  rm -f "$NEW" "$RAW" "$RES"
  echo "$(date '+%F %T') failed: only $n entries" >> "$LOG"
  exit 1
fi

{
  echo "# GitHub hosts auto-generated $(date '+%Y-%m-%d %H:%M:%S')"
  echo "# source: GitHub520, verified on tcp/443 with content check"
  cat "$NEW"
} > /var/tmp/gh_hosts.tmp
mv -f /var/tmp/gh_hosts.tmp "$OUT"
rm -f "$NEW" "$RAW" "$RES"
printf '%s\n' "$now" > "$STAMP"
rm -f "$LOCK"

echo "$(date '+%F %T') ok: $n entries" >> "$LOG"
tail -n 50 "$LOG" > /var/tmp/gh_hosts.log.tmp 2>/dev/null && mv -f /var/tmp/gh_hosts.log.tmp "$LOG"
