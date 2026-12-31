# SuperScreenshot 开发架构与修改指南

本文档帮助开发者快速定位功能、判断改动影响范围。产品行为以 [REQUIREMENTS.md](REQUIREMENTS.md) 为准。

## 1. 技术概览

- 原生 Swift/AppKit 菜单栏应用，使用 Swift Package Manager 构建。
- 最低系统版本为 macOS 12.0。
- 截图和录屏基于 ScreenCaptureKit/CoreGraphics；视频编辑与导出使用 AVFoundation。
- 更新使用 Sparkle 2。
- 应用图标以 `AppBundle/Assets/SuperScreenshot.iconset` 为源。`build-app.sh` 复制同目录已验证的 ICNS。更换图标时用 `iconutil` 生成并反解，逐像素核对全部 10 个尺寸。本版在 ic04、ic05 的 ARGB 数据末尾各补一个零字节并更新块和文件长度，避免系统解码遗漏末尾的蓝色分量。
- 发布产物为同时包含 arm64 与 x86_64 的 Universal 应用和 ZIP。

## 2. 核心流程

### 截图

`AppDelegate/全局快捷键` → `CaptureCoordinator.beginSelection()` → `SelectionOverlayController` → `DirectAnnotationController` → 剪贴板、长截图或录屏

截图入口统一检查权限，主线程读取屏幕布局和本应用可共享窗口编号，`WindowCandidate.discover` 在后台查询窗口，同时 `ScreenCapture.freezeDisplays` 在本次触发事件内采集快照。覆盖层显示前复核屏幕布局，取色和裁剪复用同一快照。调整截图入口时保留重复触发保护，避免后台任务访问 AppKit 窗口。

`ScreenshotEditorView.renderedImage()` 先提交输入中的文字。仅当画布包含底图且无标注时直接返回当前图片，其他情况保留合成流程。`CaptureResponseTests` 使用独立剪贴板检查裁剪边界，并模拟多屏快照失败重试。

### 截图翻译

`DirectAnnotationController` 从当前选区发起 Vision OCR，在截图画布挂载 SwiftUI 遮罩，按识别、请求翻译和合成三个阶段切换内容。系统 Translation 或模型请求由遮罩视图承载。合成保留原图尺寸，根据 OCR 行的间距、对齐和字号合并连续文本，按段翻译后在各段像素区域内测量字体和行距，使用可容纳的最大字号并将译文垂直居中。合成时在原图文字区域对前景颜色取样，以段落主色绘制译文，并依照 Vision 词框给仍能唯一匹配的彩色片段着色。遮罩用 SwiftUI 时间轴驱动光环，通过可观察的段落计数更新进度。系统 Translation 按请求标识收集逐段结果，模型从 Chat Completions 流中的完整 JSON 字符串计算段落进度并在结束后校验整批译文。取消时卸载遮罩并取消等待中的任务，过期回调不更新画布。系统减少动态效果时停用光环动画。设置窗口按 SwiftUI 内容的理想高度调整 AppKit 面板。`ScreenshotTranslationProvider` 集中维护三个服务商的地址和默认模型，设置界面切换地址时通过 ScreenshotTranslationKeyStore 从应用支持目录加载对应的密钥文件。文件以 API 地址的 SHA-256 命名，目录权限 0700，文件权限 0600。推理开关存入 UserDefaults，模型请求只对已知官方端点和模型填充各自支持的参数。画布通过 `replaceImage` 切换底图，共用现有标注和剪贴板渲染。选区变化或编辑器关闭时取消翻译并清理状态。

### 长截图

`CaptureCoordinator.startLongCapture()` → `LongCaptureEngine` → `ImageStitcher` → 长截图状态与预览 → `ScreenshotEditorController`

`ImageStitcher` 的预览和导出共用切片及绘制逻辑。`FixedEdgeCleanup` 在三个不同的视口位置按像素核对两侧边缘，要求背景色占多数、整列图案在屏幕坐标上固定，并在按正文位移对齐后确实发生变化。符合条件的列只在后续切片仍吻合时才用实测背景色绘制。

