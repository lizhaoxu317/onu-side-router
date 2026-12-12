# DNS 去广告统计 + 下载队列页面（由 stats_http.sh 调用）
# 输入：/var/tmp/dnsq.log.1 /var/tmp/dnsq.log
# 参数：now, up, lsize, dpid, cpuuse, cores, load, memused, memtotal, mempct, diskinfo

BEGIN {
  if (cpuuse == "") cpuuse = "0"
  if (cores == "") cores = "1"
  if (load == "") load = "--"
  if (memused == "") memused = "--"
  if (memtotal == "") memtotal = "--"
  if (mempct == "") mempct = "0"
  if (diskinfo == "") diskinfo = "--"
}

function esc(s,  t) {
  t = s
  gsub(/&/, "\\&amp;", t)
  gsub(/</, "\\&lt;", t)
  gsub(/>/, "\\&gt;", t)
  return t
}

function toprows(arr, n,  k, i, mv, mi, mx) {
  mx = 0
  for (i in arr) if (arr[i] > mx) mx = arr[i]
  if (mx <= 0) { print "<tr><td colspan=3 class=muted>暂无数据</td></tr>"; return }
  split("", used)
  for (k = 0; k < n; k++) {
    mv = -1; mi = ""
    for (i in arr) if (!(i in used) && arr[i] > mv) { mv = arr[i]; mi = i }
    if (mi == "") return
    used[mi] = 1
    printf "<tr><td class=d>%s</td><td class=n>%d</td><td class=b><span style=\"width:%d%%\"></span></td></tr>\n", esc(mi), arr[mi], arr[mi] * 100 / mx
  }
}

function clientrows(n,  k, i, mv, mi, mx) {
  mx = 0
  for (i in q) if (q[i] > mx) mx = q[i]
  if (mx <= 0) { print "<tr><td colspan=4 class=muted>暂无数据</td></tr>"; return }
  split("", used)
  for (k = 0; k < n; k++) {
    mv = -1; mi = ""
    for (i in q) if (!(i in used) && q[i] > mv) { mv = q[i]; mi = i }
    if (mi == "") return
    used[mi] = 1
    printf "<tr><td>%s</td><td class=n>%d</td><td class=n>%d</td><td class=d>%s</td></tr>\n", esc(mi), q[mi], bq[mi] + 0, topdoms(mi, 3)
  }
}

function topdoms(cip, n,  k,i,mv,mi,usedl,s,d) {
  split("", usedl)
  s = ""
  for (k = 0; k < n; k++) {
    mv = -1; mi = ""
    for (i = 1; i <= cn[cip]; i++) {
      d = cdom[cip " " i]
      if (!(d in usedl) && cd[cip " " d] > mv) { mv = cd[cip " " d]; mi = d }
    }
    if (mi == "") break
    usedl[mi] = 1
    if (s == "") s = esc(mi) " (" mv ")"
    else s = s "<br>" esc(mi) " (" mv ")"
  }
  return s
}

