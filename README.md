<div align="center">
  <img src="Assets/AppIcon-1024.png" width="128" alt="EdgeGuard icon">
  <h1>EdgeGuard</h1>
  <p><strong>让 macOS 窗口在屏幕边缘像碰到实体墙一样停止。</strong></p>
  <p>不平铺 · 不缩放 · 不弹回 · 支持随航与多显示器</p>

  [![macOS 14+](https://img.shields.io/badge/macOS-14%2B-black?logo=apple)](https://github.com/shenmingyan/EdgeGuard/releases)
  [![Swift](https://img.shields.io/badge/Swift-5-orange?logo=swift)](Sources/EdgeGuard/main.swift)
  [![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
  [![Release](https://img.shields.io/github/v/release/shenmingyan/EdgeGuard)](https://github.com/shenmingyan/EdgeGuard/releases/latest)

  **简体中文** · [English](README_EN.md)
</div>

---

## EdgeGuard 是什么？

EdgeGuard 是一个免费、开源、原生的 macOS 菜单栏工具。拖动窗口时，它会让窗口完整地停留在当前屏幕的可用区域内，避免窗口被拖到屏幕外、被菜单栏遮挡，或被 Dock 吃掉一部分。

传统窗口工具通常在窗口越界后再把它移动回来，因此会出现弹回动画、延迟或抖动。EdgeGuard 会在 AppKit 收到拖动事件**之前**限制鼠标坐标，因此窗口从一开始就不会越界，效果更接近一面真正的墙。

## 功能特点

- 🧱 窗口碰到屏幕四周立即停止
- ✨ 不自动平铺、不最大化、不改变窗口尺寸
- ⚡ 直接拦截拖动事件，没有事后弹回动画
- 🖥️ 支持内建屏幕、外接显示器和 iPad 随航
- ⌥ 按住 **Option** 拖动，可临时越过边界并移动到另一块屏幕
- 🚀 登录 macOS 后自动启动
- 🇨🇳 中文菜单栏界面
- 🔒 不联网、无账号、无分析统计、不读取剪贴板和键盘
- 🍎 原生 Swift + AppKit，体积小、资源占用低

## 系统要求

- macOS 14 Sonoma 或更高版本
- Apple 芯片或 Intel Mac（源码可在对应架构编译）
- “辅助功能”权限，用于识别窗口位置并修改拖动事件

## 安装

1. 从 [Releases](https://github.com/shenmingyan/EdgeGuard/releases/latest) 下载 `EdgeGuard.zip`。
2. 解压后将 `EdgeGuard.app` 放入“应用程序”文件夹。
3. 第一次启动时，允许 EdgeGuard 使用“辅助功能”权限。
4. 菜单栏出现 EdgeGuard 图标后即可使用。

> 当前公开构建是临时签名版本，尚未经过 Apple 公证。如果 macOS 拦截，请在“系统设置 → 隐私与安全性”中选择“仍要打开”。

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
| 正常拖动窗口 | 窗口被限制在当前显示器可用区域内 |
| 拖到顶部 | 停在菜单栏下方 |
| 拖到左右或底部 | 停在屏幕或 Dock 边缘 |
| 按住 `⌥ Option` 拖动 | 本次拖动临时绕过边界，可跨屏 |
| 点击菜单栏图标 | 暂停/启用 EdgeGuard 或退出程序 |

## 已知限制

当窗口已经被 macOS 完全平铺或填充为大窗口，并且 EdgeGuard 正在启用时：

- 可以从**左下角或右下角**拖动缩小；
- 从**左上角或右上角**拖动可能无法缩小。

这是因为窗口上方区域同时属于窗口标题栏拖动区域，EdgeGuard 会优先把它识别为窗口移动并阻止越过顶部边界。需要从上方角落缩小时，可以先在菜单栏中暂停 EdgeGuard，完成调整后再重新启用。

## 为什么不使用普通窗口移动通知？

使用 macOS 辅助功能窗口通知时，程序只能在窗口已经越界后把它拉回来，这会产生可见的回弹或抖动。EdgeGuard 使用 CGEvent Tap，在系统处理鼠标拖动事件之前计算允许的位置并限制事件坐标，因此窗口不会先越界。

## 随航和多显示器

每块屏幕都使用自己的菜单栏、Dock 和可用区域作为边界。默认情况下，屏幕边缘是一面墙。需要把窗口移到另一块显示器时，按住 `⌥ Option` 再拖动即可。

## 隐私

EdgeGuard：

- 不连接网络；
- 不收集使用数据；
- 不读取键盘输入；
- 不读取剪贴板、文件或窗口内容；
- 只在鼠标拖动时读取窗口几何位置和显示器边界。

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

## 项目结构

```text
EdgeGuard/
├── Assets/                 # 应用图标
├── Resources/              # LaunchAgent 示例
├── Scripts/build.sh        # 可复现构建脚本
└── Sources/EdgeGuard/      # Swift 源码
```

## 贡献

欢迎提交 Issue、功能建议和 Pull Request。贡献前请阅读 [CONTRIBUTING.md](CONTRIBUTING.md)。

## 许可证

EdgeGuard 使用 [MIT License](LICENSE) 开源。
