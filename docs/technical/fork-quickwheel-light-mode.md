# 手脑互联 fork：轻量模式、快捷轮盘与手机状态挂件

本分支 `feature/wheel-light-tray` 基于 NectarLink v0.1.7（tag
`b2ec322`）。实现范围与许可说明见仓库根的 `FORK-NOTES.md`；QuickWheel
v1.6.0 的 MIT 声明在 `LICENSES/MIT-QuickWheel.txt`。

## 用户可见行为

### 1. 关闭主窗口 = 自动轻量模式

- 主窗口右上角 X、`Ctrl+W`/标准关闭键以及托盘“显示/隐藏主窗口”都会
  直接卸下主窗口 QML 并保留托盘进程，**不再弹出首次关闭确认框**。
- `App.qml` 的 `onMainClosed` 先保存主窗口位置，再卸载 `MainWindow`；
  `AppController.releaseLightUi()` 释放主页摘要、照片、消息、通话等
  空闲缓存。只有无投屏窗口时，`trayTrimTimer` 才会执行原有的
  `trimWorkingSet()`（包括系统工作集收缩）。
- **不改动** `openMirrors`、`Mirror.windows`、`MirrorWindow.qml` 或手机
  应用窗口状态：不关闭、不最小化、不移动已经在电脑上的手机应用窗口。
  轻量模式下轮盘及其无根弹窗独立于主窗口工作。
- 没有托盘的环境（部分 Linux 桌面）仍退出；未配对手机时也仍退出。
  退出请用托盘菜单。

### 2. 原生托盘入口 + 独立手机托盘图标（2026-12-26 更新）

- NectarLink 原托盘图标继续保留，左键/右键行为不变；轮盘手机面板也
  仍可从它打开。
- 另加一个**独立的手机状态托盘图标**（同一 `Nectarlink.TrayWindow`，
  Windows `Shell_NotifyIcon` 的 UID 2），不是顶层覆盖窗口。
  `win/tray.rs` 用 RGBA 抗锯齿绘制手机轮廓+电量条：离线灰色、在线绿色、
  低电量红色、充电蓝色+闪电；tooltip 显示手机名、连接方式、电量、充电
  状态。`App.qml` 的选机状态变化通过 `AppController.setPhoneTrayStatus`
  推给托盘线程。左键直接打开手机面板，右键打开同一托盘菜单。
- 图标尺寸按任务栏所在显示器 DPI 取 `SM_CXSMICON`，主题/高对比度变化
  通过系统广播重建；Explorer 重启（`TaskbarCreated`）会重新注册两个图标。
- Windows 11 把每个托盘图标的“是否直接显示在任务栏”保存在
  `HKCU\Control Panel\NotifyIconSettings\<id>` 的 `IsPromoted` DWORD。
  首次创建手机图标后，后台线程只对自己的条目（匹配本 exe 路径且
  `UID=2`，且尚无 `IsPromoted`）写入 `IsPromoted=1`，让手机图标直接出现
  在任务栏而不是 `^` 溢出面板；用户已有的隐藏选择不会被覆盖。
- 旧 `qml/wheel/PhoneTaskbarWidget.qml` 顶层固定坐标覆盖层已删除，
  `App.qml` 不再创建 `phoneTaskbarWidget`；其配置项也随之失效。

### 3. 集成 QuickWheel

默认快捷键：**按住 CapsLock 约 280ms → 滑动鼠标选向 → 松开触发**；
短按 CapsLock 通过低层钩子重放为正常大小写切换；左键换页；右键或 Esc
取消。原有 `Ctrl+Alt+Space` 命令面板完全保留，两者是独立入口。

- 原生钩子：`src/win/wheel_hooks.rs`（低层键盘/鼠标钩子、按住在阈值
  后捕获鼠标并隐藏光标、释放恢复；仅捕获 CapsLock）。钩子把事件发送
  给 `AppController` 的 `wheel*` 信号，不需要主窗口存在。
- QML 会话：`qml/wheel/WheelSession.qml` 组装启用页面、累积相对鼠标
  位移并打开选中的模块。物理像素位移会除以窗口 DPR，与逻辑半径/死区
  比较，保持高 DPI 下手感一致。
- 轮盘界面：`qml/wheel/QuickWheelWindow.qml` + `WheelDisc.qml`，主题
  完全使用 NectarLink 的 `Theme`/`Icons` 令牌与组件；支持弹簧/光晕/
  一次性波纹；`WheelCore.js` 是 QuickWheel 交互数学的 JS 移植。
- 页面（默认顺序）：`phone` 手机功能（通知、消息、通话、应用）→
  `taskbar` 任务栏应用 → `shortcuts` 系统快捷方式（最多 24 项，内置
  8 项默认值）。设置页“快捷轮盘”可开关、排序内置页面并调整长按阈值、
  死区、半径、模式和默认高亮手机模块；写入应用数据目录的
  `wheel-settings.json`，快捷方式列表写入 `wheel-shortcuts.json`。
- 内置页面目录第一版只含 `phone` / `taskbar` / `shortcuts`，不会按 id
  加载任意第三方 QML。`phone` 页面锁定为首个启用页面。
