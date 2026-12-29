# KiteThread / 鸢线互联 — 相对上游 NectarLink 的改动（FORK CHANGES）

本文件逐项说明本 fork 相对上游 **NectarLink v0.1.7（`b2ec322d`）** 的改动、当前状态与
已知限制。KiteThread / 鸢线互联是 **基于 NectarLink 的非官方修改版（unofficial fork）**，
不是官方项目；名称与图标说明见 [FORK-NOTICE.md](FORK-NOTICE.md) 与 [TRADEMARKS.md](TRADEMARKS.md)。

> 说明：早期轮次记录在 `docs/technical/round2…round8*.md` 与桌面端
> `docs/technical/fork-quickwheel-light-mode.md`；发布记录见仓库外的
> `fork-release/RELEASE-NOTES.md`。本文件为整理后的汇总，**不夸大验证范围**：
> 凡标注“未点测/未验证”的，均只经过编译、单元测试或静态检查，未在最新构建上做人工交互验收。

## 0. 基线与分支

| 项目 | 值 |
|---|---|
| 上游项目 | NectarLink <https://github.com/thtbee/nectarlink> |
| 上游基线 | `v0.1.7` / `b2ec322d` |
| 关系 | 浅 fork（shallow fork），不与 upstream `main` 同步 |
| 本 fork | KiteThread / 鸢线互联 <https://github.com/zcmwhh/KiteThread> |
| 许可 | 应用 GPL-3.0-or-later；核心 MPL-2.0；第三方声明保留 |

## 1. 桌面端（Windows）

### 1.1 快捷轮盘（QuickWheel 移植）

| 功能 | 状态 | 说明 / 限制 |
|---|---|---|
| 长按 CapsLock（约 280ms）唤出轮盘、拖动选择、松手触发 | 已实现 | 短按 CapsLock 仍切换 CapsLock；左键切页，右键/Esc 取消 |
| 页面：手机功能（通知/消息/通话/应用/照片）、任务栏应用、自定义系统快捷方式 | 已实现 | 全部在同进程内，共享主题与快捷键设置 |
| 手机功能以**无根弹窗**打开（不拉起主窗口） | 已实现 | 照片/通知/消息/通话/应用弹窗共用 `WheelPopupWindow` |
| 轮盘设置面板（页、模块、尺寸、快捷键） | 已实现 | `WheelSettingsPanel.qml`、`WheelSettingsStore.js` |
| 快捷方式管理 / 编辑 | 已实现 | `WheelShortcutManager.qml`、`KeymapEditor.qml` |
| “管理员模式”开关（UAC 重启提权） | 已实现 | UAC 确认/取消需人工点一次，自动化未覆盖 |
| 任务栏应用图标解析（固定任务栏/开始菜单 `.lnk`、AUMID、运行进程回落） | 已实现 | 等价 COM 在本机 24/24 打包 AUMID、12/12 真实任务栏按钮解析；轮盘页内实际渲染需人工确认 |

### 1.2 原生托盘手机面板 / 模块 / 动画

| 功能 | 状态 | 说明 / 限制 |
|---|---|---|
| 第二个原生托盘图标（UID 2）显示手机电量/充电/低电/离线 | 已实现 | Windows 11 用 `IsPromoted=1` 固定到任务栏（写 `ForkPhonePromoted=1`，不覆盖用户手动隐藏） |
| 手机面板（`PhonePanelWindow.qml`）弹入/收回动画 | 已实现 | 弹入 220ms OutCubic、收回 170ms InCubic；失焦延迟 210ms 再 dismiss，避免与 toggle 抢焦点 |
| 面板模块与页面跳转 | 已实现 | 通知/消息/通话/应用/照片等模块 |
| 面板/弹窗位置记忆 | 已实现 | 按 moduleId 存 `wheelSettings.popupPositions`，重开恢复；拖动 clamp 到当前屏可用区域 |
| 无根弹窗标题栏拖动 | 已实现 | 在 header 空白处按下即可拖动（普通桌面窗口行为，无需长按）；纯点击不保存位置、关闭按钮优先、拖动 clamp 且按模块记忆 |

### 1.3 轻量托盘 / 轻量模式

