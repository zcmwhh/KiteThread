# 八轮：移除 Android 平板模式

用户决定舍弃平板模式，代码一并删除；这是在第 7 轮 PC 修复之后独立提交的变更。

## 删除

- 整个 `android/app/src/main/kotlin/app/nectarlink/android/ui/tablet/` 包
  （TabletModeScreen、TabletMedia、TabletKeyboard、TabletNumpad、TabletLyrics、
  TabletSettings、TabletMode）。
- `android/app/src/test/kotlin/app/nectarlink/android/ui/tablet/TabletLogicTest.kt`
  及空目录。
- 资源 `res/values/tablet_strings.xml`、`res/values-zh-rCN/tablet_strings.xml`。
- `MainActivity.kt`：`ScreenRoute.Tablet`、`tabletPcId`、`tabletDevice`、
  `tabletDevice != null -> ScreenRoute.Tablet(...)`、`is ScreenRoute.Tablet`
  整个 composable 分支、`onTablet` 回调传递、`clearSubScreens` 中 tablet 清理。
- Home 入口链路：`HomeCards.kt` 的 Control 卡片“平板模式”Tile（及 `onTablet`
  参数）、`HomeGrid.kt`/`HomeScreen.kt` 的 `onTablet` 参数与传递。
- 全 `android/app/src` 搜索 `ui.tablet|ScreenRoute.Tablet|tabletPcId|onTablet|
  tablet_strings|R.string.tablet|TabletModeScreen|TabletLogic|lastKeyboardMode|
  tablet_key_|平板模式` 无剩余匹配。

## 保留

- 共享的 `LocalReducedMotion`（ui/theme）、NectarIcons、一般设备类型
  `DeviceKind.TABLET` / 配对 Android 设备卡片、Remote 对手设备触控板模式等
  不是本功能专属，全部保留。
- 桌面时钟、自动横屏桌面及开关、Remote、Deck、歌词、照片、普通 Home 功能
  未改动。
- 历史 round4/5/6 文档保留为历史记录；只在本轮 RELEASE-NOTES 说明删除。

## 验证

- 同步到 `D:\hbtools\nectarlink-android` 后：
  - `testGithubDebugUnitTest --tests LandscapeDeskAutoTest --tests LrcTest
    --tests LyricsCacheTest --tests LocalesTest --tests ThemeAndLocalizationTest
    --tests SettingsLogicTest --tests SettingsSearchTest`：BUILD SUCCESSFUL（2m2s）。
  - `assembleGithubDebug -Pnectarlink.abis=arm64-v8a`：BUILD SUCCESSFUL（35s）。
- 新 debug APK：**61,377,714 字节**，SHA-256
  `D3EA0D5AEAFD461DF00626A111202D29421F037D4C2B8B6968C2EE7B516502B1`
  （`fork-release/android/Nectarlink-0.1.7-debug-arm64.apk`），已覆盖安装到 K80
  （Success/versionName 0.1.7，保留配对/数据）。
- K80 启动后 UIA：`has_tablet_mode_text=False`；Control 卡片仅显示
  “控制电脑 / Deck / 桌面时钟 / 摄像头”等，平板模式入口消失。PC 当时离线，
  仅验证离线状态；未在 PC 在线状态再次截图/未逐页回归桌面时钟、Remote、Deck。

## 限制

- 平板模式相关代码已全部删除，无法恢复；若以后需要只能从历史提交
  `ba5ebaa` 之前找回。
- Android 版本号未变（0.1.7）；在删除平板模式后已重新构建并签名 release APK：
  37,060,999 字节，SHA-256
  `926E312CDBE0CF50BF477517E120177B8DAAAE7AF77DA95135FB326D27516096`，
  已通过 apksigner（v2）验证，无 `tablet_key_space` 字符串；已归档到
  `fork-release/android/Nectarlink-0.1.7-release-arm64.apk`，并重打包进最终 PC
  安装包（48,070,347 字节，SHA-256 `63C4EAE9…072928`）与
  `C:\Program Files\Nectarlink\fork-phone-app\`。该 release 只做了签名/内容
  哈希检查，未安装到手机（与 K80 已装正式版签名不同）。
