# 二轮：歌词对齐/翻译、PC 照片无根弹窗、PadTrack 平板模式核心版（2026-12-28）

## 1. 歌词严格进度（中途进入）

- **根因**：Windows 媒体会话对部分播放器（网易云音乐是典型）没有
  `GetTimelineProperties` 的 duration/position；PC 端原先把 `position` 发成 `None`，
  手机按 0 起算，所以歌到一半进入时歌词从第一句开始。
- **PC 端兜底**：`desktop/app/src/win/media_sessions.rs` 新增 `FallbackPositions`：
  对没有时间线的播放器，从首次看到该曲目起按会话 `playing` 累积位置（只在
  播放中累加、暂停冻结、切歌/换艺人归零、长休眠步进封顶 10s）；玩家一旦上报
  时间线，以真实上报/`SteadyTimelines` 为准并重置兜底时钟。`run()` 在
  `timelines.steady` 之后调用 `fallback.steady`。上报 state 仍遵循原有
  `players_meaningfully_changed`（线性推进不重复发状态），手机用锚点+经过时间推算。
- **手机端**：`DeskLyricsOverlay` 的 `positionMs` 初始值改成按当前 `PcMedia.Player`
  快照即时算出的位置（`currentLyricPosition`），不再从 0 开始；`remember(trackKey,
  visible)` 每次重新进入都从当前播放位置开始；首次歌词到达/加载完成时按当前
  位置定位并居中（大跳转用 `scrollToItem` 先定位），之后换行才用 800ms 平滑滚动。
  播放中每 80ms 用 `lyricPositionMs` 推算（暂停不动、duration clamp）；PC 快照
  更新/切歌/暂停恢复时以新锚点重新同步。
- **验证**：`cargo test --release -p nectarlink-desktop platform::media_sessions::tests`
  → **16 passed**（含新 3 个 FALLBACK 测试：只在播放中前进/暂停冻结、使用上报
  时间线并切歌归零、长间隔不跳）；`cargo check --release` CHECK_EXIT=0。
  Android 端单测通过（见下）。模拟器中 PC 网易云实际播放时，中途进入 Desk 时钟
  能看到当前段翻译歌词并随后换到下一句（截图 `round2-lyrics-translation-active.png`）。
  **未做数值化测量**：没有用仪器/日志对比 ±0.5s；网易云若在播放器内手动拖动
  进度条而 SMTC 不报任何时间线/事件，兜底时钟无法感知这次外部 seek，仍需后续
  引入音频电平/播放器集成。支持时间线的播放器（Edge/浏览器等）的 seek 由真实
  position 锚点处理。

## 2. 歌词模式顶部：只显示时间 + 对齐 + 长文本跑马灯

- `DeskScreen`：原大时钟/日期/电量/设备整体在歌词模式用 `deskChromeAlpha` 淡出
  （不再绘制日期等）；新增 `DeskTime` 为 internal，供歌词头部复用。
- `DeskLyricsOverlay` 顶部改成 `Row(verticalAlignment = CenterVertically)`：
  左列 `weight(1f)` 依次歌名/歌手（或摘要）/credits；右侧只放 `DeskTime`
  （`HH:mm`，本机 12/24 小时制与字体；不显示日期/电量/设备）。两列由布局
  物理分隔，中间 16dp；时间与左侧歌曲信息整块垂直居中。
- 左列三行使用 `HeaderMarquee`：单行、`Modifier.basicMarquee(iterations=Int.MAX_VALUE,
  initialDelayMillis=1600, velocity=28.dp)`，只有溢出才滚动；`clipToBounds()` 限制在
  左列内，不会覆盖右侧时间。减少动态效果时退化为 `Ellipsis`（仍不重叠）。
- 截图：`fork-release/android/screenshots/round2-lyrics-translation-active.png`
  （竖屏模拟器：可见时间 12:28 AM、仅时间、左侧歌曲信息、标题在滚动中、翻译歌词）。

## 3. 歌词翻译（默认开）

- `DeskStyle.lyricsTranslation: Boolean = true`，保存到 `desk` SharedPreferences
  `lyrics_translation`；`DeskCustomize` 在 “Scrolling lyrics” 下方新增
  “Lyric translation” 开关（仅歌词开启时显示）。16 个 `values*/strings.xml`
  各加 `desk_show_lyrics_translation`（zh-CN 歌词翻译，zh-TW 歌詞翻譯，其余英文）。
- `Lyrics.kt`：`LyricLine` 新增 `translation: String? = null`；新增
  `withTranslations(document, tlyricText)`（用同一套 Lrc 解析翻译 LRC，按最近
  时间戳 ±500ms 合并，缺失保持 null、不占位）；`fetchNeteaseLyrics` 同一响应里
  多读 `tlyric.lyric`，无需额外请求。
- `DeskLyricLines`/`LyricLineText`：原文下方按需显示较小翻译行（13sp/21sp，当前行
  更亮、非当前行淡出；原文仍高亮/发光/虚化/居中）；开关关闭即不渲染翻译；切行
  高度测量包含翻译行，居中不漂移（`showTranslation` 作为重新居中 effect 的 key）。
