# KiteThread / 鸢线互联 — 非官方修改版说明（FORK NOTICE）

**KiteThread（中文名“鸢线互联”）是 [NectarLink](https://github.com/thtbee/nectarlink)
的一个非官方修改版（unofficial fork）。它不是 NectarLink 官方项目，与上游作者
（“Bee” / thtbee）没有任何从属、赞助或背书关系。**

- 本 fork 仓库：<https://github.com/zcmwhh/KiteThread>
- 上游项目：<https://github.com/thtbee/nectarlink>
- 上游基线（upstream baseline）：NectarLink **v0.1.7**，tag `v0.1.7`，commit `b2ec322d`
- 本仓库是**浅 fork（shallow fork）**：从 v0.1.7 基线分叉，**不与 upstream `main` 保持同步**，
  上游此后的改动不会自动合入。

## 名称与图标

- 修改版依据上游 `TRADEMARKS.md` 的要求使用**自己的名字和 logo**：本 fork 使用
  **KiteThread / 鸢线互联** 名称与**风筝+线**的原创图标（`assets/brand/`），不使用
  NectarLink 的名称或蜜蜂/两环/蜂蜜配色。
- 可以准确地说本软件 **based on NectarLink**（基于 NectarLink），但**不得**称其为官方
  NectarLink，也不得暗示上游为本 fork 背书。

## 许可证与版权（保留上游）

本 fork 不改变上游的许可安排，并保留上游版权与第三方声明：

- 桌面 / Android / CLI 应用：**GPL-3.0-or-later**（见 `LICENSE`、`LICENSES/GPL-3.0-or-later.txt`）
- 核心库（`core/`）：**MPL-2.0**
- 文档 / 协议：CC BY 4.0
- NectarLink 名称与 logo：归上游，遵循上游 [TRADEMARKS.md](TRADEMARKS.md)
- 由第三方项目移植的代码（如 QuickWheel，MIT）保留其原始声明（见 `LICENSES/MIT-QuickWheel.txt`）
- 本 fork 新增的代码同样在上述许可证下发布；`LICENSE` 文件未改动。

源码中的 SPDX 头、上游版权行、第三方声明均予保留。内部 Kotlin 包名/命名空间
（`app.nectarlink.android`）、Rust crate 名与可执行文件名（`nectarlink-desktop.exe` 等）
作为内部标识保留，仅面向用户的品牌名称改为 KiteThread。

## 构建与发布

- **Windows（桌面端）**：`scripts/package.ps1` 构建并打包为
  `KiteThread-<version>-x64-setup.exe`；安装器为 `desktop/installer/nectarlink.nsi`
  （文件名保留，内部 EXE 名保留，仅显示名/安装目录/卸载项改为 KiteThread）。
- **Android**：`android/` Gradle 工程；`applicationId` 为 `app.kitethread`
  （`namespace` 仍为 `app.nectarlink.android`，debug 后缀 `.debug` → `app.kitethread.debug`）。
- 本 fork 关闭了上游自动更新（`FORK_MANUAL_UPDATE`），安装器不再创建 `Nectarlink Update`
  计划任务；更新通过手动下载本 fork 的新安装包完成。
- 具体构建命令与环境见 [docs/technical/](docs/technical/) 及仓库脚本注释。

## 致谢

感谢 NectarLink 及其作者与贡献者提供这样一个出色的开源项目，本 fork 的全部基础功能
都来自上游。也感谢 QuickWheel 等项目提供的可复用实现。若你喜欢本 fork 所基于的能力，
请也给上游项目一个 star：<https://github.com/thtbee/nectarlink>。
