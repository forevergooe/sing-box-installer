# sing-box-installer (修改版)

基于 [233boy/sing-box](https://github.com/233boy/sing-box) 脚本的修改版，原始脚本作者为 [233boy](https://github.com/233boy)。

本仓库只调整了安装时的配置生成方式与 Reality 的 SNI 选择流程，其余功能与原版一致。

## 相对原版的修改

1. **安装时不再自动生成 Hysteria2 (hy2) 配置**
   安装完成后直接进入交互模式，由你手动选择配置类型（协议）和端口；不再自动创建任何默认配置。
   - 非交互环境（标准输入不是终端，例如 `wget ... | bash`）：只写入基础 `config.json`，不创建任何代理配置，装完后登录服务器运行 `sing-box` 或 `sb` 进入菜单手动创建配置。

2. **端口手动选择**
   安装/添加配置时，若未指定端口，会提示手动输入端口（原版是随机端口）。命令行显式传入 `auto`（如 `sing-box add reality auto`）时仍按原版随机生成端口。

3. **Reality (VLESS-REALITY / VLESS-HTTP2-REALITY) 的 SNI 由你手动选择**
   创建或更改 Reality 配置且未指定 SNI 时，会自动下载并运行 [chnnic/Reality-SNI-Check](https://github.com/chnnic/Reality-SNI-Check) 的**全部分类**检测，实时显示检测结果，然后列出该脚本为当前服务器推荐的最优 SNI 排名，你输入序号手动选择（也可选择最后一项手动输入 SNI）。
   - 检测脚本默认每站探测 3 次、单次超时 5 秒，共约 70 个站点，可能需要几分钟。
   - 需要 `curl` 和 `openssl`，安装脚本会自动把它们加入依赖安装。
   - 下载失败时会尝试使用本地已缓存的检测脚本，仍不可用则回退为手动输入 SNI。
   - 如果命令行已经传入了 SNI（如 `sing-box add reality 443 uuid sni.example.com`），则不会运行检测。

4. **禁用脚本在线自动更新**
   `sing-box update sh`、`sing-box U`、菜单“更新脚本”将不再自动覆盖本修改版（避免被原版覆盖）。`sing-box update core` / `update caddy` 仍可正常使用。
   如需更新脚本文件，请手动执行（不会改动现有配置）：

   ```bash
   wget -qO /tmp/sh.tar.gz https://github.com/forevergooe/sing-box-installer/archive/refs/heads/main.tar.gz && tar zxf /tmp/sh.tar.gz --strip-components 1 -C /etc/sing-box/sh && rm -f /tmp/sh.tar.gz
   ```

5. 脚本安装源改为本仓库 `main` 分支，版本标识为 `v1.20-mod`；问题反馈与 Github 链接指向本仓库。

## 安装

在服务器上以 root 执行：

```bash
bash <(wget -qO- -o- https://raw.githubusercontent.com/forevergooe/sing-box-installer/main/install.sh)
```

支持系统与依赖与[原版脚本](https://github.com/233boy/sing-box)一致（64 位 Ubuntu / Debian / CentOS / SUSE / Alpine，systemd 或 OpenRC）。

使用代理下载核心或脚本时可加 `-p`：

```bash
bash <(wget -qO- -o- https://raw.githubusercontent.com/forevergooe/sing-box-installer/main/install.sh) -p http://127.0.0.1:2333
```

> 注意：`sing-box reinstall`（菜单“重装脚本”）会读取已安装目录中的 `install.sh` 并清空 `/etc/sing-box` 后重装，现有配置会丢失，请先自行备份。

## 安装流程

1. 执行上面的安装命令，等待 sing-box 核心与脚本安装完成。
2. 提示 `请选择协议:` 时输入序号选择配置类型（如 `VLESS-REALITY`）。
3. 提示 `请输入端口:` 时输入 1-65535 的端口（脚本会检查是否被占用）。
4. 若选择的是 Reality 协议：等待 Reality-SNI-Check 运行完全部分类检测，在推荐列表中选择 SNI（或手动输入）。
5. 完成后会显示生成的配置信息与链接。

常用命令与原版相同：

```bash
sing-box            # 进入主菜单（别名 sb）
sing-box add        # 交互添加配置，手动选择协议与端口
sing-box info       # 查看配置
sing-box change sni <配置名>   # 重新运行 Reality-SNI-Check 并手动选择 SNI
```

## 许可

本项目沿用原版脚本的 GPLv3 许可证，详见 [LICENSE](LICENSE)。

Reality-SNI-Check 检测脚本来自 [chnnic/Reality-SNI-Check](https://github.com/chnnic/Reality-SNI-Check)，运行时才下载，其版权与许可归原作者所有。
