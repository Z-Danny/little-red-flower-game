import { randomUUID } from "node:crypto";
import { spawnSync } from "node:child_process";
import {
  constants, copyFileSync, lstatSync, mkdirSync, mkdtempSync, readFileSync,
  readdirSync, renameSync, rmdirSync, rmSync, statSync,
} from "node:fs";
import { basename, dirname, join } from "node:path";
import { homedir } from "node:os";
import { fileURLToPath } from "node:url";
import { isDeepStrictEqual } from "node:util";
import { digest, fail, readRegular, reviewDirectory, validKey, withLock, writeAtomic } from "./review-layout.mjs";

const catalogScript = fileURLToPath(new URL("./export-catalog.gd", import.meta.url));
const sources = new Set(["assets", "data", "scenes", "scripts", "theme"]);
const configs = ["project.godot", "export_presets.cfg"];
const layoutFile = "data/page_layout_overrides.json";
const exportFiles = ["index.html", "index.js", "index.pck", "index.wasm"];
const revisionFormat = /^[a-f0-9]{32}$/;
const emptyState = { version: 1, basis: null, buildRevision: null, changes: [] };

function optionalStat(path) {
  try {
    return lstatSync(path);
  } catch (error) {
    if (error.code !== "ENOENT") throw error;
    return null;
  }
}

function directory(path) {
  const stat = optionalStat(path);
  if (stat && !stat.isDirectory()) fail(409, "工程目录里有链接或同名文件，请移开后重试。");
  return Boolean(stat);
}

function readState(review) {
  const path = join(review, "source.json");
  const input = readRegular(path, true);
  if (input === null) return emptyState;
  try {
    const parsed = JSON.parse(input);
    if (parsed.version === 1 && parsed.basis && Array.isArray(parsed.changes) &&
        (parsed.buildRevision === null || revisionFormat.test(parsed.buildRevision))) return parsed;
  } catch {
    // Report a malformed review manifest without replacing it.
  }
  fail(500, "无法读取源文件草稿记录。");
}

function writeState(review, lock, state) {
  const temp = join(lock, "source.tmp");
  try {
    writeAtomic(join(review, "source.json"), state, temp);
  } finally {
    rmSync(temp, { force: true });
  }
}

