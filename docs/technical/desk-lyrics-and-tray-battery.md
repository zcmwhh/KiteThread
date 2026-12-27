# 桌面时钟滚动歌词 + 任务栏手机图标电量重做（2026-12-27）

## 1. Android 桌面时钟滚动歌词

### 触发与开关

- `DeskStyle.lyrics: Boolean = true`（默认开启，写入 `desk` SharedPreferences 的
  `lyrics` key）。桌面时钟“自定义 → SHOW”里新增 **Scrolling lyrics / 滚动歌词**
  开关（`DeskCustomize.kt`，新增的 `desk_show_lyrics` 等 3 条字符串已加到全部
  16 个 `values*/strings.xml`）。
- 只有当：配对 PC 在线、PC 正在播放（`PcMedia.all` 中对应本机、`playing=true`、
  标题非空）、`style.lyrics && style.media`、桌面时钟在 Clock 页并已 settle、
  未滑页、托盘未唤醒、未打开自定义，且歌词开关开启时，才进入歌词模式。
- 触摸唤醒托盘、打开自定义、切到 Deck/Remote、暂停或停止播放都会立刻离开歌词
  模式并恢复原桌面时钟；恢复播放/关闭面板后重新进入。

### 布局与动效

- `DeskScreen.kt`：读取 `core.pcMedia.all` 选当前播放项；把原本桌面时钟的
  `top` 列（时间/日期/电量状态）用同一 `graphicsLayer` 缩到右上角：
  竖屏 `0.40`、横屏 `0.44`，480ms `FastOutSlowInEasing`（减少动态效果时 120ms）；
  同时把 `topFraction` 在歌词模式下拉满、隐藏底部 `NowPlayingStrip`，并从
  `PcMedia` 取 `artwork`。
- `DeskLyrics.kt::DeskLyricBackdrop`：全屏 `Crossfade`（900ms）显示当前封面，
  `ContentScale.Crop` + 1.18× 放大 + 64dp `blur` + 饱和度 1.5 的 ColorMatrix，
  再叠加深色渐变压暗；无封面时回退为深色渐变。`AnimatedVisibility` 700ms 淡入 /
  450ms 淡出；切歌时 Crossfade 交叉淡入。
- `DeskLyrics.kt::DeskLyricsOverlay`：歌词文字层完全不消费触摸（不添加
  clickable/scroll 手势），所以桌面时钟页的点击唤醒、HorizontalPager 横滑保持
  原行为；进入时先等 180ms 让时钟缩小，再用 650–700ms 淡入 + 上移 + 1.03×
  `scaleIn` 弹出（减少动态效果时只淡入）。顶部左侧显示歌名、歌手（或摘要）、
  制作信息（最多 2 条 credits）；右上保留已缩小的桌面时钟。
- 滚动歌词：`LazyColumn`，上下半屏 Spacer 让第一/最后一句也能居中；当前行
  `#F2F8FF`、SemiBold、1.02× 缩放、无模糊、蓝色 glow（`Shadow`）；非当前行
  `#8FA3B8`、55% 透明度、0.96× 缩放、0.8dp 模糊；用 `animateScrollBy` 800ms
  `FastOutSlowInEasing` 居中；容器 `CompositingStrategy.Offscreen` + DstIn
  垂直渐变遮罩（上下 16% 渐隐），切行时逐个文字 550ms 颜色/缩放/透明度/模糊过渡。
  当前行按真实 item 高度和 viewport 中心计算，长句折行不会累积漂移；大跳转
  （seek/新歌）先用未测高度估算 `scrollToItem`，测得真实高度后再平滑修正。

### 歌词来源、解析与时间轴

- 新增 `android/app/src/main/kotlin/app/nectarlink/android/media/lyrics/Lyrics.kt`：
  - `Lrc.parse`：支持 `[mm:ss]` / `[mm:ss.xx]` / `[mm:ss.xxx]`、一行多个时间戳、
    分数转换、按时间排序、最多 400 行；把 `作词/作曲/编曲/制作人/...` 等
    署名行从滚动列表移到 credits（最多 6 条，UI 显示前 2 条）。
  - `lyricLineIndex`：二分找当前位置所在行（首句前 -1）。
  - `lyricPositionMs`：PC 快照位置 + 手机单调时钟经过时间，仅 playing 时前进；
    duration 已知则 clamp 到 `[0,duration]`，暂停不动。
  - `LyricsCache`：按 `title|artist`（trim + lowercase）LRU 32 条；正缓存 6 小时、
    负缓存 2 分钟；异常/网络失败转成 null（不崩溃）；可注入 fetch/clock 便于测试。
  - `fetchNeteaseLyrics`：手机端 HTTPS 查询网易云公开接口（与 PadTrack 同源）：
    先 `api/search/get/web?...&limit=8`，按歌名/歌手归一化打分选最匹配的 id
    （优先标题+歌手，避免“晴天 (原唱 周杰伦)”翻唱置顶），再取
    `api/song/lyric?id=...&lv=-1&tv=-1` 的 LRC。网络请求在 `Dispatchers.IO`；
    UI `LaunchedEffect` 在无歌词时每 2 分钟静默重试，命中缓存后立即显示。
