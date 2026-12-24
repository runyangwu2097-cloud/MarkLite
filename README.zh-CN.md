# MarkLite

[English](README.md) · [使用指南](docs/guide.zh-CN.md) · [更新说明](https://github.com/runyangwu2097-cloud/MarkLite/releases/tag/v0.5.0)

MarkLite 是一款 macOS 原生 Markdown 编辑器。居中写作，沿大纲阅读长文，双击放大流程图。文档保存在本地，无需账号，可离线使用。

**[下载 MarkLite 0.5.0（Apple 芯片）](https://github.com/runyangwu2097-cloud/MarkLite/releases/download/v0.5.0/MarkLite-0.5.0-arm64.zip)** · [SHA-256 校验文件](https://github.com/runyangwu2097-cloud/MarkLite/releases/download/v0.5.0/MarkLite-0.5.0-arm64.zip.sha256) · [历史版本](https://github.com/runyangwu2097-cloud/MarkLite/releases)

适用于运行 macOS 13 或更高版本的 Apple 芯片 Mac。解压后，将 **MarkLite.app** 拖入「应用程序」。发布包使用临时签名，未经 Apple 公证，首次打开时可能被系统拦截。

![MarkLite 0.5.0 浅色界面，左侧是章节大纲，正文中有海岛插图和任务清单](docs/v0.5.0/zh-light.png)

## 0.5.0 新增与改进

- **改完一段，原地继续读。** 编辑普通段落后按 Esc，MarkLite 只重新排版这一段。修改表格、代码围栏或段落结构时，仍会完整重排。
- **上下滚动看图。** 优先加载屏幕内的图片，再沿滚动方向预加载附近的图片。多张图片陆续确定高度时，MarkLite 会合并位置调整，尽量让正在读的文字留在原处。
- **从大纲跳转。** 点击标题后，目标章节在滚动期间保持高亮。手动滚动时，大纲恢复跟随正文。跳转不会进入编辑状态。开启系统的「减少动态效果」后会直接定位。
- **看清图文细节。** 正文中的静态 SVG 先以更高分辨率绘制，再缩小到显示尺寸，让小字和细线更清晰。折叠箭头与标题首行文字垂直居中。

### 长文档性能实测

在一份 10,000 行的测试文档中，连续修改靠前的普通段落 10 次。退出编辑的中位耗时从 0.4.7 开发版的 **28.7 毫秒** 降至 0.5.0 的 **0.21 毫秒**。这项测试只计时退出编辑的处理过程。

在另一份含图片的长文档中，5 轮上下滚动共采样 1,300 次，未检测到阅读位置漂移或大纲高亮错位。其中 8 次采样间隔超过 16.67 毫秒。[测试程序](Tests/Page/main.swift)在隐藏窗口中运行，实际显示帧率会随设备和文档而变化。

## 阅读与编辑

- **折叠章节。** 点击标题左侧的箭头或按 ⌥⌘L，正文和下级标题会一起收起。按 ⇧⌥⌘L 展开全部。从大纲跳转时，目标所在的章节会自动展开。
- **原位编辑。** 双击选词，三击选中整段。按住 ⌘ 单击、按回车或右键选择「编辑」进入编辑状态，支持原生中文输入。按 Esc 在当前位置继续阅读。按 ⌘/ 切换排版与源码模式。
- **放大查看图片。** 本地图片与正文等宽，支持部分静态 SVG 图示。双击打开预览，支持的静态 SVG 可放大至 12 倍。用滚轮或双指捏合缩放，拖动查看细节。按 Esc 回到原阅读位置。按住 ⌘ 单击可编辑图片链接。
- **整理技术笔记。** 直接勾选任务，逐行编辑表格，长单元格自动换行。浅色和深色模式均支持代码语法高亮。

![MarkLite 0.5.0 深色界面，展示行程表格、行内代码和 Swift 代码块](docs/v0.5.0/zh-dark.png)

## 文件与恢复

按 ⌘O 打开文件，⇧⌘O 打开文件夹，⌘T 新建标签页，⌘S 立即保存。已有路径的文档默认在停止输入三秒后自动保存，保留支持的原始编码和换行符。文档和图片在其他应用中修改后会自动刷新，也可按 ⌘R 手动刷新。若本地有未保存的修改，MarkLite 会保留本地内容并提示冲突。异常退出后，恢复的草稿会以未命名副本打开。

## 从源码构建

MarkLite 使用 Swift、AppKit、Core Text 和 TextKit 1 开发。安装 Swift 5.9 或更高版本和命令行开发工具后，在仓库根目录运行以下命令。

```sh
scripts/test
scripts/integration
scripts/stability
scripts/build
open -a "$PWD/.build/MarkLite.app" Examples/海风来信.md
```

[架构说明](docs/architecture.md) · [测试报告](docs/test-report.md) · [性能实测](docs/performance-report.md) · [0.2.1 稳定性报告](docs/stability-0.2.1.md)

## 开发与打包

- 在已登录的图形桌面运行 `scripts/benchmark` 和 `scripts/screenshots`，窗口截图需要录屏权限。运行 `scripts/stability` 可在后台测试编辑器。
- `scripts/deploy` 将开发签名版本安装到 `~/Applications`。升级时递增 `CFBundleVersion`。使用 `--keep-running` 可保留当前窗口，重启后加载新版。
- `scripts/package` 为当前架构生成临时签名的 ZIP 和 SHA-256 校验文件。维护者发布及回下载验证步骤见[英文说明](README.md#development-and-packaging)。

[MIT 许可证](LICENSE)