自动滚动优先按请求步长附近的重叠区匹配。常规匹配失效时，`ImageStitcher.detectClampedAutomaticMotion` 在滚动方向上扩大范围，要求至少两段内容随页面移动且匹配位移无歧义。`LongCaptureEngine` 在连续两次采样确认位移及新增边缘稳定后才追加尾段。

### 录屏

`DirectAnnotationController`（齿轮预设/一键开始） → `RecordingToolbarController` → `ScreenRecorder` → `RecordingEditorController` → 保存或剪贴板

## 3. 模块与职责

| 文件 | 主要职责 | 修改时重点检查 |
| --- | --- | --- |
| `SuperScreenshotApp.swift` | 应用生命周期、录屏状态图标、更新入口。`makeStatusMenu` 构建原生分组菜单，`menuWillOpen` 刷新快捷键、屏幕读取权限和登录项状态 | 菜单本地化、录屏状态切换 |
| `CaptureCoordinator.swift` | 截图/长截图/录屏流程编排和控制器生命周期 | 覆盖层清理、异步状态、显示器归属 |
| `SelectionOverlay.swift` | 多屏覆盖层、窗口识别、拖选、取色提示。每屏复用冻结底图，取色刷新新旧面板，拖选由 `SelectionDamage` 覆盖新旧边框和尺寸文字，高亮切换时整屏刷新 | 坐标系、非激活窗口、键鼠事件 |
| `ScreenCapture.swift` | 权限、显示器快照、坐标与像素裁剪 | Retina、偏移显示器、系统版本 |
| `DirectAnnotationController.swift` | 选区上的直接标注、选区调整、工具栏转场 | 截图/长截图/录屏入口一致性 |
| `SharedAnnotationToolbar.swift` | 截图与录屏共享的标注工具栏 | 两类编辑器回调是否同步 |
| `ScreenshotEditor.swift` | 独立图片编辑器和标注画布实现 | 命中测试、文字编辑、渲染结果 |
| `ScreenshotTranslation.swift` | OCR、模型请求、译图合成、偏好与本地密钥文件 | OCR 坐标映射、模型返回顺序、上下文生命周期 |
| `ScreenshotTranslationProgress.swift` / `ScreenshotTranslationSettings.swift` | 翻译进度、系统语言下载、菜单栏翻译设置 | 最低系统版本、取消、模型配置 |
| `LongCaptureEngine.swift` | 长截图采集、自动滚动和任务状态 | 捕获节奏、停止/取消、预览提交 |
| `ImageStitcher.swift` | 位移检测、重叠匹配和图像拼接 | 重复内容、最小重叠、末尾判断 |
| `LongCaptureStatus.swift` | 长截图状态、预览与控制 | 所在显示器、用户反馈 |
| `SelectionBorder.swift` | 长截图/录屏选区边框及调整 | 选区边界、锁定状态 |
| `RecordingToolbarController.swift` | 齿轮设置面板、保存参数、直接开始、计时与停止 | 估算、持久化、重复停止 |
| `RecordingPreferences.swift` | 参数持久化及当前屏幕/选区的有效参数限制 | 高帧率回退、码率上限、默认值 |
| `ScreenRecorder.swift` | ScreenCaptureKit 录制与 MP4 写入 | 音视频同步、收尾和错误传播 |
| `RecordingEditorController.swift` | 视频预览、裁剪、标注、音频保留、导出 | 快速路径、进度、保存/剪贴板一致性 |
| `ShortcutRecorder.swift` / `GlobalHotKeyManager.swift` | 快捷键录制、注册和触发 | 冲突、持久化、生命周期 |
| `Localization.swift` / `AppBundle/Localizations` | 本地化读取和各语言字符串 | 新文本是否覆盖全部语言 |
| `AboutWindowController.swift` | 关于窗口及外部链接 | 版本信息和链接 |
| `CaptureDiagnostics.swift` | 截图与长截图诊断日志 | 日志中不得包含截图内容或敏感信息 |

