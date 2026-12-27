# 三轮：照片拖出、网易云进度二修、顶部对齐、PadTrack 风格平板模式（2026-12-28）

## 1. PC 照片无根弹窗：真实拖出到 PC

- `WheelPhotosPopup.qml` 网格 `PhotoCell` 改为 `MouseArea`：拖动超过
  `Qt.styleHints.startDragDistance` 后 `Qt.callLater(() => Photos.startDrag(cell.itemId))`，
  与 `PhotosPage.qml` 约 2270–2320 行相同，走 Rust `Photos.startDrag` 的 Windows OLE
  文件拖放；`preventStealing = ev.source === Qt.MouseEventNotSynthesized`，真实鼠标
  拖动拖出，触摸仍交给 GridView 滚动；普通单击仍打开大图。
- 查看器 stage 加 `DragHandler`：非视频且未放大（zoom<=1）时拖出；放大时让给
  ZoomImage 平移；先 `ensureFull` 保证原图。
- **实测**：从弹窗网格把缩略图拖到已打开的 Explorer 文件夹
  `F:\hbfork\photo-drop-test`，目录中出现 `e.png`；用同一输入方式拖主页面
  `nectar3.png` 也落盘。主页面原有拖出保留。视频/查看器放大时不拖出（与主页面同类）。

## 2. 网易云歌词进度二修（中途进入不再从头）

- 进一步定位：网易云 SMTC 的 `position` 不一定是 None；它可能返回一个 **停滞在 0
  或远慢于真实播放的 position**。上一版只在 `position=None` 时启用兜底，因此
  `Some(0)` / 慢慢走的报告仍会不断把手机锚点重置到前面。
- `FallbackPositions::steady` 改为：先按上一快照+真实经过时间（仅 playing、上限
  10s、暂停冻结、切歌归零）算出预测位置；若上报的 `position + 1500ms` 仍落后于
  预测，就认为不可信，**保留兜底时钟**；上报值不低于预测（正常更新或向前 seek /
  恢复真实时间线）时才信任并重置。真实时间线播放器（浏览器等）保持原逻辑。
- 新增单测：`fallback_position_ignores_a_stuck_reported_position_until_it_moves_again`、
  `fallback_position_ignores_a_reported_position_that_lags_real_playback` 等；
  `cargo test --release -p nectarlink-desktop platform::media_sessions::tests`
  → **18 passed**。
- **实测**：PC 新 exe（D4D5…）启动后，在 CloudMusic 播放 “Hope feat. Denise
  Sherwood” 约 29s 时让模拟器进入桌面时钟，首次显示即高亮当前行
  “Hey, good morning, hey.”（上方仍是开头歌词，但当前行已居中高亮），并显示中文翻译；
  不再从首句开始。截图 `round3-lyrics-mid-song-aligned.png`。
- **边界**：网易云这类不可信报告若用户在播放器内向后拖进度，无法与“过期报告”
  区分，会保留兜底时钟（向前 seek 与有真实时间线的播放器 unaffected）；若 PC 应用
  在歌曲已经播放到一半之后才首次启动，兜底时钟起点无法知道中段（需从歌曲开始
  前就在运行）；本次未仪器化测 ±0.5s。

## 3. 歌词模式时钟与歌名顶部对齐

- `DeskLyrics.kt` 顶部 `Row(verticalAlignment = Alignment.Top)`（原
  CenterVertically）；右侧 `DeskTime` 与左侧歌名同一布局顶部；不再显示日期/电量。
  模拟器截图 `round3-lyrics-mid-song-aligned.png` 可见时间顶部与左侧标题顶部平齐。

## 4. 平板模式：PadTrack 截图风格重画 + 入口移到首页控制卡片

- **入口**：删除 Home 顶部独立 `TabletModeEntryCard`（`TabletEntry.kt` 已删）；
  `HomeScreen → HomeGrid → HomeCards` 的 Control 卡片新增“平板模式”按钮（同
  Control PC/Deck/Desk clock/Webcam 一排；手机/平板都显示；PC 在线时可点，
  离线按常规隐藏/禁用）。Home UIA 实测 Control 区域出现“平板模式”按钮。