- 任务栏应用：`src/win/taskbar_apps.rs` 使用 Windows UI Automation
  读取主任务栏按钮（`Appid:`），切换已有窗口或通过 Shell 启动；
  `TaskbarModel.js` 负责解析、名称清洗与页面模型。
- 系统快捷方式：`ShortcutStore.js` 移植默认项、校验、裁剪、排序限制
  与启动桥接；`launchWheelShortcut` 负责 Shell 启动。
- 桌面端原生入口：`AppController.refreshTaskbarApps/taskbarApps/
  activateTaskbarApp/launchWheelShortcut/wheelSettings/setWheelSettings/
  wheelShortcuts/setWheelShortcuts/setWheelHoldMs`。任务栏快照和启动
  目前是同步调用（切换窗口最多等约 300ms 前台），后续应移到工作线程。

### 4. 无根手机功能弹窗

`qml/wheel/popups/` 中 `WheelPopupController` 是唯一生命周期入口。
选中手机模块后打开独立 `Qt.Tool + Frameless + StaysOnTop` 顶层窗；
不需要或不唤醒主窗口，不占任务栏；Esc、失焦、关闭按钮、窗口关闭都会
销毁弹窗，同一时间只有一个。内容复用现有 `NotificationItem`、
`CallCard`、`Avatar`、`Segmented`、`LockChip` 等组件及 bridge 模型：

- 通知：私有 `NotificationModel`，不改全局 `NotificationList` 筛选；
- 消息：复用 `Messages` 单例，关闭时恢复进入前 device/thread；不调用
  `setOnScreen`；
- 通话：复用 `PhoneCall`；关闭时恢复之前的 `PhoneCall.device`；
- 应用：复用 `Mirror.apps*` 与 `Mirror.startApp`，已有窗口标记可见。

注意 Messages/Calls/Mirror.appsDevice 是单例模型，弹窗打开期间主窗口
对应页会看到同一会话/设备；弹窗不会切换主窗口页面，也不会改已打开的
手机应用窗口。

## 本次已做验证（结果与边界）

环境：Windows 10.0.26200 主机，无 Qt/CMake/MSVC 完整桌面构建链；
工作区 `.tools` 中安装了 Node 22.14.0、Rust 1.100.1、PySide6
6.12.1（仅作 QML 编译器/运行时验证）。

已通过：

- **纯逻辑 Node 测试**（87 项，全部通过）：
  - `desktop/app/tests/wheel-core.test.cjs`：28 项，覆盖 QuickWheel
    WheelMath/WheelMotion/WheelPageCycle/JoystickVector/Shortcut 目录等；
  - `desktop/app/tests/taskbar-shortcuts.test.cjs`：51 项，覆盖任务栏名
    解析、页面契约、快捷方式默认/上限/校验/增删排序/持久化适配/启动；
  - `desktop/app/tests/wheel-settings.test.cjs`：8 项，覆盖页面目录归一化、
    禁用/排序/锁定手机页、数值夹取和序列化。
  运行：
  `node --test desktop/app/tests/wheel-core.test.cjs desktop/app/tests/taskbar-shortcuts.test.cjs desktop/app/tests/wheel-settings.test.cjs`
- **QML 语法检查**（qmllint 6.12.1，带 PySide6 QtQuick 导入）：
  新增/修改的 `App.qml`、`QuitFlow.qml`、全部 `qml/wheel/` QML 未报语法
  或解析错误。`SettingsPage.qml` 仅报上游原本就存在的重复 id 警告（基准
  v0.1.7 同样报），未引入新错。
- **隔离组件烟雾测试**：用 PySide6 6.12.1（offscreen QtQuick）只加载
  `QuickWheelWindow` + `WheelDisc` 及其 QML 依赖（用最小 stub 替换
  Theme 依赖的 Preferences/AppController；不加载 Rust 桥）。已观察到：
  窗口对象创建；`showWheel` 后选择为 -1；四向指针给出正确扇区；左键
  分页 `phone→taskbar→shortcuts→phone`；`activateCurrent` 发出
  `itemActivated("phone","messages")` 并隐藏；`cancel` 隐藏；空选择
  activate 返回 false。未验证实际视觉、颜色、字体/动画观感。
- **static checks**：`python scripts/check-qml-files.py` 通过（176 个
   QML 全部登记）；`python scripts/check-qml-mirroring.py` 退出 0；
  `rustfmt` 成功解析 `app.rs`、`wheel_hooks.rs` 等改动文件。
- **Rust 类型检查只完成了一部分**：`taskbar_apps_parse.rs` 由
  `rustc --emit=metadata` 通过；`taskbar_apps.rs` 用按 windows 0.101
  调用形状制作的本地 stub 做过 `--emit=metadata` 检查（由子代理执行）。
  对真实 `windows` crate 的独立 `cargo check` 在本机因缺少 MSVC
  `link.exe`（编译 proc-macro 构建脚本时即失败）未完成；整个 desktop
  crate 也因缺 Qt/CMake/MSVC 未构建。`wheel_hooks.rs` 和 `app.rs` 的
  新增集成代码只做了解析/格式检查，**未过 Rust 类型检查**。

**未做/未验证**（不能当作已完成）：