- 无歌词/加载中保持歌词模式（用户确认）：模糊封面 + 歌名/歌手 + “Loading lyrics…”
  或“No lyrics for this song”；不退回普通时钟。
- 歌词每 80ms 用 `SystemClock.elapsedRealtime` 更新位置；`activeIndex` 用
  `derivedStateOf` 只在换行时触发重组；`PcMedia` 的 `atElapsedMs` 快照在暂停/
  恢复/seek 后更新时，下一次 tick 自动对齐新位置。

### 验证结果

- 单元测试（JVM，`testGithubDebugUnitTest --tests ...LrcTest ...LyricsCacheTest`）：
  **BUILD SUCCESSFUL**。覆盖 LRC 解析/排序/上限/credits、行查找、播放位置
  clamp/暂停/无时长、正负缓存 TTL、异常降级、标题/歌手匹配评分。
- 本地化测试 `LocalesTest` + `ThemeAndLocalizationTest`：**BUILD SUCCESSFUL**
  （新增字符串在全部 offered 语言都有翻译/占位）。
- APK 构建：`assembleGithubDebug -Pnectarlink.abis=arm64-v8a` 成功，最终
  61,376,654 字节，SHA-256 `DA4B35D4F9AFFD9A1AB834F035304B5749F7AFBCC2F4CE754CE3435B456969B1`。
- **模拟器实测（轻量 2GB/2 核，API 37.2 x86_64，AEHD 2.2，无窗口）**：
  - debug 版通过 PC 配对二维码的 `nectarlink://pair` 深链配对 PC（设备“凸”）。
  - 真实 PC 播放“プロポーズ / 9Lana”（先 cloudmusic，后 Edge 本地 90s 测试音轨
    + Media Session metadata）时：桌面时钟自动缩到右上角；出现模糊封面/深色
    渐变背景、歌名/歌手/制作信息、歌词列表；当前行高亮居中、上下渐隐、
    非当前行模糊；隔 4 秒截图当前行从“聞いて聞いて聞いて”滚动到
    “優しく抱いて”；截图见 `fork-release/android/screenshots/lyrics-active.png`、
    `lyrics-scrolled.png`。
  - 暂停播放：立即恢复普通大时钟 + 底部 Now Playing 条（截图
    `lyrics-paused-normal-clock.png`）；恢复播放后重新进入歌词模式。
  - 自定义里“Scrolling lyrics”开关：关闭后 `desk.xml` 中 `lyrics=false`，即使
    正在播放也回到普通时钟（截图 `lyrics-disabled-normal-clock.png`）；重新打开
    `lyrics=true` 并恢复歌词模式（截图
    `fork-release/android/screenshots/lyrics-restored.png`）。
  - 无歌词回退：在 4GB 模拟器阶段第一次进入歌词模式时，`プロポーズ` 查询失败/
    缓存负结果，界面显示模糊背景 + 标题/歌手 + “No lyrics for this song”
    （截图 `lyrics-no-lyrics-with-blurred-cover.png`）；后来用带
    `-dns-server` 的轻量模拟器，网易云 LRC 正常加载并滚动。
  - 注意：模拟器无窗口截图为 1080×2400 原图（归档目录内为原始分辨率）；
    `README` 中缩略预览只用于对话展示。

### 未验证 / 边界

- **最终歌词版 APK 未在 REDMI K80 Ultra 真机上安装/验证**（USB 频繁掉线、
  锁屏挂起 adb、HyperOS 无线调试端口不稳定；用户同意先用模拟器验证）。
  手机上此前成功安装的 `app.nectarlink.debug` 是较早的环境验证版，不含本轮
  歌词改动；正式版与旧 debug 数据未被卸载/清除。
