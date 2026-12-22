# NotHoyo

[English](README.md) | **简体中文**

NotHoyo 是一款 NotProton 插件，让你在 Mac 上通过 Steam，用官方的 HoYoPlay（米哈游启动器）安装并游玩米哈游的游戏！

像在 Windows 上一样使用 HoYoPlay：直接在里面安装、更新和启动游戏。每款游戏还会添加到你的 Steam 游戏库中，封面图和设置都已预先配好。

<img src=".github/images/steam-library.zh-Hans.webp" alt="米哈游启动器和每款游戏在 Steam 中各有自己的快捷方式" width="838">

## 支持的游戏

- 原神
- 崩坏：星穹铁道
- 绝区零
- 崩坏3
- 星布谷地

除星布谷地外，每款游戏都支持 [XXMI](https://github.com/SpectrumQT/XXMI-Launcher) 模组。

## 安装

将以下命令复制粘贴到“终端”中运行：

```bash
curl -fsSL https://github.com/AliciaBurrito/NotHoyo/releases/latest/download/nothoyo.sh | sh
```

或者手动下载：

1. 从[最新版本](https://github.com/AliciaBurrito/NotHoyo/releases/latest)下载 `NotHoyo.zip`
2. 解压后双击 `Install-NotHoyo.command`

如果提示无法打开 Install-NotHoyo，请前往“系统设置”>“隐私与安全性”，滚动到底部并点按“仍要打开”。

如果还是不行，请将 `xattr -cr` 复制粘贴到“终端”中，并在后面加一个空格，再把 `Install-NotHoyo.command` 拖进“终端”窗口，然后按下 Return 键。之后再试一次。

## 系统要求

- 搭载 Apple 芯片、运行 macOS Sequoia (15) 或更高版本的 Mac
- [NotProton](https://github.com/NotProtonNot/NotProton) 1.3.2 或更高版本
- [CrossOver](https://www.codeweavers.com/crossover) 26.3 或更高版本，推荐使用最新的 ARM64 版 [CrossOver Preview](https://www.codeweavers.com/preview)
  - FEX 需要 macOS 26.5 及 ARM64 版 CrossOver Preview 20260731 或更高版本
  - CrossArch 需要 macOS 27 及 ARM64 版 CrossOver Preview 20261211 或更高版本

## 更新与卸载

再次运行安装程序，即可打开选项菜单：

- 更新 NotHoyo
- 修复和管理 NotHoyo 的 Steam 快捷方式与游戏容器
- 卸载 NotHoyo，你的游戏和游戏数据都会保留

游戏文件存放在 HoYoPlay 的游戏容器中，游戏数据则存放在各游戏自己的游戏容器中。如需彻底清除，请在 NotProton 应用中删除对应的游戏容器。

## 报告问题

请在这里提交 [issue](https://github.com/AliciaBurrito/NotHoyo/issues)。我们更希望你亲手撰写问题报告，但也可以借助 AI 补充更多信息。每份问题报告请附上日志。

日志可以通过安装程序导出，也可以在 Steam 中对应快捷方式的 NotHoyo 设置里导出。

### 已知问题
- 绝区零的光线追踪无法正确显示。
- 原神在 FEX 下会崩溃，而开启“FEX 崩溃规避方案”会让加载变慢。
  - 请改用 Rosetta 2 或 CrossArch。
- 在 Rosetta 2 下，原神、绝区零和星布谷地可能因网络不佳而在启动时崩溃。
  - 开启“连接超时修复”，但更推荐视情况改用 CrossArch 或 FEX。

## 从源码构建

需要 Xcode 命令行工具和几个 Homebrew 软件包：

```bash
xcode-select --install
```

```bash
brew bundle
```

然后构建并安装到 NotProton：

```bash
make install
```

运行 `make help` 可查看其他命令，包括测试。

## 致谢
- [NotProton](https://github.com/NotProtonNot/NotProton)
- [YAAGL](https://github.com/yaagl/yet-another-anime-game-launcher)
- [mkrsym1](https://github.com/mkrsym1)
- [XXMI Launcher](https://github.com/SpectrumQT/XXMI-Launcher)
- [SteamGridDB 的美术作者们](CREDITS.md)

## 免责声明

NotHoyo 是非官方项目，与米哈游没有任何关联，也未获得其认可。与任何非官方项目一样，使用风险需自行承担。
