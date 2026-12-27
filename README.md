# sing-box-installer (修改版)

基于 [233boy/sing-box](https://github.com/233boy/sing-box) 脚本的修改版，原始脚本作者为 [233boy](https://github.com/233boy)。

本仓库在原版基础上调整了安装时的配置生成方式、端口与 Reality 的 SNI 选择流程（行为对齐 V6）；其余功能与原版一致。

## 相对原版的修改

1. **安装服务前完成协议选择，不再自动生成 Hysteria2 (hy2) 配置**
   安装脚本在写入配置并安装/启动服务**之前**，会先让你交互选择配置类型（协议）、设置端口（`*-tls` 协议还会被询问 Caddy 端口），Reality 协议会先完成 SNI 检测与选择；全部选定后才写入配置、启动服务并安装该配置。不再自动创建任何默认配置。
   - 如果已经装过其他配置、脚本保留了 Caddy，预检会读取已有 Caddy 的端口作为冲突检查依据；此时 HTTP 端口不再询问，对外 HTTPS 端口可沿用原端口。
   - 安装结束时会调用 sing-box 核心执行配置检查（`sing-box check -c config.json -C conf`），失败即退出并返回非零退出码。
   - 无人值守：`--non-interactive`，或标准输入不是终端（例如 `wget ... | bash`）时，跳过 `get_ip`/清屏/交互预检，只写入基础 `config.json`，不创建任何代理配置、不执行 SNI 检测，装完后在终端运行 `sing-box`（或 `sb`）进入菜单，或用 `sb add` 手动创建配置。

2. **端口手动输入或随机生成**
   安装/添加配置时，若未指定端口，会提示输入端口：输入 `1-65535` 之间的可用端口，或者输入 `r`、`rand`、`random`、`auto`（也支持直接回车，`q` 取消）随机选择 `1024-65535` 中的空闲端口。脚本会检查端口是否有效、是否被占用以及是否与 Caddy 的 HTTP/HTTPS 端口冲突。修改配置端口（`change port` / 菜单“更改端口”）时同样支持手动输入或随机生成，命令行参数 `r`/`rand`/`random`/`auto` 不区分大小写。
   - 对 `*-tls` 协议（如 `vless-tls`、`vmess-tls`、`trojan`、`hysteria` 等需要 Caddy 自动 TLS 的协议），会分别询问：**Caddy 对外 HTTPS 端口**、**sing-box 本地回源端口**；如果 80 端口被占用，还会询问 **Caddy HTTP 端口**（用于 HTTP-01 证书申请与跳转）。若已存在 Caddy，则读取其现有端口：HTTP 端口不再询问，对外 HTTPS 端口可直接沿用原端口。
   - 命令行显式传入 `auto`（如 `sing-box add reality auto`）时不询问，直接随机生成端口；非 TLS 且非修改场景下，命令行传入 `r`/`rand`/`random` 也等同于 `auto`。

3. **Reality (VLESS-REALITY / VLESS-HTTP2-REALITY) 的 SNI 自动检测与选择**
   创建或更改 Reality 配置时（按 V6 行为，命令行传入的 SNI 不会绕过检测与选择），脚本会先通过 GitHub API 检查 [chnnic/Reality-SNI-Check](https://github.com/chnnic/Reality-SNI-Check) 的 `main` 分支上该文件的最后提交：
   - 未更新则复用 `/etc/sing-box/cache/reality-sni` 中已缓存的脚本；首次或有更新时按该提交下载，检查 Bash 语法与菜单标识后计算 SHA-256 摘要并切换缓存，只保留当前版和上一有效版本；本地摘要仅用于检测损坏，并不是上游签名。
   - 网络故障时使用本地 SHA-256 校验通过的缓存；检测失败时可重试，或用 `R` 随机、`M` 手填，也可取消。自动更新会以服务器权限执行上游代码，语法检查和本地摘要不代表上游安全审计。
   - 每次运行均重新测速，不复用排名。默认自动输入菜单 `2`，按上游默认参数逐站检测 10 类共 79 站，耗时取决于网络。
   - 显示最终排名中最多 6 个站点，序号连续，分为全合规与次优候选（`【全合规推荐】` / `【次优候选 · 非全合规】`）。**只有存在全合规项时，回车才默认选择第 1 项**；仅有次优项或没有结果时回车无效，必须显式输入。次优项可能缺少 h2/X25519 或证书链偏长。
   - 菜单选项：`R` 大厂随机SNI（从原版内置 `servername_list` 的 6 个固定大厂域名随机选择，与本次检测无关）；`A` 从本轮显示的结果随机（含次优，没有结果时隐藏）；`M` 手动填写 SNI（仅校验域名格式）；`C` 手动填写检测分类并重新检测（空格或逗号分隔，留空恢复全部分类；可用分类：cdn、cloud、tech、fin、edu、media、social、gaming、ecom、region）；`T` 重新执行全部分类检测；`Q` 取消配置。
   - 检测依赖 `curl`、`openssl`、`timeout`、`sha256sum`、`jq`，安装脚本会自动把它们加入依赖安装。
   - 下载检测脚本（包括 GitHub API 与 raw 文件）时使用 `curl -k` 跳过 HTTPS 服务器证书验证，避免系统 CA 证书缺失或时间不正确导致下载失败。
   - 按 V6 行为，新增/切换 Reality 以及修改 SNI 时都会进入上述检测与选择菜单（不采用命令行传入的 SNI）；`sb change sni <配置名>` 同样如此。

4. **禁用脚本在线自动更新与内置重装**
   `sing-box update sh`、`sing-box U`、菜单“更新脚本”将不再自动覆盖本修改版（避免被原版覆盖），`sing-box reinstall`（菜单“重装脚本”）也已禁用；如已安装旧版请先备份 `/etc/sing-box` 与相关 Caddy 配置、卸载后再运行安装命令。`sing-box update core` / `update caddy` 仍可正常使用。
   如需手动更新脚本文件（不会改动现有配置）：

   ```bash
   wget --no-check-certificate -qO /tmp/sh.tar.gz https://github.com/forevergooe/sing-box-installer/archive/refs/heads/main.tar.gz && tar zxf /tmp/sh.tar.gz --strip-components 1 -C /etc/sing-box/sh && rm -f /tmp/sh.tar.gz
   ```

5. 脚本以本仓库 `main` 分支为安装源（流式下载 `main.tar.gz` 后解压到 `/etc/sing-box/sh`），版本标识为 `v1.20-V6`；问题反馈与 Github 链接指向本仓库。下载层统一带 `--no-check-certificate`（`wget`），与上方说明的跳过 HTTPS 证书验证一致。

## 安装

在服务器上以 root 执行（已通过 `--no-check-certificate` 跳过 HTTPS 服务器证书验证）：

```bash
bash <(wget --no-check-certificate -qO- -o- https://raw.githubusercontent.com/forevergooe/sing-box-installer/main/install.sh)
```

无人值守安装（只安装程序、服务与基础配置，不创建代理节点，后续执行 `sb add`）：

```bash
bash <(wget --no-check-certificate -qO- -o- https://raw.githubusercontent.com/forevergooe/sing-box-installer/main/install.sh) --non-interactive
```

支持系统与依赖与[原版脚本](https://github.com/233boy/sing-box)一致（64 位 Ubuntu / Debian / CentOS / SUSE / Alpine，systemd 或 OpenRC）。交互式安装请直接执行文件并在终端操作，不要用管道传递菜单答案。

使用代理下载核心或脚本时可加 `-p`：

```bash
bash <(wget --no-check-certificate -qO- -o- https://raw.githubusercontent.com/forevergooe/sing-box-installer/main/install.sh) -p http://127.0.0.1:2333
```

## 安装流程

1. 执行上面的安装命令，等待 sing-box 核心安装完成。已安装过的机器请先备份 `/etc/sing-box` 和相关 Caddy 配置，不支持直接覆盖安装。
2. 提示 `请选择协议:` 时输入序号选择配置类型（如 `VLESS-REALITY`），这一步发生在写入配置、安装并启动服务之前。
3. 提示输入端口时，输入 `1-65535` 的端口，或输入 `r` / `rand` / `random` / `auto` / 直接回车随机生成（`q` 取消）；脚本会检查端口是否有效、是否被占用以及是否与 Caddy 端口冲突。若选择的是 `*-tls` 协议，会分别询问 Caddy 对外 HTTPS 端口与本地回源端口（80 被占用时还会询问 Caddy HTTP 端口）。
4. 若选择的是 Reality 协议：等待 Reality-SNI-Check 运行检测，随后在 SNI 菜单中按 `R`/`A`/`M`/`C`/`T`/`Q` 操作，或输入序号（存在全合规项时直接回车默认第 1 项；仅有次优项或没有结果时必须明确选择）。最多显示 6 项，全合规候选优先显示，次优候选一并列出。
5. 写入配置、安装并启动服务，完成后显示生成的配置信息与链接，并执行一次配置检查。

常用命令与原版相同：

```bash
sing-box            # 进入主菜单（别名 sb）
sing-box add        # 交互添加配置，手动选择协议，端口可手动输入或随机
sing-box info       # 查看配置
sing-box change sni <配置名>   # 重新运行 Reality-SNI-Check 并选择 SNI（行为同 V6）
```

## 许可

本项目沿用原版脚本的 GPLv3 许可证，详见 [LICENSE](LICENSE)。

Reality-SNI-Check 检测脚本来自 [chnnic/Reality-SNI-Check](https://github.com/chnnic/Reality-SNI-Check)，运行时才下载，其版权与许可归原作者所有。
