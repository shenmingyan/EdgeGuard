<div align="center">
  <img src="Assets/AppIcon-1024.png" width="128" alt="EdgeGuard icon">
  <h1>EdgeGuard</h1>
  <p><strong>让 macOS 窗口在屏幕左、右、下边缘像碰到实体墙一样停止。</strong></p>
  <p>免费开源 · 保持窗口原有尺寸 · 不强制分屏 · 无需注册</p>

  **[立即下载 EdgeGuard（Apple 芯片）](https://github.com/shenmingyan/EdgeGuard/releases/latest/download/EdgeGuard.zip)** · [查看版本与更新日志](https://github.com/shenmingyan/EdgeGuard/releases/latest)

  [![macOS 14+](https://img.shields.io/badge/macOS-14%2B-black?logo=apple)](https://github.com/shenmingyan/EdgeGuard/releases)
  [![Swift](https://img.shields.io/badge/Swift-5-orange?logo=swift)](Sources/EdgeGuard/main.swift)
  [![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
  [![Release](https://img.shields.io/github/v/release/shenmingyan/EdgeGuard)](https://github.com/shenmingyan/EdgeGuard/releases/latest)

  **简体中文** · [English](README_EN.md)
</div>

---

## 窗口不用分屏，也能精准停在边缘

EdgeGuard 是一个免费开源的 macOS 原生菜单栏工具。你有没有遇到过这种情况？只是想把窗口拖到屏幕边上，它却滑出屏幕，或者被系统自动分屏。EdgeGuard 为屏幕的左、右和下边缘加上一道无形的墙：普通窗口碰到边缘就停下，保持原有尺寸，顶部依然交给 macOS。若需要避免系统原生分屏，可按下文调整 macOS 的平铺设置。

<div align="center">
  <img src="Assets/EdgeGuard-demo-zh.gif" width="920" alt="EdgeGuard 开启与关闭时的窗口贴边效果示意动画">
  <p><sub>功能示意动画：左侧为关闭时可能出现的越界，右侧为开启后的边缘约束。非实机录屏。</sub></p>
</div>

| 你想做什么 | EdgeGuard 的表现 |
|---|---|
| 把窗口拖到左右边缘 | 保持窗口尺寸，在边缘停下 |
| 把窗口拖到 Dock 上方 | 保护底部可用区域 |
| 拖动浏览器标签页 | 保留浏览器的原生操作 |
| 移到另一块屏幕 | 按住 `⌥ Option` 临时绕过约束 |

## 功能特点

- 🧱 窗口拖动时保护屏幕左、右、下三条边界，顶部交给 macOS
- ✨ 不自动平铺、不最大化、不改变窗口尺寸
- ⚡ 在拖动事件送达 AppKit 前约束位置；必要时释放后一次精准纠偏，不进行循环回拉
- 🖥️ 支持内建屏幕、外接显示器和 iPad 随航
- ⌥ 按住 **Option** 拖动，可临时越过边界并移动到另一块屏幕
- 🚀 登录 macOS 后自动启动
- 🇨🇳 中文菜单栏界面；避免把 Chrome、Edge、Safari 等浏览器标签页误识别为窗口拖动
- 🔒 不联网、无账号、无分析统计、不读取剪贴板和键盘
- 🍎 原生 Swift + AppKit，体积小、资源占用低

## 系统要求

- macOS 14 Sonoma 或更高版本
- 当前预编译下载包适用于 Apple 芯片 Mac（arm64）；Intel Mac 可尝试从源码构建，尚未完成 Intel 实机验证。
- 窗口控制权限，用于识别窗口几何、原生界面角色并约束拖动事件

## 安装

1. 从 [Releases](https://github.com/shenmingyan/EdgeGuard/releases/latest) 下载 `EdgeGuard.zip`。
2. 解压后将 `EdgeGuard.app` 放入“应用程序”文件夹。
3. 第一次启动时，进入“系统设置 → 隐私与安全性”：macOS 27.3 及更高版本在“系统与 App 保护覆盖”中允许 EdgeGuard，优先选择需要管理窗口的应用；较早版本在“辅助功能”中允许 EdgeGuard。
4. 确认菜单栏显示“窗口控制权限：已生效”。不需要完全磁盘访问权限。

> 公开发布的构建可能使用临时签名、未经 Apple 公证。请核对来源和签名；也可以直接从源码构建。更新后若权限失效，请为新版本重新授权。

## 建议的 macOS 设置

为了让窗口始终以原始尺寸停在边缘，建议前往：

```text
系统设置 → 桌面与程序坞 → 窗口
```

关闭以下两个选项：

- **将窗口拖到屏幕左侧或右侧以平铺**；
- **将窗口拖到菜单栏以填充屏幕**。

关闭后，EdgeGuard 会只限制窗口位置，不会触发 macOS 的平铺或填充效果。如果你仍然需要系统平铺功能，也可以根据自己的习惯保留其中一个或两个选项；EdgeGuard 不会主动修改这些系统设置。

## 使用方法

| 操作 | 效果 |
|---|---|
| 正常拖动窗口 | 窗口的左、右、下边界受保护 |
| 拖到顶部 | 由 macOS 原生处理；EdgeGuard 不限制顶部 |
| 拖到左右或底部 | 停在屏幕或 Dock 边缘 |
| 按住 `⌥ Option` 拖动 | 本次拖动临时绕过边界，可跨屏 |
| 点击菜单栏图标 | 暂停/启用 EdgeGuard 或退出程序 |

## 已知限制

- 自定义标题栏的辅助功能树因应用而异。EdgeGuard 会先核对窗口服务器中的实际前后顺序及窗口几何，避免辅助功能命中被遮挡的窗口。对普通应用的模糊命中，确认同一窗口随拖动真实移动后才约束边界；浏览器保留标签页防误拦截机制。无法确认时优先放行。
- 启用 macOS 原生平铺/填充时，系统仍可能执行其自身的窗口行为。EdgeGuard 不主动平铺、缩放或修改这些设置。
- 1.1.6 优化后台菜单刷新与状态写入，通过 80 项自测；此前 iPhone 镜像、微信、音乐、普通窗口及 Chrome、Edge 标签拖动已抽测。不同系统和应用版本仍应结合实际情况验证。
- 超出当前显示器可用区域大小的窗口，无法保证全部边界同时贴合。受权限、应用自定义窗口行为及 AX 响应限制，不保证所有窗口和任意速度都完全没有单次位置调整。

## 为什么不使用普通窗口移动通知？

使用 macOS 辅助功能窗口通知时，程序只能在窗口已经越界后把它拉回来，这会产生可见的回弹或抖动。EdgeGuard 使用 CGEvent Tap，在系统处理鼠标拖动事件之前计算允许的位置并限制事件坐标，以尽量减少拖动过程中的回移。由于第三方工具无法对其他应用施加系统原生窗口约束，必要时还会在确认同一窗口确实移动、尺寸不变后于鼠标释放时最多执行一次位置纠偏。极快速拖动可能看见一次短暂的位置调整。

## 随航和多显示器

每块屏幕都使用自身的可用区域。EdgeGuard 保护左、右、下边界，顶部由系统管理。需要把窗口移到另一块显示器时，按住 `⌥ Option` 再拖动即可。

## 隐私

EdgeGuard：

- 不连接网络；
- 不收集使用数据；
- 不读取键盘输入；
- 不读取剪贴板、文件或窗口内容；
- 使用鼠标按下、拖动和释放事件，读取窗口几何、显示器边界、前台窗口所属进程标识和原生界面角色/控件矩形；不读取窗口内容。
- 本地健康状态仅记录版本、时间和权限状态；自 1.1.6 起，正常模式在启动或状态变化时才写入（时间表示最后一次状态更新），权限仍每两秒检查。显式启用诊断模式时额外记录匿名聚合计数，默认关闭。

更多说明见 [SECURITY.md](SECURITY.md)。

## 从源码构建

```bash
git clone https://github.com/shenmingyan/EdgeGuard.git
cd EdgeGuard
./Scripts/build.sh
```

构建结果位于：

```text
dist/EdgeGuard.app
```

运行自测：`dist/EdgeGuard.app/Contents/MacOS/EdgeGuard --self-test`。若本机已有专用的 `EdgeGuard Local Code Signing` 签名身份，构建脚本优先复用；可通过 `EDGEGUARD_SIGN_IDENTITY` 显式指定，否则使用临时签名。

## 项目结构

```text
EdgeGuard/
├── Assets/                 # 应用图标与功能演示
├── Resources/              # LaunchAgent 示例
├── Scripts/build.sh        # 可复现构建脚本
└── Sources/EdgeGuard/      # Swift 源码
```

## 贡献

如果 EdgeGuard 让你的窗口操作更顺手，欢迎点个 Star。遇到不兼容的应用或窗口，请 [提交 Issue](https://github.com/shenmingyan/EdgeGuard/issues/new)，注明 macOS 版本、应用名称与复现步骤（无需提供隐私内容）。也欢迎功能建议和 Pull Request；贡献前请阅读 [CONTRIBUTING.md](CONTRIBUTING.md)。

## 许可证

EdgeGuard 使用 [MIT License](LICENSE) 开源。