/query\[/ {
  dom = $6; ip = $8
  if (dom != "" && ip != "") {
    q[ip]++; qd[dom]++; total++
    last[dom] = ip; cl[ip] = 1
    if (firstts == "") firstts = $3
    lastts = $3
  }
}

/ (config|\/[^ ]*) [^ ]+ is (0\.0\.0\.0|::)$/ {
  dom = $6
  blk[dom]++; btotal++
  cip = (dom in last) ? last[dom] : ""
  if (cip != "") {
    bq[cip]++
    bcl[cip] = 1
    cdk = cip " " dom
    if (!(cdk in cd)) {
      cn[cip]++
      cdom[cip " " cn[cip]] = dom
    }
    cd[cdk]++
  }
  idx = btotal % 12
  et[idx] = $3; ed[idx] = dom; eip[idx] = cip
  if (firstts == "") firstts = $3
  lastts = $3
}

END {
  d = int(up / 86400); h = int((up % 86400) / 3600); m = int((up % 3600) / 60)
  if (d > 0) upstr = d " 天 " h " 小时"
  else if (h > 0) upstr = h " 小时 " m " 分"
  else upstr = m " 分钟"

  rate = 0
  if (total > 0) rate = btotal * 100 / total

  print "<!DOCTYPE html><html lang=zh><head><meta charset=utf-8>"
  print "<meta name=viewport content=\"width=device-width,initial-scale=1\">"
  print "<meta http-equiv=refresh content=60>"
  print "<title>旁路由面板</title><style>"
  print "*{box-sizing:border-box}body{margin:0;font:14px/1.5 -apple-system,'Segoe UI',Roboto,sans-serif;background:#f5f6f8;color:#222}"
  print "header{background:#1f6feb;color:#fff;padding:16px 20px}h1{margin:0;font-size:18px;font-weight:600}"
  print "main{max-width:960px;margin:0 auto;padding:16px}"
  print ".cards{display:flex;flex-wrap:wrap;gap:12px;margin-bottom:16px}"
  print ".card{flex:1 1 150px;background:#fff;border-radius:10px;padding:14px 16px;box-shadow:0 1px 3px rgba(0,0,0,.08)}"
  print ".card b{display:block;font-size:24px;color:#1f6feb}.card span{color:#666;font-size:12px}"
  print "section{background:#fff;border-radius:10px;padding:14px 16px;margin-bottom:16px;box-shadow:0 1px 3px rgba(0,0,0,.08)}"
  print "h2{font-size:15px;margin:0 0 10px}h3{font-size:14px;margin:14px 0 6px}table{width:100%;border-collapse:collapse}"
  print "td,th{padding:6px 4px;border-bottom:1px solid #eee;text-align:left;font-size:13px}"
  print "th{color:#666;font-weight:500}.n{text-align:right;white-space:nowrap}"
  print ".b span{display:block;height:6px;background:#1f6feb;border-radius:3px;min-width:2px}"
  print ".d{word-break:break-all}.ok{color:#1a7f37}.fail{color:#cf222e}.skip{color:#9a6700}"
  print "form{display:flex;gap:8px;flex-wrap:wrap}input[type=url]{flex:1;min-width:220px;padding:8px;border:1px solid #ccc;border-radius:6px}"
  print "button{padding:8px 16px;border:0;border-radius:6px;background:#1f6feb;color:#fff;font-size:14px}"
  print ".muted{color:#888;font-size:12px}ul.q{margin:8px 0 0;padding-left:18px;word-break:break-all}"
  print "a{color:#1f6feb;text-decoration:none}"
  print "</style></head><body><header><h1>旁路由面板</h1>"
  printf "<div class=muted style=\"color:#dbe7ff\">%s　运行 %s　DNS 日志 %d KB　·　<a href=\"/files\" style=\"color:#fff\">文件管理</a>　·　<a href=\"/history\" style=\"color:#fff\">历史曲线</a></div></header><main>\n", now, upstr, lsize / 1024

  printf "<div class=cards><div class=card><b>%d</b><span>DNS 查询总数</span></div>", total
  printf "<div class=card><b>%d</b><span>广告域名拦截</span></div>", btotal
  printf "<div class=card><b>%.1f%%</b><span>拦截率</span></div>", rate
  printf "<div class=card><b>%d</b><span>活跃客户端</span></div></div>\n", length(cl)

  # ---- 系统状态 ----
  print "<section><h2>系统状态</h2><table>"
  printf "<tr><th>CPU</th><td>%s%% · %s 核 · 负载 %s</td></tr>\n", cpuuse, cores, load
  printf "<tr><th>内存</th><td>%s / %s（%s%%）</td></tr>\n", memused, memtotal, mempct
  printf "<tr><th>存储</th><td>%s</td></tr>\n", diskinfo
  print "</table></section>"

  # ---- 文件与历史 ----
  print "<section><h2>文件与媒体</h2><div><a href=\"/files\">浏览 U 盘文件 / 在线播放</a>　·　<a href=\"/history\">CPU / 内存 / U 盘历史曲线</a></div></section>"

  # ---- 下载队列 ----
  print "<section><h2>下载队列 · <a href=\"/bt\">BT / 磁力下载</a></h2>"
  print "<form action=\"/dl\" method=get><input type=url name=url placeholder=\"粘贴 HTTP / HTTPS / FTP 直链，回车加入队列\" required><button type=submit>添加</button></form>"
  cur = ""
  if ((getline cline < "/var/tmp/dlq/current") > 0) cur = cline
  if (cur != "") printf "<div class=muted style=\"margin-top:10px\">正在下载：%s</div>\n", esc(cur)
  qn = 0
  while ((getline l < "/var/tmp/dlq/queue") > 0) {
    qn++
    if (qn <= 6) qtext = qtext "<li>" esc(l) "</li>"
  }
  printf "<div class=muted style=\"margin-top:10px\">待下载 %d 个</div>", qn
  if (qtext != "") printf "<ul class=q>%s</ul>", qtext
  print "<div style=\"margin-top:10px\"><a href=\"/dl?clear=1\">清空下载记录</a></div>"
  hn = 0
  while ((getline l < "/var/tmp/dlq/history") > 0) { hn++; h[hn] = l }
  if (hn > 0) {
    print "<table style=\"margin-top:12px\"><tr><th>时间</th><th>结果</th><th>文件</th></tr>"
    st = hn - 9; if (st < 1) st = 1
    for (i = st; i <= hn; i++) {
      split(h[i], f, " ")
      cls = "ok"
      if (f[3] == "FAIL") cls = "fail"
      if (f[3] == "SKIP") cls = "skip"
      printf "<tr><td class=n>%s %s</td><td class=%s>%s</td><td class=d>%s</td></tr>\n", f[1], f[2], cls, f[3], esc(f[4])
    }
    print "</table>"
  }
  print "</section>"

  # ---- 拦截域名 ----
  print "<section><h2>被拦截域名 Top 15</h2><table>"
  toprows(blk, 15)
  print "</table></section>"

  # ---- 客户端 ----
  print "<section><h2>客户端 DNS 统计</h2><table><tr><th>客户端 IP</th><th class=n>查询</th><th class=n>拦截</th><th>Top 拦截域名</th></tr>"
  clientrows(12)
  print "</table></section>"

  # ---- 按客户端 Top 拦截域名 ----
  print "<section><h2>按客户端 Top 拦截域名</h2>"
  print "<div class=muted style=\"margin-bottom:8px\">统计为当前日志窗口累计值，白名单调整前的记录也会计入。</div>"
  split("", usedc)
  for (k = 0; k < 6; k++) {
    mv = -1; mi = ""
    for (i in bcl) if (!(i in usedc) && bq[i] > mv) { mv = bq[i]; mi = i }
    if (mi == "" || mv <= 0) break
    usedc[mi] = 1
    printf "<h3>%s <span class=muted>拦截 %d 次</span></h3><table>", esc(mi), bq[mi]
    split("", usedd)
    for (j = 0; j < 8; j++) {
      dmv = -1; dmi = ""
      for (i = 1; i <= cn[mi]; i++) {
        d = cdom[mi " " i]
        if (!(d in usedd) && cd[mi " " d] > dmv) { dmv = cd[mi " " d]; dmi = d }
      }
      if (dmi == "") break
      usedd[dmi] = 1
      printf "<tr><td class=d>%s</td><td class=n>%d</td></tr>\n", esc(dmi), dmv
    }
    print "</table>"
  }
  print "</section>"

  # ---- 最近拦截 ----
  print "<section><h2>最近拦截</h2><table><tr><th>时间</th><th>域名</th><th>客户端</th></tr>"
  if (btotal == 0) print "<tr><td colspan=3 class=muted>暂无拦截记录</td></tr>"
  else {
    st = btotal - 11; if (st < 1) st = 1
    for (i = st; i <= btotal; i++) {
      k = i % 12
      printf "<tr><td class=n>%s</td><td class=d>%s</td><td>%s</td></tr>\n", et[k], esc(ed[k]), esc(eip[k])
    }
  }
  print "</table></section>"

  print "<div class=muted style=\"text-align:center;padding:0 0 20px\">日志窗口 "
  if (firstts != "") printf "%s ~ %s", firstts, lastts
  else printf "尚无查询记录"
  print "　·　dnsmasq " (dpid == "" ? "未运行" : "运行中") "</div>"
  print "</main></body></html>"
}
