# USB Everything v1.0.0

U 盘便携版文件极速检索客户端，界面与搜索语法参考 Voidtools Everything，**只索引、只检索 U 盘自身**，不写注册表、不写 `%APPDATA%`。

## 下载与运行

- `USB-Everything.exe`：单文件客户端（自带检索图标，内嵌 PowerShell 核心与脚本），**复制到 U 盘根目录双击即可运行**。
- `assets/app.ico`：程序检索图标（多尺寸 16/24/32/48/64/128/256）。

只需 Windows 10/11（自带 PowerShell 5.1 + .NET Framework 4.8），无需安装、无需管理员权限、无需 Python / .NET SDK。

## 功能

- 自动识别 U 盘：exe 放在 U 盘上时只锁定该盘；放在电脑上运行时优先选中已插入的可移动盘，也可在顶部下拉框切换。
- 窗口标题栏、任务栏与托盘均有检索图标，托盘支持双击显示/隐藏、右键重建索引与退出。
- 结果列表按 Windows 系统关联显示真实文件类型图标（文件夹、txt、iso、zip、exe 自身图标、lnk 快捷方式箭头等），与 Everything 一致。
- 即时过滤：空格 AND、`-` 排除、`ext:iso;zip`、`path:关键词`、正则、区分大小写、匹配路径、仅文件 / 仅文件夹。
- 自带轻量索引缓存（`<U盘>\.usb-everything\index-<盘符>.tsv`），目录修改时间剪枝增量更新，每 20 秒自动刷新，`F5` 强制重建。
- 双击 / `Enter` 打开，`Ctrl+Enter` 打开所在文件夹，`Ctrl+C` 复制路径，`Esc` 清空搜索，列头排序，右键菜单复制文件。

## 说明

- 适用于 exFAT / FAT32 / NTFS U 盘与移动硬盘；exFAT 无 USN 变更日志，新增/删除文件在 20 秒内或按 `F5` 后进入索引。
- MIT 许可，与 Voidtools 无关。
