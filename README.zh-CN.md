# MarkLite

[English](README.md) · [使用说明](docs/guide.zh-CN.md) · [性能实测](docs/performance-report.md)

面向 macOS 13 及以上的本地 Markdown 编辑器。用 Swift、AppKit 和 TextKit 1 实现。居中写作、按大纲跳转，随时切换等宽源码。无需账号，不请求网络资源。

![深色界面](docs/dark.png)

## 试用 0.2.1

需要 Swift 5.9 或更高版本及命令行开发工具。在项目根目录运行以下命令。

```sh
scripts/test
scripts/integration
scripts/build
open -a "$PWD/.build/MarkLite.app" Examples/海风来信.md
```

⌘O 打开文档，⇧⌘O 打开文件夹，⌘/ 切换模式，⇧⌘F 替换。按 ⌘S 立即保存。已有路径的文件默认在停止输入三秒后自动保存。保留 UTF-8、带 BOM 的 UTF-16 和原换行符。检测到原文件被外部改写时拒绝覆盖，请另存后比较。

排版模式会隐藏非编辑区域的标记。点击任务框、表格行或图片即可切换任务或编辑原文，⌘T 新建标签页。支持本地图片粘贴、基础语法高亮与异常退出草稿恢复。详见[验证报告](docs/test-report.md)。

## 开发与打包

在有图形桌面的会话中运行 scripts/benchmark 和 scripts/screenshots，后者需要录屏权限。scripts/deploy 使用本机开发身份安装到 ~/Applications，升级时递增 CFBundleVersion。scripts/package 独立生成当前架构的临时签名 ZIP 和 SHA-256 文件，未经公证，下载后可能被系统拦截。正式发布和回下载验证流程见英文 README。

MIT 协议。本预览版尚未发布 GitHub Release。

[0.2.1 稳定性与性能验证](docs/stability-0.2.1.md)。使用 scripts/deploy --keep-running 可在不退出应用的情况下安装更新，旧进程会在下次正常重启后切换到新版。
