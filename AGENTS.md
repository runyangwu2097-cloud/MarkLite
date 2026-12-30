# MarkLite 本地部署

每次本地部署都要完成升级、重启、验证和清理，只保留最新可用版本。

1. 使用 `./scripts/deploy` 安装到 `~/Applications/MarkLite.app`。应用正在运行时使用 `./scripts/deploy --keep-running`，保留旧副本直到重启验证通过。
2. 正常退出旧进程，确认退出后从上述安装路径打开新版。遇到未保存提示时保留用户的选择，不强制退出。
3. 对照项目 `Info.plist` 核对安装版本和 Build 号，确认新进程实际加载的是该安装路径下的新版可执行文件。检查签名、启动窗口及 `~/Applications/MarkLite.app/Contents/MacOS/MarkLite --check-editor` 的结果。
4. 验证全部通过后，自动清理本地部署遗留的旧版 MarkLite 安装包和备份，包括 `~/Applications/.MarkLite.*/MarkLite.app`。逐项确认应用标识、版本和路径，确保没有进程仍在使用旧副本。保留最新版本，不删除用户文档、配置、其他应用或 GitHub 发布资产。
5. 复查旧副本已清理且新版仍在正常运行。若重启或验证失败，保留回滚副本并报告原因。无法确认归属或版本的文件不删除，列出待核对项。
