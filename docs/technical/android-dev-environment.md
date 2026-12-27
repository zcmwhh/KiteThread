# Android 开发环境（本机，2026-12-27）

本机 Android 手机端开发工具链已安装到 D 盘，用于后续给 NectarLink Android
APP 增加功能与真机调试。**本轮只搭建环境并验证当前代码可构建，没有改手机端
功能。**

## 已安装组件与位置

| 组件 | 版本 | 位置 |
|---|---|---|
| Android Studio | Rabbit 3 Patch 1 `2026.2.3.7`（build `AI-262.10968.63.2623.17261753`） | `D:\hbtools\android-studio`（含 JBR `25.0.4.1`） |
| JDK | JBR 25.0.4.1（项目 `compileOptions` 仍为 Java 17） | `D:\hbtools\android-studio\jbr` |
| Android SDK Platform | 37.1（`compileSdk 37.1`） | `D:\hbtools\android-sdk\platforms\android-37.1` |
| Build-Tools | 36.0.0（AGP 实际使用）与 37.0.0 | `D:\hbtools\android-sdk\build-tools` |
| Platform-Tools / adb | 37.0.4（adb 1.0.41 / 37.0.4） | `D:\hbtools\android-sdk\platform-tools` |
| NDK | 30.0.16248370 (r30) | `D:\hbtools\android-sdk\ndk\30.0.16248370` |
| Command-line Tools | 24.0.0（新版 `android` CLI + sdkmanager） | `D:\hbtools\android-sdk\cmdline-tools\latest` |
| Gradle | 9.9.3（wrapper 下载缓存；官方包经腾讯镜像下载，SHA-256 校验通过） | `D:\hbtools\gradle-home` |
| Rust Android targets | `aarch64-linux-android`、`x86_64-linux-android`（stable-x86_64-pc-windows-msvc） | `F:\hbtools\rustup` |
| cargo-ndk | 4.1.2 | `F:\hbtools\cargo\bin\cargo-ndk.exe` |
| 下载的原始归档 | 约 2.9 GB，保留供重装 | `D:\hbtools\android-dl` |

Android Studio 开始菜单快捷方式已创建（`Android Studio.lnk`）。

## 用户级环境变量（已写入）

`JAVA_HOME=D:\hbtools\android-studio\jbr`、`ANDROID_HOME=D:\hbtools\android-sdk`、
`ANDROID_SDK_ROOT=D:\hbtools\android-sdk`、`ANDROID_NDK_HOME=D:\hbtools\android-sdk\ndk\30.0.16248370`、
`GRADLE_USER_HOME=D:\hbtools\gradle-home`、`CARGO_HOME=F:\hbtools\cargo`、
`RUSTUP_HOME=F:\hbtools\rustup`、`RUSTUP_TOOLCHAIN=stable-x86_64-pc-windows-msvc`；
用户 PATH 追加了 JBR/SDK platform-tools/cmdline-tools/Android Studio/cargo bin。
在已有终端或脚本中可先执行 `. D:\hbtools\android-env.ps1`。

## 关键限制：项目路径必须为 ASCII

Android Gradle Plugin 拒绝包含非 ASCII 字符的项目路径；原始仓库路径
`F:\资产\工具资产\手脑互联\nectarlink` 无法直接构建 Android。已用 git
worktree 在 ASCII 路径建立构建/开发树：

- `D:\hbtools\nectarlink-android`（基于分支最新提交，含 build.gradle 的
  debug `applicationIdSuffix = ".debug"` 设置；`android/local.properties`
  写入 `sdk.dir=D:/hbtools/android-sdk`，该文件被 gitignore；工作树应与主仓库
  HEAD 保持一致）
- Android Studio 应打开 `D:\hbtools\nectarlink-android\android`
- 后续流程：产品代码在 main 仓库修改并提交，然后在 worktree 中
  `git reset --hard <commit>` 同步后构建；或在 worktree 内建 Android 分支开发，
  再合并回 main 仓库分支。不要直接在中文路径下运行 Gradle。

## Debug 变量与上一构建验证

- `android/app/build.gradle.kts` 已为 **debug** buildType 增加
  `applicationIdSuffix = ".debug"`：debug APK 包名 `app.nectarlink.debug`，
  可与手机上正式版（`app.nectarlink`）并存，不需要卸载正式版或清数据。
- 构建命令（worktree 根目录）：
  `scripts\android-dev.ps1 -Abi arm64-v8a -NoInstall -NoLogcat`
  或 `android\gradlew.bat --console=plain assembleGithubDebug -Pnectarlink.abis=arm64-v8a`
- 已成功构建产物：
  `D:\hbtools\nectarlink-android\android\app\build\outputs\apk\github\debug\app-github-debug.apk`
  （当前 58,531,342 字节；包名 `app.nectarlink.debug`、versionName 0.1.7、
  native-code `arm64-v8a`、Android Debug 证书签名；SHA-256
  `E8D4C5FFB65D56B48E6DF15CD68279EB7FB0A692575726342853E3DE05933545`）
- 构建耗时：首次 14m04s（含 Rust core 用 cargo-ndk 编译 7m14s），
  之后增量/clean 重建约 46–61 秒。
- 已把 SDK 管理的 `platforms/android-37.1-2` 合并回 `android-37.1`（含
  package.xml），Gradle 重新干净构建成功；`local.properties` 只留
  `sdk.dir`，NDK 通过 build.gradle 的 `ndkVersion` 定位，无 NDK 路径警告。

## 真机（REDMI K80 Ultra）安装与启动 — 待用户授权

- 已执行 `adb devices -l`，目前没有设备；**尚未安装/启动 debug APK**。
- 手机端需要：USB 调试打开、数据线连接、手机弹窗允许 RSA 调试指纹
  （HyperOS 若提示“USB 安装/安全设置”按提示允许；不 root/不刷机）。
- 识别到设备后运行：
  - 安装：`adb install -r D:\hbtools\nectarlink-android\android\app\build\outputs\apk\github\debug\app-github-debug.apk`
  - 或 `scripts\android-dev.ps1 -NoBuild -Launch`（worktree 根目录）
  - 启动后 `adb logcat` 检查无崩溃；debug 版是新身份 `app.nectarlink.debug`，
    需在 PC 端重新配对（通过 PC 端设备页/二维码/附近设备）。
- 说明：debug 版使用 Android Debug 签名；它与手机上的正式版 NectarLink 包名
  不同，所以可并存；正式版及其数据不受影响。

## 后续开发提示

- 手机端是 Kotlin + Jetpack Compose（`android/app/src/main/kotlin`），
  共享核心是 Rust（`core/nectarlink-ffi` → UniFFI）。只改 Kotlin/Compose 时
  不必动 Rust 绑定；改动 FFI 需 `python core/nectarlink-ffi/check-bindings.py --update`。
- Google 服务下载慢时：Android Studio/Gradle 可使用本机已缓存的
  `D:\hbtools\gradle-home`；官方包下载见 `D:\hbtools\android-dl`。
