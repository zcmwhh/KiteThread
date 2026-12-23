# Wheel phone popups

轮盘四个手机模块（通知 / 消息 / 通话 / 应用）的“无根弹窗”QML 框架与紧凑内容。
只新增文件；没有改动 `App.qml`、`MainWindow.qml`、`pages/*`、`build.rs`、Rust 或 QuickWheel。
所有数据都来自现有 bridge 单例（`NotificationModel/NotificationList`、`Messages`、
`PhoneCall`、`Mirror`、`DeviceList`、`AppController`、`Preferences`），没有假数据。

## 文件

| 文件 | 作用 |
|---|---|
| `WheelPopupController.qml` | **推荐入口**。App.qml 持有的生命周期管理者：同一时间只有一个弹窗；`open(...)` / `close()`；关闭后 `destroy()`。 |
| `WheelPopupWindow.qml` | 独立顶层窗口壳：`Qt.Tool | FramelessWindowHint | WindowStaysOnTop`、透明背景、圆角主题面板 + 阴影、标题栏（模块图标/标题/手机名/关闭按钮）；按 `moduleId` 载入内容；Esc/失焦/关闭 → `closeRequested(reason)`。 |
| `WheelNotificationsPopup.qml` | `moduleId = "notifications"`：`NotificationItem` 列表 + 搜索 / 暂停弹窗 / 清空确认 / 撤销 / 权限空态；复用 `NotificationAppSheet`、`NotificationImageSheet`。 |
| `WheelMessagesPopup.qml` | `moduleId = "messages"`：会话列表（搜索、未读数、应用标签）、打开会话（气泡、Load older）、回复框（草稿）、新建短信。 |
| `WheelCallsPopup.qml` | `moduleId = "calls"`：活动通话（真实 `CallCard`）、最近通话 / 联系人（`Segmented` 切换、搜索、回拨、刷新）、号码输入 + Call。 |
| `WheelAppsPopup.qml` | `moduleId = "apps"`：`Mirror.apps` 应用网格（搜索、头像/图标回退、已打开标记、关闭状态）、刷新、加载/失败/空态、权限/不可用说明。 |
| `WheelPopupSearch.qml` | 弹窗共用搜索框（与页面同配色、焦点环、hint）。 |
| `WheelPopupEmpty.qml` | 弹窗共用空态 / 不可用态（图标圆底、标题、正文、可选 `LockChip`、可选一个动作按钮）。 |
| `README.md` | 本文件。 |

## build.rs 登记（需要 lead 加；我没有改 build.rs）

`desktop/app/build.rs` 顶部的 `QML: &[&str]` 常量里加入：

```rust
"qml/wheel/popups/WheelAppsPopup.qml",
"qml/wheel/popups/WheelCallsPopup.qml",
"qml/wheel/popups/WheelMessagesPopup.qml",
"qml/wheel/popups/WheelNotificationsPopup.qml",
"qml/wheel/popups/WheelPopupController.qml",
"qml/wheel/popups/WheelPopupEmpty.qml",
"qml/wheel/popups/WheelPopupSearch.qml",
"qml/wheel/popups/WheelPopupWindow.qml",
```

（不是 singleton，**不要**放进 `QML_SINGLETONS`；不用改 qrc 列表。`WheelPopupWindow` 通过
`Qt.resolvedUrl("Wheel*Popup.qml")` 找内容，qrc 路径与 QML 列表的相对路径一致即可。）

## App.qml 接入

App.qml 根是 `QtObject`，没有默认属性，所以用一个具名属性持有（名字按你的风格改）：

```qml
readonly property WheelPopupController phonePopups: WheelPopupController {}
```

在轮盘选中手机功能、**轮盘窗口隐藏之后**调用：

```js
// moduleId: "notifications" | "messages" | "calls" | "apps"
app.phonePopups.open(moduleId, deviceId, deviceName, anchorX, anchorY)
```

