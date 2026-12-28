# MarkLite

[English](README.md) · [使用指南](docs/guide.zh-CN.md) · [更新说明](https://github.com/runyangwu2097-cloud/MarkLite/releases/tag/v0.9.8)

MarkLite 是一款 macOS 原生 Markdown 编辑器。居中写作，沿大纲阅读长文，双击放大流程图。文档保存在本地，无需账号，可离线使用。

**[下载 MarkLite 0.9.8 DMG](https://github.com/runyangwu2097-cloud/MarkLite/releases/download/v0.9.8/MarkLite-0.9.8-arm64.dmg)** · [ZIP](https://github.com/runyangwu2097-cloud/MarkLite/releases/download/v0.9.8/MarkLite-0.9.8-arm64.zip) · [DMG 校验值](https://github.com/runyangwu2097-cloud/MarkLite/releases/download/v0.9.8/MarkLite-0.9.8-arm64.dmg.sha256) · [ZIP 校验值](https://github.com/runyangwu2097-cloud/MarkLite/releases/download/v0.9.8/MarkLite-0.9.8-arm64.zip.sha256) · [历史版本](https://github.com/runyangwu2097-cloud/MarkLite/releases)

## 0.9.8 新功能

- 关闭最后一个标签页后回到起始页，窗口保持打开，不再自动创建未命名文档。
- 在「项目」中浏览文件，在「大纲」中定位当前文档的标题。切换文件时保留目录展开状态，修复侧栏闪烁和长文件名突然缩短的问题。
- 每个标签页都显示关闭按钮。关闭当前标签页时保留原窗口和最大化状态。

## 测试导图

- 直接在 Markdown 导图中编写测试用例。Tab 添加子节点，Enter 添加同级，⌥Tab 添加模块。试试[登录回归示例](Examples/TestMap.md)，或查看[导图操作指南](docs/MindMap.md)。
- 按标签和状态筛选，批量更新匹配节点，快速定位失败项。模块进度只统计用例标题。
- 画布和 PNG、SVG 导出均显示 P0–P2 等级徽章、模块进度条和与内容等高的左侧色条。

## 安装与更新

需要 Apple 芯片 Mac 和 macOS 13 或更高版本。请选择一种安装方式，避免同时保留多个副本。

**图形安装。** 打开 DMG，将 MarkLite 拖到 Applications，推出磁盘后从「应用程序」启动。也可以解压 ZIP 并拖入同一目录。手动升级前先保存并退出，再替换旧应用。

**Homebrew。** 已安装 [Homebrew](https://brew.sh/) 的用户可用以下命令从[项目 Tap](https://github.com/runyangwu2097-cloud/homebrew-tap) 安装。若已有手动安装的副本，请先退出并将旧应用移出「应用程序」。

```sh
brew install --cask runyangwu2097-cloud/tap/marklite
```

退出 MarkLite 后运行以下命令升级。

```sh
brew update && brew upgrade --cask runyangwu2097-cloud/tap/marklite
```

如需卸载，请运行以下命令。

```sh
brew uninstall --cask marklite
```

**检查更新。** 选择「MarkLite → 检查更新…」查询 GitHub 最新正式版。仅手动检查时联网，不上传文档内容，不会自动安装或重启。

**首次打开。** 三种安装方式均采用临时签名，未经 Apple 公证，macOS 可能拦截。请确认来源可信，并将安装包与对应的 .sha256 文件放在同一目录，在该目录中运行以下命令。ZIP 用户请将 dmg 换为 zip。

```sh
shasum -a 256 -c MarkLite-0.9.8-arm64.dmg.sha256
```

校验失败请勿运行。校验值只能确认文件是否一致。若已核实来源且 macOS 提示无法验证开发者，请参阅 [Apple 官方说明](https://support.apple.com/zh-cn/102445)。不要关闭系统安全保护。

![MarkLite 0.5.2 浅色界面，左侧是章节大纲，正文中有海岛插图和任务清单](docs/v0.5.2/zh-light.png)

## 阅读和编辑技巧

- **切换界面语言。** 在「MarkLite → 语言」选择跟随系统、简体中文或 English。菜单、侧栏和状态栏即时切换。退出并重新打开 MarkLite 后，系统提供的打开和保存对话框也会切换。此设置仅影响 MarkLite。
- **在正文里右键操作。** 选中文字后可设置粗体、斜体、链接或标题级别。右键点击标题可折叠本节，点击图片可打开预览，点击任务可切换完成状态。
- **删除空行后继续编辑。** 在段落边界用退格键或向前删除键移除空行时，光标留在段落编辑器中，避免页面跳到底部。
- **选中文字更清楚。** 选区绘制在文字下方，保留代码原色。跨行选区避开行间距，行内代码的选区与背景对齐。

### 长文档性能实测

普通段落单独排版，图片优先加载可见区域，再沿滚动方向预加载。点击大纲时，目标标题保持高亮，手动滚动后恢复跟随。

在 0.5.4 的一次[隐藏窗口测试](Tests/Page/main.swift)中，连续编辑一万行文档靠前的段落 10 次，退出编辑的处理耗时中位数为 **0.22 毫秒**。另一份含图文档的 1,300 次滚动采样中，未检测到位置漂移或大纲错选，6 次采样间隔超过 16.67 毫秒。实际显示帧率因设备和文档而异。

## 阅读与编辑

- **折叠章节。** 点击标题左侧的箭头或按 ⌥⌘L，正文和下级标题会一起收起。按 ⇧⌥⌘L 展开全部。从大纲跳转时，目标所在的章节会自动展开。
- **原位编辑。** 双击选词，三击选中整段。按住 ⌘ 单击、按回车或右键选择「编辑」进入编辑状态，支持原生中文输入。按 Esc 在当前位置继续阅读。按 ⌘/ 切换排版与源码模式。
- **放大查看图片。** 本地图片与正文等宽，支持部分静态 SVG 图示。双击打开预览，支持的静态 SVG 可放大至 12 倍。用滚轮或双指捏合缩放，拖动查看细节。按 Esc 回到原阅读位置。按住 ⌘ 单击可编辑图片链接。
- **整理技术笔记。** 直接勾选任务，逐行编辑表格，长单元格自动换行。浅色和深色模式均支持代码语法高亮。

![MarkLite 0.5.2 深色界面，展示行程表格、行内代码和 Swift 代码块](docs/v0.5.2/zh-dark.png)

## 文件与恢复

**项目侧栏**。在「项目」中点底部的「添加」或按 ⇧⌘O，可一次选择多个目录。项目路径和手动展开的目录保存在本机。右键项目可从列表移除，不删除磁盘文件。通过 Finder 打开的项目外文件不会自动加入项目列表。

单击文档在当前窗口的标签组中打开，重复点击复用已有标签。按 Control-Tab 或 Control-Shift-Tab 前后切换。当前文件会自动定位并高亮。选中文件夹后按 ⇧⌘N、点新建按钮或右键选择「在此新建文档」，输入名称即可创建 Markdown 文件。省略扩展名时自动补全 .md，同名文件不会被覆盖。

按 ⌘O 打开文件，⌘T 新建标签页，⌘S 立即保存。已有路径的文档默认在停止输入三秒后自动保存，保留支持的原始编码和换行符。文档和图片在其他应用中修改后会自动刷新，也可按 ⌘R 手动刷新。若本地有未保存的修改，MarkLite 会保留本地内容并提示冲突。异常退出后，恢复的草稿会以未命名副本打开。

## 从源码构建

MarkLite 使用 Swift、AppKit、Core Text 和 TextKit 1 开发。安装 Swift 5.9 或更高版本和命令行开发工具后，在仓库根目录运行以下命令。

```sh
scripts/test
scripts/language-test
scripts/update-test
scripts/integration
scripts/stability
scripts/build
open -a "$PWD/.build/MarkLite.app" Examples/海风来信.md
```

[架构说明](docs/architecture.md) · [测试报告](docs/test-report.md) · [性能实测](docs/performance-report.md) · [0.2.1 稳定性报告](docs/stability-0.2.1.md)

## 开发与打包

- 在已登录的图形桌面运行 `scripts/benchmark` 和 `scripts/screenshots`，窗口截图需要录屏权限。运行 `scripts/stability` 可在后台测试编辑器。
- `scripts/deploy` 将开发签名版本安装到 `~/Applications`。升级时递增 `CFBundleVersion`。使用 `--keep-running` 可保留当前窗口，重启后加载新版。
- `scripts/package` 在 Apple 芯片 Mac 上生成 DMG、ZIP 和各自的 SHA-256 校验文件。发布脚本会回下载并验证这四个文件，再更新 Homebrew Tap。详见[维护者指南](docs/releasing.md)。

[MIT 许可证](LICENSE)