## 4. 共享行为与耦合点

- `SharedAnnotationToolbar` 的截图主行包含录屏、最近工具、长截图、翻译和完成，记录/长截图采用同高 48 pt 的灰色按钮；录屏左下角叠加浅色独立齿轮点击区。撤销与删除放在左侧独立的 `actionsBackground/actionStrip` 中，仅有标注时出现。
- `SharedAnnotationToolbar` 同时服务截图和录屏；新增工具或调整颜色交互时必须验证两条流程。
- `ScreenshotAnnotationMode` 是共享工具模式定义；修改枚举时同步检查直接标注和录屏标注适配层。
- `SelectionBorderController` 同时用于长截图与录屏区域；修改拖拽或锁定逻辑会影响两者。
- 坐标在 AppKit 全局点、显示器局部点和输出像素之间转换；转换应集中使用 `ScreenCapture` 辅助函数，避免各控制器自行取整。
- 录屏编辑器在“无裁剪、无标注、音频设置不变”时有原文件快速路径，改动导出逻辑时不得破坏该路径。

- `ScreenshotEditorView.extendPreview` 将图像像素换算成视图刷新区域。画笔覆盖当前完整笔画以保留圆角抗锯齿，图形合并前后两次边界，马赛克按视图位移至少 0.5 点采样并刷新新增段。色块平铺固定在图像坐标，避免刷新范围改变纹理位置。修改描边宽度、箭头或坐标变换后运行 `AnnotationPreviewTests` 核对局部刷新。
- 自由画笔在 `ScreenshotEditorView` 中记录输出像素坐标、颜色和笔宽；输入按视图缩放换算笔宽，预览与导出共用渲染分支。画笔模式优先新增笔画，其他形状工具可命中笔画并整体移动；自由笔画不提供缩放手柄。
- `SharedAnnotationToolbar` 提供画笔与粗细控件；独立长截图编辑器同步提供入口。笔宽默认 4 pt，范围 1–24 pt，仅保存在当前编辑会话。

- `AnnotationToolsHoverView` 负责当前工具、工具面板及参数区域的悬停。当前工具移入后启动可取消的 300 ms 参数显示任务，提前退出取消；当前工具按钮按下时，`SharedAnnotationToolbar` 立即取消悬停计时并无动画关闭参数气泡；按钮按住、工具选择和面板动画期间禁止重新显示，右击及键盘打开也统一关闭参数。离开全部区域后延迟 180 ms 收起，选择后保持参数关闭，重新移入当前工具才计时显示。
- 参数使用 `NSPopover`；竖排工具选择使用当前工具上方的独立非激活子 `NSPanel`，`pickerAnimationTask` 用 220 ms smoothstep 插值面板高度及透明度，支持快速反向及减少动态效果。收回动画期间保留 `pickerPanel` 作为参数显示屏障，忽略窗口尺寸变化触发的进入/退出事件；动画结束按真实鼠标位置恢复悬停状态，鼠标仍位于当前工具时须移出再移入。主工具栏不移动，面板位置限制在屏幕可见范围。`toolPickerContentView` 提供交互测试入口。
- 主条高度 48 pt、初始宽 348 pt，有标注时向左增加 94 pt（86 × 48 pt 操作胶囊 + 8 pt 间距）；工具面板为 204 × 239 pt，使用半透明材质。
- `AnnotationToolPickerRow` 将工具图标、名称和图钉分列布局，并单独绘制当前、悬停与默认状态。工具按钮和图钉使用独立点击区域，面板不增加主条宽度。录屏与长截图与底板融合，完成按钮为深绿色，当前工具按钮以浅蓝背景标记选中状态，关闭按钮的系统边框。
- `AnnotationToolPreference` 使用 `UserDefaults` 的 `annotation.defaultTool` 保存默认图钉，实时截图、长截图编辑器和录屏标注初始化时读取同一偏好。图钉保存后调用与点选工具相同的 `activateTool`，切换当前工具并收起面板。
- `closeTransientUI()` 在完成、录屏、长截图、关闭或隐藏编辑器时取消悬停任务并立即关闭工具面板与参数气泡，避免临时 UI 泄漏进下一状态。
- `RecordingToolbarController` 在录制中按时间与视频/音频码率计算累计 MB 估算；与设置中的每分钟大小估算分开显示，不代表文件实测大小。

