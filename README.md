# sing-box-installer (修改版)

基于 [233boy/sing-box](https://github.com/233boy/sing-box) 脚本的修改版，原始脚本作者为 [233boy](https://github.com/233boy)。

本仓库在原版基础上调整了安装时的配置生成方式、端口与 Reality 的 SNI 选择流程，并移除了脚本界面中的推广信息；其余功能与原版一致。

## 相对原版的修改

1. **安装服务前完成协议选择，不再自动生成 Hysteria2 (hy2) 配置**
   安装脚本在下载核心、写入配置并安装/启动服务**之前**，会先让你交互选择配置类型（协议）、设置端口（`*-tls` 协议还会被询问 Caddy 端口），Reality 协议会先完成 SNI 检测与选择；全部选定后才写入配置、启动服务并安装该配置。不再自动创建任何默认配置。
   - 如果已经装过其他配置、脚本保留了 Caddy，预检会读取已有 Caddy 的端口并作为冲突检查依据。
   - 安装结束时会调用 sing-box 核心执行配置检查（`sing-box check -c config.json -C conf`），失败会给出错误提示并退出。
   - 非交互环境（标准输入不是终端，例如 `wget ... | bash`）：跳过交互预检，只写入基础 `config.json`，不创建任何代理配置，装完后登录服务器运行 `sing-box` 或 `sb` 进入菜单手动创建配置。

2. **端口手动输入或随机生成**
   安装/添加配置时，若未指定端口，会提示输入端口：输入 `1-65535` 之间的可用端口，或者输入 `r`、`auto`（`rand`/`random` 也兼容，直接回车也可以）随机生成。脚本会检查端口是否有效、是否被占用以及是否与 Caddy 的 HTTP/HTTPS 端口冲突。修改配置端口（`change port` / 菜单“更改端口”）时同样支持手动输入或随机生成。
   - 对 `*-tls` 协议（如 `vless-tls`、`vmess-tls`、`trojan`、`hysteria` 等需要 Caddy 自动 TLS 的协议），会分别询问：**Caddy 对外 HTTPS 端口**、**sing-box 本地回源端口**；如果 80 端口被占用，还会询问 **Caddy HTTP 端口**（用于 HTTP-01 证书申请与跳转）。若已存在 Caddy，则沿用其现有端口。
   - 命令行显式传入 `auto`（如 `sing-box add reality auto`）时不询问，直接随机生成端口。

3. **Reality (VLESS-REALITY / VLESS-HTTP2-REALITY) 的 SNI 自动检测，支持排名选择、随机、手动输入与手动分类**
   创建或更改 Reality 配置且未指定 SNI 时，会自动下载并运行 [chnnic/Reality-SNI-Check](https://github.com/chnnic/Reality-SNI-Check) 检测脚本，实时显示检测结果，并列出该脚本为当前服务器推荐的最优 SNI 排名（全合规候选优先，次优候选一并列出作为备选）。随后可以选择：
   - 输入序号：选择排名中对应的 SNI；
   - **直接回车**：有推荐结果时默认选择排名第 1 的 SNI；没有推荐结果时，回车会从原脚本内置的 `servername_list` 中随机选择一个 SNI；
   - **随机选择 SNI**：与原版 233boy 脚本一致，从脚本内置的 `servername_list`（6 个固定大厂域名）中随机挑选一个，与本次检测排名无关（即使检测失败或没有可推荐候选也可随机）；
   - **手动输入 SNI**：自行填写 SNI，会校验域名格式（如 `www.example.com`）；
   - **手动填写分类并重新检测**：输入检测脚本支持的自定义分类（空格或逗号分隔，如 `cdn tech edu`），重新检测后再次选择；留空则恢复全部分类。
   - 默认检测全部分类，检测脚本默认每站探测 3 次、单次超时 5 秒，共约 70 个站点，可能需要几分钟。
   - 需要 `curl` 和 `openssl`，安装脚本会自动把它们加入依赖安装。
   - 下载检测脚本时使用 `curl -k` 跳过 HTTPS 服务器证书验证，避免系统 CA 证书缺失或时间不正确导致下载失败。
   - 下载失败时会尝试使用本地已缓存的检测脚本，仍不可用则回退为手动输入 SNI。
   - 如果命令行已经传入了 SNI（如 `sing-box add reality 443 uuid sni.example.com`），则不会运行检测。

4. **禁用脚本在线自动更新**
   `sing-box update sh`、`sing-box U`、菜单“更新脚本”将不再自动覆盖本修改版（避免被原版覆盖）。`sing-box update core` / `update caddy` 仍可正常使用。
   如需更新脚本文件，请手动执行（不会改动现有配置）：

   ```bash
   wget --no-check-certificate -qO /tmp/sh.tar.gz https://github.com/forevergooe/sing-box-installer/archive/refs/heads/main.tar.gz && tar zxf /tmp/sh.tar.gz --strip-components 1 -C /etc/sing-box/sh && rm -f /tmp/sh.tar.gz
   ```

5. 脚本安装源改为本仓库 `main` 分支，版本标识为 `v1.20-mod`；问题反馈与 Github 链接指向本仓库。

6. **移除界面推广信息**
   删除了脚本输出中的推广广告、原作者的频道/群组/网站/Twitter 链接、二维码生成外链及安装输出里的推广提示；分享链接与配置备注中的品牌前缀改为 `sing-box-`，Socks 默认用户名改为 `singbox`（新建 Socks 时提示“请设置用户名（回车默认 singbox）”，直接回车即使用 `singbox`）。首次安装时会尝试一并安装 `qrencode`（Alpine 为 `libqrencode-tools`）用于本地生成二维码，安装失败只警告、不中断。原始作者署名与 GPLv3 许可信息仍然保留。

## 安装

在服务器上以 root 执行（已通过 `--no-check-certificate` 跳过 HTTPS 服务器证书验证）：

```bash
bash <(wget --no-check-certificate -qO- -o- https://raw.githubusercontent.com/forevergooe/sing-box-installer/main/install.sh)
```

支持系统与依赖与[原版脚本](https://github.com/233boy/sing-box)一致（64 位 Ubuntu / Debian / CentOS / SUSE / Alpine，systemd 或 OpenRC）。

使用代理下载核心或脚本时可加 `-p`：

```bash
bash <(wget --no-check-certificate -qO- -o- https://raw.githubusercontent.com/forevergooe/sing-box-installer/main/install.sh) -p http://127.0.0.1:2333
```

> 注意：`sing-box reinstall`（菜单“重装脚本”）会读取已安装目录中的 `install.sh` 并清空 `/etc/sing-box` 后重装，现有配置会丢失，请先自行备份。

## 安装流程

1. 执行上面的安装命令，等待 sing-box 核心安装完成。
2. 提示 `请选择协议:` 时输入序号选择配置类型（如 `VLESS-REALITY`），这一步发生在写入配置、安装并启动服务之前。
3. 提示输入端口时，输入 `1-65535` 的端口，或输入 `r` / `auto`（直接回车）随机生成；脚本会检查端口是否有效、是否被占用以及是否与 Caddy 端口冲突。若选择的是 `*-tls` 协议，会分别询问 Caddy 对外 HTTPS 端口与本地回源端口（80 被占用时还会询问 Caddy HTTP 端口）。
4. 若选择的是 Reality 协议：等待 Reality-SNI-Check 运行检测，随后在 SNI 菜单中输入排名序号（直接回车默认第 1 项）、选择“随机选择 SNI”“手动输入 SNI”“手动填写分类并重新检测”。全合规候选优先显示，次优候选一并列出。选择“随机选择 SNI”始终从原脚本内置的 `servername_list`（6 个固定大厂域名）中随机抽取；没有推荐结果时直接回车也会从该列表随机选择。
5. 写入配置、安装并启动服务，完成后显示生成的配置信息与链接，并执行一次配置检查。

常用命令与原版相同：

```bash
sing-box            # 进入主菜单（别名 sb）
sing-box add        # 交互添加配置，手动选择协议，端口可手动输入或随机
sing-box info       # 查看配置
sing-box change sni <配置名>   # 重新运行 Reality-SNI-Check，选择排名 / 回车默认 / 随机 / 手动输入（校验格式）SNI 或填写分类
```

## 许可

本项目沿用原版脚本的 GPLv3 许可证，详见 [LICENSE](LICENSE)。

Reality-SNI-Check 检测脚本来自 [chnnic/Reality-SNI-Check](https://github.com/chnnic/Reality-SNI-Check)，运行时才下载，其版权与许可归原作者所有。
