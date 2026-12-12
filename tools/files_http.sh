#!/bin/sh
# U 盘网页文件管理 + 在线播放
# 由 stats_http.sh 路由：/files /files/raw /files/play /files/action

path=${1:-/files}
set -f
ROOT=/var/tmp/ftproot
mkdir -p "$ROOT" 2>/dev/null

# ---- 读请求头（Range 用于视频拖动） ----
RANGE=""
while read -r line; do
  line=$(printf '%s' "$line" | tr -d '\r')
  [ -z "$line" ] && break
  case "$line" in
    [Rr]ange:*) RANGE=${line#*:}; RANGE=$(printf '%s' "$RANGE" | tr -d ' ') ;;
  esac
done

q=""
case "$path" in *\?*) q=${path#*\?} ;; esac
route=${path%%\?*}

qget() {
  case "&$q&" in
    *"&$1="*) v=${q#*"$1="}; v=${v%%&*}; printf '%s' "$v" ;;
    *) printf '' ;;
  esac
}

urldecode() {
  printf '%s' "$1" | awk '
    function h(c){ return index("0123456789abcdef", tolower(c)) - 1 }
    {
      gsub(/\+/, " ")
      out = ""
      for (i = 1; i <= length($0); i++) {
        c = substr($0, i, 1)
        if (c == "%" && i + 2 <= length($0)) {
          a = h(substr($0, i + 1, 1)); b = h(substr($0, i + 2, 1))
          if (a >= 0 && b >= 0) { out = out sprintf("%c", a * 16 + b); i += 2 }
          else out = out c
        } else out = out c
      }
      printf "%s", out
    }'
}

esc() {
  printf '%s' "$1" | sed 's/&/\&amp;/g; s/</\&lt;/g; s/>/\&gt;/g; s/"/\&quot;/g'
}

send() {
  code=$1; ctype=$2; body=$3
  printf 'HTTP/1.0 %s\r\nContent-Type: %s\r\nCache-Control: no-cache\r\nConnection: close\r\nContent-Length: %d\r\n\r\n%s' \
    "$code" "$ctype" "$(printf '%s' "$body" | wc -c)" "$body"
  exit 0
}

err() {
  send "$1" 'text/html; charset=utf-8' "<!DOCTYPE html><html lang=zh><meta charset=utf-8><meta name=viewport content=\"width=device-width,initial-scale=1\"><h2>$2</h2><p><a href=\"/files\">返回文件管理</a></p>"
}