| 功能 | 状态 | 说明 / 限制 |
|---|---|---|
| 点主窗口关闭按钮 → 立即隐藏主窗口并释放其 QML 缓存 | 已实现 | 手机连接、通知、全局快捷键、已打开的手机应用窗口保留 |
| 显式退出仍在托盘菜单 | 已实现 | 轻量模式不改变真正退出流程 |

### 1.4 任务栏手机挂件

| 功能 | 状态 | 说明 / 限制 |
|---|---|---|
| 早期任务栏手机状态挂件（手机名/电量/充电/连接） | 历史/已被取代 | 原 `PhoneTaskbarWidget.qml` 已删除，改为 **原生托盘手机图标 + 手机面板**（见 1.2）；不再用顶层固定坐标覆盖层 |

### 1.5 主题 / 外观与设置

| 功能 | 状态 | 说明 / 限制 |
|---|---|---|
| 沿用上游 Glass/主题与 Token 体系；轮盘/面板复用同一主题 | 已实现 | 轮盘、弹窗、面板、手机挂件共用 `Theme`/`Tokens` |
| 设置项与设置搜索 | 已实现 | 轮盘/桌面时钟等相关设置接入 Settings |
| 旧封面/模糊背景偶发上一首 | 已修复 | 见 1.7（ArtCache 修复，PC 与 Android 共用逻辑） |

### 1.6 歌词：兜底时钟与 seek 改进

| 功能 | 状态 | 说明 / 限制 |
|---|---|---|
| 不支持 SMTC 时间线的播放器（如网易云）按会话累积位置兜底 | 已实现 | 暂停冻结、切歌归零、10s 封顶步进；一旦有真实时间线以真实值为准并重置 |
| 落后 >1.5s 的上报仅在同步前进（Δ∈[0.75,1.25]×elapsed）视为真实 seek | 已实现 | 停滞/慢速上报被拒绝，避免被慢速 position 拽回 |
| 手机端歌词初始位置按当前锚点即时计算、换行才 800ms 居中 | 已实现 | 重新进入/加载完成按当前位置定位 |
| 边界限制 | 未完全解决 | 网易云在播放器内手动向后拖 seek 且 SMTC 无事件时，兜底时钟无法与过期报告区分；PC 应用在歌曲过半后才启动无法得知中段；未做 ±0.5s 仪器化实测 |

### 1.7 桌面时钟：歌词翻译 / 封面与模糊背景

| 功能 | 状态 | 说明 / 限制 |
|---|---|---|
| 歌词翻译（网易云 `tlyric`，原句下显示译文） | 已实现 | `Lyrics.kt` 的 `translation`/`withTranslations`；设置「歌词翻译」默认开 |
| 桌面时钟滚动歌词（PC 端媒体信息 → Android 时钟） | 已实现 | Android 端见 2.1 |
| 封面/模糊背景偶发显示上一首 | 已修复 | `ArtCache` 首次见新 track 时先记 `(1,None)`、400ms 重试；新增按 album 校验 hash，拒绝跨 album 旧图；磁盘缓存换 `cache/art-v2` |
| 顶部对齐 | 已实现 | 歌词 header 与时间顶部对齐 |
| 边界限制 | 未完全解决 | 未逐帧录制动画曲线；封面修复未在最新构建上以真实切歌反复观察 |

### 1.8 照片：无根弹窗 / 拖出 / 搜索 / 多选 / 复制删除 / 保存目录

| 功能 | 状态 | 说明 / 限制 |
|---|---|---|
| 轮盘「手机功能 → 照片」独立弹窗（相册 chips、懒加载网格、查看器） | 已实现 | `WheelPhotosPopup.qml` |
| 本地搜索（已加载行文件名/相册名，可加载更旧） | 已实现 | 未在 PC 上实点验证 |
| 多选（全选/清除/超限提示），多选时禁拖出 | 已实现 | `Photos.copyItems` / `Photos.deleteItems`（删除二次确认） |
| 保存目录选择（FolderDialog + `chooseSaveFolder`，显示当前目录） | 已实现 | 早期只用默认 Downloads\Nectarlink |
| 真实拖出到资源管理器（OLE 文件拖放） | 已实现 | 超过拖拽阈值 `Photos.startDrag`；已实测拖到 Explorer 目录落盘 |
| 手机照片设备切换（弹窗随当前设备刷新） | 已修复 | `WheelSession` 直接读 `DeviceList.revision`+`currentDevice`，不再因 roleAt 不通知而停留在旧设备 |
| 边界限制 | 未完全验证 | 搜索/多选/复制/删除/目录/设备切换未在最新构建逐项 PC 实点；视频/放大不拖出 |