function allowed(relative) {
  if (!validKey(relative)) return false;
  if (configs.includes(relative)) return true;
  const [top, ...rest] = relative.split("/");
  return sources.has(top) && rest.length > 0 &&
    rest.every(part => !part.startsWith(".") && !/[<>|?*"]|[ .]$/u.test(part));
}

function safeDestination(root, relative, createDirectories = false) {
  if (!allowed(relative)) fail(409, `路径不属于 Godot 审阅范围：${relative}`);
  const parts = relative.split("/");
  let parent = root;
  const created = [];
  for (const part of parts.slice(0, -1)) {
    parent = join(parent, part);
    if (!directory(parent) && createDirectories) {
      try {
        mkdirSync(parent);
        created.push(parent);
      } catch (error) {
        if (error.code !== "EEXIST" || !directory(parent)) throw error;
      }
    }
  }
  return { path: join(parent, parts.at(-1)), created };
}

function checksum(path) {
  const stat = optionalStat(path);
  if (stat && !stat.isFile()) fail(409, "源文件必须是实际文件，不能通过链接应用。");
  return stat ? digest(readFileSync(path)) : null;
}

function scan(root, includeLayout = false) {
  if (!directory(root)) fail(404, "未找到 Godot 审阅工作副本。");
  const inventory = {};
  const names = new Set();
  function add(relative) {
    if (!allowed(relative)) fail(409, `工程包含无法审阅的路径：${relative}`);
    const canonical = relative.normalize("NFC").toLowerCase();
    if (names.has(canonical)) fail(409, `文件名冲突：${relative}`);
    names.add(canonical);
    const value = checksum(join(root, relative));
    if (value === null) fail(409, `扫描时有文件被移走：${relative}`);
    inventory[relative] = value;
  }
  function walk(relative) {
    if (!directory(join(root, relative))) return;
    for (const entry of readdirSync(join(root, relative), { withFileTypes: true })) {
      if (entry.name.startsWith(".")) continue;
      const path = `${relative}/${entry.name}`;
      if (entry.isDirectory()) walk(path);
      else if (includeLayout || path !== layoutFile) add(path);
    }
  }
  for (const name of configs) {
    if (optionalStat(join(root, name))) add(name);
  }
  if (!inventory["project.godot"] || !inventory["export_presets.cfg"]) {
    fail(404, "缺少 project.godot 或 Web 导出预设。");
  }
  for (const folder of sources) walk(folder);
  return inventory;
}

function copyInventory(from, to, inventory, overrideRoots = new Map()) {
  mkdirSync(to);
  for (const [relative, expected] of Object.entries(inventory)) {
    const source = safeDestination(overrideRoots.get(relative) ?? from, relative).path;
    if (checksum(source) !== expected) fail(409, `复制时文件已修改：${relative}`);
    const { path } = safeDestination(to, relative, true);
    copyFileSync(source, path, constants.COPYFILE_EXCL);
    if (checksum(path) !== expected) fail(409, `复制时文件已修改：${relative}`);
  }
}

function compare(basis, candidate) {
  const paths = [...new Set([...Object.keys(basis), ...Object.keys(candidate)])].sort();
  return paths.flatMap(path => {
    const before = basis[path] ?? null;
    const after = candidate[path] ?? null;
    if (before === after) return [];
    return [{ path, before, after, kind: before === null ? "added" : after === null ? "removed" : "modified" }];
  });
}

function inventoryRevision(inventory) {
  return digest(JSON.stringify(Object.keys(inventory).sort().map(path => [path, inventory[path]])));
}

function buildProgram(override) {
  const installed = join(homedir(), "Applications", "Godot-4.6.2", "Godot.app", "Contents", "MacOS", "Godot");
  const binary = override || process.env.GODOT_BIN || (process.platform === "darwin" && optionalStat(installed) ? installed : "godot");
  const version = spawnSync(binary, ["--headless", "--version"], { encoding: "utf8", windowsHide: true });
  if (version.status !== 0 || !/^4\.6\.2\.stable/m.test(version.stdout || "")) {
    fail(400, "请安装 Godot 4.6.2，或把 GODOT_BIN 指向该版本的可执行文件。");
  }
  return binary;
}

function runGodot(binary, args) {
  const run = spawnSync(binary, args, { encoding: "utf8", maxBuffer: 16 * 1024 * 1024, windowsHide: true });
  if (run.stdout) process.stdout.write(run.stdout);
  if (run.stderr) process.stderr.write(run.stderr);
  if (run.status !== 0 || /\b(?:SCRIPT ERROR|Parse Error)\b/i.test(`${run.stdout}\n${run.stderr}`)) {
    fail(409, "Godot 构建失败，浏览器仍保留上次可用预览。");
  }
}

function writePreviewCatalog(binary, exportFolder) {
  const temporary = join(exportFolder, `.levels-${randomUUID()}.tmp`);
  try {
    runGodot(binary, ["--headless", "--main-pack", join(exportFolder, "index.pck"),
      "--script", catalogScript, "--", temporary]);
    if (!Array.isArray(JSON.parse(readFileSync(temporary, "utf8")))) fail(409, "关卡目录导出失败。");
    renameSync(temporary, join(exportFolder, "index.levels.json"));
  } finally {
    rmSync(temporary, { force: true });
  }
}

function sourceReport(state) {
  return {
    sourceInitialized: state.basis !== null,
    buildRevision: state.buildRevision,
    sourceChanges: state.changes.map(({ path, kind }) => ({ path, kind })),
  };
}

export function getSourceReview(gameRoot) {
  return sourceReport(readState(reviewDirectory(gameRoot)));
}

export function refreshPreviewCatalog(gameRoot) {
  const bin = buildProgram();
  const base = join(gameRoot, ".layout-editor-web");
  if (optionalStat(join(base, "index.pck"))) writePreviewCatalog(bin, base);
  const { buildRevision } = getSourceReview(gameRoot);
  if (buildRevision) writePreviewCatalog(bin, reviewExportRoot(gameRoot, buildRevision));
}

export function initializeSourceReview(gameRoot) {
  const review = reviewDirectory(gameRoot, true);
  const project = join(review, "project");
  return withLock(join(review, "source.lock"), lock => {
    const state = readState(review);
    if (state.basis && directory(project)) return project;
    if (directory(project)) fail(409, "审阅工作副本已存在，但源文件记录缺失。请保留副本并检查记录。");
    const files = scan(gameRoot, true);
    const temp = mkdtempSync(join(review, "initializing-"));
    try {
      const working = join(temp, "project");
      copyInventory(gameRoot, working, files);
      delete files[layoutFile];
      renameSync(working, project);
      try {
        writeState(review, lock, { ...emptyState, basis: files });
      } catch (error) {
        renameSync(project, working);
        throw error;
      }
    } finally {
      rmSync(temp, { recursive: true, force: true });
    }
    return project;
  });
}

export function buildSourceReview(gameRoot, { godotBin } = {}) {
  const review = reviewDirectory(gameRoot, true);
  return withLock(join(review, "source.lock"), lock => {
    const project = join(review, "project");
    const state = readState(review);
    if (!state.basis || !directory(project)) fail(404, "请先运行 review.mjs init 建立审阅工作副本。");
    const bin = buildProgram(godotBin);
    const temp = mkdtempSync(join(review, "building-"));
    try {
      const staged = join(temp, "project");
      const output = join(temp, "output");
      mkdirSync(output);
      const files = scan(project);
      const changes = compare(state.basis, files);
      const official = scan(gameRoot, true);
      const preview = { ...official };
      const overrideRoots = new Map();
      for (const change of changes) {
        if ((official[change.path] ?? null) !== change.before) {
          fail(409, `游戏与草稿都修改过该文件：${change.path}`);
        }
        if (change.after === null) delete preview[change.path];
        else {
          preview[change.path] = change.after;
          overrideRoots.set(change.path, project);
        }
      }
      copyInventory(gameRoot, staged, preview, overrideRoots);
      delete official[layoutFile];
      const reviewedBasis = inventoryRevision(official);
      runGodot(bin, ["--headless", "--path", staged, "--import"]);
      for (const change of changes) {
        if (change.after !== null && change.path.endsWith(".gd")) {
          runGodot(bin, ["--headless", "--path", staged, "--check-only", "--script", `res://${change.path}`]);
        }
      }
      runGodot(bin, ["--headless", "--path", staged, "--export-release", "Web", join(output, "index.html")]);
      if (!exportFiles.every(file => statSync(join(output, file)).size > 0)) fail(409, "Godot 网页预览文件不完整。");
      writePreviewCatalog(bin, output);
      if (!isDeepStrictEqual(files, scan(project))) fail(409, "构建期间草稿发生变化。请重新构建当前草稿。");
      if (inventoryRevision(scan(gameRoot)) !== reviewedBasis) fail(409, "构建期间游戏源文件有变化。请重新构建。");
      const revision = randomUUID().replaceAll("-", "");
      const versioned = join(review, "web");
      if (!directory(versioned)) mkdirSync(versioned);
      const marker = join(temp, "marker.tmp");
      writeAtomic(join(output, ".built"), { version: 1, revision }, marker);
      renameSync(output, join(versioned, revision));
      const built = { ...state, buildRevision: revision, reviewedBasis, changes };
      writeState(review, lock, built);
      pruneOldBuilds(versioned, [revision, state.buildRevision]);
      return sourceReport(built);
    } finally {
      rmSync(temp, { recursive: true, force: true });
    }
  });
}

// 每次构建用新目录名，避免浏览器缓存旧包；只留本次和上一次，其余删掉，防止磁盘被旧预览占满。
function pruneOldBuilds(versioned, keep) {
  for (const entry of readdirSync(versioned, { withFileTypes: true })) {
    if (!entry.isDirectory() || keep.includes(entry.name) || !revisionFormat.test(entry.name)) continue;
    rmSync(join(versioned, entry.name), { recursive: true, force: true });
  }
}

export function reviewExportRoot(gameRoot, buildRevision) {
  if (!revisionFormat.test(buildRevision)) fail(404, "未找到该预览版本。");
  const web = join(reviewDirectory(gameRoot), "web");
  const folder = join(web, buildRevision);
  const marker = directory(web) && directory(folder) && readRegular(join(folder, ".built"), true);
  if (!marker || !isDeepStrictEqual(JSON.parse(marker), { version: 1, revision: buildRevision })) {
    fail(404, "未找到该预览版本。");
  }
  return folder;
}

function removeEmptyDirectories(created) {
  for (const path of created.reverse()) {
    try {
      rmdirSync(path);
    } catch (error) {
      if (!["ENOENT", "ENOTEMPTY", "EEXIST"].includes(error.code)) throw error;
    }
  }
}

export function applySourceReview(gameRoot, buildRevision) {
  const review = reviewDirectory(gameRoot, true);
  return withLock(join(review, "source.lock"), lock => {
    const state = readState(review);
    if (typeof buildRevision !== "string" || state.buildRevision !== buildRevision || !state.basis) {
      fail(409, "可用预览已经更新。请试玩当前版本后再应用。");
    }
    reviewExportRoot(gameRoot, buildRevision);
    if (!state.changes.length) return getSourceReview(gameRoot);
    const project = join(review, "project");
    if (!isDeepStrictEqual(compare(state.basis, scan(project)), state.changes)) {
      fail(409, "构建后工作副本又改过。请构建并试玩最新草稿。");
    }
    if (state.reviewedBasis !== inventoryRevision(scan(gameRoot))) {
      fail(409, "构建后游戏源文件有变化。请重新构建并试玩。");
    }
    if (state.changes.some(change => change.kind === "removed")) {
      fail(409, "草稿涉及删除文件。请单独确认要移入废纸篓的文件后重新构建。");
    }
    for (const change of state.changes) {
      if (!allowed(change.path) || change.path === layoutFile || checksum(safeDestination(gameRoot, change.path).path) !== change.before) {
        fail(409, `游戏源文件已修改，暂未应用草稿：${change.path}`);
      }
    }
    const transaction = mkdtempSync(join(review, "applying-"));
    const staged = [];
    const written = [];
    const created = [];
    let preserve = false;
    try {
      for (const [index, change] of state.changes.entries()) {
        const destination = safeDestination(gameRoot, change.path).path;
        const next = join(transaction, `next-${index}`);
        const backup = join(transaction, `original-${index}`);
        copyFileSync(safeDestination(project, change.path).path, next, constants.COPYFILE_EXCL);
        if (checksum(next) !== change.after) fail(409, `草稿已修改：${change.path}`);
        if (change.before !== null) {
          copyFileSync(destination, backup, constants.COPYFILE_EXCL);
          if (checksum(backup) !== change.before) fail(409, `游戏源文件已修改：${change.path}`);
        }
        staged.push({ ...change, next, backup });
      }
      writeAtomic(join(transaction, "manifest.json"), {
        files: staged.map(({ path, before, after, next, backup }) =>
          ({ path, before, after, staged: basename(next), backup: before === null ? null : basename(backup) })),
      }, join(transaction, "manifest.tmp"));
      for (const item of staged) {
        const destination = safeDestination(gameRoot, item.path, true);
        created.push(...destination.created);
        if (checksum(destination.path) !== item.before) fail(409, `游戏源文件已修改：${item.path}`);
        renameSync(item.next, destination.path);
        written.push({ ...item, destination: destination.path });
      }
      const basis = { ...state.basis };
      for (const item of written) {
        if (checksum(item.destination) !== item.after) fail(409, `应用后源文件又改过：${item.path}`);
        basis[item.path] = item.after;
      }
      const approved = { ...state, basis, reviewedBasis: null, changes: [] };
      writeState(review, lock, approved);
      return sourceReport(approved);
    } catch (error) {
      const recovery = [];
      for (const item of written.reverse()) {
        try {
          if (checksum(item.destination) !== item.after) throw new Error(item.path);
          if (item.before === null) renameSync(item.destination, item.next);
          else renameSync(item.backup, item.destination);
        } catch {
          recovery.push(item.path);
        }
      }
      try {
        removeEmptyDirectories(created);
      } catch {
        recovery.push("目录");
      }
      if (recovery.length) {
        preserve = true;
        fail(409, `应用时有其他程序修改了源文件。原文件备份保存在 .layout-editor-review/${basename(transaction)}。`);
      }
      throw error;
    } finally {
      if (!preserve) rmSync(transaction, { recursive: true, force: true });
    }
  });
}
