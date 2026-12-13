# 从旁路由拉取 GitHub 可用 IP 列表，更新本机 hosts 中的标记段。
# 列表由 /var/config/gh_hosts.sh 在设备上生成并逐 IP 验证，失败时保留旧记录。

param(
  [string]$Url = 'http://192.168.1.250:8088/hosts',
  [switch]$DryRun
)

$ErrorActionPreference = 'Stop'
$hostsPath = Join-Path $env:WINDIR 'System32\drivers\etc\hosts'
$beginMark = '# BEGIN GITHUB AUTO'
$endMark = '# END GITHUB AUTO'
$managed = @(
  'github.com', 'api.github.com', 'github.githubassets.com', 'codeload.github.com',
  'raw.githubusercontent.com', 'objects.githubusercontent.com',
  'avatars.githubusercontent.com', 'user-images.githubusercontent.com', 'gist.github.com'
)

try {
  $resp = Invoke-WebRequest -Uri $Url -TimeoutSec 20 -UseBasicParsing
} catch {
  Write-Host "拉取失败，hosts 未改动：$($_.Exception.Message)"
  exit 1
}

$cand = @{}
foreach ($line in ($resp.Content -split "`r?`n")) {
  if ($line -notmatch '^\s*(\d+\.\d+\.\d+\.\d+)\s+(\S+)\s*$') { continue }
  $ip = $Matches[1]
  $name = $Matches[2].ToLower()
  if ($managed -notcontains $name) { continue }
  if (-not $cand.ContainsKey($name)) { $cand[$name] = @() }
  if ($cand[$name] -notcontains $ip) { $cand[$name] += $ip }
}

# 同一域名给了多个候选时，用本机 curl 逐个试，取第一个返回 200 的。
# 设备端验证与本机写入之间可能隔了几小时，GitHub 边缘 IP 波动很大。
$curl = Join-Path $env:SystemRoot 'System32\curl.exe'
function Test-GitHubIp([string]$name, [string]$ip) {
  if (-not (Test-Path $curl)) { return $true }
  $code = & $curl -s -m 6 -o NUL --resolve "${name}:443:${ip}" -w '%{http_code}' "https://$name/" 2>$null
  return ("$code".Trim() -eq '200')
}

$entries = @()
foreach ($name in $managed) {
  if (-not $cand.ContainsKey($name)) { continue }
  $pick = $cand[$name][0]
  if ($cand[$name].Count -gt 1) {
    foreach ($ip in $cand[$name]) {
      if (Test-GitHubIp $name $ip) { $pick = $ip; break }
    }
  }
  $entries += [pscustomobject]@{ IP = $pick; Name = $name }
}

if ($entries.Count -lt 3 -or -not ($entries | Where-Object { $_.Name -eq 'github.com' })) {
  Write-Host "列表无效（$($entries.Count) 条），hosts 未改动"
  exit 1
}

$block = @($beginMark, "# updated $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')")
$block += ($entries | ForEach-Object { "$($_.IP)`t$($_.Name)" })
$block += $endMark

$old = Get-Content -Path $hostsPath -ErrorAction Stop
$kept = @()
$inBlock = $false
foreach ($line in $old) {
  if ($line.Trim() -eq $beginMark) { $inBlock = $true; continue }
  if ($line.Trim() -eq $endMark) { $inBlock = $false; continue }
  if ($inBlock) { continue }
  if ($line -match '^\s*\d+\.\d+\.\d+\.\d+\s+(\S+)' -and $managed -contains $Matches[1].ToLower()) { continue }
  $kept += $line
}
while ($kept.Count -gt 0 -and $kept[-1].Trim() -eq '') { $kept = $kept[0..($kept.Count - 2)] }
$new = @($kept) + '' + $block

if ($DryRun) {
  Write-Host "将写入 $($entries.Count) 条："
  $block | ForEach-Object { Write-Host "  $_" }
  exit 0
}

$backup = "$hostsPath.bak"
Copy-Item -Path $hostsPath -Destination $backup -Force
try {
  Set-Content -Path $hostsPath -Value $new -Encoding ASCII
} catch {
  Copy-Item -Path $backup -Destination $hostsPath -Force
  Write-Host "写入失败，已回滚：$($_.Exception.Message)"
  exit 1
}

ipconfig /flushdns | Out-Null
Write-Host "已更新 $($entries.Count) 条 GitHub 记录，备份在 $backup"
