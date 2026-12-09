# Omarchy 4.5 恢复入口

适用 x86_64 Omarchy 4.5.0 系列。标准 Omarchy 的 Hyprland、Quickshell、Bash、
LazyVim、zoxide、终端和主题仍然由 Omarchy 管理。不要在此系统上运行旧的全量 Linux
模块清单。不同 Omarchy 版本先在隔离用户配置中核验，不要绕过版本门槛。

新装机器：完成 Omarchy 安装和首次登录，**不要先打开 Clash Verge**。两种来源用同一个入口：

```bash
bash /path/to/dotfiles/setup.sh --platform omarchy
```

- **从 GitHub 克隆**：将 `dotfiles` 与 `dotfiles-private` 克隆到同一个目录；私库
  `main` 提供 `clash/config.yaml`，安装包来自同一个 private origin 的独立分支
  `omarchy-kit-4.5.0`，只读取该分支的 `omarchy-kit.tar.gz`、`SHA256SUMS`，
  不切换任何仓库分支。GitHub 克隆路径本身需要能连上 GitHub 并访问私库。
  使用已授权的 SSH 或 Git HTTPS 凭证，恢复脚本不调用 gh。
- **从移动盘恢复**：直接在日期目录内运行上面的命令，`dotfiles/` 旁边放
  `omarchy-kit/`（或同名归档和校验清单）与
  `dotfiles-private.git.bundle`。脚本直接从本地 bundle 的 `main` 取 Clash 配置，
  不需要解密或输入密码。相邻的 `dotfiles-private/clash/config.yaml` 也可读取。
  兼容以前的 `.git.bundle.gpg` 加密备份。本地私库或 kit 不会上传。日期备份缺少
  本地 kit 时会停止，不会回退到 Git 远端。用 `bash` 运行兼容 noexec 挂载。
- 自定义来源可传 `--bundle /path/to/omarchy-kit --clash-profile /path/to/profile.yaml`。
  先加 `--dry-run` 可检查；加密备份的 dry run 不会要求输入密码。

离线阶段使用本地 `pacman -U`，不是复制孤立的二进制。仅安装缺失的包，不下载、
不升级系统，也不调整用户现有的包。依赖不足/版本不合或校验失败则停止。系统包操作
可能要求在终端输入一次 sudo 密码。新的 Clash Verge 数据目录会写入已选中的私有
本地 profile，和 GeoIP/GeoSite 离线数据。对已经用过的 Clash Verge 则绝不覆盖配置；
需要替换时请在 GUI 中手工导入，而不是删除运行时数据。

打开 Clash Verge，确认选中 **Omarchy offline** 且本地代理端口为 7897。
脚本不自动改 TUN 或系统代理。联网恢复阶段默认安装 CUA 并启用本机输入：

```bash
bash /path/to/dotfiles/setup.sh --platform omarchy --proxy-url http://127.0.0.1:7897
```

CUA 的 `cua-driver-bin` 和 `cua-hyprland-plugin` 从已同步的仓库安装，不在离线 kit 内。
可以联网直连时也可显式传 `--install-cua`；不想装或启用时在这次运行传 `--skip-cua`。
已装的包不会重装；如果依赖解析需要替换已装包则停止。安装后写入个人 Hyprland Lua
配置；有活动的 Hyprland 会话时热加载，否则下次登录时生效。输入端点只供本机同 UID
连接，保留 CUA Driver 的动作权限，不开放网络、不注册其他 Agent、不重启桌面。
Hyprland 插件必须匹配合成器 ABI；不同应用的后台输入支持不同。
要关闭已启用的输入，运行
`python3 /path/to/dotfiles/linux/omarchy/cua-setup.py disable && hyprctl reload`。

中国镜像如需配置，仅在已验证的 Omarchy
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
- 私有 profile 单独保存，包含节点凭证，不提交公开仓库，不放在公开或共享盘上；
  不把 Clash 日志、缓存、账号状态一起打包。支持可选的 `--clash-state DIR`
  作为已有 Clash 快照输入，仍只写入全新应用目录。优先用单文件 `--clash-profile`。

## 桌面差异与继续恢复

- 输入法保留 Omarchy 的 Fcitx5 和拼音配置：`Ctrl+Space` 是主开关；
  在拼音模式单按左 `Shift` 暂时切到英文直输，再单按一次回到拼音。
  全量恢复会自动应用这两项。Omarchy 4.6 上可以单独运行
  `bash /path/to/dotfiles/setup.sh --platform omarchy --input-method-only`；
  不跑旧版整机恢复、不装包。已登录时可执行 `fcitx5-remote --check -r` 重读配置，
  或在下次登录时生效。