- 验证：`LrcTest` 新增翻译按时间合并/缺失为 null 测试通过；模拟器截图
  `round2-lyrics-translation-active.png` 中每句原文下有中文翻译；`DeskCustomize`
  实测出现 “Lyric translation” 行（截图 `round2-lyrics-translation-setting.png`）。
  未逐一手动切换该开关验证（默认 true 由代码+UI 行+持久化 key 覆盖）。

## 4. 更方便的手机测试流程

- `D:\hbtools\deploy-debug.ps1`（及 `deploy-debug.cmd`；工作区有
  `部署手机调试版.cmd`）：无 `-Serial` 时优先选非模拟器的在线设备；没有则读
  `adb mdns services` 的 `_adb-tls-connect._tcp` 并 `adb connect`；增量
  `assembleGithubDebug -Pnectarlink.abis=arm64-v8a`（`-NoBuild` 跳过）；`adb install -r -d`
  覆盖同 debug 签名/同包名 `app.nectarlink.debug`（保留配对、设置与数据）；
  monkey 启动并抓最近 300 行 fatal；最后显示 versionName。`-Serial emulator-5554`
  可指定模拟器，`-NoLaunch` 只装不启动。
- 已实测：K80 无线 ADB（mDNS `adb-OVXS..._adb-tls-connect._tcp`）上 `-NoBuild`
  覆盖安装并启动/抓 logcat 成功；随后最终 APK 也 `-NoBuild -NoLaunch` 安装成功。
  每次手动传 APK 不再必要；只有卸载 debug 包才会丢配对/设置。

## 5. PC 轮盘“手机功能”新增“照片”无根弹窗

- 新增 `desktop/app/qml/wheel/popups/WheelPhotosPopup.qml`（约 766 行）：
  相册 chips（全部+所有相册）、`GridView` 虚拟化缩略图（`needThumb`/`dropThumb`、
  `loadOlder`）、大图查看（返回相册/播放系统视频/保存/上一张/下一张/方向键/Esc）、
  保存当前照片到默认 Downloads\Nectarlink（`saveItems`、进度/完成提示）、
  no-device/offline/unsupported/空相册等空态、刷新。
- 接线：`WheelSession.phonePage` 加照片（第 5 项）；`WheelSettingsPanel.phoneModules`
  与预览项加照片；`WheelSettingsStore.PHONE_MODULES` 加 `"photos"`（否则默认手机模块
  归一化会退回通知）；`WheelPopupController.isModule/moduleSize`、`WheelPopupWindow`
  标题/图标/contentUrl 加 photos（440×620）；`desktop/app/build.rs` QML 列表登记
  `WheelPhotosPopup.qml`；未动其它页面/Rust/App.qml。
- 验证（最终安装的 PC exe，PID 7480，ROOT 重启后实测）：用 CapsLock 长按+鼠标移动
  打开轮盘，UIA 列表含“照片”项（截图 `round2-pc-wheel-photos-item.png`）；选中后
  打开独立窗口 `Photos · REDMI K80 Ultra · NectarLink`（不打开主窗口），显示
  全部照片+Camera/Screenshots/WeiXin 等相册 chips 和真实照片网格（截图
  `round2-pc-photos-popup.png`）；点击第一张打开查看器（返回相册/播放/保存/上一张/
  下一张），保存按钮 enabled 并成功生成
  `D:\Users\sun13\Downloads\Nectarlink\1797747060649--1108874875.jpg`（该机 Downloads
  重定向到 D:；截图 `round2-pc-photos-viewer.png`）。
- 注意/限制：手机端 NectarLink 需正在运行并已授照片权限、PC 端已连接该手机；
  首版不做搜索、多选、删除、复制、文件区，保存只用默认目录；不调用
  `Photos.setColumns`（共享列布局无 getter，若主页面按天分行布局过可能出现少量
  空 gap 行）。不会改主窗口，不改现有通知/消息/通话/应用四模块。

## 6. Android 平板模式（PadTrack 核心版，原生 Compose）

- 入口：Home 顶部“平板模式”卡片（有配对 PC 时显示；手机/平板都可见）→
  `ScreenRoute.Tablet` 全屏 `TabletModeScreen`，返回键回 Home。
  入口/文案用中文字面量，未新增 strings.xml（避免改 lead 的本地化文件）。
- 新增 `android/app/src/main/kotlin/app/nectarlink/android/ui/tablet/`：
  `TabletMode.kt`（模式、104 键布局/键映射纯逻辑、Prefs、三指判定、惯性）、
  `TabletTouchpad.kt`（手势状态机）、`TabletKeyboard.kt`（键帽/修饰键/Caps 灯/
  F-J 定位杆）、`TabletMedia.kt`（媒体胶囊/进度/音量/静音）、`TabletLyrics.kt`
  （滚动歌词+模糊封面）、`TabletSettings.kt`、`TabletModeScreen.kt`、`TabletEntry.kt`；
  单测 `test/.../ui/tablet/TabletLogicTest.kt`（15 个）。
