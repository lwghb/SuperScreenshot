# SuperScreenshot / 超强截图

一款轻量、原生的 macOS 截图、录屏与标注工具。
A lightweight, native, and local-first screenshot, screen recording, and annotation tool for macOS.

> **仅支持 macOS / macOS only** — 支持 Apple 芯片与 Intel Mac。

[下载最新版本 / Download the latest release](https://github.com/lwghb/SuperScreenshot/releases/latest)

## 中文

### 功能

- macOS 13 及以上可右击菜单栏图标，勾选“开机自动启动”，登录后在后台运行。默认关闭。macOS 12 可在系统偏好设置的“用户与群组”中手动添加登录项。
- 区域截图与窗口自动识别
- 多显示器与 Retina 高分辨率支持
- 箭头、文字、矩形、椭圆及自由画笔（支持颜色和粗细调节）
- 马赛克直接用随机灰阶方块遮挡内容。请完整涂满敏感区域并留出边距，录屏中还要检查内容移动后的范围。遮挡仅作用于标注成品，翻译仍读取原图。
- 标注颜色可自定义
- 标注工具列表支持悬停高亮，点击右侧图钉会立即选中该工具，并设为下次标注的默认工具。
- 长截图，支持手动和自动滚动，并减少纯色侧边留白上的固定工具栏重复。
- 一键区域录屏，齿轮中预设并保存 30/60/120 FPS、视频码率和系统声音
- 可选系统声音录制，不采集麦克风
- 录屏预览、片段裁剪、标注、保存及复制到剪贴板
- 鼠标取色，按 `C` 复制当前色值
- 自定义全局截图快捷键，当前组合显示在“开始截图”旁。“检查系统权限”旁的对勾表示已获屏幕读取权限。点击“关于超强截图”查看版本。
- 完成后自动复制到剪贴板
- 内置安全的自动更新检查
- 截图原位翻译，支持切换原图和译图

标注工具条默认只显示最近工具（初始为箭头），悬停满 300 ms 后显示参数气泡；点击或右击当前工具向上平滑展开带图标及名称的工具选择面板，选择后自动收回。产生标注后，撤销与删除图标显示在工具条左侧的独立胶囊。

工具条左侧的录屏按钮可直接开始录制；悬停按钮左下角的浅色齿轮满 300 ms 后显示设置气泡，可预设帧率、码率和系统声音，调整自动保存。

使用画笔时，按下并拖动即可画任意线条；切换箭头工具可选中和移动已有笔画，撤销按整笔处理。

选区完成后点击“翻译”，截图上的遮罩会显示当前阶段和已翻译段数，点击“取消”或按 Esc 可返回原图。译文会在原文段落的位置自动适配字号和换行，尽量填满该段，并保留段落主色和可匹配的彩色片段。点击“原图”或“译图”切换，点击“完成”复制当前版本。右击菜单栏图标打开“翻译设置”，可交换中英文方向、自动识别原文并选择目标语言，或配置兼容 Chat Completions 的自定义模型。选择 DeepSeek、OpenAI（ChatGPT）或 Gemini 会自动填入 API 地址和模型名称，也可以手动填写。支持的官方模型可开启「深度思考」，默认使用较快的推理设置。API 密钥存于应用的本地配置目录，从旧版本升级时需重新填写一次。自定义模型只接收识别到的文字，系统翻译在本机运行。

### 快捷启动与剪贴板历史

菜单中「快捷启动」左侧的 ✓ 表示已启用。窗口默认在鼠标所在屏幕水平居中，上沿紧贴菜单栏下缘。拖动放大镜、搜索栏上方或下方的空白、设置页标题即可移动窗口，本次运行期间按屏幕记住位置。

从菜单栏选择「快捷启动」，手动启用后双击 ⌘ 打开面板。双击需要输入监控权限，也可以选用自定义组合键。输入应用名称、拼音或首字母搜索，回车打开。中文输入法下可直接输入 super 搜索超强截图，无需先选字。齿轮进入设置，外观跟随系统。窗口使用多色流光，开启系统“减少动态效果”后保持静态。剪贴板选中项以淡蓝灰底色和细发光边框标示。按截图快捷键可截取当前面板及悬停预览，分享前请留意可见的剪贴板内容。

剪贴板历史独立开启，默认关闭。在历史列表上滚动鼠标滚轮可平滑横向浏览，悬停图片预览原图，点击复制。满一分钟后不再显示秒。仅在本机保存最近 60 条，最长 7 天，合计不超过 100 MiB。暂停保留已有记录。历史未单独加密，未标记的敏感内容也可能被记录，复制前可暂停。

#### 网页搜索与问答

在快捷框直接输入算式即可本地计算，例如 `(120+80)×15%` 得到 `30`，`2^3` 得到 `8`。按回车或点击结果复制并收起。支持用 `=` 开头，单独输入数字仍搜索应用。

在快捷框输入命令，按回车执行。输入 `bd 天气` 或 `gg SwiftUI` 用默认浏览器搜索，单独输入 `bd` 或 `gg` 打开对应首页。百度、Google、豆瓣和 DeepSeek 命令均显示品牌图标。齿轮 → 网页搜索可设置自定义指令，例如关键词 `wk` 和网址 `https://zh.wikipedia.org/w/index.php?search={query}`。

输入 `ds 如何整理笔记` 并回车，DeepSeek 在原快捷窗口内回答。命令行右侧和问答区顶部可分别开关深度思考、联网搜索，默认关闭并记住选择。联网使用 Flash，由模型按需搜索。回答中的 Markdown 表格按列显示，行列间均有分隔线，快捷窗随内容平滑扩展，超宽表格可左右滚动，复制保留原文。鼠标悬停表格时，点击右上角下载按钮即可将该表保存为 CSV 到系统「下载」文件夹。单独输入 `ds` 可展开空白问答区。命令入口、问答区和历史页均显示 DeepSeek 鲸鱼图标。底部继续追问，Shift+回车换行。翻译设置中配置 DeepSeek 官方 API Key。只在主动发送后提交问题与本轮对话上下文，修改顶部查询或关闭面板会停止生成。齿轮 → 问答历史可恢复对话继续追问、删除单条记录或确认清空。对话以未另加密的文件保存在本机，不保存未发送的草稿。

输入 `db 盗梦空间` 并停顿 450 毫秒，片名会发送到豆瓣，显示海报、评分、评价人数和简介。悬停海报放大，点击标题或海报打开详情。命令提示位于快捷启动设置底部。

### 系统要求

- macOS 12.0 或更高版本
- 录屏功能需要 macOS 13.0 或更高版本
- 系统翻译需要 macOS 15 或更高版本
- 支持 Apple 芯片与 Intel Mac

### 安装

1. 从 [Releases](https://github.com/lwghb/SuperScreenshot/releases) 下载最新通用版 ZIP。
2. 解压后将“超强截图”拖入“应用程序”文件夹。
3. 首次使用时，根据系统提示授予屏幕录制权限。
4. 当前测试版尚未经过 Apple 公证。如果系统阻止打开，请在 Finder 中右键应用并选择“打开”，或前往“系统设置 → 隐私与安全性”选择“仍要打开”。

### 反馈

这是一个持续改进中的测试版本。遇到问题或有功能建议，请提交 [Issue](https://github.com/lwghb/SuperScreenshot/issues)。

---

## English

### Features

- On macOS 13 or later, right-click the menu bar icon and select Launch at Login to start in the background. Off by default.
- Region capture and automatic window detection
- Multi-display and Retina support
- Arrow, text, rectangle, ellipse, and freehand annotations with adjustable brush color and width
- Mosaic uses opaque random gray blocks. Cover the entire sensitive area with a margin and check moving content in recordings. Masking applies to the annotated output only. Translation still reads the source image.
- Custom annotation colors
- Scrolling capture
- One-click region recording with saved FPS (30/60/120), bitrate, and system-audio settings
- Optional system-audio capture without microphone input
- Recording preview, trimming, annotation, saving, and clipboard export
- On-screen color picker — press `C` to copy the current color
- The current shortcut appears next to the capture command. A checkmark beside Check System Permissions indicates screen access. Open About SuperScreenshot to see the version.
- Automatically copies the finished capture to the clipboard
- Built-in secure update checks
- In-place screenshot translation with original and translated previews

Right-click the menu bar icon to open **Translation Settings**. Choose English to Chinese, Chinese to English, or automatic source detection with a target language. System translation runs locally. Choose the DeepSeek, OpenAI (ChatGPT), or Gemini preset to fill in the API endpoint and model, or enter them manually. A Chat Completions-compatible model receives the recognized text. **Done** copies the view currently displayed.

### Quick Launcher and clipboard history

Enable Quick Launcher from the menu bar. A checkmark indicates it is enabled. The launcher opens at the top center of the pointer’s screen, just below the menu bar. Drag the magnifying glass, space above or below the search field, or the settings title to move the panel. Its position is remembered per display for the current session. Double-tap ⌘ (requires Input Monitoring) or set a custom shortcut. Search by name, pinyin or initials and press Return to launch. English queries also work during Chinese input composition. The screenshot shortcut captures the visible panel and hover preview, so check for private clipboard content before sharing. Use the gear for settings. Appearance follows macOS. Reduce Motion freezes the animated border. A subtle blue tint and glow mark the selected history card.

Clipboard history is separately opt-in. Use the mouse wheel over history to scroll horizontally. Hover over images to preview and click to copy. Seconds are hidden after the first minute. Up to 60 items are stored locally for up to 7 days (100 MiB total). Pausing keeps existing entries. History has no additional encryption and may include unmarked sensitive data.

#### Web search and chat

Type an expression like `(120+80)*15%` or `2^3` for an instant local result. Press Return or click to copy and close. A leading `=` is optional.

Press Return after `bd weather` or `gg SwiftUI` to search in the default browser. Use `bd` or `gg` alone to open the corresponding homepage. Built-in commands show brand icons. DeepSeek tables show row and column dividers, expand the panel smoothly and scroll horizontally when needed. Hover over a table and click the download arrow to save that table as CSV in Downloads. Copy keeps the original Markdown. Use the gear → Web search to add a keyword and an HTTPS URL containing `{query}`. Use `ds Explain SwiftUI` for inline DeepSeek answers. The DeepSeek whale identifies the command, chat and history views. Toggle Deep Thinking and Web search independently on the command row or chat header. Both start off and remember your choices. Search uses Flash and runs at the model’s discretion. Enter sends a follow-up and Shift+Enter inserts a line break. Set the DeepSeek API key in Translation Settings. Only submitted text and completed turns are sent. Editing the search or hiding the panel stops generation. Open the gear → Chat history to resume, delete or clear local conversations. Files have no additional encryption. Unsent drafts are not saved.

Type `db Inception` to automatically send the title to Douban after a 450 ms pause. Hover over a poster to enlarge it or click through to its page. Command hints appear at the bottom of launcher settings.

### Requirements

- macOS 12.0 or later
- Screen recording requires macOS 13.0 or later
- System translation requires macOS 15 or later
- Apple silicon and Intel Macs are supported

### Installation

1. Download the latest universal ZIP from [Releases](https://github.com/lwghb/SuperScreenshot/releases).
2. Extract it and move SuperScreenshot to the Applications folder.
3. Grant Screen Recording permission when macOS asks.
4. This beta is not yet notarized by Apple. If macOS blocks it, right-click the app in Finder and choose **Open**, or allow it under **System Settings → Privacy & Security**.

### Feedback

This is an actively developed beta. Please report bugs and feature requests through [GitHub Issues](https://github.com/lwghb/SuperScreenshot/issues).

---

## 源代码 / Source Code

本仓库包含 SuperScreenshot 的完整源代码和版本安装包。
This repository contains the complete SuperScreenshot source code and release builds.

产品需求见 [REQUIREMENTS.md](REQUIREMENTS.md)，开发架构与修改指南见 [ARCHITECTURE.md](ARCHITECTURE.md)，版本变化见 [CHANGELOG.md](CHANGELOG.md)。
See [REQUIREMENTS.md](REQUIREMENTS.md) for product requirements, [ARCHITECTURE.md](ARCHITECTURE.md) for the development guide, and [CHANGELOG.md](CHANGELOG.md) for release changes.

## 开源许可 / License

本项目基于 [MIT License](LICENSE) 开源。使用、修改或再分发时请保留版权与许可证声明。

This project is open source under the [MIT License](LICENSE). Please retain the copyright and license notice when using, modifying, or redistributing the software.

## 本地打包与发布

运行 `./build-app.sh` 保留当前版本和构建号。仅在准备发布新版本时运行 `./build-app.sh --release`，默认补丁号和构建号各加一。需要指定更高版本时可配合 `RELEASE_VERSION`。打包不会自动上传。
