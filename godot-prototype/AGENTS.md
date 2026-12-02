# Godot 分支约定

- 在 `godot-mini-game` 开发微信小游戏和 Godot 网页版；两个导出目标共用此目录的源工程。
- `main` 是原 React 网页版。Godot 功能不改动、推送或合入 `main`；根目录的 Web 源文件保留为旧版参考和素材来源。
- 编辑入口为 `project.godot`。提交场景、脚本、素材、资源导入配置和工具；不提交 `.godot/`、导出包、实际 AppID、本机预览地址或任何凭据。
- 保留仓库根目录 `AGENTS.md` 的关卡规则和浏览器验收要求。Godot 回归先运行 `tests/`；改 Web 导出再核对实际 HTML/WASM，微信运行环境单独验证。

## 微信正式版分支（2026-12-01 起）

- 要发布到微信小游戏的修改都提交到 `wechat-release`。`competition-web-source` 停在 `5f17212`「51 关草率制作」，作为试错阶段的存档，不再往上提交。
- 所有改关对话共用主工程 `~/dannyprojects/aigame/go-out-competition-editor` 和同一个工作台 `http://127.0.0.1:8787/`，Denny 在这一个工作台看全部对话的改动。Paseo 可以照常给每个对话新建 worktree（起点选 `wechat-release`），worktree 只作对话的落脚点，改动一律做进主工程的草稿；主工程保持在 `wechat-release`，不切分支。
- 改动照旧做成草稿，运行 `review.mjs build` 后请 Denny 在 8787 试玩。build 会带上其他对话的草稿，预览坏了先确认是不是自己的改动造成的，别人的改动不撤、不覆盖。
- 记下本对话改过的每个文件。Denny 说这项可以后：在工作台写回（写回是整批的，会带上其他对话的草稿，这没关系），然后只提交本对话的文件，用 `git commit -m "…" -- 文件1 文件2…` 列明路径，不用 `git add -A`，再推送 `origin wechat-release`。提交和推送不再另问 Denny。别的对话写回后留在工作区、尚未提交的文件，不要顺手提交。
- 共用文件（如 `data/page_layout_overrides.json`、`data/map_positions.json`、`project.godot`、首页和地图公共脚本）改前先看 `git diff` 有没有别人的未提交改动；有就只改自己那几行，提交时用 `git add -p` 只暂存自己的部分。
- Denny 不要某项改动时，由做这项的对话撤回自己的文件，不动别人的。

## 魔搭参赛版的逐关审阅

- Denny 要在关卡工作台审阅的修改先做成草稿。布局走 `tools/layout-editor/review.mjs layout-read/layout`，场景、判定、玩法和素材在 `.layout-editor-review/project/` 修改，再运行 `review.mjs build`。
- 工作台在同一网页直达关卡。Denny 试玩确认后，在网页上写入正式工程。Agent 交付待审草稿时记录关卡名、页 ID 和所改文件。操作入口见 [README](README.md#关卡工作台)。

- 游戏或工作台弹窗有新增、改名、改样式、改位置、改触发或删除时，同一批更新 `tools/layout-editor/popup-catalog.json`。外观变更后用实际导出更新对应截图和草稿编号，暂未复拍时移除旧截图的目录引用及文件。删除弹窗时同时移除目录项和截图。交付前运行 `node godot-prototype/tools/layout-editor/check-popup-catalog.mjs`，并打开工作台「弹窗目录」核对。
