# USB Everything

<p align="center"><img src="assets/icon.svg" alt="USB Everything icon" width="128" height="128"></p>

一个放在 U 盘上、即插即用的 Windows 文件极速检索工具。界面与搜索语法参考 [Voidtools Everything](https://www.voidtools.com/)，但**只索引、只检索一块 U 盘**，不会扫描本机硬盘，也不会向系统写入任何数据。

## 下载客户端（Release）

从 [Releases](../../releases/latest) 下载 `USB-Everything.exe`（单文件客户端，自带检索图标，内嵌 PowerShell 核心）和 `app.ico`，把 exe 复制到 U 盘根目录双击即可运行。每次推送到 `main` 会由 GitHub Actions 自动编译并发布到 `v1.0.0` Release。

发布者本地操作：先在 GitHub 新建空仓库 `USB-Everything`，再双击 `publish_to_github.cmd` 推送 main；Actions 会自动生成图标、编译带图标的 `USB-Everything.exe` 并创建 Release。也可以直接双击 `build_exe.cmd` 在本地生成 exe。

> 适用于 exFAT / FAT32 / NTFS 格式的 U 盘、移动硬盘。无需安装、无需管理员权限、无需 Python / .NET SDK / 编译器，Windows 10/11 自带 PowerShell 5.1 + .NET Framework 即可运行。

## 为什么自己写，而不是改 Everything 本体？

- Everything 本体是闭源免费软件，源码不可修改；官方 [everything_sdk3](https://github.com/voidtools/everything_sdk3) 与 [es](https://github.com/voidtools/es) 依赖本机已运行的 Everything 服务，不是完全独立的便携程序。
- GitHub 上的开源替代品（如 [Lertaro](https://github.com/chenjingxiong/Lertaro)、[SwiftList](https://github.com/SwiftList/SwiftList)）基于 .NET 10 + SYSTEM 后台服务 + 插件体系，功能强大但体积和依赖较重，面向"全盘搜索 + 启动器"，不方便缩成"只扫 U 盘"的单目录绿色工具。
- Everything 的毫秒级速度来自直接读取 NTFS `$MFT` / USN 日志；而 U 盘常见格式是 **exFAT**，没有 MFT 也没有 USN 日志。因此本项目采用「**U 盘内自带轻量索引缓存 + 目录修改时间剪枝增量更新 + 内存过滤**」的方案，插入任意 Windows 电脑都能保持极速检索。

## 特性

- **锁定 U 盘**：程序放在 U 盘上时自动锁定自身所在盘符；放在电脑上运行时自动优先选择已插入的可移动磁盘，也能在顶部下拉框手动切换。
- **零系统写入**：索引缓存与配置全部保存在程序目录下的隐藏文件夹 `.usb-everything\`，不写注册表、不写 `%APPDATA%`、不创建服务。
- **秒开、秒搜**：长文件名预计算大小写与显示字段，ListView 虚拟模式渲染；输入防抖 120ms；缓存命中后即时出结果。
- **增量索引**：按目录 `LastWriteTime` 剪枝，只重扫变动目录；每 20 秒自动增量刷新，也可按 `F5` 强制全量重建。
- **Everything 风格搜索**：空格分词 AND、`-` 排除、`ext:iso;zip`、`path:关键词`、正则、匹配大小写、匹配路径、仅文件 / 仅文件夹。
- **检索程序图标**：窗口标题栏、任务栏、托盘和搜索框均使用自绘放大镜 + U 盘图标（多尺寸 ICO），托盘支持双击显示/隐藏、右键重建索引与退出。
- **常用操作**：双击或 `Enter` 打开、`Ctrl+Enter` 打开所在文件夹、`Ctrl+C` 复制完整路径、`Esc` 清空搜索、右键菜单复制文件、列头点击排序、文件类型图标。

## 使用方法

1. 把整个文件夹复制到 U 盘根目录（例如 `G:\USB-Everything\`）。
2. 双击 `启动搜索.cmd`。
3. 顶部下拉框显示当前检索的盘符（如 `G: RED8G [U盘]`），直接输入文件名即可实时过滤。
4. 首次运行会扫描 U 盘并建立索引；以后每次打开直接读取缓存，并按目录修改时间做增量更新。
5. 换到另一台电脑、盘符变化时无需任何配置，程序会自动识别自身所在盘符。

> 若双击 `.cmd` 时杀毒软件拦截，可右键 `USB-Everything.ps1` → 使用 PowerShell 运行，或在 PowerShell 中执行：
> `powershell -NoProfile -ExecutionPolicy Bypass -File "X:\USB-Everything\USB-Everything.ps1"`

## 搜索语法示例

| 输入 | 含义 |
| --- | --- |
| `snipaste` | 文件名包含 snipaste（不区分大小写） |
| `iso zip` | 文件名同时包含 iso 和 zip |
| `ext:iso;zip` | 只显示 .iso 或 .zip 文件 |
| `-setup ext:zip` | .zip 文件，排除名称含 setup 的 |
| `path:2026` | 完整相对路径包含 2026 |
| `^win.*\.iso$` + 勾选 `.*` | 正则表达式匹配 |

勾选 `Aa` 区分大小写，勾选 `路径` 用完整路径匹配所有关键词，勾选 `仅文件` / `仅文件夹` 限制类型。

## 文件结构

```text
USB-Everything/
├── USB-Everything.exe    # Release 客户端（单文件，带检索图标，内嵌 ps1）
├── Launcher.cs           # C# 原生启动器源码（嵌入 ps1，注入真实 exe 目录）
├── build_exe.cmd         # 本地一键编译 exe（使用系统自带 csc.exe）
├── build_icon.ps1        # 生成多尺寸检索图标 assets/app.ico 与 app.png
├── assets/
│   ├── icon.svg          # 矢量图标（README 预览）
│   ├── app.ico           # 多尺寸 ICO（由 build_icon.ps1 生成）
│   └── app.png           # 512x512 PNG（由 build_icon.ps1 生成）
├── .github/workflows/release.yml  # 推送 main 自动编译并发布 Release
├── RELEASE_NOTES.md      # Release 正文
├── 启动搜索.cmd          # 源码模式双击入口（无 exe 时使用）
├── USB-Everything.ps1    # 全部核心源码：GUI + 索引引擎 + 搜索
├── 使用说明.txt          # 随 U 盘携带的简短说明
├── 修改指南.txt          # 复制到任意 Windows 电脑后的二次开发说明
├── LICENSE               # MIT
├── .gitignore
└── .usb-everything/      # 运行时自动生成（隐藏，已 gitignore）
    ├── config.ini        # 筛选/排序偏好
    └── index-G.tsv       # 按盘符分开保存的索引缓存
```

## 二次开发

**整个文件夹可以直接复制到任何 Windows 10/11 电脑上修改**：所有脚本均使用相对路径，不依赖本机盘符、用户名、Python 或 .NET SDK，编译仅使用系统自带的 .NET Framework `csc.exe`。详见 [修改指南.txt](修改指南.txt)。

核心是单文件 PowerShell 脚本，按功能分区：`工具函数` → `索引构建` → `搜索解析与过滤` → `界面构建` → `事件` → `启动`。
修改后双击 `build_exe.cmd` 即可重新生成带图标的 `USB-Everything.exe`（使用 Windows 自带 .NET Framework `csc.exe`），或先做语法检查：

```powershell
$t=$null; $e=$null
[void][System.Management.Automation.Language.Parser]::ParseFile('.\USB-Everything.ps1',[ref]$t,[ref]$e)
$e
```

## 已知限制

- U 盘是 exFAT/FAT32 时没有硬件变更日志，因此「已插入 U 盘后」在另一台电脑上新增/删除的文件，依赖 20 秒轮询或 `F5` 刷新进入索引。
- 搜索在 UI 线程执行（120ms 防抖），适合 U 盘常见的几千到几万文件量级；若索引到数十万文件，建议拆分为独立后台线程。

## 许可

MIT License，详见 [LICENSE](LICENSE)。界面与搜索语法参考 Voidtools Everything，本项目与 Voidtools 无关。