resolve() {
  rel=$(urldecode "$1")
  rel=${rel#/}
  case "/$rel/" in *"/../"*) return 1 ;; esac
  full=$(readlink -f "$ROOT/$rel" 2>/dev/null)
  [ -n "$full" ] || return 1
  case "$full" in
    "$ROOT"|"$ROOT"/*) printf '%s' "$full"; return 0 ;;
    *) return 1 ;;
  esac
}

ctype_of() {
  case "$1" in
    mp4|m4v) echo 'video/mp4' ;;
    webm) echo 'video/webm' ;;
    mkv) echo 'video/x-matroska' ;;
    avi) echo 'video/x-msvideo' ;;
    mov) echo 'video/quicktime' ;;
    ts) echo 'video/mp2t' ;;
    mp3) echo 'audio/mpeg' ;;
    m4a|aac) echo 'audio/mp4' ;;
    flac) echo 'audio/flac' ;;
    wav) echo 'audio/wav' ;;
    ogg|oga) echo 'audio/ogg' ;;
    jpg|jpeg) echo 'image/jpeg' ;;
    png) echo 'image/png' ;;
    gif) echo 'image/gif' ;;
    webp) echo 'image/webp' ;;
    bmp) echo 'image/bmp' ;;
    pdf) echo 'application/pdf' ;;
    txt|log|md|csv) echo 'text/plain; charset=utf-8' ;;
    zip) echo 'application/zip' ;;
    rar) echo 'application/vnd.rar' ;;
    7z) echo 'application/x-7z-compressed' ;;
    *) echo 'application/octet-stream' ;;
  esac
}

# ---------- 目录列表 ----------
list_page() {
  raw=$(qget path)
  rel=""
  if [ -n "$raw" ]; then
    full=$(resolve "$raw") || err 400 "路径不合法"
    [ -d "$full" ] || err 400 "不是目录"
    rel=${full#"$ROOT"}
    rel=${rel#/}
  else
    full=$ROOT
  fi

  dfs=$(df -k "$ROOT" 2>/dev/null | tail -n 1)
  set -- $dfs
  dtot=${2:-0}; dused=${3:-0}; dpct=${5%\%}
  dpct=${dpct:-0}
  if [ "$dtot" -gt 0 ] 2>/dev/null; then
    if [ "$dtot" -ge 1048576 ]; then dtotal_s="$((dtot / 1048576))G"; else dtotal_s="$((dtot / 1024))M"; fi
    if [ "$dused" -lt 1048576 ]; then dused_s="$((dused / 1024))M"; else dused_s="$((dused / 1048576))G"; fi
    case "${1:-}" in
      /dev/sd*|fuse*) dlabel="U 盘" ;;
      tmpfs|rootfs|/dev/root) dlabel="内存盘（U 盘未挂载）" ;;
      *) dlabel="存储" ;;
    esac
    diskinfo="${dused_s} / ${dtotal_s}（${dpct}%）· ${dlabel}"
  else
    diskinfo="未检测到存储"
  fi

  printf 'HTTP/1.0 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nCache-Control: no-cache\r\nConnection: close\r\n\r\n'
  printf '<!DOCTYPE html><html lang=zh><head><meta charset=utf-8><meta name=viewport content="width=device-width,initial-scale=1"><title>U 盘文件</title><style>'
  cat <<'CSS'
*{box-sizing:border-box}body{margin:0;font:14px/1.5 -apple-system,'Segoe UI',Roboto,sans-serif;background:#f5f6f8;color:#222}
header{background:#1f6feb;color:#fff;padding:16px 20px}h1{margin:0;font-size:18px;font-weight:600}
header a{color:#dbe7ff;text-decoration:none;font-size:13px}
main{max-width:1100px;margin:0 auto;padding:16px}
section{background:#fff;border-radius:10px;padding:14px 16px;margin-bottom:16px;box-shadow:0 1px 3px rgba(0,0,0,.08)}
table{width:100%;border-collapse:collapse}td,th{padding:7px 4px;border-bottom:1px solid #eee;text-align:left;font-size:13px;vertical-align:middle}
th{color:#666;font-weight:500}.n{text-align:right;white-space:nowrap}.muted{color:#888;font-size:12px}
.tag{display:inline-block;padding:1px 6px;border-radius:4px;background:#eef2ff;color:#1f6feb;font-size:11px;margin-right:6px}
.tag.d{background:#fff4e5;color:#9a6700}.tag.v{background:#e8f5e9;color:#1a7f37}.tag.i{background:#f3e8ff;color:#8250df}
a{color:#1f6feb;text-decoration:none;word-break:break-all}
button{padding:5px 10px;border:0;border-radius:6px;background:#1f6feb;color:#fff;font-size:12px;cursor:pointer;margin:1px}
button.gray{background:#6e7781}button.red{background:#cf222e}
.ops{text-align:right;white-space:nowrap}.path{font-weight:600;word-break:break-all}
@media(max-width:640px){.mt{display:none}.ops button{padding:4px 7px}}
CSS
  printf '</style></head><body data-rel="%s"><header><h1>U 盘文件</h1><a href="/">← 返回面板</a></header><main>' "$(esc "$rel")"
  printf '<section><div class=path>%s</div><div class=muted style="margin-top:4px">%s</div>' "/$(esc "$rel")" "$(esc "$diskinfo")"
  cat <<'HTML'
<div style="margin-top:10px">
<button onclick="mkdirPrompt()">新建文件夹</button>
<button class="gray" onclick="location.href='/files'">根目录</button>
<span class=muted style="margin-left:8px">上传请用 FTP 或 SMB；视频可直接点文件名在线播放。</span>
</div></section>
<section><table><thead><tr><th>名称</th><th class=n>大小</th><th class="n mt">修改时间</th><th class=ops>操作</th></tr></thead><tbody>
HTML
  emit_rows "$full" "$rel" | awk -F '\t' -v rel="$rel" '
    function esc(s){ gsub(/&/,"\\&amp;",s); gsub(/</,"\\&lt;",s); gsub(/>/,"\\&gt;",s); gsub(/"/,"\\&quot;",s); return s }
    function human(n){
      if (n < 1024) return n " B"
      if (n < 1048576) return sprintf("%.1f KB", n/1024)
      if (n < 1073741824) return sprintf("%.1f MB", n/1048576)
      return sprintf("%.2f GB", n/1073741824)
    }
    {
      typ=$1; name=$2; size=$3+0; mt=$4
      full=(rel=="" ? name : rel "/" name)
      ext=tolower(name); sub(/.*\./,"",ext)
      if (typ=="d") {
        printf "<tr><td><span class=\"tag d\">目录</span><a href=\"#\" data-type=\"d\" data-path=\"%s\" onclick=\"openItem(this)\">%s</a></td><td class=n>-</td><td class=\"n mt\">%s</td><td class=ops><button class=gray data-path=\"%s\" onclick=\"act('"'"'rename'"'"',this)\">重命名</button><button class=red data-path=\"%s\" onclick=\"act('"'"'delete'"'"',this)\">删除</button></td></tr>\n", esc(full), esc(name), esc(mt), esc(full), esc(full)
      } else if (ext ~ /^(mp4|m4v|webm|mov|ts|mp3|m4a|aac|flac|wav|ogg|oga)$/) {
        printf "<tr><td><span class=\"tag v\">媒体</span><a href=\"#\" data-type=\"v\" data-path=\"%s\" onclick=\"openItem(this)\">%s</a></td><td class=n>%s</td><td class=\"n mt\">%s</td><td class=ops><button data-path=\"%s\" onclick=\"openItem(this)\">播放</button><button class=gray data-path=\"%s\" onclick=\"dl(this)\">下载</button><button class=gray data-path=\"%s\" onclick=\"act('"'"'rename'"'"',this)\">重命名</button><button class=red data-path=\"%s\" onclick=\"act('"'"'delete'"'"',this)\">删除</button></td></tr>\n", esc(full), esc(name), human(size), esc(mt), esc(full), esc(full), esc(full), esc(full)
      } else if (ext ~ /^(jpg|jpeg|png|gif|webp|bmp)$/) {
        printf "<tr><td><span class=\"tag i\">图片</span><a href=\"#\" data-type=\"i\" data-path=\"%s\" onclick=\"openItem(this)\">%s</a></td><td class=n>%s</td><td class=\"n mt\">%s</td><td class=ops><button data-path=\"%s\" onclick=\"openItem(this)\">查看</button><button class=gray data-path=\"%s\" onclick=\"dl(this)\">下载</button><button class=gray data-path=\"%s\" onclick=\"act('"'"'rename'"'"',this)\">重命名</button><button class=red data-path=\"%s\" onclick=\"act('"'"'delete'"'"',this)\">删除</button></td></tr>\n", esc(full), esc(name), human(size), esc(mt), esc(full), esc(full), esc(full), esc(full)
      } else {
        printf "<tr><td><span class=\"tag\">文件</span><a href=\"#\" data-type=\"f\" data-path=\"%s\" onclick=\"openItem(this)\">%s</a></td><td class=n>%s</td><td class=\"n mt\">%s</td><td class=ops><button class=gray data-path=\"%s\" onclick=\"dl(this)\">下载</button><button class=gray data-path=\"%s\" onclick=\"act('"'"'rename'"'"',this)\">重命名</button><button class=red data-path=\"%s\" onclick=\"act('"'"'delete'"'"',this)\">删除</button></td></tr>\n", esc(full), esc(name), human(size), esc(mt), esc(full), esc(full), esc(full)
      }
    }'
  cat <<'HTML'
</tbody></table></section>
</main>
<script>
var REL=document.body.getAttribute('data-rel')||'';
function openItem(el){var t=el.getAttribute('data-type'),p=el.getAttribute('data-path');if(t==='d'){location='/files?path='+encodeURIComponent(p)}else if(t==='v'||t==='i'){location='/files/play?path='+encodeURIComponent(p)}else{dl(el)}}
function dl(el){var p=el.getAttribute('data-path');var n=p.split('/').pop();location='/files/raw?dl=1&name='+encodeURIComponent(n)+'&path='+encodeURIComponent(p)}
function act(op,el){var p=el.getAttribute('data-path');if(op==='delete'){if(!confirm('确定删除 '+p+' ？'))return}if(op==='rename'){var n=prompt('新名称',p.split('/').pop());if(!n)return;fetch('/files/action?op=rename&path='+encodeURIComponent(p)+'&name='+encodeURIComponent(n)).then(function(r){if(r.ok)location.reload();else r.text().then(function(t){alert(t)})});return}fetch('/files/action?op='+op+'&path='+encodeURIComponent(p)).then(function(r){if(r.ok)location.reload();else r.text().then(function(t){alert(t)})})}
function mkdirPrompt(){var n=prompt('新文件夹名称');if(!n)return;fetch('/files/action?op=mkdir&path='+encodeURIComponent(REL)+'&name='+encodeURIComponent(n)).then(function(r){if(r.ok)location.reload();else r.text().then(function(t){alert(t)})})}
</script></body></html>
HTML
  exit 0
}

emit_rows() {
  dir=$1
  set +f
  for typ in d f; do
    for f in "$dir"/* "$dir"/.[!.]* "$dir"/..?*; do
      [ -e "$f" ] || continue
      name=${f##*/}
      [ "$name" = "." ] && continue
      [ "$name" = ".." ] && continue
      if [ "$typ" = "d" ] && [ ! -d "$f" ]; then continue; fi
      if [ "$typ" = "f" ] && [ -d "$f" ]; then continue; fi
      size=$(stat -c %s "$f" 2>/dev/null)
      [ -n "$size" ] || size=0
      mt=$(date -r "$f" '+%m-%d %H:%M' 2>/dev/null)
      [ -n "$mt" ] || mt="-"
      printf '%s\t%s\t%s\t%s\n' "$typ" "$name" "$size" "$mt"
    done
  done
}

