# 退役光猫改造为旁路由（RTL9607C）

一台光路已停用的 GPON 光猫改作内网服务节点：DNS 去广告、运行状态面板、U 盘文件服务、离线下载。实现全部基于 BusyBox sh，不引入 Python、OpenWrt 或容器，运行在 512MB 内存的设备上。

前提：设备已能取得 root shell。仓库与文档均不含获取 root 的方法。

## 目标设备

| 项 | 值 |
|---|---|
| 平台 | RTL9607C 方案光猫，MIPS 大端 4 核 1.15GHz |
| SoC | Realtek RTL9607C，MIPS 大端 4 核 1.15GHz |
| 内存 / 存储 | 512MB RAM / 256MB NAND |
| 接口 | 4×GE、USB Host、96 路 GPIO、3 个可控 LED |
| 系统 | 厂商 Linux + BusyBox 1.22，无 `sort`、`rmdir`、`pgrep`、`python` |
| 无线 | 无，设备只能作为有线节点 |

设备改造后不承担拨号，仅挂在主路由 LAN 侧提供服务。

## 功能

- DNS 去广告：dnsmasq 加载 hosts 黑名单，命中域名返回 `0.0.0.0`，支持白名单与 Gitee 源自动更新，时间错误时先校时再下载。
- 运行面板：`http://<设备IP>:8088/`，展示客户端查询排名、拦截量、服务状态和下载队列；后台生成缓存 JSON，页面每 30 秒拉取。
- U 盘文件管理：网页浏览、重命名、删除、新建目录，视频支持 HTTP Range 拖动播放。
- 离线下载：Entware 安装 aria2，前端通过同源 `/rpc` 转发调用 RPC，支持断点续传、BT 与磁力链接。
- 文件共享：FTP（2121）、SMB1、DLNA，供电视、手机和旧设备访问。
- 历史数据：每 5 分钟采样 CPU、内存、U 盘占用，归档到 `/var/config/history.tsv`，网页绘制曲线。
- 远程访问：内网穿透客户端开机自启，仅限本人使用。
- GitHub 入口维护：每 6 小时拉取 GitHub520 候选 IP，逐个验证 HTTPS 与内容后写入 `/var/tmp/gh_hosts.txt`，由 `/hosts` 接口提供给局域网内的电脑更新本机 hosts。

## 架构

```
                 ┌──────────── 主路由 192.168.1.1（拨号/DHCP）────────────┐
                 │                                                        │
   手机/电视 ────┤                                                        │
                 │                    LAN                                 │
                 └───────────────────────┬────────────────────────────────┘
                                         │
                          旁路由 192.168.1.250（本设备，静态 IP）
                                         │
        ┌────────────────────────────────┼─────────────────────────────────┐
        │                                │                                 │
   dnsmasq :53                    inetd :8088                      aria2 / ftpd / smbd
   hosts 黑名单                   单请求 sh HTTP 服务               U 盘 /var/tmp/ftproot
   log-queries                    ├─ /            面板
        │                         ├─ /files       U 盘管理 + Range 播放
   /var/tmp/dnsq.log ──30s──>     ├─ /history     历史曲线
        │                         ├─ /dl          aria2 RPC 转发
        │                         └─ /hosts       GitHub 可用 IP 列表
   statsd.sh ──> /var/tmp/stats.json ──> dashboard.html
        │
   history_sampler.sh ──> /var/config/history.tsv（持久分区）
```

## 设计取舍

1. 不使用 Web 框架。inetd 为每个连接启动一个 sh 进程，脚本自行解析请求行与请求头并输出响应。该方式内存占用低，也避开了 BusyBox 缺少常用命令的问题；代价是每个请求都要重新解析。
2. 持久化空间很小。仅 `/var/config`（11MB）掉电保留，`/var/tmp` 为内存盘。脚本、配置、证书和历史归档放在前者，日志与缓存放在后者，减少 NAND 写入。
3. 部署脚本幂等。所有 `*_setup.sh` 先检查再写入，可重复执行；看门狗每 30 秒调用一次，重启后自动恢复。
4. 脚本单文件自包含，不依赖外部库，便于单独复制到设备调试。

