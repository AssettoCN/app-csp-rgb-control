# RGB 灯光控制

通过 OpenRGB 在《神力科莎》中控制 RGB 设备，让转速、赛旗和车辆状态触发灯效。支持为各设备分区配置效果，并保存和分享预设。

## 安装

1. 从本仓 Release 下载 `csp-rgb-control-v0.8.7-cn.1.zip`，可用同一 Release 的 `SHA256SUMS.txt` 验证文件。
2. 将 ZIP 解压到 Assetto Corsa 根目录，确认 `apps/lua/csp-rgb-control/manifest.ini` 存在。
3. 进入赛道后从应用栏打开 RGB Control。先确认 OpenRGB 已启用 SDK 服务器，再选中设备和分区。把按条件生效的灯效放在列表上方，把始终生效的灯效放在下方。

## 上游与许可

本应用由 x4fab 开发，基于 [CSP 官方应用 RGBControl](https://github.com/ac-custom-shaders-patch/app-csp-defaults/tree/7b9a279919ecc44cf0903dbb30547c53d03a2561/RGBControl)。许可与汉化详情见 [LICENSE](LICENSE) 和 [NOTICE.md](NOTICE.md)。
