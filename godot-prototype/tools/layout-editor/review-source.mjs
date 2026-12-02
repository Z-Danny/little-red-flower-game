// 合成预览：wechat-release + 各个 worktree（含未提交改动）临时拼成一份，再导出网页给工作台试玩。
// 不改任何 worktree、不改正式分支；拼合结果放在 .layout-editor-preview/，随时可删、刷新会重建。
import { randomUUID } from "node:crypto";
import { spawn, spawnSync } from "node:child_process";
import {
  copyFileSync, lstatSync, mkdirSync, readFileSync, readdirSync, renameSync, rmSync, statSync,
} from "node:fs";
import { dirname, join, resolve } from "node:path";
import { homedir, tmpdir } from "node:os";
import { fileURLToPath } from "node:url";
import { fail, readRegular, withLock, writeAtomic } from "./review-layout.mjs";

const catalogScript = fileURLToPath(new URL("./export-catalog.gd", import.meta.url));
const reviewScript = fileURLToPath(new URL("./review.mjs", import.meta.url));
const exportFiles = ["index.html", "index.js", "index.pck", "index.wasm"];
const revisionFormat = /^[a-f0-9]{32}$/;
export const releaseBranch = process.env.GO_OUT_RELEASE_BRANCH || "wechat-release";
const game = "godot-prototype";

function optionalStat(path) {
  try {
    return lstatSync(path);
  } catch (error) {
    if (error.code === "ENOENT") return null;
    throw error;
  }
}
const directory = path => optionalStat(path)?.isDirectory() ?? false;

function git(cwd, args, { env, allowFail = false } = {}) {
  const run = spawnSync("git", args, {
    cwd, encoding: "utf8", maxBuffer: 64 * 1024 * 1024, windowsHide: true,
    env: env ? { ...process.env, ...env } : process.env,
  });
  if (run.status !== 0 && !allowFail) {
    fail(409, `git ${args[0]} 失败：${(run.stderr || run.stdout || "").trim().split("\n")[0]}`);
  }
  return run;
}
const out = (cwd, args, options) => git(cwd, args, options).stdout.trim();

const repoOf = gameRoot => resolve(gameRoot, "..");

// 由任意 worktree 找到主工程（共用 .git 所在的那份）的 godot-prototype。
export function mainGameRoot(gameRoot) {
  const common = resolve(gameRoot, out(gameRoot, ["rev-parse", "--git-common-dir"]));
  return join(dirname(common), game);
}
export const previewDirectory = gameRoot => join(gameRoot, ".layout-editor-preview");
const checkoutOf = gameRoot => join(previewDirectory(gameRoot), "checkout");

function ensurePreviewDirectory(gameRoot) {
  const dir = previewDirectory(gameRoot);
  if (!directory(dir)) mkdirSync(dir, { recursive: true });
  return dir;
}

function readState(gameRoot) {
  const text = readRegular(join(previewDirectory(gameRoot), "state.json"), true);
  return text ? JSON.parse(text) : {};
}

function writeState(gameRoot, value) {
  const dir = ensurePreviewDirectory(gameRoot);
  writeAtomic(join(dir, "state.json"), value, join(dir, `state-${randomUUID()}.tmp`));
}

