#!/bin/sh
# 旁路由面板：DNS 去广告统计 + 下载队列
# 由 inetd 在 8088 端口启动：stats stream tcp nowait root /bin/sh sh /var/config/stats_http.sh

read -r req
set -f
set -- $req
path=$2
[ -n "$path" ] || path=/

# ---------- 文件管理 / 历史曲线（独立脚本） ----------
case "$path" in
  /files|/files\?*|/files/*) exec /bin/sh /var/config/files_http.sh "$path" ;;
  /history|/history\?*) exec /bin/sh /var/config/history_http.sh "$path" ;;
esac

# 读完请求头，避免关闭 socket 时残留数据导致 RST
cr=$(printf '\r')
CL=0
while read -r line; do
  [ -z "$line" ] && break
  [ "$line" = "$cr" ] && break
  case "$line" in
    Content-Length:*|content-length:*)
      CL=${line#*:}
      CL=$(printf '%s' "$CL" | tr -d ' \r')
      ;;
  esac
done

# ---------- 仪表盘 / 统计 API ----------
case "$path" in
  /api/stats|/api/stats\?*)
    f=/var/tmp/stats.json
    if [ -f "$f" ]; then body=$(cat "$f"); else body='{"ready":false}'; fi
    printf 'HTTP/1.0 200 OK\r\nContent-Type: application/json\r\nCache-Control: no-cache\r\nConnection: close\r\nContent-Length: %d\r\n\r\n%s' "$(printf '%s' "$body" | wc -c)" "$body"
    exit 0
    ;;
  /hosts|/hosts\?*)
    f=/var/tmp/gh_hosts.txt
    if [ -f "$f" ]; then body=$(cat "$f"); else body='# not ready'; fi
    printf 'HTTP/1.0 200 OK\r\nContent-Type: text/plain; charset=utf-8\r\nCache-Control: no-cache\r\nConnection: close\r\nContent-Length: %d\r\n\r\n%s' "$(printf '%s' "$body" | wc -c)" "$body"
    exit 0
    ;;
  /|/index.html|/\?*|/index.html\?*)
    if [ -f /var/config/dashboard.html ]; then
      printf 'HTTP/1.0 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nCache-Control: no-cache\r\nConnection: close\r\n\r\n'
      cat /var/config/dashboard.html
      exit 0
    fi
    ;;
esac

case "$path" in
  /favicon.ico*)
    printf 'HTTP/1.0 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n'
    exit 0
    ;;
esac

# ---------- aria2 RPC 同源转发（8088/rpc -> 127.0.0.1:6800） ----------
if [ "$path" = "/rpc" ]; then
  body=""
  if [ "$CL" -gt 0 ] 2>/dev/null; then
    body=$(dd bs=$CL count=1 2>/dev/null)
  fi
  resp=$(printf '%s' "$body" | curl -s -m 15 --data-binary @- http://127.0.0.1:6800/jsonrpc)
  [ -n "$resp" ] || resp='{"jsonrpc":"2.0","id":null,"error":{"code":-1,"message":"aria2 RPC unavailable"}}'
  rlen=$(printf '%s' "$resp" | wc -c)
  printf 'HTTP/1.0 200 OK\r\nContent-Type: application/json\r\nCache-Control: no-cache\r\nConnection: close\r\nContent-Length: %d\r\n\r\n%s' "$rlen" "$resp"
  exit 0
fi

# ---------- 下载队列接口 ----------
case "$path" in
  /dl|/dl\?*)
    q=""
    case "$path" in *\?*) q=${path#*\?} ;; esac
    add=""
    case "&$q&" in
      *"&url="*)
        add=${q#*url=}
        add=${add%%&*}
        ;;
    esac
    if [ -n "$add" ]; then
      url=$(printf '%s' "$add" | awk '
        function h(c){ return index("0123456789abcdef", tolower(c)) - 1 }
        {
          gsub(/\+/, " ")
          out = ""
          for (i = 1; i <= length($0); i++) {
            c = substr($0, i, 1)
            if (c == "%" && i + 2 <= length($0)) {
              a = h(substr($0, i + 1, 1)); b = h(substr($0, i + 2, 1))
              if (a >= 0 && b >= 0) {
                out = out sprintf("%c", a * 16 + b)
                i += 2
              } else {
                out = out c
              }
            } else {
              out = out c
            }
          }
          printf "%s", out
        }')
      url=$(printf '%s' "$url" | tr -d '\r\n\t')
      case "$url" in
        http://*|https://*|ftp://*)
          mkdir -p /var/tmp/dlq
          printf '%s\n' "$url" >> /var/tmp/dlq/queue
          ;;
      esac
    fi
    case "&$q&" in
      *"&clear=1"*) : > /var/tmp/dlq/history ;;
    esac
    printf 'HTTP/1.1 303 See Other\r\nLocation: /\r\nContent-Length: 0\r\nConnection: close\r\n\r\n'
    exit 0
    ;;
esac

# ---------- BT / 磁力页（aria2 RPC 6800） ----------
case "$path" in
  /bt|/bt\?*)
    printf 'HTTP/1.0 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nCache-Control: no-cache\r\nConnection: close\r\n\r\n'
    cat <<'HTMLEOF'
<!DOCTYPE html><html lang=zh><head><meta charset=utf-8>
<meta name=viewport content="width=device-width,initial-scale=1">
<title>BT 下载</title>
<style>
*{box-sizing:border-box}body{margin:0;font:14px/1.5 -apple-system,'Segoe UI',Roboto,sans-serif;background:#f5f6f8;color:#222}
header{background:#1f6feb;color:#fff;padding:16px 20px}h1{margin:0;font-size:18px;font-weight:600}
main{max-width:960px;margin:0 auto;padding:16px}
section{background:#fff;border-radius:10px;padding:14px 16px;margin-bottom:16px;box-shadow:0 1px 3px rgba(0,0,0,.08)}
h2{font-size:15px;margin:0 0 10px}table{width:100%;border-collapse:collapse}
td,th{padding:6px 4px;border-bottom:1px solid #eee;text-align:left;font-size:13px;vertical-align:top}
th{color:#666;font-weight:500}.n{text-align:right;white-space:nowrap}
input[type=text]{width:100%;padding:8px;border:1px solid #ccc;border-radius:6px}
button{padding:6px 12px;border:0;border-radius:6px;background:#1f6feb;color:#fff;font-size:13px;cursor:pointer}
button.gray{background:#6e7781}.muted{color:#888;font-size:12px}.d{word-break:break-all}
a{color:#1f6feb;text-decoration:none}
</style></head><body>
<header><h1>BT / 磁力下载</h1></header><main>
<section><h2>添加任务</h2>
<input id=uri placeholder="粘贴 magnet:?xt=... 或 HTTP 直链">
<div style="margin-top:8px"><button onclick="add()">开始下载</button> <span id=msg class=muted></span></div>
<div class=muted style="margin-top:8px">下载目录：U 盘 /opt/downloads（FTP 里可看到）。支持磁力、.torrent 链接和普通 HTTP/HTTPS 直链。</div>
</section>
<section><h2>任务 <span id=stat class=muted></span></h2>
<table><thead><tr><th>名称</th><th class=n>进度</th><th class=n>速度</th><th class=n>状态</th><th></th></tr></thead><tbody id=rows><tr><td colspan=5 class=muted>加载中…</td></tr></tbody></table>
<div style="margin-top:10px"><button class=gray onclick="refresh()">刷新</button> <a href="/">返回首页</a></div>
</section>
</main>
<script>
var TOKEN='CHANGE_ME_RPC_TOKEN';
function rpc(m,p,cb){var x=new XMLHttpRequest();x.open('POST','/rpc');x.onload=function(){try{var r=JSON.parse(x.responseText);cb(r.result)}catch(e){cb(null)}};x.onerror=function(){cb(null)};x.send(JSON.stringify({jsonrpc:'2.0',id:1,method:m,params:['token:'+TOKEN].concat(p||[])}))}
function fmt(n){n=Number(n)||0;var u=['B','KB','MB','GB'];var i=0;while(n>=1024&&i<3){n/=1024;i++}return n.toFixed(i?1:0)+u[i]}
function render(list){
 var tb=document.getElementById('rows');if(!list||!list.length){tb.innerHTML='<tr><td colspan=5 class=muted>暂无任务</td></tr>';return}
 var h='';
 for(var i=0;i<list.length;i++){var t=list[i];var f=(t.files&&t.files[0])||{};var name=f.path||(t.bittorrent&&t.bittorrent.info&&t.bittorrent.info.name)||t.gid;
  var len=Number(t.totalLength)||0,done=Number(t.completedLength)||0;var pct=len?Math.floor(done*100/len):0;
  var sp=Number(t.downloadSpeed)||0;
  h+='<tr><td class=d>'+name+'<div class=muted>'+t.gid+'</div></td><td class=n>'+pct+'%<div class=muted>'+fmt(done)+'/'+fmt(len)+'</div></td><td class=n>'+fmt(sp)+'/s</td><td class=n>'+t.status+'</td><td class=n><button class=gray onclick="act(\'aria2.remove\',\''+t.gid+'\')">删除</button></td></tr>'}
 tb.innerHTML=h}
function refresh(){
 rpc('aria2.getGlobalStat',[],function(g){document.getElementById('stat').textContent=g?('↓'+fmt(g.downloadSpeed)+'/s ↑'+fmt(g.uploadSpeed)+'/s'):'RPC 无响应'});
 rpc('aria2.tellActive',[],function(a){rpc('aria2.tellWaiting',[0,20],function(w){rpc('aria2.tellStopped',[0,10],function(s){render((a||[]).concat(w||[]).concat((s||[]).filter(function(x){return x.status!='removed'})))})})})
}
function add(){var u=document.getElementById('uri').value.trim();if(!u){return}
 var m=document.getElementById('msg');m.textContent='提交中…';
 rpc('aria2.addUri',[[u]],function(r){if(r){m.textContent='已加入：'+r;document.getElementById('uri').value='';setTimeout(refresh,800)}else{m.textContent='失败（检查链接或 RPC）'}})}
function act(m,g){rpc(m,[g],function(){setTimeout(refresh,600)})}
refresh();setInterval(refresh,5000);
</script></body></html>
HTMLEOF
    exit 0
    ;;
esac

# ---------- 统计页 ----------
L1=/var/tmp/dnsq.log.1
L2=/var/tmp/dnsq.log
touch "$L2" 2>/dev/null
LSZ=$(wc -c < "$L2" 2>/dev/null)
[ -n "$LSZ" ] || LSZ=0
NOW=$(date '+%Y-%m-%d %H:%M:%S')
UP=$(awk '{ printf "%d", $1 }' /proc/uptime 2>/dev/null)
[ -n "$UP" ] || UP=0
set -- $(pidof dnsmasq 2>/dev/null)
DPID=$1

# ---------- 系统状态（CPU / 内存 / 存储） ----------
read -r _ u1 n1 s1 i1 w1 ir1 si1 st1 g1 < /proc/stat 2>/dev/null
sleep 1
read -r _ u2 n2 s2 i2 w2 ir2 si2 st2 g2 < /proc/stat 2>/dev/null
du=$(( ${u2:-0} - ${u1:-0} )); dn=$(( ${n2:-0} - ${n1:-0} ))
ds=$(( ${s2:-0} - ${s1:-0} )); di=$(( ${i2:-0} - ${i1:-0} ))
dw=$(( ${w2:-0} - ${w1:-0} )); dir=$(( ${ir2:-0} - ${ir1:-0} ))
dsi=$(( ${si2:-0} - ${si1:-0} )); dst=$(( ${st2:-0} - ${st1:-0} ))
dt=$((du + dn + ds + di + dw + dir + dsi + dst))
cpuuse=0
[ "$dt" -gt 0 ] && cpuuse=$(( (dt - di - dw) * 100 / dt ))
[ "$cpuuse" -ge 0 ] 2>/dev/null || cpuuse=0
cores=$(grep -c '^processor' /proc/cpuinfo 2>/dev/null)
[ -n "$cores" ] && [ "$cores" -gt 0 ] || cores=1
load=$(awk '{print $1" "$2" "$3}' /proc/loadavg 2>/dev/null)
[ -n "$load" ] || load="--"

memtotal=$(awk '/^MemTotal:/{print $2}' /proc/meminfo 2>/dev/null)
memavail=$(awk '/^MemAvailable:/{print $2}' /proc/meminfo 2>/dev/null)
[ -n "$memavail" ] || memavail=$(awk '/^MemFree:/{print $2}' /proc/meminfo 2>/dev/null)
memtotal=${memtotal:-0}; memavail=${memavail:-0}
memused=$((memtotal - memavail))
[ "$memused" -ge 0 ] 2>/dev/null || memused=0
mempct=0
[ "$memtotal" -gt 0 ] && mempct=$((memused * 100 / memtotal))
memused_s="$((memused / 1024))M"
memtotal_s="$((memtotal / 1024))M"

dfs=$(df -k /var/tmp/ftproot 2>/dev/null | tail -n 1)
set -- $dfs
dtot=${2:-0}; dused=${3:-0}; dpct=${5%\%}
dpct=${dpct:-0}
diskinfo="未检测到"
if [ "$dtot" -gt 0 ] 2>/dev/null; then
  if [ "$dtot" -ge 1048576 ]; then
    dtotal_s="$((dtot / 1048576))G"
  else
    dtotal_s="$((dtot / 1024))M"
  fi
  if [ "$dused" -lt 1048576 ]; then
    dused_s="$((dused / 1024))M"
  else
    dused_s="$((dused / 1048576))G"
  fi
  case "${1:-}" in
    /dev/sd*|fuse*) dlabel="U 盘" ;;
    tmpfs|rootfs|/dev/root) dlabel="内存盘" ;;
    *) dlabel="存储" ;;
  esac
  diskinfo="${dused_s} / ${dtotal_s}（${dpct}%）· ${dlabel}"
fi

printf 'HTTP/1.0 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nCache-Control: no-cache\r\nConnection: close\r\n\r\n'

if [ -f "$L1" ]; then
  awk -v now="$NOW" -v up="$UP" -v lsize="$LSZ" -v dpid="$DPID" \
      -v cpuuse="$cpuuse" -v cores="$cores" -v load="$load" \
      -v memused="$memused_s" -v memtotal="$memtotal_s" -v mempct="$mempct" \
      -v diskinfo="$diskinfo" -f /var/config/stats.awk "$L1" "$L2" 2>/dev/null
else
  awk -v now="$NOW" -v up="$UP" -v lsize="$LSZ" -v dpid="$DPID" \
      -v cpuuse="$cpuuse" -v cores="$cores" -v load="$load" \
      -v memused="$memused_s" -v memtotal="$memtotal_s" -v mempct="$mempct" \
      -v diskinfo="$diskinfo" -f /var/config/stats.awk "$L2" 2>/dev/null
fi
