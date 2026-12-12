#!/bin/sh
# CPU / 内存 / U 盘历史曲线页
# 由 stats_http.sh 路由：/history

path=${1:-/history}
set -f
# 消费请求头
while read -r line; do
  line=$(printf '%s' "$line" | tr -d '\r')
  [ -z "$line" ] && break
done

LOG=/var/config/history.tsv
touch "$LOG" 2>/dev/null

last=$(tail -n 1 "$LOG" 2>/dev/null)
set -- $last
ts=${1:-0}; cpu=${2:-}; mem=${3:-}; disk=${4:-}
case "$ts" in ''|*[!0-9]*) ts=0 ;; esac

cpuv="--"; memv="--"; diskv="--"
case "$cpu" in ''|*[!0-9]*) ;; *) cpuv="$cpu%" ;; esac
case "$mem" in ''|*[!0-9]*) ;; *) memv="$mem%" ;; esac
case "$disk" in ''|*[!0-9]*) ;; *) diskv="$disk%" ;; esac
lasttime="-"
[ "$ts" -gt 0 ] 2>/dev/null && lasttime=$(date -r "$LOG" '+%m-%d %H:%M' 2>/dev/null)
[ -n "$lasttime" ] || lasttime="-"

printf 'HTTP/1.0 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nCache-Control: no-cache\r\nConnection: close\r\n\r\n'
cat <<'HTML'
<!DOCTYPE html><html lang=zh><head><meta charset=utf-8><meta name=viewport content="width=device-width,initial-scale=1">
<meta http-equiv=refresh content=60>
<title>系统历史曲线</title><style>
*{box-sizing:border-box}body{margin:0;font:14px/1.5 -apple-system,'Segoe UI',Roboto,sans-serif;background:#f5f6f8;color:#222}
header{background:#1f6feb;color:#fff;padding:16px 20px}h1{margin:0;font-size:18px;font-weight:600}
header a{color:#dbe7ff;text-decoration:none;font-size:13px}
main{max-width:1000px;margin:0 auto;padding:16px}
section{background:#fff;border-radius:10px;padding:14px 16px;margin-bottom:16px;box-shadow:0 1px 3px rgba(0,0,0,.08)}
.cards{display:flex;gap:12px;flex-wrap:wrap;margin-bottom:16px}
.card{flex:1 1 120px;background:#fff;border-radius:10px;padding:12px 14px;box-shadow:0 1px 3px rgba(0,0,0,.08)}
.card b{display:block;font-size:24px;color:#1f6feb}.card span{color:#666;font-size:12px}
#chart{width:100%;height:320px;display:block}
.btns{display:flex;gap:8px;margin-top:10px;flex-wrap:wrap}
button{padding:7px 14px;border:0;border-radius:6px;background:#e8ecf3;color:#333;font-size:13px;cursor:pointer}
button.on{background:#1f6feb;color:#fff}.muted{color:#888;font-size:12px}
a{color:#1f6feb;text-decoration:none}
</style></head><body><header><h1>系统历史曲线</h1><a href="/">← 返回面板</a></header><main>
HTML

printf '<div class=cards><div class=card><b>%s</b><span>CPU 使用率</span></div><div class=card><b>%s</b><span>内存使用率</span></div><div class=card><b>%s</b><span>U 盘使用率</span></div></div>\n' "$cpuv" "$memv" "$diskv"
printf '<section><div class=muted>最近一次采样：%s　·　每 5 分钟采样，保留最近 7 天</div>\n' "$(printf '%s' "$lasttime")"
printf '<canvas id=chart></canvas><div class=btns><button class=on id=b6 onclick="setRange(6)">6 小时</button><button id=b24 onclick="setRange(24)">24 小时</button><button id=b168 onclick="setRange(168)">7 天</button></div></section>\n'

printf '<script>var DATA=['
awk 'NF>=4 { printf "%s[%s,%s,%s,%s]", (n++?",":""), $1, $2, $3, $4 }' "$LOG" 2>/dev/null
printf '];</script>\n'

cat <<'HTML'
<script>
var COLORS=['#1f6feb','#1a7f37','#d29922'];
var NAMES=['CPU','内存','U 盘'];
var cur=6;
function setRange(h){cur=h;['b6','b24','b168'].forEach(function(id){document.getElementById(id).className=''});document.getElementById('b'+(h===6?'6':(h===24?'24':'168'))).className='on';draw()}
function fmt(t){var d=new Date(t*1000);function p(n){return (n<10?'0':'')+n}return p(d.getMonth()+1)+'-'+p(d.getDate())+' '+p(d.getHours())+':'+p(d.getMinutes())}
function draw(){
 var c=document.getElementById('chart');if(!c)return;
 var dpr=window.devicePixelRatio||1,w=c.clientWidth||320,h=320;
 c.width=w*dpr;c.height=h*dpr;var g=c.getContext('2d');g.setTransform(dpr,0,0,dpr,0,0);g.clearRect(0,0,w,h);
 var pad={l:38,r:12,t:22,b:28},W=w-pad.l-pad.r,H=h-pad.t-pad.b;
 if(!DATA.length){g.fillStyle='#888';g.font='13px sans-serif';g.fillText('还没有采样数据，等待下一次采样…',pad.l,pad.t+H/2);return}
 var now=Date.now()/1000,from=now-cur*3600;
 var d=DATA.filter(function(x){return x[0]>=from});
 if(!d.length)d=DATA.slice(-1);
 g.strokeStyle='#e5e7eb';g.fillStyle='#888';g.font='11px sans-serif';g.lineWidth=1;
 for(var v=0;v<=100;v+=25){var y=pad.t+H-v/100*H;g.beginPath();g.moveTo(pad.l,y);g.lineTo(pad.l+W,y);g.stroke();g.fillText(v+'%',4,y+3)}
 g.fillText(fmt(from),pad.l,pad.t+H+18);
 g.textAlign='right';g.fillText(fmt(now),pad.l+W,pad.t+H+18);g.textAlign='left';
 for(var s=1;s<=3;s++){
  g.strokeStyle=COLORS[s-1];g.lineWidth=2;g.beginPath();
  for(var i=0;i<d.length;i++){var x=pad.l+(d[i][0]-from)/(now-from||1)*W;var y=pad.t+H-d[i][s]/100*H;if(i===0)g.moveTo(x,y);else g.lineTo(x,y)}
  g.stroke();
  if(d.length===1){var x1=pad.l+(d[0][0]-from)/(now-from||1)*W,y1=pad.t+H-d[0][s]/100*H;g.fillStyle=COLORS[s-1];g.beginPath();g.arc(x1,y1,3,0,6.283);g.fill()}
 }
 var lx=pad.l;for(var s=0;s<3;s++){g.fillStyle=COLORS[s];g.fillRect(lx,4,8,8);g.fillStyle='#444';g.font='12px sans-serif';g.fillText(NAMES[s],lx+12,12);lx+=62}
}
window.addEventListener('resize',draw);draw();
</script></main></body></html>
HTML
exit 0
