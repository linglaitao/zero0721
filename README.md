# 零七二一

[GitHub 仓库](https://github.com/linglaitao/zero0721) · [Actions 构建](https://github.com/linglaitao/zero0721/actions/workflows/ios.yml) · [Releases](https://github.com/linglaitao/zero0721/releases) · [更新清单](更新清单.md)

零七二一是 iOS 17+ 的视觉小说游戏库。可以从「文件」导入游戏，也可以在「发现」搜索公开来源，下载有权使用的 ZIP、7z 或 RAR。游戏库会标明作品能否启动。

[build-22 未签名 IPA（真机中文 7z 修复版，含三引擎）](https://github.com/linglaitao/zero0721/releases/download/build-22/Zero0721-unsigned.ipa) · [校验文件](https://github.com/linglaitao/zero0721/releases/download/build-22/SHA256SUMS) · [实测记录与截图](docs/验收.md)

## 第一次运行

1. 在「发现」的 Suika2 分类打开《零点之后》，点「下载并自动导入」。也可把 [midnight.zip](https://raw.githubusercontent.com/linglaitao/zero0721/build-22/Catalog/midnight.zip) 从「文件」导入。作品独立托管，IPA 不预装游戏。
2. 下载完成后直接点「开始游戏」。进入天文台后先点存档，轻触画面进入黎明，点读档返回夜景。继续轻触可选方向。游戏库卡片、详情和横屏封面流显示累计前台游玩时长。
3. 进入「设置」选择跟随系统、浅色或深色。长按游戏卡片或在详情点垃圾桶，确认后删除安装文件和记录。已有存档可选择保留。存档随安装副本编号保存，目前重新导入不会自动关联旧存档。
4. 「发现」默认启用直链和磁力来源。在「设置」开启未分级列表可以浏览更多平台目录。搜索「千恋万花」「魔女的夜宴」，优先显示真红小站的压缩包版本。选择文件后加入后台下载，下载完成后会校验、解压并识别引擎，成功后直接入库。这些作品的平台与 Suika2 不同，下载完成不代表能在 iOS 启动。登录、验证及提取码操作在原站进行。

### 旧版升级

已下载的《零点之后》1.0 缺少新引擎需要的字库、配置、界面与声音文件。请从发现页重新下载 2.0。两份安装独立，旧版脚本快照无法当作 Suika2 原生存档读取。

## 启动其他引擎

请保留完整目录结构和素材。打开详情，核对识别结果，点击启动并确认信任游戏。三套新增运行环境在游戏中使用横屏，退出后恢复应用允许的方向。存读档格式由各引擎管理。

| 游戏 | 导入入口 | 操作 |
|---|---|---|
| KiriKiri Z | 包含 startup.tjs、系统脚本和素材的目录，或含 data.xp3 的完整游戏 | 支持 KAG 书签的作品可用左上角存档和读档。任意单个 XP3 资源包无法作为完整游戏启动。 |
| Ren’Py | 保留 game 目录内的脚本、归档和资源 | 使用游戏自带菜单，也可以从右上角发送 Esc、回车或空格。 |
| ONScripter | 0.txt、00.txt、nscript.dat 或 nscr_sec.dat 所在目录及素材 | 使用游戏内按钮或右上角游戏菜单。字体可放在游戏根目录 default.ttf。 |

## 压缩包入库

- 在游戏库点「导入游戏」或「从文件导入」，选择压缩包或完整游戏文件夹。可用 [Suika2 测试包](https://raw.githubusercontent.com/linglaitao/zero0721/build-22/TestData/midnight.7z) 验证本地导入，完成后在游戏库搜索「零点之后」。
- 升级前已经下载的文件，在「下载」中点「解压入库」，无需重下。成功后会清理下载缓存。「文件」中的原件会保留。
- 如果提示分卷或密码，请保存所有分卷，在外部工具中从首卷解压，按需输入密码，再选择完整游戏目录。遇到嵌套包，请选择内层游戏本体。下载后解压失败时仍可导出原件。
- 单个压缩包上限 16 GiB，解压后上限 32 GiB、50,000 个条目。请给原包和解压结果都留足空间。Windows 应用或仅支持识别的引擎会显示兼容性说明。

## 编译与测试

需要 Xcode 26、iOS 模拟器、XcodeGen、CMake、Python 3.12 和 Node.js 22+。Git 不跟踪生成的 Xcode 工程。macOS 下在仓库根目录运行以下命令。

```sh
python3 -m venv .venv
source .venv/bin/activate
python3 -m pip install -r tools/requirements.txt
python3 tools/preflight.py
brew install xcodegen cmake
python3 tools/prepare_test_games.py
bash tools/fetch_ports.sh simulator
xcodegen generate
open Zero0721.xcodeproj
```

第一次编译会从 Vendor/Suika 和 Vendor/Archive 下的源码归档生成 iOS 静态库，需要完整的 Xcode 命令行工具。预编译框架提供 x86_64 模拟器和 arm64 设备版本。CI 使用 Intel Mac。Apple Silicon 使用兼容的模拟器目标，或自行编译对应架构。选 Zero0721 scheme 和 iPhone 模拟器运行。也可以运行 `bash tools/simulator.sh` 做两种外观的 XCTest 和 XCUITest，或 `bash tools/ipa.sh` 生成 `build/Zero0721-unsigned.ipa`。本地再次跑模拟器前请移出旧的 `build/*.xcresult`。

- 一条命令复查本机全部项目用 `python tools/preflight.py --strict --live`。严格模式要求本机有 Actionlint、Bash 和 Liquid Glass 技能脚本。没有这些工具可去掉 `--strict`，缺少项会列为 SKIP。
- `--live` 检查真红两部作品的 7z 文件头、GGBases 与 Csze 的磁力、鲲的资料。未下载完整游戏。TouchGal 使用本地响应样本。
- Swift 的静态语法检查不覆盖 SDK 类型检查。发布前需同时核对 [验收清单](docs/验收.md)、Actions 和实际设备表现。
- 推送 main 的代码变动或手动运行 iOS workflow，先预检，再并行运行模拟器和真机编译。可从 unsigned artifact 取得设备包。设备、界面回归和引擎实测三个任务全部通过后，按 [BUILD_NUMBER](BUILD_NUMBER) 生成 `build-N` 预发布版和 SHA256SUMS，自动在更新清单顶部追加记录。要发布新版本时先递增 BUILD_NUMBER，重跑分支不占用版本号。未签名的 IPA 需另行签名，安装时效由所用签名方式决定。

## 目前支持的范围

| 功能 | 实现与限制 |
| --- | --- |
| 游戏库 | SwiftData 保存元数据、分类、版本、收藏、启动次数、上次游玩时间与累计时长。游戏画面打开后按前台时间累计，切到后台暂停，返回后续计。不到 1 分钟显示秒数，满 1 分钟显示小时和分钟。支持搜索、筛选、列表和网格。再次导入会新增独立副本。 |
| 作品运行 | Suika2 iOS 引擎负责图像、对话、动画、跨脚本、转场、音频与存档。支持带 conf/config.txt、txt/init.txt 的完整游戏目录及 data01.arc。Ink 作为轻量剧情核心，支持已编译 JSON 和部分标准 Web 导出包。 |
| 原生运行环境 | KiriKiri Z、Renios 8.5.3 和 ONScripterYuri 随应用编译或打包。按入口选择运行环境，兼容性范围及已测样例见[能力表](docs/能力.md)。 |
| 限制 | 不直接运行 Windows EXE。需要专有插件、加密资源或特定运行环境的作品可能无法启动。只运行可信脚本，游戏代码可以访问应用数据和网络。 |
| 发现 | 项目 ZIP、真红小站直链、TouchGal 公开分享、GGBases 磁力与 Csze 近期种子。鲲需单独开启，仅提供搜索与作品资料。TouchGal 受站点验证限制，原站可在应用内打开，实站直链仍待验证。 |
| 下载 | 后台 URLSession、进度、暂停续传、取消、CRC、可选 SHA-256、ZIP、7z、RAR 自动解压入库。支持 Live Activity、灵动岛和下载后启动。支持重试和导出未入库的下载。BT 交给外部客户端，加密或分卷包需先在外部解压。|
| 界面 | 四个标签页，三档外观，横屏封面流移植自 [ashishgogula/coverflow](https://github.com/ashishgogula/coverflow)。iOS 26 使用系统玻璃材质。|

## 代码位置

- `App/Presentation` 存放四个页面、封面布局和阅读器。
- `App/Core` 管理 SwiftData、目录复制、导入和元数据。
- `App/DownloadSystem` 管理后台传输、校验与解压。ZIP 走 ZIPFoundation，7z、RAR 和 RAR5 通过 Native/ArchiveReader.c 调用 libarchive。
- `App/SourceProviders` 与 `Assets/providers.js` 负责来源配置、网络调度和解析。域名与功能状态在 [sources.json](sources.json) 维护。
- Native/Suika 与 Native/S2Bridge.m 负责完整原生引擎，App/EngineRuntime 与 Assets/player.js 保留 Ink。[架构决策](docs/架构.md) 及 [交接记录](docs/交接.md) 包含实现边界。

## 许可与数据

本仓库自有代码采用 [MIT](LICENSE)。集成发行包含独立许可的第三方组件，包括 [Aether 的 GPLv3 代码](https://github.com/AetherKiri/Aether/blob/44ebced651f8d83e7e6de7eae3041582b52bf80f/LICENSE)。原生框架来源、构建脚本和许可文件见[架构决策](docs/架构.md)。只导入或获取有权使用的内容。第三方站点的内容、授权和可用性由各站负责。应用不预装游戏。打开「发现」会向已启用的榜单来源请求作品，封面由对应图片主机提供。真红的文件目录没有图片字段，应用优先读取本地封面网址索引。缺图时可能将可见条目的作品名发送到 VNDB 或 Bangumi 查图，不会发送本地游戏路径。输入的搜索词或对应译名会发送到已启用的搜索站点，可在设置分别关闭。启动时从本仓库读取来源清单。游戏与存档保留在设备应用目录。

[libarchive](https://github.com/libarchive/libarchive/releases/tag/v3.8.12) 与 [XZ Utils](https://github.com/tukaani-project/xz/releases/tag/v5.8.5) 的来源与许可见 [Archive-LICENSE](Assets/Archive-LICENSE.md)。在 Linux 上安装 CMake、C 编译器、libbz2-dev 与 zlib1g-dev 后运行 `python3 tools/build_archive.py`，可单独编译并检查解压模块。

[inkjs](https://github.com/y-lohse/inkjs) 使用 [MIT](Assets/Ink-LICENSE.md)，[ZIPFoundation](https://github.com/weichsel/ZIPFoundation) 使用 [MIT](Assets/ZIP-LICENSE.md)。应用图标由项目方提供，原图保存在 Assets/AppIcon-source.jpg。

Suika2 和 Cover Flow 的许可分别见 [Suika-LICENSE](Assets/Suika-LICENSE.md)、[CoverFlow-LICENSE](Assets/CoverFlow-LICENSE.md)。[第三方库许可](Assets/Suika-Dependencies.txt) 随包分发。独立示例使用 [Noto Sans SC 子集](Catalog/OFL.txt) 与原创环境音效。签名时先签 Frameworks 内所有动态框架和 PlugIns/DownloadIsland.appex，再签主应用，保留扩展标识前缀关系。