- `deviceId`：轮盘当前手机 id。**可以为 `""`**：弹窗仍会打开，内容显示无设备 / 配对提示，不会打开主窗口。
- `deviceName`：只用于显示（header 副标题、搜索提示、部分空态文案）。`""` 时 header 显示 “No phone selected”。
- `anchorX/anchorY`：逻辑坐标（轮盘中心或光标）。弹窗从该点向右放（`anchorGap: 18`），放不下翻到左侧，
  垂直居中，并 clamp 到锚点所在屏幕（含负坐标的扩展屏）；锚点省略或 `NaN` → 主屏居中。
- 弹窗总尺寸 = 面板 + 四周 22px 透明阴影边；默认面板：

  | moduleId | 宽 | 高 |
  |---|---|---|
  | `notifications` | 420 | 600 |
  | `messages` | 440 | 620 |
  | `calls` | 420 | 620 |
  | `apps` | 440 | 600 |

  想统一改：`phonePopups.preferredWidth = 460` / `preferredHeight = 680`（>0 生效，开新弹窗时采用）。
- 只存在一个弹窗：再次 `open(...)`（同模块或别的模块）会先把旧的隐藏并 `destroy()`，再建新的。
  旧的 `popupClosed("replaced")` 不会发；`popupOpened(moduleId)` 会发。
- `phonePopups.close()` → 等价于弹窗 `dismiss("programmatic")`，也走 `popupClosed`。
- 只读：`opened`、`moduleId`、`deviceId`、`deviceName`、`popup`（不要持有它）。
- 信号：`popupOpened(moduleId)`、`popupClosed(moduleId, reason)`（仅供日志/状态，不需做任何事；资源已经释放）。

所有关闭路径都会先 `hide()` 再由 controller `destroy()`：

| reason | 触发 |
|---|---|
| `"escape"` | Esc（内容没消费时冒泡到窗口根 `FocusScope`） |
| `"focusLoss"` | 弹窗失去激活（约 140 ms 宽限，避免换焦点抖动） |
| `"close"` | header 的关闭按钮 |
| `"windowClose"` | Alt+F4 / 系统关闭（`onClosing`，允许关闭并回调） |
| `"notActivated"` | 约 1.7 s 内始终没拿到键盘焦点（避免留下僵尸弹窗） |
| `"programmatic"` | `phonePopups.close()` |
| 其它 | `popup.dismiss("...")` 透传 |

窗口语义：`Qt.Tool | Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint`，**不**设
`WindowDoesNotAcceptFocus`；显示后 `show()/raise()/requestActivate()`，激活时把焦点交给内容
（搜索框/回复框/拨号框）；不创建/显示/激活主窗口，不改变已打开的镜像窗口。

`WheelPopupWindow` 也可单独用（不经过 controller）：`createObject` → 连接 `closeRequested`
→ `present(anchorX, anchorY)` → 回调里 `destroy()`。每个实例只 `present()` 一次。

## 每个模块复用什么、没做什么

### notifications
- 私有 `NotificationModel { deviceFilter: ...; search: ... }` 实例负责列表 / 搜索；**不改**
  `NotificationList.search` / `.deviceFilter`（主通知页的过滤不受影响）。无设备时用非法 deviceFilter
  保证列表为空。
- 行委托就是 `NotificationItem`（与主页相同的分组、内联回复、动作、OTP、Live 更新、删除）；
  行内动作仍走全局 `NotificationList` 单例（和主页行为一致）。`NotificationAppSheet` /
  `NotificationImageSheet` 直接复用。
- 复用：暂停弹窗（`AppController.notificationsPaused` / `toggleNotificationsPaused()`）、清空确认
  （`feed.dismissAll(deviceId)`）、撤销（`feed.undoLabel` / `undoDismiss()` / `clearUndo()`）、
  “Windows notifications are off / Turn on”、feature 权限/开关空态与 `LockChip`。
- 未做：整页的“How to turn on”（`AppController.currentPage="guide"`）、`Open device settings`
  （`triggerHighlight("settings:notifications")`）、`Pair a phone` 按钮——这些都会切主窗口页面，
  所以紧凑版只给同等文案的提示；没有搜索/筛选历史由页面切换保留的细节。