// 列出参与拼合的 worktree：排除主工程、拼合用的 checkout、目录已不存在的，以及停在正式分支上的。
export function listSources(gameRoot) {
  const repo = repoOf(gameRoot);
  const own = resolve(repo);
  const checkout = resolve(checkoutOf(gameRoot));
  const entries = out(repo, ["worktree", "list", "--porcelain"]).split("\n\n").map(block => {
    const item = {};
    for (const line of block.split("\n")) {
      const [key, ...rest] = line.split(" ");
      item[key] = rest.join(" ") || true;
    }
    return item;
  });
  return entries
    .filter(item => item.worktree && !item.bare && !item.prunable)
    .map(item => ({ path: resolve(item.worktree), branch: typeof item.branch === "string" ? item.branch.replace(/^refs\/heads\//, "") : null }))
    .filter(item => item.path !== own && item.path !== checkout && directory(item.path))
    .filter(item => item.branch !== releaseBranch)
    .sort((a, b) => a.path.localeCompare(b.path));
}

// 把一个 worktree 的当前状态（含未提交、未跟踪但未被忽略的文件）变成一个临时提交，不碰它自己的暂存区。
function snapshot(worktree) {
  const head = out(worktree, ["rev-parse", "HEAD"]);
  const realIndex = resolve(worktree, out(worktree, ["rev-parse", "--git-path", "index"]));
  const tempIndex = join(tmpdir(), `go-out-preview-${randomUUID()}.index`);
  try {
    if (optionalStat(realIndex)) copyFileSync(realIndex, tempIndex);
    const env = { GIT_INDEX_FILE: tempIndex };
    git(worktree, ["add", "-A", "--", "."], { env });
    const tree = out(worktree, ["write-tree"], { env });
    const dirty = tree !== out(worktree, ["rev-parse", "HEAD^{tree}"]);
    const commit = dirty
      ? out(worktree, ["commit-tree", tree, "-p", head, "-m", "preview snapshot"], {
        env: { GIT_AUTHOR_NAME: "preview", GIT_AUTHOR_EMAIL: "preview@local", GIT_COMMITTER_NAME: "preview", GIT_COMMITTER_EMAIL: "preview@local" },
      })
      : head;
    return { head, commit, dirty };
  } finally {
    rmSync(tempIndex, { force: true });
  }
}

const identity = { GIT_AUTHOR_NAME: "preview", GIT_AUTHOR_EMAIL: "preview@local", GIT_COMMITTER_NAME: "preview", GIT_COMMITTER_EMAIL: "preview@local" };

// 计算合成结果：正式分支依次合入每个有改动的 worktree；冲突的 worktree 跳过并记下冲突文件。
export function compose(gameRoot) {
  const repo = repoOf(gameRoot);
  const base = out(repo, ["rev-parse", `refs/heads/${releaseBranch}`]);
  let current = base;
  const sources = [];
  const conflicts = [];
  for (const source of listSources(gameRoot)) {
    const shot = snapshot(source.path);
    const merged = git(repo, ["merge-base", "--is-ancestor", shot.commit, current], { allowFail: true }).status === 0;
    const files = merged ? [] : out(repo, ["diff", "--name-only", `${base}...${shot.commit}`]).split("\n").filter(Boolean);
    const entry = { name: source.path.split("/").pop(), branch: source.branch, path: source.path, uncommitted: shot.dirty, files: files.length };
    if (merged || !files.length) continue;
    const run = git(repo, ["merge-tree", "--write-tree", "--name-only", "--no-messages", current, shot.commit], { allowFail: true });
    const lines = run.stdout.trim().split("\n");
    if (run.status === 0) {
      current = out(repo, ["commit-tree", lines[0], "-p", current, "-p", shot.commit, "-m", `preview: ${entry.name}`], { env: identity });
      sources.push(entry);
    } else if (run.status === 1) {
      conflicts.push({ ...entry, conflictFiles: lines.slice(1).filter(Boolean) });
    } else {
      fail(409, `合成 ${entry.name} 失败：${(run.stderr || "").trim().split("\n")[0]}`);
    }
  }
  const tree = out(repo, ["rev-parse", `${current}^{tree}`]);
  return { base, commit: current, tree, sources, conflicts };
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
  const run = spawnSync(binary, args, { encoding: "utf8", maxBuffer: 64 * 1024 * 1024, windowsHide: true });
  if (run.stdout) process.stdout.write(run.stdout);
  if (run.stderr) process.stderr.write(run.stderr);
  if (run.status !== 0 || /\b(?:SCRIPT ERROR|Parse Error)\b/i.test(`${run.stdout}\n${run.stderr}`)) {
    fail(409, "Godot 构建失败，工作台仍保留上次可用预览。");
  }
}

function writePreviewCatalog(binary, exportFolder) {
  const temporary = join(exportFolder, `.levels-${randomUUID()}.tmp`);
  try {
    runGodot(binary, ["--headless", "--main-pack", join(exportFolder, "index.pck"), "--script", catalogScript, "--", temporary]);
    if (!Array.isArray(JSON.parse(readFileSync(temporary, "utf8")))) fail(409, "关卡目录导出失败。");
    renameSync(temporary, join(exportFolder, "index.levels.json"));
  } finally {
    rmSync(temporary, { force: true });
  }
}

// 把拼合结果放进常驻的 checkout（独立的 detached worktree），保留 .godot 导入缓存，只更新有变化的文件。
function materialize(gameRoot, commit) {
  const repo = repoOf(gameRoot);
  const checkout = checkoutOf(gameRoot);
  ensurePreviewDirectory(gameRoot);
  if (!directory(checkout)) {
    git(repo, ["worktree", "prune"]);
    git(repo, ["worktree", "add", "--detach", "--force", checkout, commit]);
  } else {
    git(checkout, ["checkout", "--detach", "--force", commit]);
    git(checkout, ["clean", "-fdq"]);
  }
  return join(checkout, game);
}

function sourceReport(gameRoot, state, live) {
  return {
    sourceInitialized: true,
    buildRevision: state.buildRevision ?? null,
    sourceChanges: [],
    preview: {
      releaseBranch,
      builtAt: state.builtAt ?? null,
      building: building(gameRoot),
      stale: live ? live.tree !== state.tree : null,
      sources: (live ?? state).sources ?? [],
      conflicts: (live ?? state).conflicts ?? [],
      error: state.error ?? null,
    },
  };
}

export function getSourceReview(gameRoot, { live = false } = {}) {
  const state = readState(gameRoot);
  let current = null;
  if (live) {
    try {
      current = compose(gameRoot);
    } catch (error) {
      const report = sourceReport(gameRoot, state);
      return { ...report, preview: { ...report.preview, error: error.message } };
    }
  }
  return sourceReport(gameRoot, state, current);
}

const lockPath = gameRoot => join(previewDirectory(gameRoot), "build.lock");
function building(gameRoot) {
  return gameRoot ? directory(lockPath(gameRoot)) : undefined;
}

export function buildSourceReview(gameRoot, { godotBin, force = false } = {}) {
  ensurePreviewDirectory(gameRoot);
  const report = withLock(lockPath(gameRoot), () => {
    const state = readState(gameRoot);
    const result = compose(gameRoot);
    if (!force && state.buildRevision && state.tree === result.tree && optionalStat(join(previewDirectory(gameRoot), "web", state.buildRevision))) {
      writeState(gameRoot, { ...state, sources: result.sources, conflicts: result.conflicts, error: null });
      return sourceReport(gameRoot, readState(gameRoot), result);
    }
    try {
      const bin = buildProgram(godotBin);
      const staged = materialize(gameRoot, result.commit);
      const web = join(previewDirectory(gameRoot), "web");
      mkdirSync(web, { recursive: true });
      const revision = randomUUID().replaceAll("-", "");
      const output = join(web, `.building-${revision}`);
      mkdirSync(output);
      try {
        const timing = {};
        let t = Date.now();
        // 导出前编辑器启动时会扫描并重新导入有变化的素材；只有首次（没有 .godot 缓存）才单独全量导入。
        if (!optionalStat(join(staged, ".godot", "imported"))) runGodot(bin, ["--headless", "--path", staged, "--import"]);
        timing.import = Date.now() - t; t = Date.now();
        runGodot(bin, ["--headless", "--path", staged, "--export-release", "Web", join(output, "index.html")]);
        timing.export = Date.now() - t; t = Date.now();
        if (!exportFiles.every(file => statSync(join(output, file)).size > 0)) fail(409, "Godot 网页预览文件不完整。");
        // 关卡清单只在关卡数据、场景或脚本变化时重新导出，否则沿用上一版，省一次加载整个资源包。
        const previous = state.buildRevision && join(web, state.buildRevision, "index.levels.json");
        const levelInputs = state.commit
          ? out(repoOf(gameRoot), ["diff", "--name-only", `${state.commit}..${result.commit}`, "--", `${game}/data`, `${game}/scenes`, `${game}/scripts`, `${game}/tools/layout-editor/export-catalog.gd`])
          : "changed";
        if (previous && optionalStat(previous) && !levelInputs) copyFileSync(previous, join(output, "index.levels.json"));
        else writePreviewCatalog(bin, output);
        timing.catalog = Date.now() - t;
        console.error(`合成预览耗时（毫秒）：${JSON.stringify(timing)}`);
        writeAtomic(join(output, ".built"), { version: 1, revision }, join(output, ".built.tmp"));
        renameSync(output, join(web, revision));
      } finally {
        rmSync(output, { recursive: true, force: true });
      }
      const next = {
        buildRevision: revision, tree: result.tree, commit: result.commit, base: result.base,
        sources: result.sources, conflicts: result.conflicts, builtAt: new Date().toISOString(), error: null,
      };
      writeState(gameRoot, next);
      pruneOldBuilds(web, [revision, state.buildRevision]);
      return sourceReport(gameRoot, next, result);
    } catch (error) {
      writeState(gameRoot, { ...state, conflicts: result.conflicts, error: error.message });
      throw error;
    }
  });
  report.preview.building = building(gameRoot);
  return report;
}

// 工作台发现拼合结果变了时，在后台起一个构建进程，不阻塞网页。
export function startBackgroundBuild(gameRoot) {
  if (building(gameRoot)) return false;
  const child = spawn(process.execPath, [reviewScript, "build"], { cwd: gameRoot, detached: true, stdio: "ignore" });
  child.unref();
  return true;
}

function pruneOldBuilds(web, keep) {
  for (const entry of readdirSync(web, { withFileTypes: true })) {
    if (!entry.isDirectory() || keep.includes(entry.name)) continue;
    if (revisionFormat.test(entry.name) || entry.name.startsWith(".building-")) {
      rmSync(join(web, entry.name), { recursive: true, force: true });
    }
  }
}

export function reviewExportRoot(gameRoot, buildRevision) {
  if (!revisionFormat.test(buildRevision)) fail(404, "未找到该预览版本。");
  const folder = join(previewDirectory(gameRoot), "web", buildRevision);
  const marker = directory(folder) && readRegular(join(folder, ".built"), true);
  if (!marker || JSON.parse(marker).revision !== buildRevision) fail(404, "未找到该预览版本。");
  return folder;
}

// 预览里的页面布局取自拼合结果，没有拼合结果时取正式工程。
export function previewLayoutFile(gameRoot) {
  const file = join(checkoutOf(gameRoot), game, "data", "page_layout_overrides.json");
  return optionalStat(file) ? file : join(gameRoot, "data", "page_layout_overrides.json");
}

export function refreshPreviewCatalog(gameRoot) {
  const bin = buildProgram();
  const { buildRevision } = readState(gameRoot);
  if (buildRevision) writePreviewCatalog(bin, reviewExportRoot(gameRoot, buildRevision));
}

export function initializeSourceReview() {
  return "已改为合成预览，不再需要 init。直接运行 review.mjs build。";
}

export function applySourceReview() {
  fail(410, "工作台不再写回。确认后在 Paseo 里提交并合并到 wechat-release。");
}
