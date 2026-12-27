# Antigravity macOS Splash

一款为 **Google Antigravity (macOS)** 打造的**零侵入式原生启动开屏动画**（Swift + LaunchAgent + 预热 `WKWebView` + 纯 Canvas 60/120fps 渲染）。

不修改官方 `Antigravity.app` 任何文件、不破坏签名、不需要辅助功能权限、不会触发「下载文件夹」权限弹窗，后台预热待机 **0.0% CPU**，冷启动 `< 16ms` 瞬时出首帧，播完丝滑淡出直接露出已就绪的 Antigravity 主窗口。

## 动画预览（5.95s）

1. **深空星空 + 118 元素周期表逐格显现**（`0.00–2.10s`）
2. **自动识别并点亮官方 Gemini 元素模型**（`2.10–2.90s`，如 `H / He / C / Ne / Ar`，后台可静默同步新上线模型）
3. **元素波纹解体 → 1,900 颗 3D 星爆粒子汇聚成旗舰大尺寸四色 `A` Logo**（`2.90–3.95s`）
4. **顶冠纯白高能耀斑 + 彩色星屑 + 右肩钻石星芒点睛**（`3.84–4.66s`）
5. **参考反重力手机版刷新动画的「火箭蓄力 → 水平音爆光束 → 蓝白等离子尾焰冲天飞出」**（`4.70–5.95s`）

| 周期表与官方模型点亮 | 1,900 颗 3D 粒子双翼汇聚 |
| :---: | :---: |
| ![周期表与模型点亮](previews/01-periodic-models.png) | ![粒子双翼汇聚](previews/02-particle-convergence.png) |

| 四色官方 Logo 顶冠星芒 | 火箭点火音爆与蓝白等离子冲天 |
| :---: | :---: |
| ![官方四色 Logo](previews/03-hero-logo-flare.png) | ![火箭点火](previews/04-rocket-liftoff.png) |

## 环境要求

- **macOS 13.0+**（Apple Silicon / Intel 均可）
- **Xcode Command Line Tools**（含 `swiftc`，终端运行 `xcode-select --install` 即可安装）
- 可选：**Node.js**（用于后台自动同步官方最新 Gemini 元素模型；未安装时自动使用内置缓存 `H / He / C / Ne / Ar`）

## 快速安装与使用

```bash
git clone https://github.com/haobangbang/antigravity-macos-splash.git
cd antigravity-macos-splash
chmod +x build_and_install.sh

# 一键编译、安装到 ~/Applications 并注册开机自启 LaunchAgent
./build_and_install.sh install
```

### 常用命令

```bash
# 仅立即弹窗预览一次动画（不依赖重启 Antigravity，按 Esc 可随时跳过）
./build_and_install.sh test

# 仅编译，不安装后台守护
./build_and_install.sh build

# 临时停止后台守护
./build_and_install.sh stop

# 彻底卸载（移除 LaunchAgent 与 ~/Applications/AntigravitySplashDaemon.app）
./build_and_install.sh uninstall
```

也可以直接用浏览器打开 [splash/google_antigravity.html](splash/google_antigravity.html) 独立预览（移动鼠标呼出底部控制条，支持重播、调速、星空开关、音效开关）。

## 个性化配置

首次运行会自动生成 `~/.config/antigravity-splash/config.json`，修改后**即时生效，无需重新编译**：

```json
{
  "cornerRadius": 12,
  "fadeOutSeconds": 0.42,
  "finale": false,
  "htmlPath": "/Users/<your-name>/.config/antigravity-splash/splash.html",
  "sound": false,
  "speed": 1.0,
  "targetBundleId": "com.google.antigravity",
  "windowMode": "matchApp"
}
```

- `speed`：播放倍速（默认 `1.0`；想要更快可调 `1.2`–`1.4`，更舒缓可调 `0.85`）。
- `windowMode`：
  - `"matchApp"`（默认）：自动匹配 Antigravity 上次/当前主窗口的大小、位置与圆角。
  - `"fullscreen"`：全屏覆盖播放。
- `sound`：设为 `true` 可开启程序化合成音效（默认静音）。
- `fadeOutSeconds`：播完淡出露出软件主窗口的过渡时长（秒）。

## 项目结构

```text
.
├── Sources/
│   └── main.swift              # macOS 原生预热守护进程（CoreGraphics 零权限窗口匹配 + LaunchAgent）
├── splash/
│   ├── google_antigravity.html # 单文件离线开屏动画（星空 + 周期表 + 3D 粒子 + 四色 Logo + 火箭发射）
│   ├── model-sync.mjs          # 后台静默同步官方 Gemini 元素模型脚本（零第三方依赖）
│   ├── periodic-data.js        # 118 IUPAC 元素数据
│   └── detected-models.js      # 官方模型本地缓存（默认含 H/He/C/Ne/Ar）
├── previews/                   # 动画关键帧预览图
├── build_and_install.sh        # 一键编译 / 预览 / 安装 / 卸载脚本
├── LICENSE                     # MIT License
└── README.md
```

## 致谢与协议

- 本项目采用 **MIT License** 开源（详见 [LICENSE](LICENSE)）。
- 开头 118 元素周期表显现与官方 Gemini 元素模型检测模块基于 MIT 协议改编自 [Shimoxi2008/antigravity-periodic-splash](https://github.com/Shimoxi2008/antigravity-periodic-splash)。