### 1.9 安装到手机：改用本 fork 的 APK

| 功能 | 状态 | 说明 / 限制 |
|---|---|---|
| 设置「安装到手机」安装**本 fork 签名的 APK**，不再下载上游 release feed | 已实现 | `phone_install.rs` 删除 updater feed 与原版 `-android.apk` 下载；新 `fork_apk_file()` 优先 `NECTARLINK_FORK_APK`，否则 exe 旁 `fork-phone-app/*.apk`，再否则数据目录，缺失清晰报错、不回退上游 |
| `scripts/package.ps1` 打包时把 fork APK 放进 `fork-phone-app/` | 已实现 | 从 `NECTARLINK_FORK_APK` 或仓库旁 `fork-release/android/Nectarlink-<version>-release-arm64.apk` 取 |
| 边界限制 | 未完全验证 | 未在设置页实际点击安装验证；若手机已有上游签名正式版会签名冲突，沿用现有替换流程、不自动卸载 |

### 1.10 更新策略与签名

| 功能 | 状态 | 说明 / 限制 |
|---|---|---|
| 关闭上游自动更新（手动安装包升级） | 已实现 | `updater.rs` 的 `FORK_MANUAL_UPDATE=true`，`can_update()` 恒 false；安装器不再建更新任务 |
| 本地签名 release APK | 已实现（仓库外密钥） | 本地 keystore 保存在仓库外的本地目录，**不提交仓库**；证书摘要等见发布记录 |

## 2. Android 端

### 2.1 桌面时钟 / 滚动歌词

| 功能 | 状态 | 说明 / 限制 |
|---|---|---|
| 桌面时钟「滚动歌词」（PC 在线播放且开关开启） | 已实现 | 时钟缩小到右上，封面模糊暗化背景，当前行高亮居中发光，暂停/停止恢复普通时钟 |
| 前奏圆点指示（无文字/无进度条） | 已实现 | 当前播放位置在第一句歌词前时，滚动歌词首句之前显示 6 个居中圆球；圆点直径取首版 9dp 与上一版 19sp 的**面积平均值**：`LYRIC_INTRO_DOT_SIZE = sqrt((19²+9²)/2) ≈ 14.87sp`（随系统字体缩放，约 14.87dp，字体仍为 19sp），9dp 间距；按当前位置/首句时间推进，圆球从右到左逐颗缩小淡出；到首句时保留 56dp 占位避免布局跳变，圆点组 520ms 淡出+0.78 缩放，同时首句 800ms 缓动居中 + 550ms 高亮入场（圆点与首句交叉过渡）；减少动态时即时切换；无歌词/首句 0/位置或时长无效不显示；纯逻辑测试 `DeskIntroProgressTest` |
| 歌词翻译 | 已实现 | 16 个 `values*/strings.xml` 均加相关字符串；`LrcTest`、`LocalesTest`、`ThemeAndLocalizationTest` 通过 |
| 「横屏自动进入桌面时钟」设置开关 | 已实现（默认开） | `SharedPreferences("appearance")` key `auto_desk_in_landscape`，即时生效；`LandscapeDeskAutoTest` 通过 |
| 自动桌面选择当前 PC（选中非 Android PC → 第一台在线 → 第一台） | 已实现 | 已开的桌面不会被自动切 |
| 边界限制 | 未完全验证 | 未加入 SettingRow 搜索枚举（搜索搜不到该开关）；物理旋转传感器未测；部分 UI 仅编译/单测，未在最新构建点测 |

### 2.2 平板模式（**已删除，历史功能**）

> **平板模式是历史功能，已在最终版本中整体删除。** 下表仅作历史记录，当前代码不含该功能。