- 未运行完整 `cargo build -p nectarlink-desktop`：本机缺 Qt 6.12
  msvc2022_64、MSVC Build Tools、CMake/驱动等，无法生成真实可执行文件；
  因而没有新的安装包、没有启动真实 fork、没有真机重测。
- 未在真实 Windows 输入栈验证 CapsLock 钩子（管理员前台窗口下低层钩子
  不捕获、输入法冲突、多显示器 DPI、热键重入、休眠恢复等）；未验证
  `taskbar_apps.rs` 的真实 UI Automation 树、前台切换、Shell 启动。
- 未验证新的任务栏挂件的真实位置/覆盖层级/DPI/多屏/悬停提示；当前
  `edgeOffset`、`taskbarGap` 是估算值，需按目标任务栏调。
- 未验证无根弹窗在实际 Windows 上的焦点、失焦关闭、阴影、qrc 加载、
  单例恢复、消息/应用数据；`WheelSession`/`App.qml` 的 QRC 运行时
  绑定也未跑过。

## 本轮明确未收敛的设置/功能（建议下一轮）

- 触发键只接通 CapsLock（设置面板只列 CapsLock；QuickWheel 其他按键
  尚未接钩子）；长按阈值可调且立即生效（80–2000ms）。
- “跟随鼠标”模式在 `QuickWheelWindow` 中已实现，但 `WheelSession`
  当前固定 `wheelMode = "screen"`（屏幕居中）；原生捕获起点在释放前
  会停在原位，尚未把光标逻辑坐标传给 QML。设置中的 mode 值可保存但
  本轮不生效。
- 系统快捷方式编辑器 UI（增/改/删/上下移的完整表单）尚未加入设置页；
  数据层已有增删排序/校验/存储/启动函数和默认 8 项，快捷方式页可显示
  与启动它们。任务栏应用页不提取真实 Shell 图标，壳使用回退字形。
- 应用切换保留标题/路径/exe 名匹配，未移植 QuickWheel 的 AUMID 和
  ProductName/FileDescription 打分；Windows 10 任务栏 UIA 形状未验证。
- 页面目录只含内置三页，没有“新增页面”的二级模块目录或第三方 QML。
- 轻量模式没有在真实构建上做内存/CPU 对照测量；未验证打开手机应用
  窗口时关闭主窗口后的实际占用。

## 构建与复验入口（完整工具链就绪后）

按 `docs/technical/building-and-testing.md` 安装 Qt 6.12
(`msvc2022_64`)、VS Build Tools、Rust 工具链后：

```powershell
$env:QMAKE = "C:\Qt\6.12.0\msvc2022_64\bin\qmake.exe"
$env:PATH = "C:\Qt\6.12.0\msvc2022_64\bin;$env:PATH"
cargo build -p nectarlink-desktop
cargo test -p nectarlink-desktop
python scripts/check-qml-files.py
python scripts/check-qml-mirroring.py
node --test desktop/app/tests/wheel-core.test.cjs desktop/app/tests/taskbar-shortcuts.test.cjs desktop/app/tests/wheel-settings.test.cjs
```

实机验收至少应覆盖：CapsLock 短按/长按、左键翻页、右键/Esc 取消、鼠标
隐藏恢复；手机功能弹窗无根打开（主窗口处于轻量模式）；任务栏应用切换/启动；
系统快捷方式启动；关闭主窗口后已打开手机应用窗口保持播放；任务栏手机挂件
在各 DPI/多屏/全屏下的位置与悬停。

## 2026-12-25 实测修复补充（MinGW debug 实测版）

- 已用 `F:\hbtools` 的 Qt 6.12 MinGW + Rust GNU 工具链成功构建并启动
  `nectarlink-desktop.exe`；用户实测反馈轮盘、弹窗等新增功能基本正常。
  GNU 兼容改动（vcam/DirectShow、`desktop/app/build.rs` 的 Qt6Quick
  链接参数、`taskbar_apps.rs`/`wheel_hooks.rs`）已同步回仓库；cxx-qt
  的 `std::call_once` 初始化补丁目前只改在本机 cargo registry。
- 中文界面原因：`desktop-settings.json` 的 `language` 已设为 `zh_CN`，
  但 debug 版 exe 旁没有 `nectarlink_zh_CN.qm`，所以界面回退英文。
  现用 `lrelease` 编译 `nectarlink_zh_CN.ts` 并放到 exe 旁；同时为
  新增的 9 个 QML 上下文（`PhoneTaskbarWidget`、`Wheel*Popup`、
  `WheelPopupWindow`、`TaskbarPage`、`WheelSettingsPanel`）补充了
  144 条中文翻译。主界面已用截图确认显示中文。
- 任务栏手机图标原因一：`App.qml` 初始写成
  `showWhenDisconnected=false`，且 `taskbarRole()` 函数读取
  `DeviceList.revision` 不构成可靠的通知依赖，导致挂件拿不到
  在线/电量状态，常常不创建可见窗口。现在始终显示挂件（断连为
  灰色），并把每个状态改为在绑定中直接读取 `DeviceList.revision`
  和 `roleAt()`。后台验证：挂件窗口 `visible=True`、`TOPMOST`，
  手机在线时有电量填充，标题/提示走中文翻译。
