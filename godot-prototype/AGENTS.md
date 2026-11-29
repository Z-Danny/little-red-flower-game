# Godot 分支约定

- 在 `godot-mini-game` 开发微信小游戏和 Godot 网页版；两个导出目标共用此目录的源工程。
- `main` 是原 React 网页版。Godot 功能不改动、推送或合入 `main`；根目录的 Web 源文件保留为旧版参考和素材来源。
- 编辑入口为 `project.godot`。提交场景、脚本、素材、资源导入配置和工具；不提交 `.godot/`、导出包、实际 AppID、本机预览地址或任何凭据。
- 保留仓库根目录 `AGENTS.md` 的关卡规则和浏览器验收要求。Godot 回归先运行 `tests/`；改 Web 导出再核对实际 HTML/WASM，微信运行环境单独验证。

## 魔搭参赛版的逐关审阅

- Denny 要在关卡工作台审阅的修改先做成草稿。布局走 `tools/layout-editor/review.mjs layout-read/layout`，场景、判定、玩法和素材在 `.layout-editor-review/project/` 修改，再运行 `review.mjs build`。
- 工作台在同一网页直达关卡。Denny 试玩确认后，在网页上写入正式工程。Agent 交付待审草稿时记录关卡名、页 ID 和所改文件。操作入口见 [README](README.md#关卡工作台)。