| 历史功能 | 状态 | 说明 |
|---|---|---|
| 平板模式（PadTrack 风格：触控板/四形态键盘/媒体胶囊/歌词/设置） | **已删除**（`4cfd142`） | 删除 `ui/tablet/**`、`TabletLogicTest.kt`、`values*/tablet_strings.xml`；`MainActivity` 删除 `ScreenRoute.Tablet`/`tabletPcId`/`onTablet` 等分支 |
| Home「平板模式」入口卡片 | **已删除** | `HomeCards` 移除对应 Tile，清理 HomeGrid/HomeScreen 参数链 |
| 全仓残留检查 | 已完成 | 搜索 `ui.tablet`/`ScreenRoute.Tablet`/`tabletPcId`/`onTablet`/`tablet_strings`/平板模式 无剩余 |

### 2.3 Android 签名 release

| 项目 | 状态 | 说明 |
|---|---|---|
| 本 fork 签名 release APK | 已实现（仓库外密钥） | 本地 keystore（仓库外）签名，`apksigner` v2 验证通过；因签名与上游正式版不同，不能覆盖上游正式版 |

## 3. 品牌独立（本次 KiteThread 改动）

| 项目 | 改动 |
|---|---|
| 品牌名称 | 用户可见产品名由 NectarLink 改为 **KiteThread / 鸢线互联**；明确“基于 NectarLink 的非官方修改版” |
| 原创图标 | 新做**风筝+线**几何标记（靛蓝/青绿/暖橙），落在 `assets/brand/`（`icon.svg`/`icon-flat.svg`/`icon-mono.svg`/`icon-512.png` + README）；Android adaptive icon（foreground/background/monochrome）与通知小图标 `ic_notification.xml` 已替换；PC 端 `desktop/app/src/mark.rs` 重绘并由 `build.rs` 生成 `.ico`、托盘/窗口图形；`Icons.qml` 内置 mark 路径与 Linux symbolic SVG 同步更新 |
| Android applicationId | `app.nectarlink` → **`app.kitethread`**；namespace 保持 `app.nectarlink.android`；debug 后缀 `.debug` → `app.kitethread.debug` |
| PC 安装包识别 | `phone_install.rs` 的 `PACKAGE` → `app.kitethread` |
| Android 版本号 | 仍为 **0.1.7**（未改动 `Cargo.toml` / 版本逻辑） |
| 安装器 | `DISPLAY`/`APP`/Setup 名/安装目录/卸载注册表名称 → KiteThread；内部 EXE 文件名（`nectarlink-desktop.exe` 等）保留 |
| 打包输出 | `scripts/package.ps1` 输出 `KiteThread-<version>-x64-setup.exe` |
| 链接 | 桌面 `Links.qml`、Android `StoreLinks`/`Links.kt` 的 repo/releases/issue 指向本 fork；上游作者 Discord/X/赞助不再呈现为本 fork 官方链接 |
| 文档 | 新增/更新 `README.md`、`README.zh-CN.md` 顶部横幅、`FORK-NOTICE.md`、`FORK-CHANGES.md`、`TRADEMARKS.md` |

### 3.1 并存与数据

- Android 旧包（`app.nectarlink*`）与新包（`app.kitethread*`）**applicationId 不同，可并存安装**，
  数据互不迁移（不同包即不同数据沙盒）。
- 桌面端安装目录/卸载注册表键改为 KiteThread，可与旧 Nectarlink 安装并存；二者数据目录
  沿用各自约定，不做自动迁移。

## 4. 已知限制 / 未验证项（汇总）

- 大量新 UI/交互（轮盘页渲染、照片弹窗搜索/多选/删除/目录、手机面板动画、歌词切歌观察、
  自动横屏、平板删除后的逐页回归）在最近构建上**只经过编译/单元测试/静态检查或早期版本点测**，
  未在最终相关构建上逐项人工验收；不要把单元测试当成交互验收。
- 网易云等无时间线播放器的「向后拖 seek」与过期报告无法区分；PC 应用在歌曲中段启动无法得知起点；
  未做 ±0.5s 仪器化测量。
- USB/adb 安装到手机需本机装有 adb 工具；若手机已装上游签名正式版，会签名冲突（不自动卸载）。
- 本仓库为浅 fork，**不与 upstream `main` 同步**；上游后续修复需手动合并。
