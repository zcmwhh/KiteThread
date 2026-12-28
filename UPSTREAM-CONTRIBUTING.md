# 向上游 NectarLink 贡献的现状与做法

本文件记录 2026-12-28 对四项候选修复的检查结果。**没有提交上游 PR，也没有伪造 DCO 签名。**

## 检查结果

- 上游 `main` 检查时最新提交：`18229b63`（upstream 已到 v0.1.8 nightly 系列）。
- KiteThread 的基线是上游 `v0.1.7`（`b2ec322d`）；本仓库是浅 fork，**没有和
  upstream `main` 同步**。
- 四个候选里：

  | 候选 | 在上游 main 的状态 | 能否作为 bug 修复 PR |
  |---|---|---|
  | `WheelSession.qml` 设备切换后仍用旧设备 | 上游没有 `desktop/app/qml/wheel/**`；快捷轮盘/无根弹窗是本 fork 的功能 | 不能。这是整个功能，不是小修复；不应冒充通用 bug fix |
  | `WheelPhotosPopup.qml` 轻量模式 `deviceId` 晚绑定 | 同上，上游没有 `WheelPhotosPopup.qml` | 不能，来源同上是 fork 专属功能 |
  | `media_sessions.rs` ArtCache 上一首旧封面 | 上游已重构为 `win/media_sessions/art.rs`，并有 `COVER_SETTLES` /
    "read until it settles" 的专门处理和测试（`tests.rs`） | 不能直接提交本 fork 的旧实现；若发现新边界需先在 upstream 最新实现上单独复现、适配和测试 |
  | 歌词 `FallbackPositions` 向后 seek 判定 | 上游 `win/media_sessions/timelines.rs` 没有 `FallbackPositions`；兜底时钟是本 fork 增加的逻辑 | 不能作为上游 bug 修复；只能作为功能提案先讨论 |

因此本轮**没有可干净 cherry-pick 到 upstream/main 的现成 PR**。强行把 fork 专属
功能或旧文件补丁提上去会污染上游、也无法通过上游评审。后续若发现上游共享代码中
的真实 bug，再按下面的最小流程准备。

## 以后准备上游 PR 的流程

1. 用 `git fetch` 取得最新 `upstream/main`，单独建一个从它切出的分支；**不要把
   `kite-brand` 的功能/名字/图标/applicationId 带进去**。
2. 大的功能先在上游 Discussions/Issue 讨论（见上游 `CONTRIBUTING.md`）；小的
   bug 从最小复现和最小改动开始。
3. 每个 commit 用真实的 GitHub 身份签名（本仓库当前为
   `zcmwhh <zcmwhh@users.noreply.github.com>`）：

   ```sh
   git commit -s -m "fix(windows): ..."
   git rebase --signoff upstream/main   # 若之前漏签
   ```

4. 只包含相关文件、测试和必要文档；不带本地路径、个人脚本、keystore、
   KiteThread 品牌/包名、`FORK-NOTICE.md` 等。
5. 按上游要求跑检查：`./scripts/check.ps1`（至少对应平台/模块测试），并在 PR
   正文写明：问题、复现步骤、改动、测试设备/系统、已知限制。

## 可继续观察的真实上游候选

- 上游 `win/media_sessions/art.rs` 的 `COVER_SETTLES` 允许最长 3 秒的旧封面
  过渡；如果在真实 app 上仍能复现“缩略图晚于 3 秒才更新，旧图被永久缓存”，
  应在 upstream 最新代码上补一个**最小的 album/hash 保护**和测试，再单独提 PR。
- 本 fork 的歌词兜底时钟、快捷轮盘、无根照片弹窗属于产品功能，适合作为
  Discussion/Feature 提案或独立 fork 的功能，不要直接包装成 PR 修复。

## 当前 GitHub 状态

- 公开 fork：<https://github.com/zcmwhh/KiteThread>（parent：
  <https://github.com/thtbee/nectarlink>）
- 上游仓库默认分支仍是上游 main；KiteThread 的品牌发布分支是 `kite-brand`。
- 本文件不会作为上游 PR 的内容；它是 KiteThread 自己的贡献说明。
