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
  （最终歌词版 61,376,654 字节；包名 `app.nectarlink.debug`、versionName 0.1.7、
  native-code `arm64-v8a`、Android Debug 证书签名；SHA-256
  `DA4B35D4F9AFFD9A1AB834F035304B5749F7AFBCC2F4CE754CE3435B456969B1`；
  已归档为 `fork-release/android/Nectarlink-0.1.7-debug-arm64.apk`）
- 构建耗时：首次 14m04s（含 Rust core 用 cargo-ndk 编译 7m14s），
  之后增量/clean 重建约 46–61 秒。
- 已把 SDK 管理的 `platforms/android-37.1-2` 合并回 `android-37.1`（含
  package.xml），Gradle 重新干净构建成功；`local.properties` 只留
  `sdk.dir`，NDK 通过 build.gradle 的 `ndkVersion` 定位，无 NDK 路径警告。

## 真机（REDMI K80 Ultra）— 不稳定，最终歌词版待重装

- 早期（环境验证阶段）debug 版曾成功安装到 K80（`app.nectarlink.debug` 与
  正式版并存），之后 USB 连接频繁掉线/锁屏后 adb 无响应，**最终歌词版尚未
  在 K80 真机上重装/验证**；请勿把模拟器验证当作真机验证。
- 观察到的掉线原因：HyperOS 锁屏会暂停/挂起 adb（`adb shell` 卡住、重启 adb
  后 offline）；数据线/接口有时完全没有 Redmi USB 设备（不是驱动/授权）；
  重启 adb、切换无线调试会再次触发“允许 USB 调试”弹窗。建议开发者选项打开
  “停用 adb 授权超时功能”“USB 调试（安全设置）”“USB 安装”，真机测试时
  保持解锁亮屏并插充电；开发者选项的“USB 安装管理”只是列表页，没有开关。
- 更稳定路径：用 Android 模拟器做开发/回归（见下）；真机可改走同一稳定
  Wi‑Fi 下的“无线调试”（配对一次后 `adb connect IP:端口`），或换数据线/
  主板后置 USB 口。调试时避免频繁 `adb kill-server`。
- 手机安装/授权需要用户在手机端确认；不要在锁屏时发 `adb install`。

## Android 模拟器（2026-12-27 补充）

真机不稳定后，按用户同意改用官方 Android 模拟器验证歌词界面：

- Emulator `37.3.10`（`D:\hbtools\android-sdk\emulator`）
- 系统镜像 `system-images;android-37.2;google_apis;x86_64`（API 37.2 / Android
  17）手动解压到 `D:\hbtools\android-sdk\system-images\android-37.2\google_apis\x86_64`
  （官方 zip SHA-1 `3bb0633af633263a067acfcb31ddc957bdea7656` 校验通过；
  Android CLI 下载卡住后直接用官方包；按官方 sys-img XML 生成了本机
  `package.xml`，avdmanager 可识别）
- 硬件加速：`Android_Emulator_Hypervisor_Driver` AEHD 2.2，服务 `aehd` 运行；
  `emulator-check accel` 返回 `AEHD (version 2.2) is installed and usable.`
- AVD：`NectarLink_API37`（pixel_7，x86_64，Google APIs，Android 17.0），
  `ANDROID_AVD_HOME=D:\hbtools\android-avd`
- **轻量启动命令**（本机 15.7GB 物理内存，实测 4GB/4 核 + swiftshader 配置
  在重启模拟器时整机卡死并强制重启；之后改用以下 2GB/2 核配置完成验证）：

  ```powershell
  $env:ANDROID_AVD_HOME = 'D:\hbtools\android-avd'
  D:\hbtools\android-sdk\emulator\emulator.exe -avd NectarLink_API37 `
    -no-window -no-audio -no-boot-anim -gpu swiftshader_indirect -no-snapshot `
    -memory 2048 -cores 2 -dns-server 223.5.5.5,8.8.8.8
  ```

  - 启动前确认旧的 `emulator/qemu-system-x86_64` 已退出；不要 kill 后 4 秒就
    重新启动第二个实例。启动后主机空闲内存约 3–4GB（运行 Edge/网易云后更低），
    请先关闭其它占用大的程序。
  - 默认 DNS `10.0.2.3` 在本机曾解析失败；带 `-dns-server 223.5.5.5,8.8.8.8`
    启动并等网络就绪（约 30–60 秒）后可解析 `music.163.com`（ping 的 ICMP 仍
    可能 100% 丢包，但 HTTP/HTTPS 可用）。
  - 无窗口运行时用 `adb -s emulator-5554 shell screencap -p /sdcard/x.png` +
    `adb pull` 取截图（PowerShell `>` 重定向可能破坏 PNG 二进制，勿用）。
  - 模拟器里的 `app.nectarlink.debug` 曾与 PC（设备名“凸”）配对，通过 PC
    的配对二维码解码得到 `nectarlink://pair?...`，再用
    `adb shell am start -a android.intent.action.VIEW -d '<链接>' app.nectarlink.debug`
    发给模拟器并确认（注意 shell 里必须给链接加单引号，否则 `&` 会被截断）。
  - 验证完成后用 `adb -s emulator-5554 emu kill` 停止，勿在测试期间重启。

## 后续开发提示

- 手机端是 Kotlin + Jetpack Compose（`android/app/src/main/kotlin`），
  共享核心是 Rust（`core/nectarlink-ffi` → UniFFI）。只改 Kotlin/Compose 时
  不必动 Rust 绑定；改动 FFI 需 `python core/nectarlink-ffi/check-bindings.py --update`。
- Google 服务下载慢时：Android Studio/Gradle 可使用本机已缓存的
  `D:\hbtools\gradle-home`；官方包下载见 `D:\hbtools\android-dl`。
- 4GB/4 核模拟器重启时发生过一次整机强制重启（Windows `Kernel-Power 41`，
  无 minidump，不能确定根因）；之后统一用 2GB/2 核轻量配置。

## 一键部署脚本（2026-12-28）

- `D:\hbtools\deploy-debug.ps1`（`D:\hbtools\deploy-debug.cmd`；工作区 `部署手机调试版.cmd`）：
  自动优先选在线实体设备；没有时 `adb mdns services` 找无线调试地址并 connect；增量
  `assembleGithubDebug -Pnectarlink.abis=arm64-v8a`（`-NoBuild` 跳过）；`adb install -r -d`
  覆盖 `app.nectarlink.debug`（同 debug 签名/包名，保留配对、设置与数据）；启动并抓
  最近 300 行 fatal；打印 versionName。`-Serial emulator-5554` 指定模拟器；
  `-NoLaunch` 只安装不启动。
- 已实测：K80 无线 ADB（`adb-OVXS..._adb-tls-connect._tcp`）上 `-NoBuild` 覆盖安装、
  启动与 logcat 检查成功；最终 APK 也通过 `-NoBuild -NoLaunch` 安装成功。
- K80 上 `app.nectarlink.debug` 的照片权限已通过 `pm grant READ_MEDIA_IMAGES/
  READ_MEDIA_VIDEO/READ_MEDIA_VISUAL_USER_SELECTED` 授予（供 PC 照片弹窗测试）。