- 录屏设置采用 360 × 136 pt 三行布局，无完成按钮；设置更改自动保存。录屏浅色齿轮位于按钮左下角；`AnnotationSettingsHoverButton` 进入时立即取消已有气泡的关闭任务，并由 `SharedAnnotationToolbar` 启动可取消的 300 ms 显示任务，退出、点击或关闭临时 UI 时取消该任务；`RecordingToolbarController` 管理 180 ms 可取消关闭任务，气泡进入取消、退出重新计时。录制中使用 468 × 72 pt 布局：计时、双行参数/估算、结束、隐藏五个控件互不覆盖，准备状态的 FPS 标签须隐藏。

- `InstantTooltipToolbarView` 使用独立的忽略鼠标 `NSPanel` 展示提示，取消工具条内裁切；`ToolbarTooltipPlacement` 统一计算屏幕坐标、可见边界和光标避让区域。工具折叠或关闭时通过 `dismissInstantTooltip()` 清理。`Tests/ToolbarTooltipPlacementTests.swift` 覆盖顶部翻转、光标避让及偏移显示器边缘。

- `ImageStitcher.slices` 将每次位移累积为文档中的视口顶部坐标，维护已覆盖的顶部/底部边界；只从新视口裁出边界以外的像素，范围内回滚仅更新位置。最终导出与预览共用这条路径，`LongCaptureEngine` 仍保留完整已接受帧作为下一次匹配基准。`ImageStitcherTests` 用实际位移检测及像素级对比覆盖往返、反复回看、上下两端扩展。

- `SelectionView.setLockedSelection` 跳过未变化的屏幕并刷新新旧选区。冻结底图只绘一次，偶奇填充仅压暗高亮区域之外的背景。
- `ScreenshotEditorView.makeMosaicTile` 为每个画布按需生成一张独立的 128 × 128 灰度随机纹理。`drawMosaic` 禁用抗锯齿，在笔划内用不透明灰色打底，再按 16 像素方块平铺。录屏复用透明标注层，无需提取视频帧。合成失败时 `RecordingEditorController.export` 中止导出。
- `ScreenshotToolbarPlacement` 统一处理截图工具条初次显示与选区调整的定位：扣除完成按钮右侧 8 pt 留白，将按钮右边缘对齐选区；保持原先的下方优先、上方回退与可见区域限制。对应测试覆盖宽/窄选区及多屏边缘。

## 5. 本地持久化

- 开机自动启动由系统登录项管理。SuperScreenshotApp.swift 在 macOS 13+ 通过 LoginAction 将 SMAppService.mainApp.status 映射到菜单操作，每次展开菜单及切换后重新读取，不写入 UserDefaults。
当前通过 `UserDefaults.standard` 保存：

| 键 | 含义 |
| --- | --- |
| `shortcutKeyCode` | 全局快捷键键码 |
| `shortcutModifiers` | 全局快捷键修饰键 |
| `shortcutKeyLabel` | 快捷键显示文本 |
| `recording.frameRate` | 预设帧率，默认 60 FPS；不支持 120 FPS 的屏幕实际回退到 60，不覆盖预设 |
| `recording.bitRateMbps` | 预设码率，默认 1 Mbps，录制时按选区和有效帧率限制到 1–60 Mbps |
| `recording.capturesSystemAudio` | 是否录制系统声音 |