- 任务栏手机图标原因二：任务栏自动隐藏、滑出时会把自己的窗口抬到
  最前，盖住独立的 topmost 工具窗。新增
  `src/win/taskbar_widget.rs` 后台线程，每 200ms 只对自身进程内的小型
  `QWindowTool*` 窗口调用
  `SetWindowPos(HWND_TOPMOST, SWP_NOACTIVATE | SWP_NOMOVE | SWP_NOSIZE
  | SWP_NOOWNERZORDER)`；不抢焦点、不移动鼠标、不模拟输入。该线程已
  随新构建运行；因用户当时在游戏，未移动鼠标去主动唤出任务栏，所以
  “任务栏滑出时盖在其上”这一点仍需要用户空闲时目视确认（此前用
  外部循环重设 topmost 已确认可把图标显示在滑出的任务栏之上）。
- 已知限制：挂件目前不会跟随任务栏自动隐藏/全屏状态，任务栏隐藏时
  它仍会浮在屏幕右下角（可能盖在游戏上）；自动隐藏、全屏/游戏时隐藏
  需要下一轮补。
- 2026-12-26 追加：实测“手机已连接但点图标提示离线”的根因是
  `DeviceList.revision` 只在行插入/删除/身份变化时递增，连接/电量
  变化只发 `dataChanged`。`App.qml` 现增加 `taskbarPhoneRevision`
  属性并通过 `Connections` 监听 `DeviceList.dataChanged`，各
  `taskbarPhone*` 绑定读取它。新构建启动时手机尚未连接、约 4 秒后连上
  LAN，图标自动出现电量填充；此时任务栏可见，图标显示在其上方，
  UI Automation 能读到设备名 `REDMI K80 Ultra`。提示文案使用同一组
  `connected`/电量/`path` 属性，但本次未再用鼠标悬停截图逐字核对，
  需要用户点击确认。

## 2026-12-26 阶段一～三：原生托盘手机面板、设置合并与轮盘/弹窗补全

### 手机面板（阶段一，已做真实运行验证的版本）

- **只保留一个原生通知区图标**：使用 NectarLink 已有的 Windows 托盘图标，
  不再创建固定坐标的 `PhoneTaskbarWidget` 覆盖层（`App.qml` 不再调用
  `syncPhoneTaskbarWidget()`，`app.rs` 不再启动 `taskbar_widget` 置顶线程）。
  左键默认动作改为新的 `TrayClickAction::PhonePanel`（设置 key
  `phone_panel`）；双击仍默认打开主窗口。托盘右键菜单新增“打开手机面板”
  和“设置”，保留原有菜单项。已有 `desktop-settings.json` 若还是旧的
  `trayLeftClick: "open"`，本次已手动改成 `phone_panel`。
- 新增 `qml/PhonePanelWindow.qml`：贴近托盘图标弹出的无边框工具窗，
  默认模块为“手机状态”（名称、Android 版本、在线/离线、Wi‑Fi/USB 等
  路径、电量圆环、充电状态）和“通知”（内嵌 `WheelNotificationsPopup`
  的私有 NotificationModel 列表），底部固定有“进入主界面”按钮。
- 面板可点击“编辑”进入模块化模式：对模块上移/下移/隐藏，并从隐藏列表
  添加“快捷入口”（通知页/消息/通话）。模块顺序读写
  `AppController.phonePanelSettings()/setPhonePanelSettings()`，
  保存在数据目录 `phone-panel.json`；不再使用 QtCore/Qt.labs Settings。
- 阶段一在副本数据 + 本机真实数据上都验证过：托盘左键通过窗口消息触发、
  面板打开、在手机在线时显示实际电量/通知流、编辑模式可添加快捷入口、
  “进入主界面”会关闭面板并打开主窗口。最终整合版还待重新构建后复测
  `phone-panel.json` 持久化。

### 设置与 QuickWheel（阶段二）

- `SettingsPage.qml`：移除独立 `wheel` 分类和独立设置节；`WheelSettingsPanel`
  完整并入 `shortcuts`（“快捷方式和规则”），放在全局快捷键与自动化规则
  之后；旧 `page.category("wheel")` 等引用已移除。分类副标题改为
  “快捷键、自动化规则与快捷轮盘”。
- 触发键配置：`WheelSettingsPanel` 开放 CapsLock / 右 Alt / F8 / F9 / F10 /
  鼠标中键；原生 `wheel_hooks.rs` 实现对应低级键盘/鼠标钩子，长按阈值后
  才拦截，短按 SendInput 原样重放；`AppController.setWheelTriggerKey`/
  `setWheelFollowCursor` 与 `setWheelSettings` 即时下发配置。
- 跟随鼠标：`WheelEvent::Triggered(x, y)` 现在携带物理屏幕坐标；
  `WheelSession.trigger(x,y)` 按 `mode` 设 cursor/screen，`QuickWheelWindow`
  在光标锚点或屏幕中心显示并夹紧到所在屏幕。`onWheelTriggered(x,y)` 已衔接。
