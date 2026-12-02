# Godot 分支约定

- 在 `godot-mini-game` 开发微信小游戏和 Godot 网页版；两个导出目标共用此目录的源工程。
- `main` 是原 React 网页版。Godot 功能不改动、推送或合入 `main`；根目录的 Web 源文件保留为旧版参考和素材来源。
- 编辑入口为 `project.godot`。提交场景、脚本、素材、资源导入配置和工具；不提交 `.godot/`、导出包、实际 AppID、本机预览地址或任何凭据。
- 保留仓库根目录 `AGENTS.md` 的关卡规则和浏览器验收要求。Godot 回归先运行 `tests/`；改 Web 导出再核对实际 HTML/WASM，微信运行环境单独验证。

## 微信正式版分支（2026-12-01 起）

- 要发布到微信小游戏的修改都提交到 `wechat-release`。`competition-web-source` 停在 `5f17212`「51 关草率制作」，作为试错阶段的存档，不再往上提交。
- Agent 自动提交，不等 Denny 下指令：工作台写入正式工程后立即提交一次；直接改正式工程的修改，验证通过后提交。提交说明写清关卡名、页 ID 和改了什么，然后推送 `origin wechat-release`。
- 一次提交只放一件事，不混入其他对话的待审改动。需要试错时另开临时分支，临时分支上的提交和推送照常自动做。
- 把临时分支压缩合并（squash）进 `wechat-release` 或开 PR 前，先告诉 Denny 合并哪些改动，Denny 确认后再合并。

## 魔搭参赛版的逐关审阅

- Denny 要在关卡工作台审阅的修改先做成草稿。布局走 `tools/layout-editor/review.mjs layout-read/layout`，场景、判定、玩法和素材在 `.layout-editor-review/project/` 修改，再运行 `review.mjs build`。
- 工作台在同一网页直达关卡。Denny 试玩确认后，在网页上写入正式工程。Agent 交付待审草稿时记录关卡名、页 ID 和所改文件。操作入口见 [README](README.md#关卡工作台)。

- 游戏或工作台弹窗有新增、改名、改样式、改位置、改触发或删除时，同一批更新 `tools/layout-editor/popup-catalog.json`。外观变更后用实际导出更新对应截图和草稿编号，暂未复拍时移除旧截图的目录引用及文件。删除弹窗时同时移除目录项和截图。交付前运行 `node godot-prototype/tools/layout-editor/check-popup-catalog.mjs`，并打开工作台「弹窗目录」核对。
