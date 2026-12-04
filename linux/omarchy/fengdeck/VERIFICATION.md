# FengDeck 0.1.0 实测验收

验收于目标电脑的隔离、嵌套 Wayland 会话，未使用日用 Hyprland 的 IPC，也未改日用设置。包版本为 Omarchy 4.5.0-3、Hyprland 0.56.2-4、可选标题栏 omarchy-hyprland-titlebars 0.2.2-2。主测试使用 `follow_mouse=1`，覆盖目标系统默认的鼠标跟随设置。点击和 Super+J/K 通过真实 Wayland 输入协议发送，只接入私有子会话，非仅 IPC 断言。

| 验收项 | 实测 |
| --- | --- |
| 大窗错叠与稳定尺寸 | 938×910 的隔离输出上，3 张及 9 张卡片均为 800×680。9 张有 9 个不同卡槽，全都能正向循环。 |
| 重叠区命中 | 交叠区域点击传到实际前景 GTK 客户端（客户日志出现 CLICK），没有聚焦后层。 |
| 切卡与键盘 | 悬停后景标题不改焦点，点击露出的标题置前；Super+J/K 顺序前后循环及回绕。三客户端的累计尺寸回调保持 5/5/4。 |
| 短过渡 | 逐帧观察同一卡片标题从 y=77 移到 y=153，中间观察到 6 个位置，首个最终位置样本为约 141 ms。MP4 是嵌套输出的约 1 秒片段。 |
| 开关窗口 | 静默后台窗口入栈不抢焦点，关闭前景后选到存活卡片。后台和前景关闭都不使其他卡片改变尺寸。原生浮动窗口不入栈。 |
| 不同屏幕 | 第二输出模拟 1200×900、1.25×、X=-960。卡片在第二输出为 820×524 逻辑像素，两个输出独立开关与循环；卡片跨已管理工作区保持浮动，目标逻辑尺寸不同才调整尺寸。移到未管理工作区的卡片重新平铺。 |
| 退出与全屏 | 正常退出及带模块重载时还原平铺状态、清除标记，既有浮动窗口未改变；全屏时禁止循环，退出全屏后待恢复窗口自动重新平铺。旧平铺树的精确几何不承诺。 |
| 无标题应用 | 另一次嵌套会话加载现有 Omarchy 标题栏插件。3 个纯 foot 终端均报告 Hyprbar 装饰，点后层原生标题实际置前，退出仍正常恢复。 |
| 安装与卸载 | 在独立临时 XDG 数据目录实际安装，比较内容、校验不覆盖已有目录并卸载。发行包的 manifest 通过本机 `omarchy plugin validate`，QML 入口通过本机 Qt 6 `qmllint` 静态检查。 |

证据：`evidence/checks.json`、`evidence/client-*.log`、`evidence/preview.png`、`evidence/focused-title.png`、`evidence/nine-cards.png`、`evidence/second-output.png`、`evidence/motion.mp4`、`evidence/native/checks.json` 和 `evidence/native/native-titlebars.png`。

复测可选标题栏：`FENGDECK_EVIDENCE="$PWD/evidence/native" FENGDECK_TEST_TITLEBARS=1 FENGDECK_TEST_FOLLOW=1 python3 tests/run.py`。需要系统原先已装 Omarchy 标题栏组件和 foot。不在日用会话加载，也不通过测试程序安装缺少的组件。

未验收：物理多显示器热插拔和不同 GPU、XWayland 应用、Omarchy shell 按钮的真实加载/主题渲染、其他 Hyprland 或 Omarchy 版本、应用强制自身宽高时的视觉。显示保留区、逻辑比例、负坐标、旋转的尺寸公式有 Lua 单元覆盖。初次入栈会从原始布局切换到卡片尺寸；关闭 `windowsIn` 的示例用于避免 compositor 的入场缩放。位移动画实测针对切换卡片。

## V5 integrated layout regression

On Omarchy 4.5.0 / Hyprland 0.56.2, the old Floating → Cascade callback
posted its notification but rewriting the watched saved layout file reloaded
Hyprland and erased the running deck. A nested compositor loaded Omarchy's
real workspace-mode Lua and used its virtual keyboard protocol to reproduce
three windows returning to Master. The new ordering is Master → Cascade →
Scrolling → Floating → Master. Entering Cascade never rewrites the watched
mode file. The nested test sent Super+T through all four modes and repeated
the cycle. In Cascade, all three real GTK clients floated at 777×836 on an
825×910 work area. Super+J and Super+K changed focus and returned to the
original window without changing any of those dimensions.