- 系统快捷方式：新增 `qml/wheel/WheelShortcutManager.qml`，在快捷轮盘设置里
  展开管理：添加/编辑（名称、目标、参数）/删除/上移下移，上限 24、重复校验、
  FileDialog 选择 `.exe/.lnk/.bat/.cmd` 并自动填名称。工作目录字段数据模型
  没有，暂不支持；`.lnk` 用 Shell 直接启动。
- 任务栏应用页：`taskbar_apps.rs` 新增 `icon_url`（serde `iconUrl`），用
  `SHGetFileInfoW` + `win::image::encode_hicon_png` 生成 `data:image/png;base64`
  URL，按 exe 路径缓存（>128 清空），path 型 Appid 与运行中的打包应用
  （AUMID → 进程 exe）可出真实图标；匹配新增 AUMID +140、ProductName +65、
  FileDescription +30。未运行的固定商店应用仍回退字形；GUID 前缀路径未展开。
- 未完成（下一轮）：更多内置模块注册表/额外页面；引用工作目录；更新快捷方式
  页的历史测试期望（新增 `WheelShortcutManager.qml` 已注册）；
  SettingsPage 的触发键/模式是否即时生效需以新构建手测。

### 手机弹窗（阶段三）

- `WheelNotificationsPopup.qml`：Timer 改用根 Item 的 `windowShown` 属性
  （`Window.window` 只在 Item 派生类型作用域读），修掉 QML Timer 警告。
- `WheelCallsPopup.qml`：号码栏旁增加拨号盘开关，展开 3×4 数字键盘
  （1-9、*、0、#）、退格按钮；输入进现有号码框，保留原有 Call 按钮。
  三个新按钮文案（Show dial pad / Hide dial pad / Delete last digit）已加中文
  翻译并重新编译 qm。
- 未完成：通知弹窗历史记录/查看全部与设置引导按钮；消息、应用弹窗本轮
  未新增块（现有 Messages/Apps 已具备返回列表、发送状态、真实图标等基础）；
  同类弹窗跨模块状态隔离未重构（仍在 WheelPopupController 单实例层面）。

### 尚未进行

- 阶段四：MSVC 工具链安装到 D 盘、release 构建、安装包、轻量模式 release
  测量/优化。官方 MSVC 安装需要 UAC 批准（用户已同意安装，优先 D 盘）。
- 整合版构建与最终手测：最终整合构建（2026-12-26 15:21，MinGW debug）启动
  无 QML 报错；托盘左键打开手机面板，在线状态/通知正常；编辑面板添加
  “快捷入口”后写入 `phone-panel.json`，重启应用后仍加载。设置中“快捷方式
  和规则”显示 6 个触发键、轮盘模式（屏幕居中/跟随鼠标）、长按阈值与
  “管理系统快捷方式”，不再有独立快捷轮盘入口。最终构建中触发键切换、
  跟随鼠标实际选向、快捷方式增删、任务栏真实图标与通知弹窗拨号盘仍未
  逐项手测，需要用户空闲时确认。

## 2026-12-26 阶段四：MSVC Release 与本地安装包

- 官方 MSVC 工具链：`D:\VSBuildTools`（VS Build Tools 2022 17.14.47，
  VCTools 工作负载 + Windows SDK，安装退出码 0）；Qt 6.12.0 `msvc2022_64`
  从清华镜像下载并解压到 `D:\hbtools\qt\6.12.0\msvc2022_64`；NSIS 3.13
  解压到 `D:\hbtools\nsis`。Rust 使用已安装的
  `stable-x86_64-pc-windows-msvc`（通过 `RUSTUP_TOOLCHAIN` 覆盖仓库固定的
  1.100.0，避免额外下载）。
- MSVC release 首次试构建发现 MinGW 兼容补丁在 MSVC 下缺少
  `<algorithm>` 且 `std::min/max` 被 Windows 的 min/max 宏展开；已给
  `amfilter.cpp`/`mtype.cpp`/`refclock.cpp` 加 include 并把非模板调用写为
  `(std::min)(...)` / `(std::max)(...)`。修复后 `cargo build --release
  --locked -p nectarlink-desktop` 与 `scripts/package.ps1` 均退出 0。
- 发布产物（代码提交 `aa2324d`）：
  - `target/package/Nectarlink-0.1.7-x64-setup.exe`（37.8 MB，NSIS，未签名）
  - `target/package/Nectarlink/`（156.9 MB，windeployqt + Qt 运行时 +
    VC runtime + 多语言 qm + vcam/credprov/shellmenu/thumbprov/agent）
  - 工作区稳定副本：`dist/Nectarlink-0.1.7-x64-setup.exe`、
    `fork-release/Nectarlink/`、`fork-release/RELEASE-NOTES.md`、
    `启动-fork-release版.cmd`。
- Release 冒烟（stable portable 副本，`--minimized`，手机在线）：启动成功、
  `qml.log` 无新错误；从托盘左键打开的手机面板包含真实通知和
  “通知历史（最近 24 小时）”入口，快捷入口模块可从 `phone-panel.json`
  恢复。轻量模式内存：启动后先约 WS 540–646 MB / Private 96–98 MB，托盘
  trim 稳定后 WS 约 17–34 MB、Private 约 108–110 MB；20 秒空闲 CPU 增量
  0.91 s（单核秒）。旧 debug 进程 Private 约 624 MB；release 私有内存约为
  其 1/5.7。WorkingSet 含共享 Qt/GPU 页，读数会随 trim 变化。
