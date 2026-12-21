<div align="center">

<img src="src/AirTools/Assets/AirTools-512.png" width="96" alt="AirTools" />

# AirTools

**剪切板历史 · 晾衣架 · 快速命令 · 资源监控**

[![Windows Build](https://github.com/LIU-LIU-LIU/AirTools/actions/workflows/build.yml/badge.svg)](https://github.com/LIU-LIU-LIU/AirTools/actions/workflows/build.yml)
[![License](https://img.shields.io/badge/license-Apache--2.0-blue.svg)](LICENSE)
![Platform](https://img.shields.io/badge/platform-Windows%2010%2F11-0078D4)
![Platform](https://img.shields.io/badge/platform-macOS%2013%2B-555555)

</div>

![AirTools 主页](docs/images-home.png)

## 它能做什么

| 功能 | 用途 |
| --- | --- |
| **晾衣架** | 最近复制的文字收在屏幕角落的一枚小按钮里。鼠标靠近，卡片沿弧线像 Dock 一样展开，点一下就粘贴到当前输入窗口，**不会抢走焦点**。可固定常用条目、拖动换位置、一键收起。 |
| **剪切板历史** | 文本、图片、文件统一记录，搜索、置顶、清理；条数、保留时长、是否记录图片/文件都可设置，也能随时暂停记录。 |
| **快速命令** | macOS 可保存、搜索和执行 Zsh 命令。Windows 搜索启动器支持按名称或别名运行程序、终端命令、PowerShell 脚本和 SSH 远程抓包，也能搜索剪切板。 |
| **系统监控** | 在浮窗查看 CPU、内存、磁盘和网络速率。 |
| **PowerToys 命令面板（Windows）** | 安装扩展后，可直接在命令面板搜索快速命令和剪切板历史。 |

![晾衣架与设置](docs/images-rack-settings.png)

## macOS 快速开始

需要 macOS 13 或更新版本。从源码构建前请安装 Xcode Command Line Tools（`xcode-select --install`），然后在项目根目录运行下列命令。

~~~bash
bash scripts/run-macos.sh
~~~

脚本按本机架构生成 `dist/macos/AirTools.app` 并打开主窗口。以后可直接双击应用。关闭主窗口后，点击菜单栏的剪切板图标可重新打开。重新构建前，先从菜单栏退出正在运行的版本。

| 脚本参数 | 用途 |
| --- | --- |
| `--open-only` | 启动已有的应用包 |
| `--build-only` | 构建应用包，或复用源码、工具链及签名配置均匹配的已有应用包 |
| `--test` | 用独立剪切板和临时目录验证历史保存、晾衣架布局和系统指标 |

| 功能 | macOS 使用方式 |
| --- | --- |
| 剪切板历史 | `⌥⌘V` 打开。支持文本、图片、文件，搜索、置顶、删除、暂停记录。文本和文件历史位于 `~/Library/Application Support/AirTools/history.json`，图片保存在内存中。 |
| 晾衣架 | `⌥⌘R` 显示或隐藏屏幕角落的按钮。点击按钮收起或展开，收起后把鼠标移到按钮上也可临时展开。 |
| 快速命令 | `⌥⌘K` 打开。可以保存、搜索并运行 zsh 命令，查看输出和退出状态。 |
| 资源监控 | 从菜单栏或主窗口开启浮窗，查看 CPU、内存、磁盘可用空间和网络速率。 |

### 晾衣架

- 拖动圆形按钮可跨屏换位置。卡片随位置朝屏幕内侧排成弧形，悬停放大文字预览。松开后会记住位置，右键按钮可恢复到右下角。
- 最多显示 5 条文字，最多固定 4 条。固定项排在离按钮最近的位置，其余按复制时间排列。右键卡片或悬停后可固定、取消固定或取下。取下的条目仍在剪切板历史中，再次复制就会回到晾衣架。右键圆钮或卡片可打开剪切板历史。
- 先在目标应用点击输入框，再点击卡片或按 `⌥⌘1–5`。快捷键按卡片从圆形按钮往外的顺序编号。

### 自动粘贴权限

一键粘贴需要 macOS 辅助功能权限。AirTools 运行期间自动检测授权变化，右键菜单和 AirTools 设置会显示当前状态。右键晾衣架按钮或卡片，选择「辅助功能设置…」可请求授权并直达系统设置 → 隐私与安全性 → 辅助功能。

macOS 27 的系统设置可能把相关项目显示在「系统与 App 保护覆盖」。若列表里已有 AirTools 而右键菜单仍显示未授权，先用「−」移除旧的 AirTools 条目，再用「+」添加当前运行的 `dist/macos/AirTools.app`。可在 Finder 中打开 `dist/macos/AirTools.app` 定位当前应用，授权后退出并重新打开 AirTools 让权限生效。卡片只提示已复制时，可以手动按 `⌘V`。

本地构建默认使用 ad hoc 签名，二进制变动会改变签名哈希。macOS 可能继续显示旧条目，但拒绝新版使用该授权。已有代码签名证书时，可为构建脚本设置 `AIRTOOLS_MAC_SIGN_IDENTITY`，后续构建复用同一身份。授权仍由系统设置管理。

若全局快捷键与其他应用冲突，AirTools 设置会列出注册失败的快捷键，仍可从菜单栏打开相应功能。

## Windows 安装

1. 到 [Releases](https://github.com/LIU-LIU-LIU/AirTools/releases) 下载 `AirTools-<版本>-win-x64.zip`，解压到任意目录。
2. 运行 `AirTools.exe`。自包含，**无需安装 .NET**。程序常驻系统托盘，右键托盘图标打开设置。
3. 想开机自启：设置 → 常规 → 开机自动启动。

系统要求：Windows 10 / 11（x64）。

### 安装命令面板扩展（可选）

需要已安装 [PowerToys](https://learn.microsoft.com/windows/powertoys/) 的命令面板，并开启 Windows“开发人员模式”（设置 → 系统 → 开发者选项）。然后：

> AirTools 设置 → **命令面板** → **安装到命令面板**

扩展包随 zip 一起提供（`AirTools-Extension-x64.zip`），没有时会自动从 Releases 下载。安装后在命令面板里执行一次 Reload，输入 `AirTools` 即可。扩展只是入口：它不保存任何数据，也不带后台进程，AirTools 需要保持运行。

## Windows 默认快捷键

所有快捷键都可以在设置里重新录制或清除。

| 操作 | 快捷键 |
| --- | --- |
| 打开搜索启动器 | `Ctrl+Space` |
| 剪切板历史 | `Ctrl+Shift+V` |
| 显示 / 隐藏晾衣架 | `Ctrl+Alt+R` |
| 粘贴晾衣架第 1–5 件（1 为最新） | `Ctrl+Alt+1` … `Ctrl+Alt+5` |

## Windows 使用小技巧

- **晾衣架**：单击角落按钮收起 / 展开；右键卡片可固定、取下；拖动按钮到屏幕任意位置，卡片会自动朝屏幕内侧展开。
- **搜索启动器**：空输入框里输入模式键（默认 `c`）进入剪切板搜索；`Ctrl+Enter` 仅复制，`Ctrl+P` 预览图片。
- **快速命令**：设置 → 快速启动里新增任务，可设置别名、独立快捷键；“结束运行”会结束任务启动的所有进程。

## Windows 数据与隐私

- 配置：`%LOCALAPPDATA%\AirTools\launcher.json`；历史：`%LOCALAPPDATA%\AirTools\Clipboard\history.json`。设置 → 常规可以直接打开数据目录。
- 图片历史只保存在内存中，不写入磁盘。SSH 密码使用当前 Windows 用户的 DPAPI 加密。
- 程序不联网，只有点击“安装到命令面板”且本地没有扩展包时才会访问 GitHub Releases。

## 从源码构建 Windows 版

需要 Windows、.NET 8 SDK、PowerShell 7；构建命令面板扩展还需要 .NET 10 SDK。

```powershell
dotnet build AirTools.sln -c Release   # 构建
./scripts/test.ps1                      # 测试（使用临时数据目录）
./publish.ps1 -SelfContainedOnly        # 发布到 dist/self-contained/AirTools.exe
./scripts/package-extension.ps1         # 打包命令面板扩展到 dist/release/
./scripts/build-extension.ps1 -Register # 本地构建并以开发模式注册扩展
./scripts/make-icon.ps1                 # 重新生成图标
```

推送 `v*` 标签时，GitHub Actions 构建并测试 Windows 版，将 Windows 便携 ZIP、命令面板扩展和 SHA-256 校验文件发布到 Releases。macOS 应用包按上方步骤在本机生成。

## 目录结构

```
src/AirTools/                主程序（WPF + Win32）
  Services/                  应用宿主、快捷键、任务运行器、命令面板管道与安装器
  Tools/Clipboard/           剪切板历史与晾衣架
  Tools/SystemMonitor/       资源监控
src/AirTools.Core/           主程序与扩展共用的协议
src/AirTools.Mac/            macOS 菜单栏应用（SwiftUI + AppKit）
src/AirTools.CommandPalette/ PowerToys 命令面板扩展（独立版的客户端）
tests/AirTools.Tests/        自动化测试
scripts/                     测试、打包、图标脚本
docs/                        截图与设计文档
```

设计与现状见 [docs/PLAN.md](docs/PLAN.md)，开发交接见 [docs/HANDOFF.md](docs/HANDOFF.md)，验证记录见 [VALIDATION.md](VALIDATION.md)。

## 许可证

[Apache-2.0](LICENSE)。第三方组件及许可证见 [NOTICE](NOTICE)、[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) 与 [licenses/](licenses)。

致谢（交互与平台做法的参考，未复制源码）：[CopyQ](https://github.com/hluk/CopyQ)、[Ditto](https://github.com/sabrogden/Ditto)、[Flow Launcher](https://github.com/Flow-Launcher/Flow.Launcher)、[PowerToys](https://github.com/microsoft/PowerToys)、[WPF-UI](https://github.com/lepoco/wpfui)。
