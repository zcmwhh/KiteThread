# 四轮：平板模式手机自适应布局 + PadTrack 动画（2026-12-28）

## 问题

用户手机竖屏截图（1280×2772）显示 HUD、媒体胶囊、右上 4 圆按钮挤在同一行严重重叠；
横屏手机也反馈糊在一起。另要求补齐 PadTrack 上的动画。

## 布局修复（`ui/tablet/TabletModeScreen.kt` 等）

- 新增 `decideTopLayout(widthDp, heightDp)`：`width < 900dp` 或 `height > width` →
  **Stacked**；否则 SingleRow。手机竖屏 1080×2400（约 411×914dp）→ Stacked；
  手机横屏 2400×1080（约 914×411dp）→ SingleRow；窄屏/大字体也可退化为 Stacked。
- 顶部控件不再是自由浮动的 overlay，而是根 Column 的“顶栏槽”，内容区在顶栏下方
  `weight(1f)`；歌词/键盘/触控板不会钻到顶部组件下面：
  - **Stacked**：第 1 行左侧压缩 HUD（隐藏“峰值”，保留延迟+歌词偏移徽标）+
    右侧 4 个 44dp 圆按钮；第 2 行媒体胶囊居中，宽 `min(86%屏宽, 344dp)`（展开
    `min(92%, 400dp)`）；无媒体不占行。
  - **SingleRow**：HUD（限宽 30%）+ 胶囊居中（`weight` 槽内，标题 ellipsis；
    收起 `min(34%, 344)`、展开 `min(40%, 400)`）+ 4 圆按钮；不再相互覆盖。
  - 数字键盘右对齐，宽 `fillMaxWidth(0.42)+widthIn(min=220dp,max=330dp)`；竖屏可开，
    不顶掉 HUD/按钮。
- 实测（最终 1C97… APK，轻量模拟器）：
  - 竖屏 1080×2400 Home：Control 卡片有“平板模式”按钮；进入后默认上次键盘形态
    也可切换触控板；截图 `round4-tablet-portrait-keyboard.png`（环绕键盘）——
    HUD+4 按钮一行、胶囊第二行、切换条与键盘在其下，无重叠。
  - 竖屏触控板：`round4-tablet-portrait-touchpad.png`——HUD `9 ms` 与 4 按钮、
    第二行胶囊、下方歌词；无重叠/不出屏。
  - 竖屏数字键盘：`round4-tablet-portrait-numpad.png`——数字面板从右侧展开在
    HUD/胶囊下方，不盖顶栏；键位 Esc/Tab/Num/7/8/9/Enter 等 UIA 可定位。
  - 横屏 2400×1080：`round4-tablet-landscape-numpad.png`——HUD/胶囊/4 按钮同排
    但由布局槽与间距隔开；数字键盘完整显示 Esc/Tab/Num/…/Enter/0 Ins/./Del。
- 已知排版小问题：竖屏数字键盘面板很高，行间距被拉大；在最小宽度 220dp 时
  Enter 文案在模拟器上显得偏紧（按钮本身在屏内可点）。横屏观感更接近 PadTrack。

## PadTrack 动画（`TabletModeScreen.kt`/`TabletMedia.kt`/`TabletKeyboard.kt`/`TabletLyrics.kt`/`TabletMode.kt`）

- 媒体胶囊收起↔展开：宽度/圆角 `animateDpAsState` + `animateContentSize`（300ms），
  内容 `AnimatedContent` 淡入淡出+scale 0.94（300/160ms）；出现/消失
  `AnimatedVisibility` fade+scale 0.9（240/200ms）。
- 抽屉键盘：`AnimatedContent` 自底部 `slideInVertically(spring damping=0.72,
  stiffness=300)`（约 0.56s）+fadeIn 300ms；退出 slideOut+fadeOut 220ms。
- 其它键盘形态切换：fadeIn+scaleIn(1.03→1, 260ms) ↔ fadeOut+scaleOut(0.99,160ms)。
- 数字键盘：slideInHorizontally+fadeIn 280ms；关闭 slideOut+fadeOut 200ms。
- 按键：按下 scale→0.955（spring damping=0.5/stiffness=900）松开回弹；修饰键/Caps
  背景 `animateColorAsState(160ms)`。
- 歌词：逐行 alpha 550ms + scale spring + blur 0↔1.2dp 550ms + 当前行发光 Shadow；
  换行 `animateScrollToItem` 平滑滚动（spring；`TabletMotion.LYRIC_SCROLL_MS=800`
  保留为目标常量，非严格固定 800ms）。
- 顶栏 HUD/媒体栏进入 fadeIn+scaleIn(0.98,300ms)；模式 chip 背景/前景 180ms；
  圆按钮按下 scale 0.9 + 边框/图标色 180ms。
- 全部读取系统 `LocalReducedMotion`，减少动态时 0ms/None；`TabletLogicTest` 新增 4
  个布局和动画参数用例，共 **20 passed**。
- **验证边界**：编译通过、参数单测通过；模拟器观察到状态切换（数字键盘开合、
  模式切换、列表变化）与无重叠截图，但**没有逐帧录制测量每条曲线**；动画观感需
  真机/用户确认。没有证据表明任何动画造成卡顿。

## 产物与状态

- 最终 Android debug APK：`fork-release/android/Nectarlink-0.1.7-debug-arm64.apk`，
  61,377,078 字节，SHA-256
  `1C97C5FBC57F6CFB480F9A797639ADCE863BC8FEC008B46D98A5BDA58E6DAC47`；
  已在轻量模拟器安装验证（竖屏/横屏）。
- **K80 最终安装未完成**：本轮构建后 K80 无线 ADB 不在线（`adb devices` 只有
  emulator-5554）；故最新 1C97… APK 没有装进 K80，手机仍是上一版 0745…。无线
  调试重新在线后运行 `D:\hbtools\deploy-debug.ps1 -NoBuild -NoLaunch` 即可安装
  （保留数据/配对），或直接手动安装归档 APK。
- PC 本轮未改动，仍是上一轮最终版：exe SHA-256
  `D4D56A0598BE86A68F4293BAB69015901019CCA1CD9526584969B10A13181F1D`，安装包
  `D3F98BBDCE8DFEA1D60AB13CD41574E722C9568AD8EA7BD112D909DABFC8BFBF`。
- 新截图归档 `fork-release/android/screenshots/round4-*.png`。
