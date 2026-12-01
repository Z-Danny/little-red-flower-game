import { existsSync, readFileSync, readdirSync, statSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { validKey } from "./review-layout.mjs";

export function checkPopupCatalog(gameRoot) {
  const tools = join(gameRoot, "tools", "layout-editor");
  const shots = join(tools, "popup-screenshots");
  const draft = join(gameRoot, ".layout-editor-review", "project");
  const gameSources = existsSync(draft) ? draft : gameRoot;
  const entries = JSON.parse(readFileSync(join(tools, "popup-catalog.json"), "utf8"));
  const ids = new Set();
  const expectedShots = new Set();
  if (!Array.isArray(entries)) throw new Error("弹窗目录必须是列表。");

  for (const entry of entries) {
    if (typeof entry.id !== "string" || !/^[a-z0-9]+(?:-[a-z0-9]+)*$/.test(entry.id) || ids.has(entry.id)) {
      throw new Error(`弹窗目录 ID 无效或重复：${entry.id}`);
    }
    ids.add(entry.id);
    for (const field of ["title", "group", "location", "trigger"]) {
      if (typeof entry[field] !== "string" || !entry[field].trim()) {
        throw new Error(`弹窗 ${entry.id} 缺少 ${field}。`);
      }
    }
    if (!Array.isArray(entry.sources) || !entry.sources.length) {
      throw new Error(`弹窗 ${entry.id} 缺少源码位置。`);
    }
    for (const source of entry.sources) {
      const file = typeof source === "string" && source.replace(/:[1-9]\d*$/, "");
      if (!validKey(file) || !/^(?:assets|scripts|scenes|theme|data|tools\/layout-editor)\//.test(file)) {
        throw new Error(`弹窗 ${entry.id} 的源码路径无效：${source}`);
      }
      const target = join(file.startsWith("tools/") ? gameRoot : gameSources, file);
      if (!existsSync(target) || !statSync(target).isFile()) {
        throw new Error(`弹窗 ${entry.id} 的源码已移动或删除：${source}。请同步更新弹窗目录。`);
      }
    }
    if (entry.screenshot !== undefined) {
      if (typeof entry.screenshot !== "string" || !/^[a-f0-9]{32}$/.test(entry.screenshot)) {
        throw new Error(`弹窗 ${entry.id} 的截图缺少 Web 草稿编号。`);
      }
      expectedShots.add(`${entry.id}.webp`);
    }
  }

  const actualShots = new Set(readdirSync(shots).filter(name => name.endsWith(".webp")));
  for (const file of expectedShots) {
    if (!actualShots.delete(file)) throw new Error(`弹窗截图缺失：${file}`);
  }
  if (actualShots.size) throw new Error(`弹窗截图没有对应目录项：${[...actualShots].join("、")}`);
  return { entries: entries.length, screenshots: expectedShots.size };
}

if (process.argv[1] && fileURLToPath(import.meta.url) === process.argv[1]) {
  const gameRoot = join(dirname(process.argv[1]), "..", "..");
  console.log(JSON.stringify(checkPopupCatalog(gameRoot)));
}
