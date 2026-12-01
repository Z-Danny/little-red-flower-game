import { readFileSync } from "node:fs";
import { checkPopupCatalog } from "./check-popup-catalog.mjs";
import { fileURLToPath } from "node:url";
import { getLayoutReview, saveLayoutPage, validKey } from "./review-layout.mjs";
import { buildSourceReview, getSourceReview, initializeSourceReview, refreshPreviewCatalog } from "./review-source.mjs";

const gameRoot = fileURLToPath(new URL("../../", import.meta.url));
const [command, pageId, file, ...extra] = process.argv.slice(2);

function print(value) {
  console.log(JSON.stringify(value, null, 2));
}

try {
  if (command === "init" && !pageId) {
    print({ project: initializeSourceReview(gameRoot) });
  } else if (command === "build" && !pageId) {
    checkPopupCatalog(gameRoot);
    print(buildSourceReview(gameRoot));
  } else if (command === "catalog" && !pageId) {
    refreshPreviewCatalog(gameRoot);
  } else if (command === "status" && !pageId) {
    const layout = getLayoutReview(gameRoot);
    print({
      layoutRevision: layout.layoutRevision,
      draftPages: layout.draftPages,
      layoutConflicts: layout.layoutConflicts,
      ...getSourceReview(gameRoot),
    });
  } else if (command === "layout-read" && validKey(pageId) && !file) {
    print(getLayoutReview(gameRoot).document.pages[pageId] ?? {});
  } else if (command === "layout" && validKey(pageId) && file &&
      (!extra.length || (extra.length === 2 && extra[0] === "--baseline"))) {
    const baseline = extra.length
      ? JSON.parse(readFileSync(extra[1], "utf8"))
      : getLayoutReview(gameRoot).document.pages[pageId] ?? {};
    const draft = JSON.parse(readFileSync(file, "utf8"));
    const result = saveLayoutPage(gameRoot, { pageId, baseline, draft });
    print({ pageId, layoutRevision: result.layoutRevision, draftPages: result.draftPages });
  } else {
    console.error("用法：review.mjs init | build | catalog | status | layout-read <pageId> | layout <pageId> <file.json> [--baseline <原布局.json>]");
    process.exitCode = 1;
  }
} catch (error) {
  console.error(error.message);
  process.exitCode = 1;
}
