# Godot 分支约定

- 在 `godot-mini-game` 开发微信小游戏和 Godot 网页版；两个导出目标共用此目录的源工程。
- `main` 是原 React 网页版。Godot 功能不改动、推送或合入 `main`；根目录的 Web 源文件保留为旧版参考和素材来源。
- 编辑入口为 `project.godot`。提交场景、脚本、素材、资源导入配置和工具；不提交 `.godot/`、导出包、实际 AppID、本机预览地址或任何凭据。
- 保留仓库根目录 `AGENTS.md` 的关卡规则和浏览器验收要求。Godot 回归先运行 `tests/`；改 Web 导出再核对实际 HTML/WASM，微信运行环境单独验证。

## 微信正式版分支与合成预览（2026-12-02 起）

- 要发布到微信小游戏的修改都进 `wechat-release`。`competition-web-source` 停在 `5f17212`「51 关草率制作」，作为试错阶段存档，不再往上提交。
- 每个改关对话在 Paseo 分配的 worktree 里改（起点 `wechat-release`），只改自己的 worktree，不改主工程 `~/dannyprojects/aigame/go-out-competition-editor`。主工程保持在 `wechat-release`，只用来合并和跑工作台。
- 改完运行 `node godot-prototype/tools/layout-editor/review.mjs build`（在 worktree 里运行也会指向主工程）。它把 `wechat-release` 和所有 worktree 的当前状态（含未提交改动）拼成一份，导出到 8787。不需要先 commit。然后请 Denny 在 `http://127.0.0.1:8787/` 刷新试玩。
- 工作台右侧「合成预览」列出已拼入的对话。和别的对话改到同一处时，本对话会显示「暂未拼入」和冲突文件；先同步最新 `wechat-release`（`git merge wechat-release`）并解决冲突，或请 Denny 决定保留哪一版。
- 布局（位置、字号等）直接改本 worktree 的 `data/page_layout_overrides.json`。工作台只用来试玩，不再保存草稿、不再写回，`.layout-editor-review/` 已停用。
- Denny 确认后的提交和合并，由 Denny 在 Paseo 右上角点：commit → 「本地 merge」（合进 `wechat-release`）→ 归档；或 Denny 在对话里说「可以」后由 Agent 代做同样的步骤。`wechat-release` 上一有新提交，仓库的 post-commit / post-merge 钩子就在后台推送到 GitHub，不用手动 push。只 commit 不 merge 就归档，改动会留在对话分支上，不进正式版。
- 对话进行中想拿到别人已合并的改动，点 Paseo 右上角「从 wechat-release 更新」。
- 合并后本对话的改动已在 `wechat-release` 里，合成预览会自动跳过该 worktree。

- 游戏或工作台弹窗有新增、改名、改样式、改位置、改触发或删除时，同一批更新 `tools/layout-editor/popup-catalog.json`。外观变更后用实际导出更新对应截图和草稿编号，暂未复拍时移除旧截图的目录引用及文件。删除弹窗时同时移除目录项和截图。交付前运行 `node godot-prototype/tools/layout-editor/check-popup-catalog.mjs`，并打开工作台「弹窗目录」核对。