# ---------- 在线播放 ----------
play_page() {
  raw=$(qget path)
  [ -n "$raw" ] || err 400 "缺少文件路径"
  full=$(resolve "$raw") || err 400 "路径不合法"
  [ -f "$full" ] || err 404 "文件不存在"
  rel=${full#"$ROOT"}
  rel=${rel#/}
  name=${full##*/}
  ext=${name##*.}
  ext=$(printf '%s' "$ext" | tr 'A-Z' 'a-z')
  size=$(stat -c %s "$full" 2>/dev/null)
  [ -n "$size" ] || size=0

  printf 'HTTP/1.0 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nCache-Control: no-cache\r\nConnection: close\r\n\r\n'
  printf '<!DOCTYPE html><html lang=zh><head><meta charset=utf-8><meta name=viewport content="width=device-width,initial-scale=1"><title>%s</title><style>' "$(esc "$name")"
  cat <<'CSS'
*{box-sizing:border-box}body{margin:0;font:14px/1.5 -apple-system,'Segoe UI',Roboto,sans-serif;background:#111;color:#eee}
header{background:#1f6feb;padding:14px 18px}header a{color:#dbe7ff;text-decoration:none;font-size:13px}h1{margin:0;font-size:16px;font-weight:600;word-break:break-all}
main{max-width:1000px;margin:0 auto;padding:16px}video,audio,img{width:100%;max-height:80vh;background:#000;border-radius:8px;display:block}
audio{background:#222;padding:10px}img{object-fit:contain;background:#000}
.muted{color:#aaa;font-size:12px;margin-top:10px;word-break:break-all}a{color:#8ab4ff}
button{padding:8px 14px;border:0;border-radius:6px;background:#1f6feb;color:#fff;font-size:13px;margin-top:12px}
CSS
  printf '</style></head><body data-path="%s"><header><a href="/files">← 返回文件管理</a><h1>%s</h1></header><main><div id=player></div><div id=ctrl style="margin-top:10px"></div><div class=muted>%s B · 浏览器不支持 MKV/AVI 时请下载，或用 DLNA 在电视播放。</div><div><a id=dl><button>下载文件</button></a></div></main>' "$(esc "$rel")" "$(esc "$name")" "$size"
  cat <<'JS'
<script>
var P=document.body.getAttribute('data-path');
var ext=P.split('.').pop().toLowerCase();
var src='/files/raw?path='+encodeURIComponent(P);
var box=document.getElementById('player');
var v=null;
if(['mp4','m4v','webm','mov','ts'].indexOf(ext)>=0){v=document.createElement('video');v.controls=true;v.autoplay=true;v.setAttribute('playsinline','');v.setAttribute('preload','metadata')}
else if(['mp3','m4a','aac','flac','wav','ogg','oga'].indexOf(ext)>=0){v=document.createElement('audio');v.controls=true;v.autoplay=true;v.setAttribute('preload','metadata')}
else if(['jpg','jpeg','png','gif','webp','bmp'].indexOf(ext)>=0){v=document.createElement('img')}
else{box.innerHTML='<p>该格式浏览器可能无法直接播放，请下载后使用本地播放器。</p>'}
if(v){v.src=src;box.appendChild(v)}
if(v && (v.tagName==='VIDEO'||v.tagName==='AUDIO')){var b=document.createElement('button');b.textContent='播放';b.onclick=function(){v.play()};document.getElementById('ctrl').appendChild(b)}
document.getElementById('dl').href='/files/raw?dl=1&name='+encodeURIComponent(P.split('/').pop())+'&path='+encodeURIComponent(P);
</script></body></html>
JS
  exit 0
}

# ---------- 原始文件 / Range ----------
raw_file() {
  raw=$(qget path)
  [ -n "$raw" ] || err 400 "缺少文件路径"
  full=$(resolve "$raw") || err 400 "路径不合法"
  [ -f "$full" ] || err 404 "文件不存在"
  size=$(stat -c %s "$full" 2>/dev/null)
  [ -n "$size" ] || size=0
  name=${full##*/}
  ext=${name##*.}
  ext=$(printf '%s' "$ext" | tr 'A-Z' 'a-z')
  ctype=$(ctype_of "$ext")

  rstart=0; rend=$((size - 1)); partial=0; badrange=0
  case "$RANGE" in
    bytes=*)
      r=${RANGE#bytes=}
      r=${r%%,*}
      s=${r%-*}; e=${r#*-}
      if [ "$size" -le 0 ] 2>/dev/null; then
        badrange=1
      elif [ -z "$s" ]; then
        # bytes=-N：最后 N 字节
        case "$e" in
          ''|*[!0-9]*) badrange=1 ;;
          *)
            n=$e
            [ "$n" -gt 0 ] || n=1
            [ "$n" -le "$size" ] || n=$size
            rstart=$((size - n)); rend=$((size - 1)); partial=1
            ;;
        esac
      else
        case "$s" in
          *[!0-9]*) badrange=1 ;;
          *)
            case "$e" in ''|*[!0-9]*) e=$((size - 1)) ;; esac
            [ "$e" -ge "$s" ] 2>/dev/null || e=$((size - 1))
            [ "$e" -lt "$size" ] 2>/dev/null || e=$((size - 1))
            if [ "$s" -ge "$size" ]; then
              badrange=1
            else
              rstart=$s; rend=$e; partial=1
            fi
            ;;
        esac
      fi
      ;;
  esac
  if [ "$badrange" = "1" ]; then
    printf 'HTTP/1.1 416 Range Not Satisfiable\r\nContent-Range: bytes */%d\r\nConnection: close\r\nContent-Length: 0\r\n\r\n' "$size"
    exit 0
  fi
  [ "$rend" -lt 0 ] && rend=0
  len=$((rend - rstart + 1))
  [ "$len" -gt 0 ] 2>/dev/null || len=0
  [ "$size" -eq 0 ] 2>/dev/null && len=0
  status='200 OK'
  [ "$partial" = "1" ] && status='206 Partial Content'

  printf 'HTTP/1.1 %s\r\nContent-Type: %s\r\nContent-Length: %d\r\nAccept-Ranges: bytes\r\nCache-Control: no-cache\r\nConnection: close\r\n' \
    "$status" "$ctype" "$len"
  [ "$partial" = "1" ] && printf 'Content-Range: bytes %d-%d/%d\r\n' "$rstart" "$rend" "$size"
  dl=$(qget dl)
  if [ -n "$dl" ]; then
    fn=$(qget name)
    fn=$(printf '%s' "$fn" | tr -cd 'A-Za-z0-9.%_-')
    [ -n "$fn" ] || fn='download'
    printf "Content-Disposition: attachment; filename*=UTF-8''%s\r\n" "$fn"
  fi
  printf '\r\n'

  if [ "$len" -gt 0 ]; then
    if [ "$rstart" -eq 0 ] && [ "$len" -eq "$size" ]; then
      cat "$full"
    else
      tail -c +$((rstart + 1)) "$full" | head -c "$len"
    fi
  fi
  exit 0
}

# ---------- 文件操作 ----------
action() {
  op=$(qget op)
  p=$(qget path)
  n=$(qget name)
  case "$op" in
    mkdir)
      dir=$(resolve "$p") || err 400 "路径不合法"
      [ -d "$dir" ] || err 400 "父目录不存在"
      n=$(urldecode "$n")
      case "$n" in ''|*/*|.|..) err 400 "名称不合法" ;; esac
      mkdir "$dir/$n" 2>/dev/null || err 500 "创建失败"
      ;;
    rename)
      full=$(resolve "$p") || err 400 "路径不合法"
      [ "$full" != "$ROOT" ] || err 400 "不能重命名根目录"
      [ -e "$full" ] || err 404 "文件不存在"
      n=$(urldecode "$n")
      case "$n" in ''|*/*|.|..) err 400 "名称不合法" ;; esac
      dir=${full%/*}
      [ -e "$dir/$n" ] && err 409 "同名文件已存在"
      mv "$full" "$dir/$n" 2>/dev/null || err 500 "重命名失败"
      ;;
    delete)
      full=$(resolve "$p") || err 400 "路径不合法"
      [ "$full" != "$ROOT" ] || err 400 "不能删除根目录"
      [ -e "$full" ] || err 404 "文件不存在"
      # U 盘内有指向自身的 bind mount（entroot/opt），删上级目录会递归清空整盘
      if mount | awk -v p="$full" '$3 == p || index($3, p "/") == 1 { f=1 } END { exit(f ? 0 : 1) }'; then
        err 409 "该目录是挂载点或包含挂载点，已拒绝删除"
      fi
      rm -rf "$full" 2>/dev/null || err 500 "删除失败"
      ;;
    *) err 400 "未知操作" ;;
  esac
  printf 'HTTP/1.0 204 No Content\r\nConnection: close\r\n\r\n'
  exit 0
}

case "$route" in
  /files) list_page ;;
  /files/play) play_page ;;
  /files/raw) raw_file ;;
  /files/action) action ;;
  *) err 404 "页面不存在" ;;
esac