### messages
- 会话列表：`Messages.threads` / `status` / `hasChatThreads`；搜索用 `AppController.textMatches`
  （同页面字段）；行有头像/首字母、应用标签、未读/新消息数字、时间、snippet（群聊补 lastSender）。
- 会话：`Messages.openThread(id)`；消息列表 `Messages.messages`（新→旧 + `BottomToTop`，新的贴底）；
  `more` / `loadingOlder` / `loadOlder()`；文本气泡、图片缩略图（`RoundedImage`）、语音条提示、
  `failed/pending` 状态；群聊 sender。
- 回复：`Messages.send(text)`，`sending`、`currentIsChat/currentCanReply/currentAppName`、`canGroup`、
  `sims` 未单独显示（沿用桥当前 SIM）；草稿 `Messages.draft/saveDraft`（key = `device|thread`）。
- 新建：`toInput`（号码）+ 正文 → `Messages.sendTo(to, body)`（单收件人；没有联系人补全/多收件人/附件）。
- **共享单例注意**：`Messages` 只有一个 `device`/`thread`/`messages`。打开前快照
  `Messages.device`、`Messages.thread`，关闭时（`Component.onDestruction`）恢复先前的 device / thread
  （原先没有 thread 则 `closeThread()`），并保存草稿、`_releasing` 防止回调递归。弹窗**不调用**
  `Messages.setOnScreen`（它是全局阅读标记，归主页面所有）——因此在弹窗里看完一条会话**不会**
  触发桥的“在手机上标已读”。若需要，建议的桥接改进见下。
- 未做：长按多选 / 标记 / 归档 / 删除 / 附件（MMS/表情/语音）/ 应用过滤 chip / 归档区 /
  `composeTo` 跳转 / 联系人收件人建议。

### calls
- `PhoneCall.open(deviceId)`（页面同样在进入/换手机时做）；关闭时若之前 `PhoneCall.device`
  非空且不同，恢复它。`PhoneCall.refresh()`。
- `CallCard` 原样复用（活动通话时显示；`PhoneCall.active && PhoneCall.device === deviceId`）。
- Recent：`PhoneCall.callLog`、`logStatus`、`moreLog/loadingOlder/loadOlder()`；行有头像/首字母、
  missed 高亮、方向图标语义（用文字：Missed/Outgoing/Declined/Incoming）、时长、时间、回拨按钮。
- Contacts：`PhoneCall.contacts`、`contactsStatus`；主号码 + 标签；行点按填号码、按钮拨号。
- 拨号：`PhoneCall.dial(number)`、`canDial/dialing`；输入框 Enter / Call 按钮。
- 搜索：`AppController.textMatches`（同页面的 name/number 字段）；`Segmented` 切换 Recent/Contacts。
- 空态/无设备/离线/权限状态文案逐字取自 `CallsPage.qml`；failed 提供 `Try again`（`PhoneCall.refresh()`）。
- 未做：拨号盘 3×4 键盘（活动通话里的键盘在 `CallCard` 内有）、联系人详情面板、复制号码 /
  从行发短信的按钮、短信跳转（`textRequested`）、HFP 配对按钮（`CallCard` 仍显示其状态行）。

### apps
- `Mirror.loadApps(deviceId)`（`appsDevice !== deviceId || appsState=="" || failed` 时）、
  `Mirror.apps` / `appsState` / `appsError`、`Mirror.startApp(deviceId, key, label)`。
- `feature = AppController.featureState(deviceId, "mirroring.app_windows")`，`canOpen` =
  `available|partial`；另有 `mirroring.app_manage` → 只显示 `whyNoWindows` 说明（与页面同文案）。
- 网格：`GridView` + `Avatar` 图标回退、`Image` 应用图标、已打开点（`Mirror.windows` 中
  `device == deviceId && app && appKey/pkg && phase != "ended"`）、`off` 置灰 + “Off”。
