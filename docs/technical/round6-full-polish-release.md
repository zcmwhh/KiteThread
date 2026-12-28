# 六轮：平板交互修正、歌词 seek 采样、照片增强、自动桌面开关与签名发布

## 1. Android 平板模式修正（`ui/tablet/**` + `tablet_strings.xml`）

- **进入默认触控板**：`TabletModeScreen` 初始 mode 固定 Touchpad，不再从
  `prefs.lastKeyboardMode` 恢复；会话内键盘按钮仍可打开上次键盘形态。
- **原子岛（媒体胶囊）**：
  - 展开态在内容之上、胶囊/按钮之下加全屏透明点击遮罩：点胶囊外空白可靠收起，
    不触发触控板手势、不抢胶囊/按钮点击；胶囊本体（收起行整行/展开主体）可
    展开或收起；6s 自动收回/停止播放淡出保留。
  - 播放/暂停/上一首/下一首/歌单/音量/静音/左键等 emoji 全部换为 `NectarIcons`
    矢量 + `Icon`；键帽/圆按钮/悬浮点也无 ▶⏸ 类 emoji。
  - 新增 `tabletCapsuleMetrics(widthDp, phone)`：手机/平板不同的封面（26/30，
    展开 44/52）、字号（12.5/13）、内边距、圆角（20/23，展开 26/30）、按钮
    26/28dp、第二行间距 4/8dp；竖屏第二行贴近顶栏（vPad 4dp、行 2 gap 2dp），
    不再大固定 padding；展开宽度按可用宽度；顶部槽真实测量后内容做 top inset。
- **手机比例取消键盘**：纯函数 `isPhoneRatio(widthDp,heightDp,maxAspect=1.8,
  minSideDp=600)`；手机比例隐藏右上“键盘”按钮（4→3：全屏/数字键盘/设置）、
  禁止进入键盘形态并强制触控板；尺寸/旋转变化时若当前为键盘形态回触控板；
  平板比例保留键盘按钮与四形态。触控板/数字键盘/HUD 不隐藏。
- **本地化/可访问性**：新增 `res/values/tablet_strings.xml`（英文默认）与
  `values-zh-rCN/tablet_strings.xml`（中文）覆盖按钮/媒体/设置/HUD/模式/键名；
  其它语言回退英文。圆按钮、播放暂停/上下首/歌单/静音、数字键盘键、键帽补
  contentDescription/Role.Button（空格/退格/回车用资源名）。
- 单测 `TabletLogicTest` **22 passed**（新增默认 mode/遮罩、图标常量、胶囊尺寸、
  手机比例判定等；完整日志 `F:\hbfork\android-round6-tests.log`）。未开模拟器
  逐帧看最新观感（手机 UI 在 K80 上因 PC 刚重启未重连，未进入最新平板界面）；
  这是本轮未完成验证项。

## 2. 歌词进度采样器

- `FallbackPositions` 增加 `last_reported`：上报落后兜底时钟 >1.5s 时，除非它
  与 elapsed 同步前进（`delta ∈ [0.75*elapsed, 1.25*elapsed]`，elapsed 1–15s），
  才认为是**真实向后 seek 后恢复**并重新锚定；停滞/慢速报告仍被拒绝。只有
  一次回溯样本不会立即信任，下一次按真实时间推进才确认。
- 新增测试：真实向后 seek 一次确认；按真实时间一部分前进的报告拒绝。PC media
  tests 现在 **20 passed**（`F:\hbfork\...` 见 `D:\hbrelease\media-tests.log`）。
- 仍未做：Windows 音频会话级位置积分；PC 应用在歌曲已过半后才首次启动时无法
  知道中段起点；没有仪器化 ±0.5s。本轮未改 Android 歌词读取（继续用 PC 发来
  的位置）；未重新做真机中途进入测量。

## 3. 照片无根弹窗增强 + 设备切换修复

- `WheelPhotosPopup.qml`：顶部 `WheelPopupSearch`（无服务端搜索：对已加载行的
  文件名/相册名本地过滤，可继续加载更旧）；多选模式（全选/清除、
  `Photos.selectionLimit()`、超限提示）；`Photos.copyItems(ids)` 复制；
  二次确认 `Photos.deleteItems(ids)`；保存目录用 `FolderDialog` +
  `Photos.chooseSaveFolder(url)`，查看器/选择条“保存到…”会保存并记住，显示当前
  `Photos.saveFolder`。普通模式拖出保留；多选模式禁用拖出（左键用于选择）。
  仍不搬手机文件区；搜索限已加载行；删除的最终确认/回收站由 Rust/手机处理。
- **设备切换修复**：根因是 `WheelSession.deviceRow → DeviceList.roleAt` 不通知，
  设备行重排时 deviceId/deviceName 绑定不重算。改为直接读 `DeviceList.revision/
  count + AppController.currentDevice` 并用 `DeviceList.deviceIdAt/deviceNameAt`，
  手机功能四模块+照片共用修复。
- qmllint 0 语法/未知类型/赋值错误（唯 missing-property 为既有的
  `Qt.styleHints.startDragDistance` 误报）；未在真实 PC 中逐项点击搜索/多选/
  复制/删除/目录选择、未重测设备切换后的弹窗（本轮未实机验证）。

## 4. 无根弹窗拖动边界/记忆