新增持久化设置时，应在此表记录键名、默认值和迁移策略，避免不同模块重复定义。

- `DirectAnnotationController` 持有录屏设置控制器；`RecordingToolbarController` 以 transient `NSPopover` 锚定左下角齿轮，关闭时保留选区及画布，选区变化时更新码率范围；开始录制时关闭设置，转入已锁定边框和紧凑录制工具条。
- `RecordingToolbarController.show(settingsOnly:settingsAnchor:)` 复用 FPS、码率和音频控件；`startImmediately` 无需显示准备界面便触发录制，开始成功后才启动计时和启用停止。启动失败时由协调器清理录制状态并恢复截图选区。

## 6. 平台与能力边界

- 应用最低支持 macOS 12；区域录屏仅在 macOS 13 及以上启用。
- 120 FPS 录制还取决于当前显示器刷新能力。
- 屏幕捕获必须获得系统“屏幕录制”权限。
- 应用当前采用临时/本地签名构建，发布说明须如实描述公证状态。
- 多显示器可能存在负坐标、不同缩放比例和不同可见区域，不能假定主屏原点为所有计算基准。

## 7. 测试与验证

- `Tests/RecordingPreferencesTests.swift` 验证录屏设置持久化、无效值恢复、120 FPS 回退和码率限制，以及左侧按钮/文字模式布局、设置不触发录制和一键启动回调。AppKit 窗口交互测试单独串行执行；核心测试可使用 `swift test --disable-sandbox --skip RecordingToolbarInteractionTests` 完整运行。
- `Tests/FreehandBrushTests.swift` 验证轨迹转折和松手终点、相交笔画独立撤销、移动删除、点状笔画、视图缩放与选区偏移后的导出像素。
- `Tests/ImageStitcherTests.swift` 当前覆盖显示器坐标、Retina 像素对齐和长截图拼接关键场景。
- 修改 `ScreenCapture`、`ImageStitcher` 或 `LongCaptureEngine` 时，先添加问题复现测试，再运行 `swift test`。
- 标注、AppKit 窗口交互和录屏导出目前主要依靠手工验证；涉及这些模块时至少走通截图完成、长截图、无声录屏、有声录屏、裁剪与导出路径。
- `build-app.sh` 默认沿用 Info.plist 版本。仅 `--release` 在应用副本中递增版本，验签、检查双架构并压缩成功后回写项目。普通打包遇到 appcast 中已发布的同名版本时使用 `-Local-Universal.zip`。
- 每轮修改完成后运行 `./build-app.sh`，确认：
  - `outputs/SuperScreenshot.app` 存在；
  - `outputs/SuperScreenshot-v<版本>-Universal.zip` 存在；
  - 应用内版本与 ZIP 文件名一致；
  - 主可执行文件包含 arm64 和 x86_64。

## 8. 修改检查清单

1. 先在 `REQUIREMENTS.md` 更新产品行为或验收标准。
2. 根据模块表确认直接影响和共享影响。
3. 新增用户可见文字时同步更新全部 `.lproj/Localizable.strings`。
4. 新增设置时记录默认值、`UserDefaults` 键和兼容策略。
5. 补充或运行与风险相称的自动测试与手工流程。
6. 在 `CHANGELOG.md` 的“未发布”章节记录用户可感知变化。
7. 构建 Universal 应用与 ZIP，并核对版本和架构。
8. 发布到 `appcast.xml` 时添加更新说明、签名并核对最终 feed。

## 9. 后续可维护性改进

- 优先将超大控制器中的“标注模型/命中测试/渲染”和“窗口布局/流程编排”逐步拆开，但不要为拆分而改变现有用户行为。
- 为快捷键持久化、文字标注状态转换、录屏大小估算和导出决策增加纯逻辑测试。
- 保持需求编号或章节稳定，使问题、提交和测试可以引用同一行为定义。

## 快捷启动与剪贴板