- **触控板主界面（按用户 PadTrack 截图横屏重画）**：
  - 左上 HUD 玻璃胶囊：连接点 + `12 ms · 峰值 12`（rtt 来自连接状态；峰值是观测到的
    最大 rtt；无数据显示 `—`/离线）。
  - 顶部中间媒体胶囊：封面+歌名+律动条+播放/暂停；展开为进度/上一首/下一首/
    歌单占位/音量静音；6s 或操作其它区域收起；无播放时隐藏。
  - 右上 4 个圆形玻璃按钮：全屏（沉浸）、数字键盘开合（选中绿色描边）、键盘
    （进入上次键盘形态/回触控板）、设置。
  - 左侧 52% 区域为透明触控板（底层封面模糊+压暗+滚动歌词+credits）；右侧可开合
    **数字键盘**，4×6 网格与合并格照 PadTrack 截图：Esc/Tab/←Back；Num / * -；
    7 8 9 +；4 5 6；1 2 3；Enter；0/Ins、./Del。按键走现有 remoteText/remoteKey。
  - 键盘形态：不再常驻五个 chip 主视觉；进入键盘后顶部用 PadTrack 式
    触控板/抽屉/全屏/分屏/环绕切换条与“退出”；四形态 104 键内容保留。
- **模拟器实测（最终 APK）**：横屏 2400×1080 下 PadTrack 风格：HUD/胶囊/4 圆按钮
  同排不重叠，点数字键盘按钮后右侧显示完整数字面板（UIA 有 Esc/Tab/Num/7…/Enter/
  0/Ins/./Del），点键盘按钮后出现 触控板/抽屉/全屏/分屏/环绕 切换条与按键。
  截图 `round3-tablet-touchpad.png`（无数字键盘）、`round3-tablet-touchpad-numpad.png`
  （数字键盘，最接近用户截图）。
- **已知限制/差异**：
  - PadTrack 风格按横屏设计；**竖屏** 411dp 宽度下 HUD/媒体胶囊/4 圆按钮会相互
    挤压（本轮未做竖屏重排，建议横屏使用）。
  - HUD“峰值”用观测最大 RTT（无音频峰值数据源），非真实音频峰值；数字键盘
    NumLock 无 remote_keys，按下提示“暂不支持”；0/Ins 只发 0、./Del 只发 .。
  - 图标用 Nectar 矢量图标，非 PadTrack 内联 SVG 逐像素；歌词上下渐隐为透明度近似。
  - 键盘字母仍走 remoteText（不走 PC 输入法/中文候选）；Caps 不同步 PC 真 CapsLock；
    键帽层直接手势未做；滚动惯性为近似；白色毛玻璃/全屏主题未套用。
  - 系统状态卡/剪贴板卡/歌单/随机循环/副屏仍为后续阶段。
- 编译/单测：`compileGithubDebugKotlin` BUILD SUCCESSFUL；`TabletLogicTest`
  **16 passed**（含数字键盘映射）；`LrcTest`/`LyricsCacheTest`/`LocalesTest`/
  `ThemeAndLocalizationTest` 一起 BUILD SUCCESSFUL。

## 5. 最终产物

- PC release：`D:\hbrelease\package.cmd` PACKAGE_EXIT=0；stage/installed/便携
  `nectarlink-desktop.exe` **78,812,672 字节**，SHA-256
  `D4D56A0598BE86A68F4293BAB69015901019CCA1CD9526584969B10A13181F1D`（已 `/S` 安装并
  启动验证）；安装包 **39,617,991 字节**，SHA-256
  `D3F98BBDCE8DFEA1D60AB13CD41574E722C9568AD8EA7BD112D909DABFC8BFBF`
  （`dist/Nectarlink-0.1.7-x64-setup.exe`、`fork-release/Nectarlink` 已同步）。
- Android debug APK：`fork-release/android/Nectarlink-0.1.7-debug-arm64.apk`，
  **61,377,078 字节**，SHA-256
  `074570F3351DFC8610B9944CC1808B40494F95DC50A041421CEB3ADBF0B45098`；
  已用无线 ADB `-NoBuild -NoLaunch` 覆盖安装到 K80（保留数据/配对），并安装在
  轻量模拟器验证。
- 新截图归档 `fork-release/android/screenshots/round3-*.png`。
- **未验证边界**：K80 最终 APK 只完成覆盖安装，未逐项真机人工验收；PadTrack
  风格在模拟器横屏验证，竖屏布局未完成；平板模式的鼠标/键盘/音量/seek 注入未做
  独立端到端测量；照片拖出已在 Explorer 文件夹实际落盘（e.png/nectar3.png），未逐
  一拖到飞书/微信聊天窗口。