- `WheelPopupWindow.qml`：拖动时 clamp 到当前屏 `desktopAvailable` 工作区
  （shadowMargin/窗口尺寸、多显示器负坐标、跨屏按光标所在屏）；按 moduleId 在
  `AppController.wheelSettings` / `setWheelSettings` 的 `popupPositions` 记忆位置，
  再次打开 clamp 恢复；其它设置键保留。长按 350ms、短按不拖、closeButton 高 z、
  生命周期不变。qmllint 新增 3 处 AppController unqualified 属既有同类误报。
  离屏逻辑测试 clamp/负屏/记忆/阈值 ALL PASS；未在真实 PC 拖到边缘/重开验证。

## 5. Android 自动横屏桌面：当前 PC + 开关

- `HomeScreen` 新增 `onActivePcChanged`（默认 {}），activeDevice 非 Android 时
  上报 id；`MainActivity` rememberSaveable selectedPcId；`landscapeDeskTargetPcId`
  优先级：有效非 Android selectedPcId → 第一台在线非 Android → 第一台非 Android
  （Android 永不选）。自动桌面已开时不会自动切设备。
- 开关：设置 →「屏幕与控制」→「桌面时钟」分组的新行“横屏自动进入桌面时钟 /
  Open the Desk clock in landscape”，默认 true，SharedPreferences("appearance")
  key `auto_desk_in_landscape`，`Preferences.autoDeskInLandscape` StateFlow 即时生效；
  关闭不自动进入、不强制退出已开的桌面；竖屏主动退出抑制逻辑保留，开关开时
  竖→横可再次自动进。新资源 `auto_desk_strings.xml`（values + zh-rCN，其它语言
  英文 fallback）；未加入 SettingRow 搜索枚举，所以设置搜索暂时搜不到这一行。
- 单测 `LandscapeDeskAutoTest` **11 passed**；`SettingsLogicTest` 18/18、
  `SettingsSearchTest` 9/9（worktree D 编译/单测，已逐字节同步到 F）。
  **未重新在 K80 验证**当前选中 PC 切换后的自动目标/开关 UI/物理旋转（本轮时间
  用于编译和签名）；旧版自动进入/退出抑制/竖横循环在上一轮 K80 验证过。

## 6. 签名发布与回归脚本

- 本地生成 release keystore：`D:\hbtools\signing\nectarlink-release.jks`（RSA 4096，
  alias `nectarlink`，10000 天），环境 `D:\hbtools\signing\env.ps1`、密码文件
  `nectarlink-release-password.txt`（只在本地、不进仓库；**请备份**）。
  证书 SHA-256：`2bc73ef8568ec8fcf54b274dfd11957b778ad8c9f6da716584019d8bc0a60f68`。
- `D:\hbtools\build-android-release.ps1` 已用 `NECTARLINK_KEYSTORE`/password 成功
  构建 `assembleGithubRelease -Pnectarlink.abis=arm64-v8a`（BUILD SUCCESSFUL
  4m54s）；脚本因 Gradle daemon/输出句柄在后台等待被手动终止后已补 `--no-daemon`。
  为保险用 `apksigner verify --verbose --print-certs` 手工验证：Verifies（v2），
  signer DN `CN=Hand-Brain fork, OU=NectarLink, O=Local, L=Local, ST=Local, C=CN`，
  证书摘要与 keystore 一致。release APK 包名 `app.nectarlink`（不是 .debug）。
  **没有安装 release 到 K80**：手机已有官方签名不同的正式版，覆盖会签名冲突，
  且不能卸载正式版；release APK 仅归档并验证签名。
- 脚本：`D:\hbtools\android-regression.ps1`（单测集→arm64 debug 构建→可选部署）、
  工作区 `回归测试-Android.cmd`、`构建签名Release-Android.cmd`；`deploy-debug.ps1`
  沿用。新脚本已生成，本轮未完整跑一次 regression 脚本（直接跑了对应命令）。

## 7. 产物/边界

- PC release：exe **78,944,256 字节**，SHA-256
  `567225B6A1366BD1AF95A0DC9E22CCFA83AAEE6460352ADC3B0CD259A6FB2800`（已安装并启动
  PID 23680，`fork-release/Nectarlink` 同步）；安装包 **39,595,088 字节**，
  SHA-256 `6D52F9186032E188FEDB29FF6DA7DD77E791C65AA78CB68334699B694480AEA6`
  （`dist/Nectarlink-0.1.7-x64-setup.exe`）。
- Android debug APK：**61,387,814 字节**，SHA-256
  `A66DF6D5BAD461CA5887E5808CF17CEE344007AEAF84FF20313312702831D318`
  （已覆盖安装到 K80，Success/0.1.7；最新平板外观/自动桌面开关未在 K80 实机点测）。
- Android signed release APK：**37,119,795 字节**，SHA-256
  `C0253886750ABD89CC9AFB553C7549C0963207D2F40A9031F30E40BDE6823AA8`
  （`fork-release/android/Nectarlink-0.1.7-release-arm64.apk`，v2 签名验证通过）。
- 本轮主要只验证编译/单测/签名/PC 安装启动；大量新 UI 交互（平板默认触控板、
  胶囊遮罩、无 emoji、手机比例三按钮、照片搜索/多选/复制/删除/目录、弹窗拖动
  边界/记忆、自动桌面当前 PC/开关）**未在最新构建上实际点测**，需下一轮真机/PC
  验收；不要把单测/静态检查当成这些交互的实测。
