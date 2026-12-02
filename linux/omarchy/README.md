# Omarchy 4.5 恢复入口

适用 x86_64 Omarchy 4.5.0 系列。标准 Omarchy 的 Hyprland、Quickshell、Bash、
LazyVim、zoxide、终端和主题仍然由 Omarchy 管理。不要在此系统上运行旧的全量 Linux
模块清单。不同 Omarchy 版本先在隔离用户配置中核验，不要绕过版本门槛。

新装机器：完成 Omarchy 安装和首次登录，**不要先打开 Clash Verge**。先把 dotfiles
和离线 kit 拷到本地（或者从已挂载的备份直接运行脚本），再以桌面用户执行：

```bash
cd ~/dotfiles
./setup.sh --platform omarchy --bundle /path/to/omarchy-kit \
  --clash-profile ~/dotfiles-private/clash/config.yaml --dry-run
./setup.sh --platform omarchy --bundle /path/to/omarchy-kit \
  --clash-profile ~/dotfiles-private/clash/config.yaml
```

安装使用本地 `pacman -U`，不是复制孤立的二进制。仅安装缺失的包，不下载、
不升级系统，也不调整用户现有的包。依赖不足/版本不合或校验失败则停止。系统包操作
可能要求在终端输入一次 sudo 密码。新的 Clash Verge 数据目录会写入已选中的私有
本地 profile，和 GeoIP/GeoSite 离线数据。对已经用过的 Clash Verge 则绝不覆盖配置；
需要替换时请在 GUI 中手工导入，而不是删除运行时数据。

打开 Clash Verge，确认选中 **Omarchy offline** 且本地代理端口为 7897。
脚本不自动改 TUN 或系统代理。检查连接并选择安装 CUA：

```bash
./setup.sh --platform omarchy --proxy-url http://127.0.0.1:7897
./setup.sh --platform omarchy --proxy-url http://127.0.0.1:7897 --install-cua
```

CUA 使用已同步仓库的 `cua-driver-bin` 和 `cua-hyprland-plugin`，如果解析结果要替换
已安装包则退出；需另行核对 compositor/plugin ABI 并在合适时启动/验证。脚本不重启桌面、
窗口或电脑，不自动拉起 CUA 或加入 Tailscale。中国镜像如需配置，仅在已验证的 Omarchy
稳定版安装中将 `[omarchy]` 仓库的 Server 改为
`https://pkgs.omarchy.cn/stable/$arch`；保留其他仓库、签名和优先级，不覆盖
`/etc/pacman.conf`。正常系统更新应按 Omarchy 的支持流程执行，不跑部分升级。

## Kit 布局

- `packages/`：`clash-verge-rev`、`mihomo`、`clash-geoip`、固定版本的
  `archlinuxcn-keyring`，及缺失的匹配架构依赖；所有包保留对应 `.sig`，和
  `packages/SHA256SUMS`。标准镜像已带 GTK/WebKit 依赖。
- `trust/archlinuxcn-bootstrap.asc`：仅官方签名人的公钥；恢复脚本固定校验指纹、
  keyring 包 SHA-256 及其签名，在临时信任库上装包，不关闭系统签名校验。
- `clash-data/`：`Country.mmdb`、`geoip.dat`、`geosite.dat`。
  下载耗时的 Geo 数据和公钥用根目录 `EXTRAS.sha256` 校验。
- 私有 profile 单独保存，包含节点凭证，不提交公开仓库，不在 exFAT 明文存储；
  不把 Clash 日志、缓存、账号状态一起打包。支持可选的 `--clash-state DIR`
  作为已有 Clash 快照输入，仍只写入全新应用目录。优先用单文件 `--clash-profile`。

需要在移动盘保留私有 profile 时，可使用对称加密，密码通过 GPG 窗口输入，
不进命令历史。不要将密码与移动盘放在一起：

```bash
umask 077
gpg --symmetric --cipher-algo AES256 --output /path/to/clash-profile.yaml.gpg \
  ~/dotfiles-private/clash/config.yaml
# 新机器恢复：只在本机用户目录写明文临时文件
scratch="$(mktemp -d)"
gpg --output "$scratch/clash.yaml" --decrypt /path/to/clash-profile.yaml.gpg &&
  ./setup.sh --platform omarchy --bundle /path/to/omarchy-kit --clash-profile "$scratch/clash.yaml"
rm -f -- "$scratch/clash.yaml"
rmdir -- "$scratch"
```

## 桌面差异与继续恢复

- V5 的键位和 Master/Scrolling/Floating 逻辑是本次已用方案。只追加用户级 Lua；
  使用 Omarchy 4.5.0 的 14 个菜单克隆，合并现有 bar 配置，不覆盖其余设置。
  插件上游来自 [Omarchy v4.5.0](https://github.com/omacom/omarchy/tree/v4.5.0)，
  保留 MIT 许可见 `LICENSE.omarchy`。Fcitx 只合并触发键。主题仅放置
  theme-set 用户 hook；第一次可在用户会话里手动执行该 hook 恢复应用主题。
- 如已有不同的同名 overlay，脚本拒绝覆盖；已改写的用户配置原件保存在
  `${XDG_STATE_HOME:-~/.local/state}/dotfiles/omarchy/`。恢复原件或移除添加的
  Lua 标记块可撤销。默认不 reload。
- Chrome 可用现有同步找回收藏与标签，不复制旧 Cookie；Obsidian 分别打开
  Knowledge 和哥飞两个 vault，库文件单独从授权备份恢复。Magpie/Pi 在代理通后恢复
  已验证二进制和私有配置，并只读取本地 catalog 核对路由，不主动打付费 API；
  Tailscale 需新机重新授权、再申请 exit node，不能复制设备身份。Codex 桌面、
  Antigravity、Grok Bot 等大包可保留签名缓存，非首阶段依赖。
- 不恢复一般旧文档、图片、录音、Codex 产物，或把过往其他桌面的配置套进 Omarchy。

## 从移动盘直接执行

准备好的 kit 顶层含 `install.sh`（对应仓库 `linux/omarchy/kit-install.sh`）
和 `dotfiles-omarchy.tar.gz`（同一仓库的安装子集）。首次重装前，在当前电脑
对私有配置加密备份一次，记住本机 GPG 提示里设的密码：

```bash
kit=/run/media/$USER/MYDISK/omarchy-kit
bash "$kit/install.sh" --seal-profile
```

重装后在 Omarchy 终端执行 `bash "$kit/install.sh"`。不用提前复制、解压或
联网；脚本自己解包，在本机临时解密私有配置，然后通过 Pacman 校验并装包。
已有本地私库时可直接使用本地 profile；不会在移动盘写明文。
要先看改动，运行 `bash "$kit/install.sh" --dry-run`。安装完成后打开 Clash Verge。
