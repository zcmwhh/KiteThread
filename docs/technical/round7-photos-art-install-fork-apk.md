# 七轮：轻量模式照片、桌面时钟旧封面、安装手机改用 fork APK

## 1. 轻量模式照片弹窗空列表

- 根因：`WheelPopupWindow.qml` 的 Loader 在 `onLoaded` 才给内容设置
  `item.deviceId = Qt.binding(...)`，晚于 `WheelPhotosPopup.qml` 的
  `Component.onCompleted`。组件完成时 deviceId 为空，`Photos.open(deviceId)`
  没有执行；正常模式有主窗口 PhotosPage 已经打开画廊，轻量模式没有主窗口，
  因此只剩“全部照片”和保存目录，网格/相册为空。
- 修复：`WheelPhotosPopup.qml` 的 `onDeviceIdChanged` 中，deviceId 非空时再次
  `Photos.open(root.deviceId)`。`Photos.open` 对已加载/加载中的同设备是 no-op，
  不会重复加载；onLoaded 绑定触发 onDeviceIdChanged，因此轻量模式也会启动加载。
- 验证边界：PC 构建/安装成功；已在实际 PC 上完成代码路径核对，未在最新构建
  重新用真实轻量模式+快捷键点测（PC 重启后手机连接未建立，无法确认有内容）。

## 2. 桌面时钟模糊背景/播放器封面偶尔是上一首

- 根因（间歇性）：播放器先发布新曲 title/artist/album，而 SMTC 的 Thumbnail
  流还短暂是上一首。`media_sessions.rs` 的 `ArtCache::get` 在第一次看到新
  track key 时立刻读 thumbnail，并把旧 bytes 以**新 track key** 入内存/磁盘
  缓存；之后新图到达也不会再读，于是该曲一直贴上一首的封面/模糊背景。
- 修复：
  - 新 track 第一次 lookup 且有 SMTC thumbnail 时，先记 `(1, None)` 并返回
    None，等 400ms 重试再读（`needs_retry` 本来就会触发 400ms 重查），让
    SMTC 缩略图有机会更新。
  - `art_homes` 记录已接受 artwork hash 所属 album key；若新曲读到的 hash
    曾在其它 album/未知 album 下接受过，则判定为上一首旧缩略图，拒绝缓存、
    保留占位并继续重试。同一 album 的共享封面仍正常接受并只读取一次。
  - 磁盘缓存目录从 `cache/art` 改为 `cache/art-v2`，避免旧版本已写下的错误
    封面继续污染。没有确认的新封面显示占位（null），不显示上一首。
  - 覆盖：歌词模糊背景（`DeskLyricBackdrop(activePlayer.artwork)`）与
    NowPlayingStrip 的 `summary.artwork` 都来自同一 PC artwork 快照/artKey，
    PC 端修正后两者一起切换；Android PcMedia 每个 snapshot 用 artKey 成对
    取图，没有额外把旧图挂到新 title 的路径。
- 单测：`a_stale_thumbnail_from_the_previous_track_is_not_cached_for_the_next_one`
  （两次旧图拒绝→新图接受）、`the_same_album_cover_is_still_reused_and_read_once`、
  更新 `artwork_is_read_once_per_track`（首次延迟再读）。
  验证状态以最终测试日志为准（见下方“验证”）。
- 未实测：没有在本轮用真实音乐播放器切歌观察桌面时钟（时间用于构建/签名/
  删除平板模式）。

## 3. 设置 → 安装到手机：改用我们的 fork APK，不再下载原版

- `phone_install.rs` 删除 `latest_apk()` 走 `updater::channel()`+`feed::fetch()`
  的路径，以及 `http::download` 原版 APK；不再回退 GitHub。
- 新 `fork_apk_file()`：优先 `NECTARLINK_FORK_APK`（本地文件），否则在
  PC exe 同目录的 `fork-phone-app/*.apk`，再否则数据目录的 `fork-phone-app`；
  找不到时返回清晰错误，不下载原版。
- `phone_app()` 把本地 fork APK 拷入 `cache/phone-app/`，SHA-256 校验后再交给
  现有 adb 安装流程；版本取 PC `CARGO_PKG_VERSION`（同版本 0.1.7）；仍检查
  `app.nectarlink` 包名/安装/更新/替换流程。
- `scripts/package.ps1` 在 Stage 阶段把 `NECTARLINK_FORK_APK`（或仓库旁
  `fork-release/android/Nectarlink-<version>-release-arm64.apk`）复制到
  `Nectarlink/fork-phone-app/`，NSIS 安装包随之携带。本轮实际打包的
  `fork-release/Nectarlink` 与 `C:\Program Files\Nectarlink\fork-phone-app\`
  均存在 `Nectarlink-0.1.7-release-arm64.apk`。最终在移除平板模式后重新签名的
  signed release APK 为 37,060,999 字节、SHA-256
  `926E312CDBE0CF50BF477517E120177B8DAAAE7AF77DA95135FB326D27516096`（不含
  平板模式；安装后的内置 APK 与便携包均为此哈希）。
- 说明：K80 上已有上游签名正式版时，我们的 signed release 仍是不同证书，
  直接覆盖会签名冲突；沿用页面既有的“替换”流程（可能需卸载旧版并丢数据），
  不会自动卸载。没有在页面实际点击安装（当前 PC 与手机连接未建立）。

## 4. 产物与验证

- PC exe：78,841,856 字节，SHA-256
  `C41AE78BAFDAEED3B437ED4E9019A0997ABFB13DA82E1052CE6A649D8C007407`
  （已安装并启动，PID 17060，便携包同步；含内置 fork APK，157→192.3 MB stage）。
- PC 安装包：48,070,347 字节，SHA-256
  `63C4EAE982B8AC5CE69DC846C6E996ECC009D13B348A4495AE95703F51072928`
  （`dist/Nectarlink-0.1.7-x64-setup.exe`；因内置 signed release APK 而增大；
  `-SkipBuild` 重打包后的最终安装版，含平板模式移除后的新 release APK）。
- 照片/封面/安装源改动编译通过，PC package PACKAGE_EXIT=0；media tests 最终
  **22 passed; 0 failed**（`D:\hbrelease\media-tests.log`），包括滞后旧缩略图
  拒绝、同 album 共享封面、首次延迟读取等；`phone_install` 的旧 feed 测试已删除，
  未新增本地 APK 解析测试。
- **未验证边界**：轻量模式快捷打开照片的真实界面、真实曲目切换后的封面、
  “安装到手机”页面实际显示/点击安装、fork APK 校验失败时的 UI 文案，均只做了
  代码/构建/文件哈希验证，没有完成实机把玩。