- SuperScreenshotApp 连接 CaptureCoordinator 和 Launcher/QuickLauncher。后者管理非激活面板、录键与生命周期。launcher.enabled 和 launcher.history 为独立的 UserDefaults 开关。CommandGesture 和 GlobalCommandListener 处理双击，组合键通过 GlobalHotKeyManager 按事件 ID 分发。AppCatalog 后台扫描应用。
- LauncherView 和 LauncherSettings 继承系统 colorScheme。设置页使用独立标题栏、快捷启动与历史两组，开关保持原生辅助功能语义。检查时切换深浅色、权限和录键状态。
- 开启记录后每 0.8 秒检查剪贴板，快速连续复制可能遗漏中间内容。截图成功复制后直接传递合成图。ClipboardArchive 串行归档到 Application Support/SuperScreenshot/ClipboardHistory，历史写入、重载和删除按发起顺序执行。缩略图按需读取，悬停任务延迟读取原件。策略与交互边界见 REQUIREMENTS 第 12 节和 QuickLauncherTests。

- LauncherPanel 只观察本窗口当前编辑器的 NSTextStorage，临时组字用于查询，SwiftUI 绑定保留已提交文本。AppCatalog 默认优先加入主应用包。LauncherInputTests 用隐藏面板验证中英文组字与截图键分发。
- CaptureCoordinator.beginSelection 在 freezeDisplays 前收集可见浮窗的 AppKit 坐标，冻结后关闭真实面板。浮窗按前后顺序排在普通窗口候选前，因其层级高于常规窗口。输入法组字时优先处理截图键，录制快捷键时除外。

- 快捷启动启用后 QuickLauncher 在后台按目录层级扫描，首次每 20 条发布增量结果，后续扫描保留旧索引至完成。panelArea 以屏幕 visibleFrame 顶边为主体上限，两侧及底部保留 10 点。preparedPanel 优先恢复会话内拖动位置，默认顶部居中，展开详情和问答扩展共用这一边界。preparedPanel 预布局并按窗口尺寸复用，关闭时结束编辑、清空输入，禁用并关闭或退出时释放。剪贴板检查推迟到展示之后。
- LauncherView 用 LazyHStack 按需生成卡片。LauncherPanel 仅对历史区命中的 NSScrollView 转换滚轮输入，HistoryWheel 以实际帧间隔做指数插值，停止时释放定时器。HistoryWheelTests 覆盖目标累加、反向、限位、不同刷新率和实际列表命中。
- HistoryAge 按复制时刻计算显示单位和下一次变化时间。HistoryAgeLabel 只在面板展示期间挂载，用可取消的 SwiftUI task 等待该边界，不用全局秒级刷新。
- LauncherSurface 在 NSHostingView 之外留 40 点绘制空间，以固定圆角遮罩和旋转的 CAGradientLayer 实现流光，显示、隐藏与减少动态效果控制动画。LauncherPanel.bodyFrame 供截图吸附和预览定位使用。HistoryCard.cardBackground 绘制低饱和选中底色与淡蓝光晕。首尾留白位于卡片的滚动定位范围内，避免 scrollTo 切掉留白。HistoryWheelTests 验证尺寸、命中区域和动画开关。
- LauncherDragArea 将指定标题区域的鼠标按下交给 NSWindow.performDrag。QuickLauncher.endPresentation 通过 rememberDrag 按屏幕可用区域在内存保留主体原点，preparedPanel 恢复后外扩光晕。LauncherInputTests 检查区域命中、多屏定位和边界。AppDelegate.menuWillOpen 读取 launcher.enabled 更新菜单项状态，StatusMenuTests 覆盖启用与关闭。
- LauncherView.results 的 ForEach 和 ScrollViewReader 统一使用应用 URL 标识，序号仅表示当前选中位置。LauncherInputTests.narrowingSearchReplacesRenderedFirstRow 比较逐字过滤与直接搜索时首行渲染结果，避免旧行复用。

