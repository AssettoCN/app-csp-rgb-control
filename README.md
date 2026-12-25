# RGB 灯光控制（RGB Control）

## 简介与前置要求

在《神力科莎》（Assetto Corsa）中，通过 OpenRGB 让设备灯光随发动机转速、赛旗和车辆状态变化。

这是 AssettoCN 汉化的独立中文版，沿用上游 MIT 许可。应用依赖 Custom Shaders Patch（CSP），请使用 CSP build 3442 或更新版本。

请先启动 OpenRGB 并启用 **SDK 服务器**。安装包不含 OpenRGB。窗口设置中的「使用内置程序」默认开启，未检测到 SDK 服务器时，应用会尝试下载并运行精简版 OpenRGB。

## 安装方式

**推荐通过 OpenShelf 游戏内伴侣一键热装。** [查看「RGB 灯光控制」商店详情页](https://openshelf.acmods.cn/apps/csp-rgb-control)

也可使用本仓库的 ZIP 安装包。

1. 从 [Releases](https://github.com/AssettoCN/app-csp-rgb-control/releases) 下载 `csp-rgb-control-v0.8.7-cn.1.zip` 和同一版本的 `SHA256SUMS.txt`。
2. 在下载目录打开 PowerShell，运行 `Get-FileHash .\csp-rgb-control-v0.8.7-cn.1.zip -Algorithm SHA256`，将结果中的哈希值与 `SHA256SUMS.txt` 里的对应值比对。
3. 校验一致后，将 ZIP 拖入 Content Manager 确认安装，或将包内的 `apps/` 解压到 Assetto Corsa 根目录。确认 `apps/lua/csp-rgb-control/` 下直接包含 `manifest.ini` 和 `csp-rgb-control.lua`。

## 使用说明

进入赛道，从应用栏打开 **RGB Control**。

1. **选择设备和分区**　切换到目标设备的标签页，展开要控制的分区。若未显示设备，请先确认 OpenRGB 能识别设备且 SDK 服务器正在运行。
2. **添加灯效**　点击「添加」，在「按条件生效」中选择「赛旗」「车辆状态」或「RPM」。这三种灯效分别响应赛旗变化、转向灯或倒车灯等车辆状态，以及发动机转速。
3. **拖动调整顺序**　每个分区由列表中首个生效的灯效决定颜色。将按条件生效的灯效放在上方，将纯色等始终生效的灯效放在下方。例如，把「赛旗」放在「RPM」上方，出示黄旗时就会优先显示黄灯。
4. **保存和分享**　点击「分区」，在「分区预设」下点击「保存」并命名。要分享已保存的预设，点击同一处的「加载」，选择「浏览 RGB 预设交换」→「分享预设」。预设交换需要联网访问上游服务。

## 上游来源、许可与汉化

原作者为 x4fab / AC Modders Team。[上游目录 RGBControl/](https://github.com/ac-custom-shaders-patch/app-csp-defaults/tree/7b9a279919ecc44cf0903dbb30547c53d03a2561/RGBControl) 提供源代码，本版运行文件来自 CSP App Shelf 的 [RGB Control 0.8.7 官方安装包](https://acstuff.club/app/app-loader/app-RGBControl-0.8.7.zip)。

AssettoCN 汉化了设备与分区界面、灯效、条件、预设交换和连接状态，保留了上游的配置表达式关键字。上游 MIT 许可原文见 [LICENSE](LICENSE)，改动详情见 [NOTICE.md](NOTICE.md)。
