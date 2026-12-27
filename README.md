# sing-box-installer (修改版)

基于 [233boy/sing-box](https://github.com/233boy/sing-box) 脚本的修改版，原始脚本作者为 [233boy](https://github.com/233boy)。

本仓库在原版基础上调整了安装时的配置生成方式、端口与 Reality 的 SNI 选择流程（行为对齐 V7.8）；其余功能与原版一致。

## 相对原版的修改

1. **安装服务前完成协议选择，不再自动生成 Hysteria2 (hy2) 配置**
   安装脚本在向系统写入任何安装文件（源码、内核、别名、`.bashrc`、服务）**之前**，会先在临时目录加载脚本并完成交互预检：选择配置类型（协议）、设置端口（`*-tls` 协议还会询问 Caddy 端口），Reality 协议完成 SNI 检测与选择（如系统缺少 `jq`，预检期间只在临时目录使用副本，通过预检后才安装到 `/usr/bin/jq`）。预检期间在协议/端口/SNI 菜单输入 `Q` 会提示 `已退出脚本。` 并以状态码 0 退出；输入结束（EOF）等未完成情况会以非零状态码退出，但同样不会写入任何安装文件。SNI 检测脚本缓存也放在临时目录，随退出删除。全部选定后才开始写入系统，并把选定的协议、端口与 SNI 直接用于生成配置，不会重复询问。不再自动创建任何默认配置。依赖包由包管理器安装，不会因退出而卸载。
   - 如果已经装过其他配置、脚本保留了 Caddy，预检会读取已有 Caddy 的端口作为冲突检查依据；此时 HTTP 端口不再询问，对外 HTTPS 端口可沿用原端口。
   - 预检阶段、`sni` 相关命令与主菜单启动时不会自动修改 Caddy 的 systemd 服务文件；只有实际执行安装或其它管理命令时才会按原逻辑修正 Caddy 服务单元。
   - 进入写入阶段后，脚本会记录本次新建的路径。若此后安装被取消（`Q` 的正常退出）、中断（Ctrl+C）或失败，会自动回滚本次安装写入的系统文件：停止并禁用本次安装的服务、删除本次创建的源码目录、核心内核、`sb`/`sing-box` 链接、日志与配置目录、本次生成的 `config.json` 与 Caddy 文件（若由本次安装新建）、本次移到 `/usr/bin/jq` 的二进制，并只移除本次追加到 `/root/.bashrc` 的别名行（若 `.bashrc` 由本次创建且清空后为空则一并删除）。安装前已有的文件与同名旧别名不会被删除，之前由包管理器安装的依赖包也不会卸载。回滚只删除本次新建的路径，不会还原已存在目录中被本次安装覆盖的文件，因此已安装过的机器请先备份 `/etc/sing-box` 与相关 Caddy 配置。回滚后会列出仍然存在、可能含安装前旧文件的路径供核对。
   - 安装结束时会调用 sing-box 核心执行配置检查（`sing-box check -c config.json -C conf`），失败即回滚并返回非零退出码；检查通过才算安装完成。
   - 写入 `/root/.bashrc` 的 `sb`、`sing-box` 别名会先检查是否已存在完全相同的行，不会重复追加。
   - 可选组件 qrencode 在预检之后才安装，预检取消时不会触发。
   - 无人值守：`--non-interactive`，或标准输入不是终端（例如 `wget ... | bash`）时，跳过 `get_ip`/清屏/交互预检，只写入基础 `config.json`，不创建任何代理配置、不执行 SNI 检测，装完后在终端运行 `sing-box`（或 `sb`）进入菜单，或用 `sb add` 手动创建配置。

2. **端口手动输入或随机生成**
   安装/添加配置时，若未指定端口，会提示输入端口：输入 `1-65535` 之间的可用端口，或者输入 `R`（兼容小写 `r`，也支持直接回车）随机选择 `1024-65535` 中的空闲端口。脚本会检查端口是否有效、是否被占用以及是否与 Caddy 的 HTTP/HTTPS 端口冲突。修改配置端口（`change port` / 菜单“更改端口”）时同样支持手动输入或随机生成，命令行参数 `R` 不区分大小写；随机选项只接受回车或 `R`（兼容小写 `r`），`auto`、`rand`、`random` 等其他写法不再作为随机选项。
   - 在所有端口提示处（监听端口、新端口、Caddy 端口、本地回源端口、目标端口）输入 `Q`（不区分大小写）都会提示 `已退出脚本。` 并立即以状态码 0 退出脚本，不再继续后续步骤；目标端口提示同样支持 `Q` 退出，但只接受显式端口号，不接受随机。
   - 对 `*-tls` 协议（如 `vless-tls`、`vmess-tls`、`trojan`、`hysteria` 等需要 Caddy 自动 TLS 的协议），会分别询问：**Caddy 对外 HTTPS 端口**、**sing-box 本地回源端口**；如果 80 端口被占用，还会询问 **Caddy HTTP 端口**（用于 HTTP-01 证书申请与跳转）。若已存在 Caddy，则读取其现有端口：HTTP 端口不再询问，对外 HTTPS 端口可直接沿用原端口。
   - 命令行显式传入 `R`（兼容小写 `r`，如 `sing-box add reality R`、`sing-box change port <配置名> R`）时直接随机生成端口、不询问；`sing-box change id/path/passwd/method/key <配置名> R` 会随机生成对应字段。

3. **Reality (VLESS-REALITY / VLESS-HTTP2-REALITY) 的 SNI 检测与大厂指定选择**
   创建或更改 Reality 配置时（命令行传入的 SNI 不会绕过选择），端口输入后会先显示 SNI 方式菜单（`【请选择 SNI 方式】`）：`1) Reality-SNI-Check`（直接回车默认选择）进入下列自动检测流程；`2) 大厂指定SNI` 直接列出内置大厂域名供手动选择，不运行检测脚本；`Q` 退出脚本。选择 `1)` 时，脚本会先通过 GitHub API 检查 [chnnic/Reality-SNI-Check](https://github.com/chnnic/Reality-SNI-Check) 的 `main` 分支上该文件的最后提交：
   - 未更新则复用 `/etc/sing-box/cache/reality-sni` 中已缓存的脚本；首次或有更新时按该提交下载，校验兼容性（Bash 语法、菜单标识、全合规徽章、可解析的 `CAT_KEYS`）后计算 SHA-256 摘要并切换缓存，只保留当前版和上一有效版本；本地摘要仅用于检测损坏，并不是上游签名。
   - 每次检查都会先验证当前缓存与上一版本：当前缓存缺失或无效（包括被手动改动、不再是兼容版本）时，自动恢复上一有效版本；两者都无效才视为无有效缓存。
   - 网络故障（API 不可用）时若有有效缓存则直接使用缓存；若 API 不可用且没有任何有效缓存，则尝试从上游 `main` 分支下载，校验通过后以内容 SHA-256 的前 40 位作为本地版本标识记录并缓存；raw 下载或校验仍失败时使用已验证缓存，否则检测失败。
   - 检测失败或没有任何可用推荐结果时，菜单显示 `【SNI 检测无可选结果】`，只保留三项：`R）大厂指定SNI`（回车或 `R`，兼容小写 `r`，进入「大厂指定SNI」二级菜单手动选择）、`M）手动输入SNI`、`Q）退出脚本`；不接受其他按键。自动更新会以服务器权限执行上游代码，语法检查和本地摘要不代表上游安全审计。
   - 每次运行均重新测速，不复用排名。默认自动输入菜单 `2`，按上游默认参数逐站检测；检测脚本输出须包含 `本机最优 SNI 排名` 才会被采用。结果耗时取决于网络。
   - 显示最终排名中最多 6 个站点，序号连续，分为全合规与次优候选（`【全合规推荐】` / `【次优候选 · 非全合规】`）。**只有存在全合规项时，回车才默认选择第 1 项**；仅有次优候选时不设默认项，输入序号后要求明确确认（提示 `[Y/N，Q 退出脚本]`，输入 `y`/`yes` 才采用）。若上游明确报告没有可推荐的站点、检测失败或输出中无法解析出候选，则进入无推荐结果状态（标题 `【SNI 检测无可选结果】`），此时菜单只显示 `R）大厂指定SNI`、`M）手动输入SNI`、`Q）退出脚本`：直接回车或 `R`（兼容小写 `r`）进入「大厂指定SNI」二级菜单，从原版自带的 6 个固定大厂域名中手动选择 SNI；`M` 手动输入；`Q` 退出脚本；不显示 `C`/`T` 等选项，也不接受 `auto`、`rand`、`random`（其他输入提示 `请直接回车或输入 R、M、Q。`）。次优项可能缺少 h2/X25519 或证书链偏长。
   - 存在候选时的菜单选项：`R` 大厂指定SNI（进入二级菜单，列出原版自带的 6 个固定大厂域名 `www.amazon.com`、`www.ebay.com`、`www.paypal.com`、`www.cloudflare.com`、`dash.cloudflare.com`、`aws.amazon.com`，输入序号手动选择，不随机选取；`0` 返回原检测结果且不重新测速；`Q` 退出脚本）；`M` 手动填写 SNI（仅校验域名格式，错误原地重试）；`C` 手动填写检测分类并重新检测（空格或逗号分隔，留空恢复全部分类；可用分类及代码由检测脚本的 `CAT_KEYS` 动态解析，解析失败则不采用该脚本）；`T` 重新执行全部分类检测；`Q` 退出脚本；输入序号选择对应候选。手动输入 SNI、次优候选确认 `[Y/N，Q 退出脚本]`、输入检测分类时输入 `q`/`Q` 同样退出脚本。检测失败时会提示 `检测失败，未采用本轮结果。` 并以无结果菜单继续；从无结果菜单进入大厂指定SNI 后按 `0` 返回会重新显示无结果菜单，不会重复检测。所有 SNI 菜单的退出都会提示 `已退出脚本。` 并以状态码 0 结束。
   - 检测依赖 `curl`、`openssl`、`timeout`、`sha256sum`、`jq`，安装脚本会自动把它们加入依赖安装。
   - 下载检测脚本（包括 GitHub API 与 raw 文件）时使用 `curl -k` 跳过 HTTPS 服务器证书验证，避免系统 CA 证书缺失或时间不正确导致下载失败。
   - 新增/切换 Reality、修改 SNI（`sb change sni <配置名>`）都会进入同一个 SNI 方式菜单：选项 `1)`（回车默认）使用上述检测与选择流程，选项 `2)` 直接进入大厂指定SNI 二级菜单手动选择；不采用命令行传入的 SNI。
   - 独立管理：主菜单新增“独立检测 REALITY SNI”，会在不改动任何节点的情况下执行检测与选择；命令行支持 `sb sni test`（独立检测）、`sb sni status`（查看当前与回退版本的本地校验状态）、`sb sni clear`（输入 `CLEAR` 后仅删除检测脚本缓存与版本记录，不影响节点）。

4. **禁用脚本在线自动更新与内置重装**
   `sing-box update sh`、`sing-box U`、菜单“更新脚本”将不再自动覆盖本修改版（避免被原版覆盖），`sing-box reinstall`（菜单“重装脚本”）也已禁用；如已安装旧版请先备份 `/etc/sing-box` 与相关 Caddy 配置、卸载后再运行安装命令。`sing-box update core` / `update caddy` 仍可正常使用。
   如需手动更新脚本文件（不会改动现有配置）：

   ```bash
   wget --no-check-certificate -qO /tmp/sh.tar.gz https://github.com/forevergooe/sing-box-installer/archive/refs/heads/main.tar.gz && tar zxf /tmp/sh.tar.gz --strip-components 1 -C /etc/sing-box/sh && rm -f /tmp/sh.tar.gz
   ```

5. 脚本以本仓库 `main` 分支为安装源（流式下载 `main.tar.gz` 后解压到 `/etc/sing-box/sh`），版本标识为 `v1.20-V7.8`；问题反馈与 Github 链接指向本仓库。下载层统一带 `--no-check-certificate`（`wget`），与上方说明的跳过 HTTPS 证书验证一致。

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

1. 执行上面的安装命令，等待下载完成。已安装过的机器请先备份 `/etc/sing-box` 和相关 Caddy 配置，不支持直接覆盖安装。若在随后的交互预检中按 `Q` 退出，不会写入任何安装文件；若在写入阶段失败，脚本会自动回滚本次写入并列出仍需核对的路径。
2. 提示 `请选择协议:` 时输入序号选择配置类型（如 `VLESS-REALITY`），这一步发生在复制源码/内核、写入别名和配置、安装并启动服务之前。
3. 提示输入端口时，输入 `1-65535` 的端口，或输入 `R`（兼容小写 `r`）/ 直接回车随机生成（输入 `Q` 退出脚本）；脚本会检查端口是否有效、是否被占用以及是否与 Caddy 端口冲突。若选择的是 `*-tls` 协议，会分别询问 Caddy 对外 HTTPS 端口与本地回源端口（80 被占用时还会询问 Caddy HTTP 端口）。
4. 若选择的是 Reality 协议：输入端口后会先显示 SNI 方式菜单（`1) Reality-SNI-Check`、`2) 大厂指定SNI`、`Q) 退出脚本`；直接回车默认选 `1`）。选择 `1)`：等待检测运行，随后在结果菜单中按 `R`/`M`/`C`/`T`/`Q` 操作，或输入序号（存在全合规项时直接回车默认选择第 1 项；仅有次优候选时不设默认项，需输入序号并用 `y` 确认，确认处输入 `Q` 也可退出）；其中 `R` 为「大厂指定SNI」，进入二级菜单手动选择（`0` 返回已有结果且不重新检测，`Q` 退出脚本）。选择 `2)`：不运行检测，直接列出 6 个内置大厂域名，输入序号手动选择（无默认项，`0` 返回 SNI 方式菜单，`Q` 退出脚本）。若检测失败或没有任何可用结果，菜单只保留：`R）大厂指定SNI`（回车或 `R` 进入二级菜单手动选择）、`M）手动输入SNI`、`Q）退出脚本`（此时不接受其他按键）。最多显示 6 项，全合规候选优先显示，次优候选一并列出。
5. 写入配置、安装并启动服务，完成后显示生成的配置信息与链接，并执行一次配置检查。

常用命令与原版相同：

```bash
sing-box            # 进入主菜单（别名 sb）
sing-box add        # 交互添加配置，手动选择协议，端口可手动输入或随机
sing-box info       # 查看配置
sing-box change sni <配置名>   # 重新运行 Reality-SNI-Check 并选择 SNI
sing-box sni test             # 独立检测并选择 SNI，不改动节点
sing-box sni status           # 查看 SNI 检测脚本缓存的本地校验状态
sing-box sni clear            # 清理 SNI 检测脚本缓存及版本记录
```

## 许可

本项目沿用原版脚本的 GPLv3 许可证，详见 [LICENSE](LICENSE)。

Reality-SNI-Check 检测脚本来自 [chnnic/Reality-SNI-Check](https://github.com/chnnic/Reality-SNI-Check)，运行时才下载，其版权与许可归原作者所有。