- 安装包由官方 `scripts/package.ps1` 生成，但尚未在本机实际双击/静默安装
  （避免覆盖现有旧版 NectarLink 安装与系统注册），便携 staging 已实际启动
  验证。未配置独立 fork 更新源；已在当前用户 `desktop-settings.json` 关闭
  `autoUpdate` / `installUpdates`，避免上游更新覆盖 fork。
- 本轮补充功能：新增内置轮盘页“手机快捷开关”和“常用操作”（默认关闭，
  在设置中启用/排序）；通知弹窗新增 24 小时历史视图（搜索/清空/返回）；
  应用弹窗展示“已固定/最近使用/全部应用”，并在销毁时恢复
  `Mirror.appsDevice`；消息发送中状态使用 Spinner；新增翻译已编译。
  未完成：快捷开关的 capability 门控、应用弹窗内 Pin/Unpin、通知历史
   设置引导、跨窗口完全隔离。Node 测试 88/88 通过。

## 2026-12-26 用户实测反馈修复

### 1. 任务栏轮盘里未运行的应用无法启动

`qml.log` 在 09:36–09:40（UTC）记录了失败原因：
`启动路径不存在：{6D809377-6AF0-444B-8957-A3773F02200E}\Tencent\Weixin\Weixin.exe`
以及同前缀的网易云音乐。Explorer 给部分固定应用的 Appid 是
`{KNOWNFOLDERID}\相对路径`，旧代码只展开 `%VAR%`，所以 `Path::is_file()`
失败；应用已运行时却可以按进程路径/AUMID 找到窗口并切换，这解释了用户
观察到的“先手动启动后才好使”。

修复：`desktop/app/src/win/taskbar_apps.rs` 的 `expand_environment()` 现在
会识别开头的 `{GUID}`，用 `SHGetKnownFolderPath` 解析（ProgramFiles64 等
任意已知文件夹），再拼接相对路径。启动、图标查找和窗口匹配共用该函数。
本机已确认展开后的两个 exe 实际存在（`C:\Program Files\Tencent\Weixin\Weixin.exe`、
`C:\Program Files\NetEase\CloudMusic\cloudmusic.exe`）；需要在更新后的构建里
由用户实测选择未运行的应用直接启动。

### 2. 任务管理器等窗口在前台时轮盘呼不出

这是 Windows 的 UIPI（用户界面特权隔离）限制：任务管理器等以更高完整性
级别（High IL）运行，而普通启动的 NectarLink 是 Medium IL；低级别键鼠
钩子/Raw Input 在 High-IL 窗口拥有前台输入时收不到按键，这不是快捷键
映射或窗口层级 bug。没有管理员权限就无法绕过这层系统边界（参考：
<https://github.com/haxllo/nex/issues/10>、
<https://github.com/0xfullex/selection-hook/issues/15>）。

可执行方案：新增 `启动-fork-release-管理员.cmd`，先向现有实例发送
`--quit` 等待退出，再用 `Start-Process -Verb RunAs` 以管理员身份启动
便携 release（最小化到托盘，会弹一次 UAC）。普通启动保持不变；需要
在任务管理器/管理员程序前使用轮盘时再用管理员启动器。如果以管理员
运行后仍偶发失败，需要再检查 Task Manager 的“始终置顶”或覆盖层 Z 序。

### 3. 打开“手机快捷开关”时“系统快捷方式”也一起打开

用隔离数据目录 + UI Automation 已复现：把“手机快捷开关”开成 On，
随后 `wheel-settings.json` 变成 `shortcuts=true, toggles=false`（默认值），
其他开关也会误改。调试日志进一步显示 `WheelSettingsPanel` 计算出的
`next` 数组是正确的（`shortcuts:false, toggles:true`），宿主
`applyWheelPages` 收到的也是正确的 —— 问题出在
`WheelSettingsStore.normalizePages`：它用 `Array.isArray(input)` 判断页面
列表，而 QML 跨 `var` 信号传递数组后会变成 QVariantList（array-like 对象，
`Array.isArray` 返回 false），于是被当成空列表，`withPages` 回落为默认页面
（默认正好开启 phone/taskbar/shortcuts、关闭 toggles/actions）。旧实现里的
额外 `pageToggled(id,on)` 处理器再在默认页基础上改回被点的页，因此旧版
看起来像“两个页一起开”。

修复：`normalizePages` 现在接受真实 JS Array 和带 `length` 的 array-like
QML 序列；同时页面开关/排序统一走唯一的 `pagesEdited(next)` 全量数组（删除
重复的 `pageToggled`/`pageMoved` 发射与宿主处理器），避免两次更新。
新增 Node 回归测试覆盖 QML-style array-like 输入；Node 测试 88/88 通过。
更新构建（2026-12-26 19:03 编译）后用 UI Automation 在隔离数据目录
（`QT_SCALE_FACTOR=0.55` 使开关可见）回归：
`手机快捷开关 ON -> shortcuts=false, toggles=true`；
`系统快捷方式 ON -> shortcuts=true, toggles=true`；
`系统快捷方式 OFF -> shortcuts=false, toggles=true`；
`常用操作 ON -> actions=true, toggles=true`；
`手机快捷开关 OFF -> toggles=false, actions=true`，已不再联动。
新构建的便携 release 已于 19:05 替换并后台启动（PID 5452），手机连接正常，
`qml.log` 无新 [1] 级错误。

