# 零七二一

[GitHub 仓库](https://github.com/linglaitao/zero0721) · [Actions 构建](https://github.com/linglaitao/zero0721/actions/workflows/ios.yml) · [Releases](https://github.com/linglaitao/zero0721/releases) · [更新清单](更新清单.md)

零七二一是 iOS 17+ 的视觉小说游戏库。可以从「文件」导入游戏，也可以在「发现」搜索公开来源，下载有权使用的 ZIP。游戏库会标明作品能否启动。

![七月的回信，夕阳下的海边站台](Example/July/coast.png)

## 第一次运行

1. 在「游戏库」点《七月的回信》导入随附短篇。也可点右上角的加号，从「文件」选择 [July.zip](Assets/July.zip) 或解压后的 July 文件夹。
2. 打开作品详情。看到「Ink · 已安装」后点「开始游戏」。点画面或对白继续，第三句有两条分支。右上角菜单可以存档、读档、切换大号对白和重新开始。
3. 打开「发现」就能浏览热门、最新、高分和分类封面。搜索「千恋万花」或「魔女的夜宴」，点开封面查看简介和获取入口。[搜索说明和验收步骤](docs/交接.md)
4. 在「发现」右上角的更多菜单里下载同一短篇。下载页完成 SHA-256 和 ZIP 校验后自动导入。要观察 Cover Flow，可导入几部不同作品后横置手机。滑动切换或点两侧，点中央封面进入详情。
5. 在 Windows 上可直接打开 [preview/index.html](preview/index.html) 体验同一剧本，也可运行 `python tools/standalone.py` 生成单文件 `build/July.html`。网页只提供阅读和样例 ZIP，不模拟 iOS。

## 编译与测试

需要 Xcode 26、iOS 模拟器、XcodeGen、Python 3.12 和 Node.js 22+。Git 不跟踪生成的 Xcode 工程。macOS 下在仓库根目录运行以下命令。

```sh
python3 -m venv .venv
source .venv/bin/activate
python3 -m pip install -r tools/requirements.txt
python3 tools/preflight.py
brew install xcodegen
xcodegen generate
open Zero0721.xcodeproj
```

选 Zero0721 scheme 和 iPhone 模拟器运行。也可以运行 `bash tools/simulator.sh` 做两种外观的 XCTest 和 XCUITest，或 `bash tools/ipa.sh` 生成 `build/Zero0721-unsigned.ipa`。本地再次跑模拟器前请移出旧的 `build/*.xcresult`。

- 一条命令复查本机全部项目用 `python tools/preflight.py --strict --live`。严格模式要求本机有 Actionlint、Bash 和 Liquid Glass 技能脚本。没有这些工具可去掉 `--strict`，缺少项会列为 SKIP。
- `--live` 访问两站并解析一条资源，可能计入站点下载统计。它不会获取第三方作品文件。默认预检仅用本地数据，避免因站点波动阻断构建。
- Swift 的静态语法检查不覆盖 SDK 类型检查。发布前需同时核对 [验收清单](docs/验收.md)、Actions 和实际设备表现。
- 推送 main 的代码变动或手动运行 iOS workflow，先预检，再并行运行模拟器和真机编译。可从 unsigned artifact 取得设备包。两项通过后生成 `build-N` 预发布版和 SHA256SUMS，自动在更新清单顶部追加记录。未签名的 IPA 需另行签名，安装时效由所用签名方式决定。

## 目前支持的范围

| 功能 | 实现与限制 |
| --- | --- |
| 游戏库 | SwiftData 保存元数据、分类、版本、收藏、启动次数与上次游玩时间。支持搜索、筛选、列表和网格。再次导入会新增独立副本。 |
| 作品运行 | 通过 JavaScriptCore 运行随包的 inkjs 2.4.1。支持已编译 Ink JSON、静态场景、对白、选择和每部一个本地存档。脚本源码需先编译。外部函数、专用插件、音视频演出未适配。 |
| 格式识别 | Ren’Py、ONScripter、Suika2、KiriKiri 仅识别文件特征，暂不能启动。Ink 也必须成功读取首帧才能启用启动按钮。 |
| 发现 | 鲲作品榜单、分类与全站作品搜索。GGBases 并发匹配已知标题，开启未分级列表后可独立浏览。按作品汇总来源，按版本选择资源。磁力复制到外部客户端。NekoGAL、Discuz 仅有模板。 |
| 下载 | 直连 HTTPS ZIP，后台 URLSession，进度、暂停、继续、取消、重试、CRC 和可选 SHA-256、自动入库。续传取决于系统与服务端。网盘需外部操作。无内置 BT、RAR、7z 或加密 ZIP 解包。 |
| 界面 | 竖屏四个标签页，游戏库横屏 Cover Flow。iOS 26 使用系统玻璃导航和按钮，较早版本使用原生边框按钮。支持深浅外观、动态字体和减少动态效果。 |

## 代码位置

- `App/Presentation` 存放四个页面、封面布局和阅读器。
- `App/Core` 管理 SwiftData、目录复制、导入和元数据。
- `App/DownloadSystem` 管理后台传输、校验与 ZIPFoundation 解压。
- `App/SourceProviders` 与 `Assets/providers.js` 负责来源配置、网络调度和解析。域名与功能状态在 [sources.json](sources.json) 维护。
- `App/EngineRuntime` 与 `Assets/player.js` 处理引擎匹配、脚本执行及存档。[架构决策和扩展方法](docs/架构.md) 说明了如何新增作品、引擎和来源。

## 许可与数据

本项目以 [MIT](LICENSE) 开源，基础功能免费。只导入或获取有权使用的内容。第三方站点的内容、授权和可用性由各站负责。本仓库仅附带原创示例。打开「发现」会向已启用的榜单来源请求作品，封面由对应图片主机提供。输入的搜索词或对应译名会发送到已启用的搜索站点，可在设置分别关闭。启动时从本仓库读取来源清单。游戏与存档保留在设备应用目录。

[inkjs](https://github.com/y-lohse/inkjs) 使用 [MIT](Assets/Ink-LICENSE.md)，[ZIPFoundation](https://github.com/weichsel/ZIPFoundation) 使用 [MIT](Assets/ZIP-LICENSE.md)。示例插图的制作说明见 [美术记录](docs/美术记录.md)。
