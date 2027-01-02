# sing-box-installer

Linux 上的 sing-box 安装与管理脚本，基于 [233boy/sing-box](https://github.com/233boy/sing-box) 修改。首次安装自选协议和端口，不默认创建 Hysteria2 节点。

## 一键安装

在 **64 位 Linux（x86_64 或 ARM64）** 上以 root 打开 Bash 终端。需要 systemd 或 OpenRC，以及 wget。

> **安装前**：不支持覆盖安装。已有配置请先备份 `/etc/sing-box` 和相关 Caddy 配置，再卸载旧版。安装器内部部分下载会跳过 HTTPS 证书验证，且会以 root 权限运行下载的代码，请先审查 [安装脚本](install.sh) 和来源。

```bash
bash <(wget -O- https://raw.githubusercontent.com/forevergooe/sing-box-installer/main/install.sh)
```

### 无人值守安装

只安装程序、服务和基础配置，不创建节点。之后运行 `sb add` 添加节点。若通过管道（如 `wget -O- ... | bash`）在非交互终端运行，也会自动切换为此模式。

```bash
bash <(wget -O- https://raw.githubusercontent.com/forevergooe/sing-box-installer/main/install.sh) --non-interactive
```

安装后运行 `sb` 打开管理菜单。若没有启动提示，请检查 wget 的下载报错。

## 选择配置

1. **协议与端口**：输入协议序号。监听端口可填 `1–65535`，回车或 `R` 随机选取 `1024–65535` 的空闲端口。协议、端口和 SNI 菜单均可按 `Q` 退出。
2. **REALITY 的 SNI**：回车或选 `1` 运行 [Reality-SNI-Check](https://github.com/chnnic/Reality-SNI-Check)；选 `2` 从 6 个内置域名中手选（按 `0` 返回）；选 `3` 自定义输入域名（仅检查格式，回车返回）。
3. **检测结果**：有全合规项时回车选第一项；次优项需确认。`R` 选内置域名，`M` 手填（仅检查格式），`C` 自选分类，`T` 全部重测。无结果时回车进入内置列表。缓存仅保存检测脚本，不复用测速排名。

安装器先校验配置，再启动并检查服务。失败时会尝试清理本次新建的文件、服务和别名，**不会卸载依赖包，也不能恢复被覆盖的旧文件**。

## 常用命令

`sb` 是 `sing-box` 的简写。下表中的 `配置名` 请替换为实际名称。

| 命令 | 用途 |
| --- | --- |
| `sb` / `sb help` | 主菜单 / 命令帮助 |
| `sb add` / `sb info` | 添加 / 查看配置（命令行显式传入 SNI 时直接生效，省略则交互选择） |
| `sb change 配置名 sni [域名]` | 重新选择或直接指定 REALITY 的 SNI |
| `sb qr` / `sb url` | 本地生成二维码 / 查看分享链接 |
| `sb status` / `sb restart` | 查看状态 / 重启服务 |
| `sb sni` | 独立检测，不修改节点 |
| `sb sni status` / `sb sni clear` | 检查 / 清理检测脚本缓存 |
| `sb update core` / `sb update caddy` | 仅更新内核或 Caddy，不更新管理脚本 |
| `sb uninstall` | 卸载前请先备份 |

## 许可

本项目沿用 [GPLv3](LICENSE)。Reality-SNI-Check 在运行时下载，遵循其原作者的许可。
