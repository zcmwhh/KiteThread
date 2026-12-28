# 五轮：手机面板动画/切换、无根弹窗顶部拖动、横屏自动桌面时钟

## 1. PC 任务栏手机图标：弹出动画 + 再次点击收回

- `PhonePanelWindow.qml` 新增状态 `_closing/_shown` 与 `beginClose/_finishHide`：
  - 弹入：`present()` 后约 220ms OutCubic，surface opacity 0→1、scale 0.95→1、
    y +12→0；收回约 170ms InCubic，结束后才 `visible=false`。
  - 原 `onActiveChanged` 立即 `dismiss()` 会抢在再次点击任务栏图标之前把面板隐藏，
    随后 `toggle()` 看到 visible=false 又重开。现改为失焦后 **210ms** 才自动隐藏；
    `toggle()` 在 visible 时取消计时并带收回动画关闭；关闭中 `_closing=true` 时
    再次 toggle 被忽略，不会反向重开。`present()` 会取消关闭/计时；`requestMain/
    requestPage/dismiss/ESC/关闭按钮` 均走 `beginClose()`。
  - 不改 `App.qml`（`onPhonePanelRequested → phonePanel.toggle()` 已正确）。
- **实测（PC 新 exe，PID 23456）**：枚举到托盘窗口 `Nectarlink.TrayWindow`，向其
  `WM_APP+1` 发送手机图标 `NIN_SELECT` 回调：
  - 第一次后窗口列表出现 `NectarLink 手机面板`；
  - 第二次后 80ms 面板仍作为关闭动画窗口存在，430ms 后只剩 `NectarLink`（收回）；
  - 竞态：面板显示时先 `SetForegroundWindow(主窗口)` 触发失焦，25ms 内再发手机
    图标回调，500ms 后只剩主窗口（是收回，不是重新弹出）。
  动画的窗口时长与开关状态通过窗口可见性验证；未录屏逐帧看观感。

## 2. 快捷轮盘无根弹窗：长按顶部拖动

- `WheelPopupWindow.qml`（通知/消息/通话/应用/照片共用）header 内新增底层
  `MouseArea headerDragArea` + 350ms 长按 Timer：长按后 `dragging=true` 并用
  `mapToGlobal` 绝对光标坐标更新 `win.x/win.y`，避免移动导致的局部坐标抖动。
  短按不拖；关闭按钮/标题等后声明的高 z 子元素仍优先；`closeOnFocusLoss`/
  `dismiss`/`present` 生命周期未改。
- **实测**：轮盘打开通知弹窗，原窗口 rect `1302,317,580,805`；在 header 空白处
  按下 450ms 后拖动 +90,+55 → rect `1392,372,580,805`（dx=90,dy=55）。五个模块
  共用此窗口文件。短按未单独测量（350ms 阈值静态检查）；关闭按钮既有路径保留。
- qmllint 6.12.0：两个文件新增 0 条错误（PhonePanel 新增的 5 条 missing-property
  仅为既有 `Theme.*` 未解析同类）。离屏状态机测试 ALL PASS。

## 3. Android：主窗口横屏自动进入桌面时钟 + 主动退出抑制

- 新增 `ui/LandscapeDeskAuto.kt`：
  - `shouldAutoEnterLandscapeDesk(routeIsMain,isLandscape,dismissedInLandscape,targetPcExists)`
  - `landscapeDeskDismissedAfter(current,isLandscape,userExit)`：离开横屏清抑制；
    横屏中仅主动退出置 true 并保持。
- `MainActivity.kt`：`isLandscape = LocalConfiguration...ORIENTATION_LANDSCAPE`，
  `landscapeDeskDismissed` 用 rememberSaveable；`LaunchedEffect(isLandscape)` 在
  非横屏清抑制；`LaunchedEffect(currentRoute,isLandscape,landscapeDeskDismissed,autoDeskPcId)`
  在 `currentRoute is ScreenRoute.Main`、横屏、未抑制且有目标 PC 时设置
  `deskPcId = autoDeskPcId`（第一台在线非 Android PC，否则第一台非 Android PC）。
  `ScreenRoute.Desk` 的 `BackHandler` 和 `DeskScreen.onBack`（Exit 托盘/返回）
  都改走 `closeDeskByUser`：横屏时置抑制并 `deskPcId=null`；其他路由/手动桌面/
  平板模式不触发自动逻辑。
- 单测 `LandscapeDeskAutoTest`：主窗口+横屏+未抑制+有 PC→进入；非 Main/竖屏/无
  PC/已抑制→不进入；主动退出后横屏保持抑制；转竖屏清抑制；竖屏退出不影响下次
  横屏。**5 tests passed**（`testGithubDebugUnitTest` 该测试类）。
- **K80 实测（最终 APK CDD3…5226）**：
  1. 横屏启动/进入主界面 → 自动打开桌面时钟（UIA 出现日期、电量、Now playing
     歌词界面）；
  2. 返回键退出桌面时钟 → 回到“首页”，等待 2 秒仍为首页（横屏抑制生效）；
  3. `wm user-rotation lock 0` 转竖屏（首页）→ lock 1 再转横屏 → 自动再次进入
     桌面时钟（UIA 出现“不思議/星野源”歌词与翻译）→ 转回竖屏/返回首页后解除
     rotation lock。
  - Exit 托盘与返回键共用 `onBack` 路径，实测用的是返回键/系统返回；Exit 托盘
    没单独点击（代码同一 lambda）。

## 4. 产物与验证边界

- PC release：`package.cmd` PACKAGE_EXIT=0；exe **78,858,752 字节**，SHA-256
  `76C1A5E0D9630D967C558A87055F2684C5787A658EA9EB64F266A2DA300F1EF6`
  （已安装 `C:\Program Files\Nectarlink`、便携 `fork-release/Nectarlink` 同步）；
  安装包 **39,609,574 字节**，SHA-256
  `5DD25385B374ABEBB7FEF91B1347551109BCA8E8493E0AA2F23DC471F7D37631`
  （`dist/Nectarlink-0.1.7-x64-setup.exe`）。
- Android debug APK：**61,377,078 字节**，SHA-256
  `CDD350E1827D0A67DD165909D82BE3E16BA74B1E7BF6132C22E5947419455226`
  （`fork-release/android/Nectarlink-0.1.7-debug-arm64.apk`），
  已无线 ADB 覆盖安装到 K80（`app.nectarlink.debug`，Success/versionName 0.1.7，
  保留配对与设置）。
- 真机/PC 验证边界：手机面板只验证了窗口显隐与竞态时序，未录屏逐帧动画；弹窗拖动
  实测长按生效，短按不拖靠 350ms Timer 静态确认；未逐一拖拽五个弹窗（共用文件）；
  Android 自动桌面在 K80 用 `wm user-rotation lock` 实测，物理旋转传感器与多 PC
  选择优先级的边界未测；APK 真机已装但未做其它功能完整回归。