- 已实现：触控板单指移动/轻点左键/双击后拖或按住 0.3s 拖/双指滚动（自然方向、
  速度、惯性近似）/双指捏合(remoteGesture)/双指轻点右键/三指轻点开始菜单、上下
  任务视图与显示桌面、左右切窗；四种键盘形态（抽屉/全屏/分屏/环绕）完整 104 键，
  字母数字符号走 `remoteText`、命名键与带修饰键走 `remoteKey`，左 Shift 双击锁、
  Caps 灯、Shift/Ctrl/Alt/Win 临时修饰；全屏顶部 62dp 触控条+简化悬浮球（轻点
  左键）；媒体胶囊收起/展开（封面、歌名、律动条、播放/暂停、上一首/下一首、
  进度 seek、音量/静音、6s 自动收回、操作其它区域收起；不支持的能力置灰/提示）；
  滚动歌词+封面模糊背景；触控设置（灵敏度/速度/自然方向/加速/按住拖/歌词开关/
  居中/封面/黑色毛玻璃/歌词同步偏移）持久化。
- **lead 实测并修复**：模拟器（API 37.2，2GB/2核）上验证入口、四形态切换、
  媒体胶囊与歌词/封面显示；发现并修复两处布局：媒体胶囊原来盖住顶栏前四个
  形态 chip（改为 `statusTop+50dp`，TopBar 为 statusTop+44dp），分屏/环绕键盘
  第一行原来从屏幕顶开始被顶栏+胶囊遮住（加 `statusTop+100dp` 顶部留空）。
  最终 APK 截图：`round2-tablet-touchpad.png`（触控板，顶部 chip 全显示、胶囊在
  下方）、`round2-tablet-full-keyboard.png`（全屏 104 键+触控条）、
  `round2-tablet-split-keyboard.png`、`round2-tablet-surround-keyboard.png`
  （分屏、环绕）。UIA 验证四形态都渲染出键盘按键（约 90/98/94 个文本节点）。
- **简化/后续阶段（明确未做，不是已完成）**：Caps 是对本地大小写锁+灯，不能同步
  PC 真 CapsLock；键盘字母通过 `remoteText` 注入，无法走 PC 输入法/中文候选；
  双指捏合依赖 PC `input.gestures`（不支持时提示）；滚动惯性是松手时一次性补发
  近似；全屏/分屏/环绕的键帽层直接手势未做（用顶部条/右侧/环绕底部触控板代替）；
  无绝对定位（Core 只有相对 remoteMove）；白色毛玻璃/全屏主题只保存了开关未套用；
  悬浮球固定位置轻点；**未做**系统状态卡（CPU/GPU/内存/网络/截图）、剪贴板卡、
  网易云歌单浏览、随机/循环、数字键盘、PadTrack/NectarLink 副屏镜像、Python
  服务器。核心版只做了编译/单测/模拟器界面+布局验证，**未逐项在 PC 上做文本/
  鼠标/音量/seek 注入的端到端测量**（调用的是现有 RemoteScreen/Core 已在用的
  remoteText/remoteKey/remoteMove/remoteScroll/remoteButton/remoteGesture 与
  PcMedia/音量接口）。
- 编译/测试：`compileGithubDebugKotlin`、`testGithubDebugUnitTest --tests
  app.nectarlink.android.ui.tablet.TabletLogicTest`（15 passed）、
  `LrcTest`/`LyricsCacheTest`/`LocalesTest`/`ThemeAndLocalizationTest` 一起
  BUILD SUCCESSFUL。

## 7. 最终产物与哈希

- PC 安装包：`dist/Nectarlink-0.1.7-x64-setup.exe`，39,614,236 字节，
  SHA-256 `72B811FF133D301AA8F109DE6F139B8200E41C2CE8DDB89D365DBA025EF2879C`；
  已 `/S` 静默安装，安装后 exe 78,805,504 字节 / SHA-256
  `FA9A7347BD9AAE05EB44285696BAFDDC426944717E6F87F70602C85B9933CEE8`，
  与 stage、`fork-release/Nectarlink` 同步一致；构建日志 `D:\hbrelease\package.log`
  PACKAGE_EXIT=0。
- Android 最终 debug APK：`fork-release/android/Nectarlink-0.1.7-debug-arm64.apk`，
  61,377,078 字节，SHA-256 `DB274E33C8D7C37C9FD9D3ECDE67CEC4472E5F9244A0AFA7A02D205B0A827C45`；
  包含 `TabletModeScreen`、歌词翻译字符串等，已用 K80 无线 ADB 覆盖安装。
- 模拟器 / PC 截图归档在 `fork-release/android/screenshots/`（`round2-*.png`）。
- **真机验证边界**：K80 上完成最新 debug APK 的覆盖安装与启动；歌词翻译/对齐/
  平板模式 UI 截图在模拟器（轻量配置）取得；K80 首次实测见用户截图（D181 版本）。
  最终 DB27 在 K80 上未逐项人工验收；平板模式输入注入/媒体控制未做真机端到端。