## 快捷命令

- QuickCommand 和 WebEngine 解析明确的命令前缀、校验 HTTPS 模板并编码查询。QuickLauncher 通过 launcher.engines 持久化模板，LauncherSettings 中 WebEngineSettings 管理。LauncherView 的点击与 QuickLauncher.handleKey 的回车统一调用 executeCommand。未命中命令仍走应用索引。
- ChatOptionButtons 通过 AppStorage 共享 launcher.deepSeek.thinking 和 launcher.deepSeek.search。DeepSeekChat.request 读取 ChatOptions，独立设置 thinking，开启联网时使用 deepseek-flash 和 deepseek_web_search，关闭时沿用原模型选择。QuickCommandTests.independentChatOptions 验证四种组合。
- LauncherIcon.swift 缓存四种原色图标，build-app.sh 从 AppBundle/Assets 复制至 Resources。百度和 DeepSeek 来自 legal-workbench/public/launcher，Google 来自 https://www.google.com/images/branding/googleg/1x/googleg_standard_color_128dp.png ，豆瓣来自 https://www.douban.com/favicon.ico 。品牌权利归各自权利人。
- ChatAnswer.swift 的 AnswerBlock 解析管道表格，AnswerTable 按前 40 行估算列宽，使用相同列宽在整表上叠加不拦截鼠标的竖线，随内容横向滚动。AnswerTable 单独跟踪悬停状态，在表格上方预留 35 点悬停区域，下载按钮与可见表格右缘对齐。ChatTableExport 在后台对点击时的行数据进行 CSV 引号转义、公式前缀防护并写入带 BOM 的 UTF-8 文件，使用 withoutOverwriting 和数字后缀处理重名。InlineChat 通过 AnswerExtent 汇总最大表宽及内容高度，QuickLauncher.fitAnswer 按 64 点增量限制到屏幕可见范围。LauncherPanel.resizeBody 使用可取消的 200 毫秒缓出动画，切换模式和拖动时取消。ChatAnswerTests 覆盖解析、尺寸、取消与图标资源。
- QuickLauncher 在同一 LauncherPanel 展开 InlineChat，FollowUpTextView 独立处理追问和输入法，ChatSession 在内存维护本轮上下文，取消或重试时检查轮次 ID。DeepSeekChat 使用翻译模块的官方预设、按端点隔离的 ScreenshotTranslationKeyStore 和拒绝重定向的会话代理。临时 URLSession 以 SSE 读取，ChatStream 校验结束标记，约每 50 毫秒合并显示内容。QuickCommandTests 使用模拟回调验证请求边界、取消、追问和浏览器跳转。
- QuickCalculation 本地解析算式，按加减、乘除、正负号及右结合乘方分层求值。百分比除以 100，常规计算使用 Decimal，非整数或大指数幂使用 Double 近似。限制算式长度和递归深度。QuickLauncher 在输入或搜索引擎变化时更新 command，执行有效计算命令才写剪贴板。QuickCalculationTests 验证运算、分流及回车复制。
- QuickCommand 识别 bd、gg、ds、db。LauncherSettings 底部显示提示。QuickLauncher 仅对提交到输入框的 db 片名触发 MovieLookup 延时查询，切换输入或收起时 collapseDetails 取消并还原尺寸。Douban 从公开建议与详情读取并按标题核对，限制响应长度及海报域名，ImageIO 缩图后内存缓存。MovieResults 显示星级、简介及悬停海报。InlineCommandTests 覆盖评分解析与快捷窗内交互。
- ChatHistory 通过串行队列在 Application Support/SuperScreenshot/DeepSeekHistory 按会话 UUID 原子写入 JSON，目录权限 0700、文件 0600，排除备份，未另加密。ChatHistoryView 只加载摘要列表，resumeChat 读取原会话并沿用 ID，ChatSession 在回答结束后保存。InlineCommandTests 覆盖恢复、续聊、删除及清空。
