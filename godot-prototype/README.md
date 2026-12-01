# 小红花应急行动：Godot 版

## 开发分支

`godot-mini-game` 是 Godot 工程的开发分支，入口为 `godot-prototype/project.godot`。微信小游戏与 Godot 网页版共用这份源码；浏览器版用 Godot 的 `Web` 预设导出，微信版另做平台适配和资源分包。`main` 保留原 React 网页版；Godot 改动不合入 `main`，也不触发旧网页部署。

```text
git clone --branch godot-mini-game https://github.com/Z-Danny/little-red-flower-game.git
```

## 运行

用 [Godot 4.6.2 标准版](https://github.com/godotengine/godot-builds/releases/tag/4.6.2-stable)导入 `project.godot`。首次导入素材结束后按 F5。编辑器和 Windows 完整导出自带素材，不依赖网页或资源服务器。渲染用 Compatibility，逻辑画布为 576 × 1024。

- 「开始游戏」按各岛的地标编号逐关解锁。从结算返回地图时，镜头移到下一关。点「去首关」可定位当前岛第一个尚未完成且可进入的关卡。
- 首页「测试模式 · 解锁全部关卡」对本次旅程临时跳过前置条件，59 个地标均可进入。校园安全从 01「雨天校园找险」开始。新增和重做的关卡见[九岛新增关卡与玩法表](../docs/nine-islands/new-levels.md)。
- 小红花按稳定关卡 ID 保存。守护档案包含闯关进度与小红花排行榜，可在本机添加或切换玩家。原有玩家记录继续使用 `user://prototype-progress-v1.cfg`，每关补发超过旧成绩的差额。

## 旧关来历

`data/original_levels.json` 记录九岛 59 个地标、26 个原正式关、原 ID、规则引擎、解锁关系、评分参考时长和历史比对。对照 GitHub 主线 `aeded70`、换图前 `510d159`、旧四章 `ce17904`、横屏 `b96cdf7` 和早期 24 关 `edaa408`，旧正式地图地标都能在新九岛找到。

`fire-patrol`（早期同名睡前防火）、`rainstorm`、`gas-leak`、`scald` 在所核版本只留定义，从未标为可玩，也不在正式进度图中。正式「睡前防火巡查」用 `bedroom-night-check-v2`；正式「暴雨街道找险」用 `rain-street-preparation-v1`。早期定义不重复导入。

## 编辑入口

### 关卡工作台

Mac 上双击仓库根目录的「打开关卡编辑器.command」。浏览器会打开 `http://127.0.0.1:8787/`，关闭启动用的终端窗口即可停服务。其他系统可以在仓库根目录运行 `node godot-prototype/tools/layout-editor/server.mjs`。

- 左侧按岛屿或名称选关，关卡名称下方显示美术风格和主要玩法。选「试玩本关」会重新进入当前关卡，载入已经准备好的最新草稿。上方菜单直达关内、开场、成功结算、失败结算或岛内地图。
- 选「编辑」后，在画面上点选、拖动，或在右侧列表选重叠元素。右侧能调整位置、宽高、色调、文案和字体，也能隐藏可单独控制的装饰元素。对应字段按元素类型启用。
- 「存为草稿」只保存暂存版本。带着尚未存档的修改点击「试玩本关」或切页时，工作台会先暂存同一页。确认后从右上「待确认改动」写入当前关卡布局或审查并写入一批源码。若正式文件已在其他地方被改过，先核对差异再应用。

#### 弹窗目录

工作台顶部的「弹窗目录」支持按位置筛选和按标题、触发条件、源码搜索。目录用卡片网格直接显示每项的位置、触发说明、样式源码、参考缩图和可用的关卡预览入口。点击缩图可放大，点击图片外侧可关闭。[本机弹窗目录](http://127.0.0.1:8787/#popups)

`tools/layout-editor/popup-catalog.json` 是目录数据源。弹窗新增、修改或删除时，在同一批改动更新对应条目、源码位置和截图。截图放在 `tools/layout-editor/popup-screenshots/<id>.webp`，条目的 `screenshot` 记录拍摄时的 Web 草稿编号。外观变化后复拍，暂时无法复拍时移除旧图和该字段。删除弹窗时一并移除条目和截图。校验会检查文件引用和截图归属，弹窗的实际触发与外观在工作台复查。

```sh
node godot-prototype/tools/layout-editor/check-popup-catalog.mjs
```

#### Agent 草稿

从仓库根目录运行。布局草稿使用当前页面 ID 和元素路径，右侧属性栏可查看路径。常见页面 ID 如 `runner/campus-rain-check-v1`、`intro/campus-rain-check-v1`。

```sh
node godot-prototype/tools/layout-editor/review.mjs layout-read intro/campus-rain-check-v1
node godot-prototype/tools/layout-editor/review.mjs layout intro/campus-rain-check-v1 /path/to/page.json
```

布局文件包含单页的元素，例如 `{"Card/Start":{"offset":{"x":16,"y":-8},"font_size":30}}`。先读取已有草稿，再把修改合进去。点「试玩本关」或切到对应页面即可读取，布局无需重新导出。

玩法、道具位置、判定区、素材和脚本等改动在草稿工程里做。首次运行 `init` 后，编辑 `godot-prototype/.layout-editor-review/project/` 里的文件，使用原有各类关卡配置和校验方法。随后运行 `build`，在浏览器点「试玩本关」载入新版。浏览器会留在工作台并直达所选关卡。

```sh
node godot-prototype/tools/layout-editor/review.mjs init
node godot-prototype/tools/layout-editor/review.mjs build
node godot-prototype/tools/layout-editor/review.mjs status
```

构建用 Godot 4.6.2 和相同版本的 Web 发布模板。Mac 上优先使用 `~/Applications/Godot-4.6.2/Godot.app`，其他位置可用 `GODOT_BIN` 指定。共享文件会影响引用它的关卡，确认框会列出本批源码文件。需要移除的文件单独确认并按本机回收站约定处理。

#### 工作台基础预览

新增关卡或修改画风、玩法后，核对 `tools/layout-editor/export-catalog.gd` 的标签。草稿构建会一并导出关卡清单。

更新工作台自己的 Godot 脚本后，重建下列基础预览。日常改关走上述草稿流程。

```sh
mkdir -p godot-prototype/.layout-editor-web
godot --headless --path godot-prototype --import
godot --headless --path godot-prototype --export-release Web .layout-editor-web/index.html
node godot-prototype/tools/layout-editor/review.mjs catalog
```

正式导出会把已确认的布局打进游戏资源。比赛平台的部署见[魔搭创空间](https://modelscope.cn/studios/danny3969/little-red-flower)。

### Godot 工程

| 修改内容 | Godot 文件 |
| --- | --- |
| 首页、按钮和标题图 | `scenes/home.tscn` |
| 九岛顺序、名字、图片与徽标 | `scenes/archipelago.tscn` 根节点的 `islands`；`scenes/island_card.tscn` 的 `Badge` |
| 九张地图、右上角工具和关卡木牌 | `scenes/island_map.tscn`、`scenes/map_corner_tools.tscn`、`scenes/map_level_stop.tscn`；地标坐标在 `data/original_levels.json` |
| 关卡介绍、我的进度、游戏设置 | `scenes/painted_map_intro.tscn`、`scenes/journey_progress.tscn`、`scenes/journey_settings.tscn` |
| 油锅关 | `scenes/oil_fire.tscn`；[交互和美术](assets/oil_fire/README.md) |
| 找隐患类十一关 | `scenes/hunt_runner.tscn`、`scripts/hunt_runner/`、`assets/hunt_runner/` |
| 背包、收纳、分步处置及 AED | `scenes/configured_runner.tscn`、`scripts/configured_runner/`、`assets/configured_runner/levels/` |
| 找三件合成 | `scenes/find_three.tscn`、`data/find_three.json`、`data/find_three_skin.json`、`assets/find_three/` |
| 情境判断、过街与路线选择、急救分流 | `scenes/safety_choices.tscn`、`data/safety_choices.json`、`data/safety_choices_more.json`、`assets/safety_choices/` |
| 情境点击、拖放和入场演绎 | `scenes/scene_actions.tscn`、`data/scene_actions*.json`、`assets/scene_actions/` 与 `assets/scene_actions_extra/` |
| 暴雨街道、洪水居家避险 | `scenes/disaster_runner.tscn`、`scripts/disaster_rules.gd`、`assets/disaster_runner/` |
| 心肺复苏 | `scenes/cpr_runner.tscn`、`scripts/cpr_rules.gd`、`assets/cpr_runner/` |
| 结算、评分、小红花和存档 | `scenes/settlement.tscn`、`scripts/journey_save.gd` |
| 界面字体、按钮及配色 | `theme/storybook.tres` |

`scenes/main.tscn` 通过 ID 调用各类场景，共用地图和结算。原版手绘界面的素材来源见 `assets/restored_ui/sources.json` 和[结算美术索引](tools/settlement_art_sources.md)。同一玩法共用运行器，关卡规则、美术和坐标按关配置。`assets/*/verified.json` 记录 26 个旧关的迁移验收，`data/new_island_levels.json` 记录新增关的运行器和配置。同一地标启用玩法后沿用原 ID。`tools/` 的旧版素材导入命令用于追溯和批量重导，日常改 Godot 工程无需重跑。导出的 HTML、WASM、PCK 和微信目录用于试玩和分发。

## 导出

在 Godot 安装对应版本的官方导出模板后，从「项目 → 导出」选 `Web` 或 `Windows`。Web 完整导出走 HTTP 或 HTTPS。`Web` 预设包含 `*.json`，才能读取地图和运行配置。以下命令用 `godot` 表示 Godot 4.6.2 编辑器，路径从仓库根目录算起：

```text
godot --headless --path godot-prototype --import
godot --headless --path godot-prototype --script res://tests/navigation_test.gd
godot --headless --path godot-prototype --script res://tests/launch_migrated_test.gd
godot --headless --path godot-prototype --script res://tests/journey_save_test.gd
godot --headless --path godot-prototype --script res://tests/restored_ui_test.gd
```

大资源版先构建完整 Web 导出，再用 `tools/split-release-pck.py` 将其拆为含代码和规则的 `core.pck`，以及按岛和关卡加载的图像、音频包。`tools/stage-streamed-web.py` 生成可验证的分包网页版；HTTPS 专用 `packs/` 地址在构建时固定。下载后校验 SHA-256，再挂载并缓存。Godot 编辑器中的完整工程无需调用网络版构建。预览服务可用 `python godot-prototype/tools/serve_preview.py --directory <导出路径>`。

分包网页版的触控回归为 `node godot-prototype/tests/restored-ui-web.mjs`。运行前将 `GODOT_PREVIEW_URL` 设为实际的 HTTPS 预览地址，`GODOT_UI_WEB` 设为对应的导出目录，`PLAYWRIGHT_MODULE` 设为本机已安装的 Playwright 模块路径。可用 `BROWSER_EXECUTABLE` 指定 Chromium 或 Edge 可执行文件。

微信包体的静态检查独立于浏览器测试。正式微信测试需要可配置的 HTTPS 资源域名、可用的小游戏 AppID 或测试号，并在开发者工具与 iOS、Android 真机上分别核验。运行条件见[微信导出说明](tools/wechat-export.md)。

## 游戏音效

Godot 用独立的音乐和音效总线。首页和地图共用背景音乐，进入关卡和结算时暂停，返回地图时接着播放。关卡按各自配置播放音乐与环境声。游戏设置里的音效开关控制按钮、关内动作和小红花奖励。固定音效来自原工程，重新生成 `assets/journey_sfx/` 可运行 `node godot-prototype/tools/prepare_journey_sfx.mjs`。

| 玩家动作 | 音效 |
| --- | --- |
| 开始、打开关卡卡片、关弹窗、点提示 | 点击、打开、收起和提示 |
| 找隐患、三件合成、拖放、情景练习 | 圈选、拾取、放回、合成、正确和错误。找隐患和旧处置继续使用各关的专用音轨 |
| 暴雨圈选、洪水处置 | 起笔、拾取、上楼、断电、求救、装包和整理材料 |
| 结算、点「种下小红花」 | 胜负短音。首次通关返回地图时播放落地、冒芽、开花和计数，实际解锁下一关时加解锁声 |

Web 分包导出会保留 iPhone 浏览器使用的同源 WAV。原生 Godot 和微信导出使用内置音效。导出回归运行 `node godot-prototype/tests/mobile-music-web.mjs <HTTPS试玩地址> chromium sfx`，检查实际播放和种花声完整播完。同一关等分重玩时的奖励边界由 `res://tests/progression_board_test.gd` 检查。
