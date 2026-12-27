# sing-box-installer

Linux 上的 sing-box 安装与管理脚本，基于 [233boy/sing-box](https://github.com/233boy/sing-box) 修改。首次安装自选协议和端口，不默认创建 Hysteria2 节点。

## 安装

在 **64 位 Linux（x86_64 或 ARM64）** 上以 root 打开 Bash 终端。需要 systemd 或 OpenRC，以及 curl 或 wget。

> **安装前**：不支持覆盖安装。已有配置请先备份 `/etc/sing-box` 和相关 Caddy 配置，再卸载旧版。安装器内部部分下载会跳过 HTTPS 证书验证，且会以 root 权限运行下载的代码，请先审查 [安装脚本](install.sh) 和来源。

```bash
(
  f=$(mktemp) || exit 1
  trap 'rm -f -- "$f"' EXIT
  echo '正在下载 sing-box 安装入口…'
  url=https://raw.githubusercontent.com/forevergooe/sing-box-installer/main/install.sh
  if command -v curl >/dev/null; then
    curl -fSL --connect-timeout 10 --max-time 60 --retry 1 -o "$f" "$url" || exit 1
  else
    wget -T 15 -t 2 -O "$f" "$url" || exit 1
  fi
  [ -s "$f" ] || { echo '安装入口为空，已停止。' >&2; exit 1; }
  bash -n "$f" && bash "$f"
)
```

- **无人值守**：将最后的 `bash "$f"` 改为 `bash "$f" --non-interactive`。只安装程序、服务和基础配置，之后运行 `sb add` 创建节点。
- **没有启动提示**：先查看下载报错。不要用静默下载或管道传递菜单输入；标准输入不是终端时会自动进入无人值守模式。

## 选择配置

1. **协议与端口**：输入协议序号。监听端口可填 `1–65535`，回车或 `R` 随机选取 `1024–65535` 的空闲端口。协议、端口和 SNI 菜单均可按 `Q` 退出。
2. **REALITY 的 SNI**：回车或选 `1` 运行 [Reality-SNI-Check](https://github.com/chnnic/Reality-SNI-Check)；选 `2` 跳过测速，从 6 个内置域名中手选。内置菜单按 `0` 返回。
3. **检测结果**：有全合规项时回车选第一项；次优项需确认。`R` 选内置域名，`M` 手填（仅检查格式），`C` 自选分类，`T` 全部重测。无结果时回车进入内置列表。缓存仅保存检测脚本，不复用测速排名。

安装器先校验配置，再启动并检查服务。失败时会尝试清理本次新建的文件、服务和别名，**不会卸载依赖包，也不能恢复被覆盖的旧文件**。

## 常用命令

`sb` 是 `sing-box` 的简写。下表中的 `配置名` 请替换为实际名称。

| 命令 | 用途 |
| --- | --- |
| `sb` / `sb help` | 主菜单 / 命令帮助 |
| `sb add` / `sb info` | 添加 / 查看配置 |
| `sb change 配置名 sni` | 重新选择 REALITY 的 SNI |
| `sb qr` / `sb url` | 本地生成二维码 / 查看分享链接 |
| `sb status` / `sb restart` | 查看状态 / 重启服务 |
| `sb sni` | 独立检测，不修改节点 |
| `sb sni status` / `sb sni clear` | 检查 / 清理检测脚本缓存 |
| `sb update core` | 仅更新内核，不更新管理脚本 |
| `sb uninstall` | 卸载前请先备份 |

## 许可

本项目沿用 [GPLv3](LICENSE)。Reality-SNI-Check 在运行时下载，遵循其原作者的许可。
