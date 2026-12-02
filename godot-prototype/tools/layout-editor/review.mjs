import { checkPopupCatalog } from "./check-popup-catalog.mjs";
import { fileURLToPath } from "node:url";
import { buildSourceReview, getSourceReview, initializeSourceReview, mainGameRoot, refreshPreviewCatalog } from "./review-source.mjs";

// 在任何 worktree 里运行都指向主工程：合成预览只有一份，在主工程的工作台里看。
const localRoot = fileURLToPath(new URL("../../", import.meta.url));
const gameRoot = mainGameRoot(localRoot);
const [command, ...rest] = process.argv.slice(2);

function print(value) {
  console.log(JSON.stringify(value, null, 2));
}

try {
  if (command === "build" && rest.every(flag => flag === "--force")) {
    checkPopupCatalog(localRoot); // 校验运行命令的这个 worktree 自己的弹窗目录
    print(buildSourceReview(gameRoot, { force: rest.includes("--force") }));
  } else if (command === "status" && !rest.length) {
    print(getSourceReview(gameRoot, { live: true }));
  } else if (command === "catalog" && !rest.length) {
    refreshPreviewCatalog(gameRoot);
  } else if (command === "init" && !rest.length) {
    console.log(initializeSourceReview());
  } else if (command === "layout" || command === "layout-read") {
    console.error("布局草稿已停用。直接修改本 worktree 的 data/page_layout_overrides.json，再运行 review.mjs build。");
    process.exitCode = 1;
  } else {
    console.error("用法：review.mjs build [--force] | status | catalog");
    process.exitCode = 1;
  }
} catch (error) {
  console.error(error.message);
  process.exitCode = 1;
}
