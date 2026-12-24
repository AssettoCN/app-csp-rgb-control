# RGB 灯光控制的上游来源与改动说明

- 原作者为 x4fab / AC Modders Team。
- 上游项目为 [ac-custom-shaders-patch/app-csp-defaults](https://github.com/ac-custom-shaders-patch/app-csp-defaults)，对应固定提交中的 [RGBControl/](https://github.com/ac-custom-shaders-patch/app-csp-defaults/tree/7b9a279919ecc44cf0903dbb30547c53d03a2561/RGBControl)。
- 运行时基线为 [CSP AppShelf 官方 0.8.7 ZIP](https://acstuff.club/app/app-loader/app-RGBControl-0.8.7.zip)。其 SHA-256 为 `3af1b9e6576b187a8f1d0c89597802d1d75d3ac493e2be47f8129a87bb390bb7`。
- 独立中文版本为 `0.8.7-cn.1`，沿用上游 [MIT 许可证](LICENSE)。

## 拆分与汉化

- 主脚本由 `RGBControl.lua` 改名为 `csp-rgb-control.lua`，对应 `apps/lua/csp-rgb-control/`。更新 manifest 的应用元数据，保留原窗口配置、标题和入口。
- 官方 AppShelf 提供 0.8.7 的完整运行时。该版本的公开 Git 提交未找到；固定 Git 提交中的 RGBControl manifest 为 0.8.5，且缺少 AppShelf 包内的 lib/exchange.lua。以上述官方 ZIP 为运行时基线，MIT 原文取自该固定提交的仓库根目录。
- 翻译设备与分区界面、灯效、条件、预设交换和连接状态。设备名、服务端数据、诊断日志及用于配置表达式的关键字沿用上游。
- 上游允许在未检测到 SDK 服务器时下载并运行其精简版 OpenRGB。安装包未附带该外部程序。预设交换也依赖上游服务。