- 搜索：`AppController.textMatches(query, pkg, label)`；Enter 打开第一个结果；刷新。
- 空态/加载/失败（`Mirror.appsError` + Try again）/无匹配/无设备/不可用（`whyNoWindows`、`LockChip`）。
- 未做：置顶 / Recent / System apps / 管理（force stop 等）/ 卸载 / 安装 apk / 拖放 /
  右键菜单 / 快捷方式。点开启用的 app 不会动已经打开的镜像窗口；点 off 的 app 只在弹窗里给提示。

## 需要的桥接改动（可选，不是当前编译的阻塞项）

这次**没有新增任何 Rust API**；上面所有内容用的都是现有 cxx-qt 方法/属性。严格来说只有以下
“共享单例”限制，若要主窗口与弹窗同时使用且互不影响，才需要桥接改动（不改也能用，见各条）：

1. **Messages 的每窗口状态**：`Messages.device`、`Messages.thread`、`Messages.messages`、
   `Messages.setOnScreen(bool)` 是应用级单例。弹窗已尽量快照/恢复 device+thread，但弹窗打开期间
   主窗口 Messages 页也会跟着跳到同一会话；`setOnScreen` 只有一个全局 bool，弹窗不碰它，
   所以弹窗内阅读不会触发手机端已读。若要完整支持：在 `src/bridge/messages.rs` 增加按 window /
   session 的 view（例如 `openView(sessionId, device)` / `openThreadIn(sessionId, thread)` /
   `setViewOnScreen(sessionId, bool)`），或在 Rust 侧把 `ON_SCREEN` 改成引用计数/多视图并集。
2. **Calls 的显示手机**：`PhoneCall.device`（`open(deviceId)` 设置）是单例字段；弹窗关闭时会恢复
   之前的值，但打开期间主窗口 Calls 页看到的是同一手机。若要隔离，需要 per-window 的 call log /
   contacts 视图。
3. **Apps 的列表设备**：`Mirror.loadApps(deviceId)` 会切换单例 `Mirror.appsDevice`；
   没有卸载/恢复另一台手机列表的 API。主窗口 Apps 页每次激活都会 `loadIfNeeded()` 重新加载自己的
   设备，所以通常自愈；若要并行使用需要 per-device 缓存。
4. （不需要改动）Notifications 的私有 `NotificationModel` 实例已把 search/deviceFilter 隔离开；
   只需 `NotificationList` 单例继续存在（`NotificationItem` 的删除/回复动作调它）。
5. 无设备 / 权限不足的空态都不调用主窗口 API。`WheelPopupEmpty` 只用纯 QML 文案 + `LockChip`；
   `LockChip` 的 tooltip 交互与现有页面一致（悬停提示 helper）。

## 静态验证 & 未验证项

- 已做：括号/字符串/注释平衡检查；`Icons.*`、`Theme.*` 名称对照 `Icons.qml`/`Theme.qml` 全量校验；
  本目录里 `foo.bar` 的 `foo` 与声明的 `id`、函数局部变量、属性逐一对照；bridge 字段方法名对照
  `src/bridge/{notifications,messages,calls,mirror}.rs` 与 `app.rs` 的 qproperty / cxx_name。
- **没有 Qt / qmllint / qmlcachegen / qmlscene**，所以没有跑 QML 编译、没有运行、没有 qmltest；
  `WheelPopupWindow` 的 `Qt.Tool` 在 Windows 上的激活/失焦行为、`MultiEffect` 阴影、`Qt.resolvedUrl`
  载入、`NotificationModel` 私有实例、`Messages` 快照/恢复只有代码层面依据，需在装有 Qt 6.12 的
  环境里做一次真实窗口验证（尤其：Esc/失焦只关一次、打开后键盘焦点落在内容、弹窗不出现在任务栏）。
- `preferredWidth/preferredHeight`、`anchorX/anchorY` 的负坐标扩展屏 clamp 只做了逻辑走查。
- 未改任何现有文件；`git status` 里本目录以外属于其他 agent 的改动不是本任务产生的。