- 模拟器用 Edge Media Session 的本地测试音轨（无真实封面）验证了歌词滚动；
  真实封面模糊背景在 cloudmusic 阶段验证过（背景随封面呈紫灰色模糊），
  Edge 测试无 artwork 时正确回退到深色渐变。
- 网络歌词依赖网易云公开接口；接口变更/不可达时回退“无歌词”并 2 分钟后重试。
- 4GB/4 核 + swiftshader 的无窗口模拟器在“kill 后立即重启”时整机卡死并强制
  重启（Windows `Kernel-Power 41`，无 minidump，根因无法确认）；之后改用
  2GB/2 核并在启动前确认旧进程退出，验证全程稳定。详见
  `docs/technical/android-dev-environment.md`。

## 2. PC 任务栏手机图标电量条

- `desktop/app/src/win/tray.rs::charge_fill_bounds(battery, online)`：
  `PHONE_SCREEN_TOP=0.20`、`PHONE_SCREEN_BOTTOM=0.82`；`top = bottom -
  (bottom-top) * clamp(battery,0,100)/100`；0% 清空、100% 填满听筒与 home 条之间
  的整个可视屏幕，离线/未知电量视为 0。
- `PhoneIconLook` 的电量绘制值来自 `PHONE_FILL`（动画中的当前值）；tooltip 仍读
  `phone_status()` 的真实电量，不显示动画中间值；低电量红色阈值按真实状态。
- 平滑动画：新增独立 `TIMER_PHONE_ANIM=4`（16ms，300ms 三次 ease-out）；
  `WM_UPDATE_PHONE` 调 `start_phone_anim`，`WM_TIMER` 分支 `phone_anim_tick`；
  离线/未知直接归 0 不动画，变化 <0.5% 不启动，快速连续更新从当前缓动值
  re-target；`Drop for Tray` 里 `KillTimer` 并重置状态；与既有的
  timer id 1/2/3 不冲突。
- 验证：`cargo test -p nectarlink-desktop tray::tests` 21 passed；
  `charge_fill_maps_linearly_to_the_screen`（0/50/100 的 top/bottom）、
  `charge_fill_clamps_and_snaps_offline_to_empty`、`full_charge_fills_the_whole_visible_screen`
  通过；`D:\hbrelease\check.cmd` exit 0；完整 `package.cmd` 成功（PACKAGE_EXIT=0）。
- 预览网格 `F:\hbfork\pc-battery-preview.png`（归档
  `fork-release/android/screenshots/pc-battery-preview-grid.png`）：0/20/50/80/100%/
  充电 60%/离线 × 16/24/32/48px；100% 填满可视屏幕，80/50/20% 明显相应比例。
- **实际安装版截图**（PC 新 exe 78,586,368 字节，SHA-256
  `86032026F0E9C758365759E676547525E0F691387C5A317D10FBE26841BDE0CC`）：
  电池 99% 充电时任务栏手机图标蓝色屏幕填满整个可视区域（截图
  `pc-tray-battery-99-charging.png` + 放大 `pc-tray-battery-99-zoom.png`）；重启后
  97% 充电截图 `pc-tray-battery-97-charging.png`，屏幕仍几乎填满；`IsPromoted=1` /
  `ForkPhonePromoted=1` 仍生效，图标位于任务栏。
- 100% 的像素级满屏由单测 + 预览确认；安装版实机截图最高到 99%（手机之后
  掉到 97%），未等到恰好 100% 的安装版截图。

## 3. 安装包与复现

- PC 安装包：`dist/Nectarlink-0.1.7-x64-setup.exe`（39,553,806 字节；
  SHA-256 `59111E35AE28A775AF936FBCB226D64F109057EC7A3B763C42F1993EBE1C0BB8`）。
  已 `/S` 安装到 `C:\Program Files\Nectarlink`；安装后 exe 哈希与构建副本一致。
- PC 构建：`D:\hbrelease\package.cmd`（源目录 `D:\hbrelease\nectarlink`；
  本轮只同步了 `tray.rs` 与本轮 Android 源；结果 PACKAGE_EXIT=0）。
- Android debug APK：`fork-release/android/Nectarlink-0.1.7-debug-arm64.apk`
  （就是 `app.nectarlink.debug`，哈希见上）。
- 验证时启动的本地测试音轨/页面：`F:\hbfork\lyrictest.html`、`lyrictest.wav`
  （仅 90s 440Hz 低音量 PCM + Media Session metadata；未进入仓库）。
- 详细环境、轻量模拟器命令、DNS/AEHD/配对步骤见
  `docs/technical/android-dev-environment.md`。