### 4. “默认手机模块”选项是做什么的

它只决定轮盘第一次打开（第一页为“手机功能”时）**预先高亮哪一个扇区**：
通知、消息、通话或应用。`QuickWheelWindow.showWheel()` 用
`defaultHighlightIndex()` 选中对应 `id`，不会自动弹出任何窗口；用户松开
触发键时，`WheelSession.release()` 才会激活当前高亮的项。把它设为“通知”
时，呼出后不移动光标直接松开就会打开通知；设为“应用”时同样操作会打开
应用弹窗。它适合把最常用的手机模块变成“呼出→松手”的一步直达项，若想
每次从通知开始就选“通知”。

## 2026-12-26 用户补充验收（20:43 release）

### 管理员模式开关

“快捷方式和规则”里的轮盘设置现在有“管理员模式”行：显示当前是否以管理员
身份运行（`AppController.isRunningAsAdmin()` → `win/elevated::is_elevated`），
未提权时是一个 Toggle；打开后调用 `AppController.restartAsAdmin()` →
`win/elevated::start`（`runas` UAC），并传入
`--wait-for-pid <旧PID> --minimized --data-dir <当前数据目录>`。新实例在
拿单实例锁之前等旧 PID 退出（`win/elevated::process_exists`）；UAC 被取消时
`restartAsAdmin()` 返回 false、旧实例继续运行并让开关回退；已提权时开关
显示 On 且禁用。安装后的最终构建中用 UI Automation 确认该复选框存在、
名称“管理员模式”、状态 Off、可用；**UAC 确认/取消流程需要用户手动点一次
UAC 验收**（自动测试未点击 UAC）。

### 原生第二托盘图标与 Windows 11 直接显示

`win/tray.rs` 现在注册第二个 `Shell_NotifyIcon`（UID 2）：手机轮廓 + 电量条
（在线绿、≤20% 红、充电蓝/闪电、离线灰），DPI 取任务栏 `SM_CXSMICON`，
主题/高对比度、`TaskbarCreated` 自动重建；左键直接 `PhonePanel`，右键同一
托盘菜单。`App.qml` 在设备状态变化时调用 `setPhoneTrayStatus`。

Windows 11 的显示位置由 `HKCU\Control Panel\NotifyIconSettings` 自己的条目
（匹配本 exe 的 `ExecutablePath` + `UID=2`，安装版路径是 `{KNOWNFOLDERID}`，
匹配前用 `expand_known_folder_prefix` 展开）的 `IsPromoted` DWORD 决定。
程序在后台线程首次发现自己的手机图标条目时写入 `IsPromoted=1` 和私有标记
`ForkPhonePromoted=1`；之后用户手动隐藏写出的 `IsPromoted=0` 因标记已存在
而不会被覆盖。最终安装版实测：清空 `IsPromoted`/标记后启动，12 秒内自动
变成 `IsPromoted=1`、`ForkPhonePromoted=1`；`Shell_NotifyIconGetRect`
返回 UID2 `(2254,1380)-(2294,1440)`（紧邻 UID1 主图标），任务栏截图可见
手机轮廓绿色电量图标；向 UID2 发送左键回调实测打开手机面板。

旧 `PhoneTaskbarWidget.qml` 顶层覆盖层已删除并移出 `build.rs`（QML 列表
177 个）；App.qml 不再创建该覆盖层。

### 任务栏应用图标（AUMID/UWP）

`taskbar_apps_icon.rs` 新增 `icon_data_url_for_aumid`：通过
`shell:AppsFolder\<AUMID>` → `SHCreateItemFromParsingName` →
`IShellItemImageFactory::GetImage(SIZE 32×32, SIIGBF_ICONONLY|SIIGBF_RESIZETOFIT)`
→ `GetDIBits`（32bpp BGRA，straight alpha）→ `image::encode_png` → data URL；
缓存键 `aumid:<lower>`。`fill_icons` 对 path-style 仍用 GUID/环境变量展开后的
exe 图标；对 AUMID 优先走 Shell 命名空间（未运行的 UWP/打包应用也能取到），
失败再回退运行中进程 exe。子代理用本机 PowerShell/C# COM 对 24 个打包 AUMID
走同一调用链，24/24 得到 32×32 图标；cargo check 与新构建通过。
**轮盘里的实际渲染效果仍需用户手测确认**（自动化无法在不发送键鼠输入的情况下
打开选向轮盘）。

### fork 更新方案与旧入口

- `updater.rs` 增加 `FORK_MANUAL_UPDATE=true`：`start`/`check_soon`/`check_now`/
  `install`/`stage`/`run_service`/`run_elevated` 入口立即返回或报手动更新
  错误，`can_update()` 恒 false；`settings.rs` 默认 `auto_update=false`、
  `install_updates=false`（已有用户设置保留）。
