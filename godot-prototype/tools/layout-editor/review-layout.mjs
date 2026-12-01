import { createHash } from "node:crypto";
import { lstatSync, mkdirSync, readFileSync, renameSync, rmdirSync, rmSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { isDeepStrictEqual } from "node:util";

export function fail(status, message) {
  throw Object.assign(new Error(message), { status });
}

export function isObject(value) {
  return value !== null && typeof value === "object" && !Array.isArray(value);
}

export function digest(value) {
  return createHash("sha256").update(value).digest("hex");
}

export function validKey(key) {
  return typeof key === "string" && key.length <= 500 &&
    !key.includes(":") && !key.includes("\\") && !/[\u0000-\u001f]/u.test(key) &&
    key.split("/").every(part => part.trim() && ![".", "..", "__proto__", "constructor", "prototype"].includes(part));
}

function validDimensions(value) {
  return isObject(value) && Object.keys(value).length === 2 &&
    [value.width, value.height].every(n => Number.isInteger(n) && n >= 1 && n <= 8192);
}

export function validPage(page) {
  if (!isObject(page)) return false;
  return Object.entries(page).every(([path, entry]) => {
    if (!validKey(path) || !isObject(entry) || !isObject(entry.offset)) return false;
    const { x, y } = entry.offset;
    return Object.keys(entry.offset).length === 2 &&
      [x, y].every(value => Number.isInteger(value) && value >= -2147483648 && value <= 2147483647) &&
      Object.entries(entry).every(([key, value]) => {
        switch (key) {
          case "offset": return true;
          case "text": return typeof value === "string";
          case "font_size": return Number.isInteger(value) && value >= 8 && value <= 144;
          case "font_family": return ["ui", "display"].includes(value);
          case "size": return validDimensions(value);
          case "tint": return typeof value === "string" && /^#[\da-f]{6}(?:[\da-f]{2})?$/i.test(value);
          case "hidden": return typeof value === "boolean";
          default: return false;
        }
      });
  });
}

export function reviewDirectory(gameRoot, create = false) {
  const dir = join(gameRoot, ".layout-editor-review");
  if (create) {
    try {
      mkdirSync(dir);
    } catch (error) {
      if (error.code !== "EEXIST") throw error;
    }
  }
  try {
    if (!lstatSync(dir).isDirectory()) fail(409, "审阅目录必须是项目内的实际目录。");
  } catch (error) {
    if (error.code !== "ENOENT") throw error;
  }
  return dir;
}

export function readRegular(path, optional = false) {
  try {
    if (!lstatSync(path).isFile()) fail(409, "审阅文件必须是实际文件。");
    return readFileSync(path, "utf8");
  } catch (error) {
    if (optional && error.code === "ENOENT") return null;
    throw error;
  }
}

export function writeAtomic(path, value, temporary) {
  writeFileSync(temporary, JSON.stringify(value, null, 2) + "\n", { encoding: "utf8", flag: "wx" });
  renameSync(temporary, path);
}

export function withLock(lock, action) {
  try {
    mkdirSync(lock);
  } catch (error) {
    if (error.code === "EEXIST") fail(409, "已有保存或构建正在进行。请稍后重试。");
    throw error;
  }
  try {
    return action(lock);
  } finally {
    rmdirSync(lock);
  }
}

const emptyDocument = () => ({ schema_version: 1, pages: {} });
const row = (document, pageId) => document.pages[pageId] ?? {};

function parseDocument(contents, isValid, description) {
  let document;
  try {
    document = JSON.parse(contents);
  } catch {
    fail(500, `无法解析${description}。`);
  }
  if (!isObject(document) || document.schema_version !== 1 || Object.keys(document).length !== 2 ||
      !isObject(document.pages) ||
      !Object.entries(document.pages).every(([key, page]) => validKey(key) && isValid(page))) {
    fail(500, `${description}格式不匹配。`);
  }
  return document;
}

function paths(gameRoot) {
  const data = join(gameRoot, "data");
  if (!lstatSync(data).isDirectory()) fail(409, "工程数据必须保存在实际目录里。");
  return {
    official: join(data, "page_layout_overrides.json"),
    drafts: join(reviewDirectory(gameRoot), "layout.json"),
  };
}

function load(files) {
  const original = readRegular(files.official);
  const stored = readRegular(files.drafts, true);
  const official = parseDocument(original, validPage, "工程布局文件");
  const drafts = parseDocument(stored ?? JSON.stringify(emptyDocument()),
    item => isObject(item) && Object.keys(item).length === 2 && validPage(item.base) && validPage(item.draft), "布局草稿");
  return { original, stored, official, drafts };
}

function applyPage(document, pageId, value) {
  if (Object.keys(value).length) document.pages[pageId] = value;
  else delete document.pages[pageId];
}

function effective(state) {
  const document = structuredClone(state.official);
  const draftPages = [];
  const layoutConflicts = [];
  for (const [pageId, { base, draft }] of Object.entries(state.drafts.pages)) {
    const current = row(state.official, pageId);
    if (isDeepStrictEqual(current, draft)) continue;
    draftPages.push(pageId);
    if (!isDeepStrictEqual(base, current)) layoutConflicts.push(pageId);
    applyPage(document, pageId, draft);
  }
  const layoutRevision = digest(JSON.stringify([state.original, state.stored]));
  return { document, layoutRevision, draftPages: draftPages.sort(), layoutConflicts: layoutConflicts.sort() };
}

export function getLayoutReview(gameRoot) {
  return effective(load(paths(gameRoot)));
}

function writeUnderLayoutLock(gameRoot, callback) {
  reviewDirectory(gameRoot, true);
  const files = paths(gameRoot);
  return withLock(`${files.official}.lock`, lock => {
    const temp = join(lock, "pages.tmp");
    try {
      return callback(files, load(files), temp);
    } finally {
      rmSync(temp, { force: true });
    }
  });
}

export function saveLayoutPage(gameRoot, { pageId, baseline, draft }) {
  if (!validKey(pageId) || !validPage(baseline) || !validPage(draft)) fail(400, "无法识别页面布局数据。");
  return writeUnderLayoutLock(gameRoot, (files, state, temp) => {
    const current = row(state.official, pageId);
    const now = effective(state);
    if (!isDeepStrictEqual(row(now.document, pageId), baseline)) {
      fail(409, "此页草稿刚刚改过。请载入最新草稿。");
    }
    if (now.layoutConflicts.includes(pageId)) {
      fail(409, "游戏里的这页布局在草稿创建后改过。请先处理冲突。");
    }
    if (isDeepStrictEqual(baseline, draft)) return now;
    if (isDeepStrictEqual(current, draft)) delete state.drafts.pages[pageId];
    else state.drafts.pages[pageId] = { base: current, draft };
    ensureUnchanged(files, state);
    writeAtomic(files.drafts, state.drafts, temp);
    return getLayoutReview(gameRoot);
  });
}

function ensureUnchanged(files, state) {
  if (readRegular(files.official) !== state.original || readRegular(files.drafts, true) !== state.stored) {
    fail(409, "布局文件刚刚更新。请载入最新草稿。");
  }
}

export function resolveLayoutPages(gameRoot, { pageId, pageIds = [pageId], revision }, apply) {
  if (!Array.isArray(pageIds) || !pageIds.length || pageIds.length > 100 ||
      !pageIds.every(validKey) || typeof revision !== "string") {
    fail(400, "请选择已有草稿的页面。");
  }
  return writeUnderLayoutLock(gameRoot, (files, state, temp) => {
    const now = effective(state);
    if (revision !== now.layoutRevision) fail(409, "草稿已更新。请确认当前版本后再操作。");
    const selected = [...new Set(pageIds)].filter(id => now.draftPages.includes(id));
    if (!selected.length) return now;
    for (const id of selected) {
      if (apply && now.layoutConflicts.includes(id)) fail(409, "游戏里的这页布局已经修改，草稿无法直接应用。");
      if (apply) applyPage(state.official, id, state.drafts.pages[id].draft);
      delete state.drafts.pages[id];
    }
    ensureUnchanged(files, state);
    if (apply) writeAtomic(files.official, state.official, temp);
    writeAtomic(files.drafts, state.drafts, temp);
    return getLayoutReview(gameRoot);
  });
}