- V5 的键位和 Master/Scrolling/Floating 逻辑是本次已用方案。只追加用户级 Lua；
  使用 Omarchy 4.5.0 的 14 个菜单克隆，合并现有 bar 配置，不覆盖其余设置。
  插件上游来自 [Omarchy v4.5.0](https://github.com/omacom/omarchy/tree/v4.5.0)，
  保留 MIT 许可见 `LICENSE.omarchy`。Fcitx 只合并触发键。
- 外观只恢复通用设置：原生 Dock 默认关闭，主题切换时不强制 GTK 应用配色。
  不备份或恢复当前主题名称、当前壁纸、生成的配色文件或本机 Omarchy 主题状态；
  新安装沿用系统默认主题，已有系统保留自己的选择。
- 如已有不同的同名 overlay，脚本拒绝覆盖；已改写的用户配置原件保存在
  `${XDG_STATE_HOME:-~/.local/state}/dotfiles/omarchy/`。恢复原件或移除添加的
  Lua 标记块可撤销。默认不 reload。
- Chrome 可用现有同步找回收藏与标签，不复制旧 Cookie；Obsidian 分别打开
  Knowledge 和哥飞两个 vault，库文件单独从授权备份恢复。Magpie/Pi 在代理通后恢复
  已验证二进制和私有配置，并只读取本地 catalog 核对路由，不主动打付费 API；
  Tailscale 需新机重新授权、再申请 exit node，不能复制设备身份。Codex 桌面、
  Antigravity、Grok Bot 等大包可保留签名缓存，非首阶段依赖。
- 不恢复一般旧文档、图片、录音、Codex 产物，或把过往其他桌面的配置套进 Omarchy。

## 创建日期备份（重装前）

准备好两个相邻的完整 Git 仓库，并先在私库本地缓存已核验的
`origin/omarchy-kit-4.5.0`。先创建公库和签名 kit 的日期目录。对于本机明确选择
无密码的 MYDISK，使用：

```bash
bash ~/dotfiles/linux/omarchy/backup.sh --prepare
bash ~/dotfiles/linux/omarchy/backup.sh --seal-plaintext
```

`--seal-plaintext` 将完整私库 Git 历史以未加密 bundle 写入指定移动盘。
能读取该盘的人也能读取私库中的凭证。其他场景可用 `--seal` 加密备份，用 GPG 在
本机输入密码。两个选项均不覆盖既有私库备份。恢复时仍然运行
`bash dotfiles/setup.sh --platform omarchy`。

## Zsh 和 Neovim

- 同一 Omarchy 入口使用签名 kit 里的 Zsh、Powerlevel10k 和三个 Zsh 补全/交互包，不需要 AUR、Zplug 或启动时联网。已安装的包不降级。复用 Omarchy 自带的 fzf 和 zoxide；`z 关键词` 直接按 Tab 可补全历史目录，原生的「空格 + Tab」选择仍可用。
- 新用户生成一个短的 `~/.zshrc`，加载用户目录中的 Omarchy 配置；不替换已有的 `~/.zshrc`、Powerlevel10k 配置或历史文件。默认 Foot 终端没有自定义 shell 时设置为 Zsh。系统账户登录 Shell 是另一项设置，若 SSH 或其他终端也要默认 Zsh，由账号本人用 `chsh -s /usr/bin/zsh` 认证。
- Neovim 继续使用 Omarchy 的 LazyVim 和现有主题。追加旧补全、命令搜索、LSP、Git、Harpoon、编号终端及调试键，不运行旧的全量安装脚本。首次启动 Neovim 时，Lazy 需要联网安装新增的固定版本插件；离线安装入口只写配置，并不预装这些插件。
- `Space e` 打开 Harpoon（文件树仍可用 `Ctrl+E`、`F3` 或 `Space E`）。有 LSP 工作区符号支持时，普通模式的 `Ctrl+S` 搜工作区符号；其他模式保留原有行为，保存也可使用 `:w`。补全中 `Ctrl+J/K` 上下选择，签名帮助仍可用普通模式的 `gK`。
- Go 调试使用 Delve（`dlv`）。新机器若没装，在 Clash 联网后用 `sudo pacman -S --needed delve` 安装；脚本不会为调试器阻断离线配置恢复。

### Plasma 备用桌面

Omarchy 联网恢复阶段默认安装 `plasma-desktop`、`konsole` 和 `dolphin`；
不放入离线 kit，也不升级已有系统包。直连可在同一入口加 `--install-plasma`，
不需要备用桌面可传 `--skip-plasma`。脚本在确认两套会话和 Qt6 登录页可用后，
只新增 `/etc/sddm.conf.d/zz-local-desktop-choice.conf`，启用带会话选择的 Breeze Qt6 登录页，
关闭自动登录，不更换登录管理器、重启 SDDM 或注销当前会话。

Plasma 复用旧 `linux/desktop/kde/plasma6.kksrc` 中与新版兼容的窗口、数字桌面和常用启动器快捷键，
不导入旧活动 ID、第三方 KWin 脚本、X11 或整套外观。原配置在写入前备份；不改 Hyprland。
若 Plasma 正在运行，退出后从 Omarchy 或 TTY 运行 `python3 dotfiles/linux/omarchy/plasma-personal.py`。

下次 SDDM 启动后可选择 **Omarchy (Hyprland uwsm)** 或 **Plasma (Wayland)**。
Plasma 只用于绕过 Hyprland 用户桌面故障；SDDM 自身的渲染器或系统启动异常仍需 TTY。
撤销只需移除上述 drop-in，原登录配置保留。若发现同名不同内容的 drop-in，
或其他配置覆盖，脚本停止而不是覆盖。

#### 不经登录界面，从 TTY 启动 Plasma

Omarchy 4.6 改为 greetd 后也能用。按 `Ctrl+Alt+F3`（或换一个空闲的 F 键）进本机 TTY，
用普通账号登录，然后运行：

```bash
bash ~/dotfiles/linux/omarchy/plasma-tty.sh
```

这会启动 Plasma Wayland。注销 Plasma 后回到 TTY。脚本不需要 sudo，不修改登录管理器，
也不会强行关闭现有桌面。若同一账号的 Hyprland 仍在运行，先保存工作并注销它。
如果 greetd 在故障后反复拉起桌面，可以在 TTY 手动运行 `sudo systemctl stop greetd.service`，
但这会结束 greetd 管理的会话，未保存内容可能丢失。修完后可运行
`sudo systemctl start greetd.service` 恢复；不需要禁用服务或改变开机设置。
加 `--check` 只验证 Plasma 启动文件，不启动图形会话。Plasma 需要预先安装。

### 安卓远程桌面（可选）
联网装好基础环境后运行 `bash dotfiles/setup.sh --platform omarchy --install-wayvnc`。
电脑需要先加入自己的 Tailscale 网络；WayVNC 跟随图形桌面登录启动，注销后停止，只监听本机的 Tailscale IPv4 和 5900 端口。
安卓 AVNC 填 Tailscale 地址、端口和 Linux 用户名。首次启动在电脑本地生成独立密码和 TLS 证书，保留已有密码，不写入 Git。密码在电脑终端查看：
`sed -n 's/^password=//p' ~/.config/wayvnc/config`。
从未启动过该服务的机器须先登录图形桌面。停用：`systemctl --user disable --now wayvnc-session.service`。

## 层叠窗口和顶栏

`dotfiles/main` 的 Omarchy 恢复入口会自动安装层叠布局，不需要另外下载或启动应用。
Super+T 循环：Master → 层叠（Cascade） → Scrolling → Floating → Master。
在层叠布局中 Super+J/K 按顺序前后轮切，也可以点露出的后层窗口。窗口只为边框和卡片条带保留空间，切换不改尺寸。
默认仍是 Master；其他布局的按键、全局动画和原有浮动标题栏不变。

新机恢复相邻的 `dotfiles` 和 `dotfiles-private` 仓库的最新 `main` 后，仍运行
`bash dotfiles/setup.sh --platform omarchy`。无需切换分支或导入专用 bundle。
已经装好 Omarchy、只想更新层叠布局时，运行 `python3 dotfiles/linux/omarchy/restore.py --fengdeck-only`，
然后热加载 Hyprland。去掉前先运行 `hyprctl repl 'return FengDeck.recover()'`，
确认返回 0 后，移除 Hyprland 用户入口中的 FengDeck 区块并热加载，再删除 `hypr/fengdeck` 目录。不需要退出会话或重启。

桌面恢复也会固定显示每个屏幕的十个工作区编号 `1 2 3 4 5 6 7 8 9 0`，空工作区保留并变淡，
当前工作区用下划线标记。普通窗口边框为 3 像素，保留原主题颜色。

顶栏在工作区编号右侧显示当前布局名称。Super+T 和点击当前工作区都执行同一套轮换，
成功时不再弹通知，仅在布局保存或应用失败时提示。