## 目录结构

```
tools/
  panel_setup.sh          部署入口：inetd 服务 + dnsmasq 日志 + 看门狗
  statsd.sh               统计缓存生成（30s，带锁）
  stats_http.sh           面板主路由（:8088）
  files_http.sh           U 盘文件管理 + 视频 Range 播放
  history_http.sh         历史曲线页面/接口
  history_sampler.sh      定时采样归档
  dashboard.html          前端单页（无依赖）
  stats.awk               日志聚合
  bypass.sh               旁路由网络配置（静态 IP、DNS、阻断 DHCP/RA）
  ftp_setup.sh            FTP 服务（2121）
  smb_setup.sh + smb.conf SMB1 共享
  dlna_setup.sh + minidlna.conf  DLNA
  aria2_setup.sh          离线下载部署（Entware chroot）
  aria2.conf              aria2 配置模板
  aria2_on_complete.sh    下载完成回调
  run_test.sh             看门狗：幂等自愈 + 超时保护
  auto_update.sh          黑名单自动更新（校时、下载、合并、白名单、重载）
  adhosts_whitelist       白名单示例
  gh_hosts.sh             GitHub 可用 IP 维护（6 小时节流、逐 IP 验证）
  update_github_hosts.ps1 电脑端：拉取列表并更新本机 hosts（可选）
docs/
  部署与复现.md           条件判断、替换项、分阶段部署、故障档案与排错
```

`tools/` 中的脚本来自实际设备，已做脱敏，网络参数为示例值（`192.168.1.250`）。上机前需按自己的网段和密码修改。

## 部署

1. 确认设备已取得 root shell。
2. 检查可写分区与 inetd：`ls /var/config && which inetd`。
3. 将 `tools/` 复制到 `/var/config/`。
4. 修改 `bypass.sh` 中的 IP 与上游 DNS，执行：
   ```sh
   sh /var/config/bypass.sh
   ```
5. 部署面板：
   ```sh
   sh /var/config/panel_setup.sh
   ```
6. 浏览器访问 `http://192.168.1.250:8088/`。
7. 需要开机自启时，将 `panel_setup.sh` 挂到固件的启动脚本中，位置因厂商而异。

其他设备上的适配判断、占位符替换、分阶段验证和故障对照见 [部署与复现](docs/部署与复现.md)。

## 限制

- DNS 只能按域名拦截。客户端使用 DoH/DoT、直接请求 IP 或 App 内置 DNS 时无法拦截；返回 `0.0.0.0` 对部分 App 表现为请求挂起，而非立即失败。
- 设备不是网关，不做 NAT 和流量转发。客户端需手动将 DNS 指向该设备，或在主路由 DHCP 中下发。
- 面板没有鉴权，设计前提是纯内网使用。暴露到公网需自行增加反向代理和 Basic Auth。
- SMB1 与明文 FTP 均为旧协议，仅为兼容旧设备保留。
- 并发连接较多时 inetd 会创建大量 sh 进程，面板响应会变慢。

## 合规与免责

- 本项目仅用于本人拥有的设备，记录硬件退役后的再利用过程。
- 不包含固件提取物、厂商定制二进制，也不提供绕过设备认证或计费限制的方法。
- 仓库中的账号、密码、IP、MAC、GPON SN 均为占位符或示例值。
- 使用本项目导致的设备损坏、数据丢失、网络异常或违反当地法规与设备服务协议，作者不承担责任。

## 参考

- 黑名单来源：[Ad-set-hosts](https://gitee.com/nothesong/Ad-set-hosts)、[AdRules](https://gitee.com/spiswe/AdRules)
- [Entware](https://github.com/Entware/Entware)、[aria2](https://aria2.github.io/)、[MiniDLNA](https://sourceforge.net/projects/minidlna/)

## License

MIT，见 [LICENSE](LICENSE)。