- SettingsPage 的更新区只保留版本行中文说明与“What's new”；不再显示上游
  检查/通道/自动安装控件。CrashCard 的失效 `Update` 按钮已移除，文字改为
  手动安装包说明。Android 手机端 APK 下载仍使用上游 release feed，与自动
  更新无关（如要求彻底断网需另行处理）。
- `desktop/installer/nectarlink.nsi` 不再注册 `Nectarlink Update` 计划任务，
  安装时执行 `schtasks /Delete /TN "Nectarlink Update" /F`；实际安装后
  `Get-ScheduledTask` 确认该任务已不存在。
- `启动-fork实测版.cmd` 已改为直接启动 `fork-release\Nectarlink\nectarlink-desktop.exe`，
  不再指向旧 debug 构建。
- 未签名（没有正式代码签名证书），SHA-256 已记入 RELEASE-NOTES。

### 安装包实机验证

最终安装包已在本机按默认路径静默安装（`/S`，默认 `C:\Program Files\Nectarlink`，
用户已确认替换旧安装）：安装后 exe 大小 78,564,864 字节、版本 0.1.7、
`HKLM\Software\Nectarlink InstallDir=C:\Program Files\Nectarlink`，卸载项
`NectarLink 0.1.7` 正常；开始菜单快捷方式更新时间戳；安装目录 156.6 MB；
安装后以 `--minimized` 启动成功，手机 2 秒内连接，`qml.log` 无新 [1] 级错误，
WorkingSet ≈ 33.9 MB / Private ≈ 108.9 MB（trim 后）。便携 release 已同步
为同一构建（exe 哈希与 Program Files 中一致）。

## 2026-12-26 手机托盘图标重绘 + 轮盘任务栏图标兜底

### 手机托盘图标重绘

用户反馈旧版“圆角框 + 竖电池条”更像电池。`win/tray.rs` 的
`render_phone_icon` 重新设计为一眼可辨的手机：

- 更宽的圆角手机机身（0.50×0.88 比例）与独立电池条改为**整块屏幕式电量填充**；
  在线绿色、≤20% 红色、充电蓝色+闪电、离线灰色；
- 机身内顶部**听筒/扬声器开孔**、底部**主页指示条**；
- 右侧突出机身的**电源键**和**音量键**（两段硬件按键凸起）；
- 16–24px 仍保留这些硬件细节（4×4 超采样抗锯齿），DPI/主题/高对比度逻辑不变。

新构建（22:00 编译）已重新静默安装并用 `CopyFromScreen` 截取任务栏实图
`F:\hbfork\taskbar-new-phone-icon-v2.png`（放大图 `...-zoom.png`）：绿色屏幕
手机图标直接位于任务栏 `^` 与输入法指示器之间；右缘两段电源/音量键凸起
可见，顶部听筒与底部主页条可见。`IsPromoted=1`/`ForkPhonePromoted=1`
保持生效；模拟手机图标 UID2 左键回调实测仍能打开手机面板。

### 轮盘任务栏应用图标（快捷方式/系统 Appid 兜底）

用户截图仍有四方格默认图标。lead 用 UI Automation 枚举本机主任务栏真实
按钮（12 项）并诊断：仅靠 AppsFolder AUMID 无法解析经典 Win32 固定应用与
系统 Explorer；`taskbar_apps_icon.rs`/`taskbar_apps.rs` 已扩展为自动多级链：
1. `Microsoft.Windows.Explorer` 系统 Appid → `%SystemRoot%\explorer.exe` 图标；
2. path-style Appid（`%VAR%`、`{KNOWNFOLDERID}` 展开）→ exe 图标；
3. AUMID → `shell:AppsFolder\<AUMID>` 的 `IShellItemImageFactory` 图标；
4. 固定任务栏 / 用户与公共开始菜单 `.lnk` 索引：按 `System.AppUserModel.ID`
   匹配（`IShellItem2::GetString(PKEY_AppUserModel_ID)`），其次按名称 stem
   匹配；图标依次尝试 `.lnk` 自身 Shell 图标 → `IShellLinkW::GetIconLocation`
   + `ExtractIconExW` → 目标 exe 图标；每进程只扫描一次；
5. 运行进程 AUMID→exe 映射；6. `find_best_window` 匹配窗口的进程 exe。

子代理用同款算法在本机 12 个真实任务栏按钮上验证 **12/12 全部可解析**：
Explorer（explorer.exe 特殊项）、DeepSeek Harness（AppsFolder）、Edge
（固定栏 lnk AUMID）、微信（GUID 路径）、Minecraft（AppsFolder）、WPS
（AppsFolder）、Steam（开始菜单 lnk stem）、网易云（GUID 路径）、雷神加速器
（路径）、图吧工具箱（路径）、NectarLink（开始菜单 lnk stem）、微信运行窗
AutoGenerated Appid（AppsFolder）。理论兜底：既无 AppsFolder 项、又无快捷
方式且未运行的孤立 AUMID 仍只能回退字形（没有数据源可读）。新构建已打包
安装；**轮盘 UI 中的最终渲染仍需用户打开任务栏应用页确认**（自动测试不能
发送键鼠输入呼出轮盘）。
