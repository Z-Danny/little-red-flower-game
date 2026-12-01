/** Isolated browser checks against the exported Godot HTML and the local editor. */
import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { once } from 'node:events';
import { createHash } from 'node:crypto';
import { createReadStream } from 'node:fs';
import { copyFile, cp, mkdir, mkdtemp, readFile, stat, symlink, writeFile } from 'node:fs/promises';
import { createServer } from 'node:http';
import { createRequire } from 'node:module';
import path from 'node:path';
import { setTimeout as delay } from 'node:timers/promises';

const { chromium } = createRequire(import.meta.url)(process.env.PLAYWRIGHT_MODULE || 'playwright');
const [exportPath, reportPath, mode] = process.argv.slice(2);
if (!exportPath || !reportPath) {
  throw new Error('Usage: node tests/layout-editor-web.mjs <export-directory> <report-directory> [--editor]');
}
const exported = path.resolve(exportPath);
const output = path.resolve(reportPath);
const godot = process.env.GO_OUT_TEST_GODOT;
const report = { checks: [], errors: [], physicalDevice: 'not_run', humanAudio: 'not_run' };
const types = { '.html': 'text/html; charset=utf-8', '.js': 'text/javascript', '.png': 'image/png', '.wasm': 'application/wasm', '.wav': 'audio/wav', '.mp3': 'audio/mpeg' };
const rainSteps = [[142, 623], [290, 760], [288, 937], [288, 683], [433, 487, 900], [288, 968]];
await mkdir(output, { recursive: true });

const server = createServer(async (request, response) => {
  try {
    const name = new URL(request.url, 'http://localhost').pathname.slice(1) || 'index.html';
    if (name === 'favicon.ico') {
      response.writeHead(204).end();
      return;
    }
    const file = path.resolve(exported, decodeURIComponent(name));
    if (!file.startsWith(exported + path.sep)) {
      response.writeHead(404).end();
      return;
    }
    const info = await stat(file);
    if (!info.isFile()) {
      response.writeHead(404).end();
      return;
    }
    response.writeHead(200, {
      'Content-Type': types[path.extname(file)] || 'application/octet-stream',
      'Content-Length': info.size,
      'Cache-Control': 'no-store',
    });
    createReadStream(file).on('error', error => response.destroy(error)).pipe(response);
  } catch (error) {
    if (response.headersSent) response.destroy(error);
    else response.writeHead(error.code === 'ENOENT' ? 404 : 500).end();
  }
});

function monitor(page) {
  page.on('pageerror', error => report.errors.push(error.message));
  page.on('console', message => {
    const value = message.text();
    if (message.type() === 'error' || /SCRIPT ERROR|^ERROR:/.test(value)) {
      report.errors.push(value);
    }
    if (!report.engine && value.startsWith('Godot Engine')) report.engine = value;
  });
  page.on('response', response => {
    if (response.status() >= 400) report.errors.push(`${response.status()} ${response.url()}`);
  });
}

async function browserContext(browser, urls, settings = {}) {
  const origins = new Set(urls.map(url => new URL(url).origin));
  const context = await browser.newContext({ reducedMotion: 'reduce', ...settings });
  await context.route('**/*', async route => {
    const url = new URL(route.request().url());
    if (origins.has(url.origin)) await route.continue();
    else {
      report.errors.push(`Unexpected external request: ${url.origin}`);
      await route.abort();
    }
  });
  return context;
}

async function progress() {
  if (!(await indexedDB.databases()).some(database => database.name === '/userfs')) return '';
  return new Promise((resolve, reject) => {
    const request = indexedDB.open('/userfs');
    request.onerror = () => reject(request.error);
    request.onsuccess = () => {
      const db = request.result;
      if (!db.objectStoreNames.contains('FILE_DATA')) {
        db.close();
        resolve('');
        return;
      }
      const cursor = db.transaction('FILE_DATA', 'readonly').objectStore('FILE_DATA').openCursor();
      cursor.onerror = () => {
        db.close();
        reject(cursor.error);
      };
      cursor.onsuccess = () => {
        const item = cursor.result;
        if (item && !String(item.key).endsWith('/prototype-progress-v1.cfg')) {
          item.continue();
          return;
        }
        db.close();
        resolve(item ? new TextDecoder().decode(item.value.contents) : '');
      };
    };
  });
}

async function waitForSavedResult(page, id) {
  const deadline = Date.now() + 10000;
  while (Date.now() < deadline) {
    const save = await page.evaluate(progress);
    if (save.includes(`[${id}]`)) return save;
    await delay(300);
  }
  throw new Error(`Game did not save completion for ${id}`);
}

async function verifyGame(browser, gameUrl) {
  const context = await browserContext(browser, [gameUrl], {
    viewport: { width: 432, height: 768 },
    hasTouch: true,
  });
  let page;
  try {
    page = await context.newPage();
    monitor(page);
    const canvas = page.locator('#canvas');
    const tap = async (x, y, wait = 230) => {
      const { x: left, y: top, width, height } = await canvas.boundingBox();
      const scale = Math.min(width / 576, height / 1024);
      await page.touchscreen.tap(
        left + (width - 576 * scale) / 2 + x * scale,
        top + (height - 1024 * scale) / 2 + y * scale,
      );
      await delay(wait);
    };
    assert.equal((await page.goto(gameUrl, { waitUntil: 'domcontentloaded' })).status(), 200);
    await page.locator('#status').waitFor({ state: 'detached', timeout: 65000 });
    await canvas.waitFor({ state: 'visible' });
    assert.equal(await page.evaluate(() => typeof window.GoOutLayoutEditor), 'undefined');
    assert.equal(await page.locator('script[src="/editor/bridge.js"]').count(), 0);
    await tap(288, 879, 1600);
    await page.keyboard.press('Enter');
    await delay(620);
    await page.screenshot({ path: path.join(output, 'game-first-level-card.png') });
    await tap(370, 650, 1750);
    await page.screenshot({ path: path.join(output, 'game-first-level.png') });
    for (const [x, y, wait] of rainSteps) await tap(x, y, wait);
    const save = await waitForSavedResult(page, 'campus-rain-check-v1');
    assert.match(save, /\[campus-rain-check-v1\][^\[]*flowers=[1-3]/);
    await page.screenshot({ path: path.join(output, 'game-first-level-complete.png') });
    report.checks.push('普通游戏从首页进入校园 01，完成玩法并保存小红花');
  } catch (error) {
    await page?.screenshot({ path: path.join(output, 'game-failure.png') });
    throw error;
  } finally {
    await context.close();
  }
}

async function eventually(read, predicate, description, timeout = 12000) {
  const deadline = Date.now() + timeout;
  while (Date.now() < deadline) {
    const value = await read();
    if (predicate(value)) return value;
    await delay(150);
  }
  throw new Error(description);
}

async function startTestEditor() {
  const sandbox = await mkdtemp(path.join(output, 'test-project-'));
  const gameRoot = path.join(sandbox, 'godot-prototype');
  const toolsDir = path.join(gameRoot, 'tools');
  const dataDir = path.join(gameRoot, 'data');
  await mkdir(toolsDir, { recursive: true });
  await mkdir(dataDir);
  await cp(path.join(import.meta.dirname, '../tools/layout-editor'), path.join(toolsDir, 'layout-editor'), { recursive: true });
  const filename = 'page_layout_overrides.json';
  const layout = path.join(dataDir, filename);
  await copyFile(path.join(import.meta.dirname, '../data', filename), layout);
  if (godot) {
    const source = path.join(import.meta.dirname, '..');
    for (const name of ['assets', 'scenes', 'scripts', 'project.godot', 'export_presets.cfg']) {
      await cp(path.join(source, name), path.join(gameRoot, name), { recursive: true });
    }
    await cp(path.join(source, 'data'), dataDir, { recursive: true });
  }
  await symlink(exported, path.join(gameRoot, '.layout-editor-web'), process.platform === 'win32' ? 'junction' : 'dir');
  const portProbe = createServer();
  await new Promise((resolve, reject) => {
    portProbe.once('error', reject);
    portProbe.listen(0, '127.0.0.1', resolve);
  });
  const port = portProbe.address().port;
  await new Promise(resolve => portProbe.close(resolve));
  const child = spawn(process.execPath, [path.join(toolsDir, 'layout-editor', 'server.mjs')], {
    cwd: sandbox,
    env: { ...process.env, GO_OUT_EDITOR_PORT: String(port) },
    windowsHide: true,
    stdio: ['ignore', 'ignore', 'pipe'],
  });
  let stderr = '';
  child.stderr.setEncoding('utf8').on('data', chunk => { stderr += chunk; });
  const closed = new Promise(resolve => child.once('close', resolve));
  const stop = async () => {
    child.kill();
    await closed;
  };
  const base = `http://127.0.0.1:${port}/`;
  try {
    await eventually(async () => {
      if (child.exitCode !== null) throw new Error(stderr);
      return fetch(new URL('health', base)).then(response => response.ok).catch(() => false);
    }, ready => ready, 'Editor server did not start.');
    return { base, layout, gameRoot, stop };
  } catch (error) {
    await stop();
    throw error;
  }
}

async function canvasMouse(page, canvas) {
  const box = await canvas.boundingBox();
  assert.ok(box, 'Canvas is visible');
  const scale = Math.min(box.width / 576, box.height / 1024);
  const x = box.x + (box.width - 576 * scale) / 2;
  const y = box.y + (box.height - 1024 * scale) / 2;
  const point = (left, top) => [x + left * scale, y + top * scale];
  return {
    click: async (left, top) => {
      await page.mouse.click(...point(left, top));
      await delay(180);
    },
    drag: async (start, end) => {
      await page.mouse.move(...point(...start));
      await page.mouse.down();
      await page.mouse.move(...point(...end), { steps: 12 });
      await page.mouse.up();
      await delay(180);
    },
  };
}

async function layoutDocument(editor) {
  const result = await fetch(new URL('api/layout', editor.base));
  assert.ok(result.ok, 'The local review service can read its document.');
  return result.json();
}

async function stageAgentLayout(editor, pageId, update) {
  const before = await layoutDocument(editor);
  const baseline = before.document.pages[pageId] ?? {};
  const proposed = path.join(output, 'agent-layout-proposal.json');
  await writeFile(proposed, JSON.stringify(update(baseline), null, 2) + '\n');
  await runReview(editor, 'layout', pageId, proposed);
  return layoutDocument(editor);
}

async function runReview(editor, action, ...args) {
  const cli = path.join(editor.gameRoot, 'tools/layout-editor/review.mjs');
  const child = spawn(process.execPath, [cli, action, ...args], {
    cwd: editor.gameRoot,
    env: godot ? { ...process.env, GODOT_BIN: godot } : process.env,
    signal: AbortSignal.timeout(180000),
    windowsHide: true,
    stdio: ['ignore', 'pipe', 'pipe'],
  });
  let messages = '';
  child.stdout.setEncoding('utf8').on('data', chunk => { messages += chunk; });
  child.stderr.setEncoding('utf8').on('data', chunk => { messages += chunk; });
  const [status] = await once(child, 'close');
  assert.equal(status, 0, `Review command ${action} failed:\n${messages}`);
  return messages;
}

async function verifyEditor(browser, editor) {
  const context = await browserContext(browser, [editor.base], { viewport: { width: 1512, height: 1250 } });
  const first = 'campus-rain-check-v1';
  const second = 'campus-lab-check-v1';
  const documentOnDisk = async () => JSON.parse(await readFile(editor.layout, 'utf8'));
  const before = await documentOnDisk();
  let page;
  try {
    page = await context.newPage();
    monitor(page);
    const frame = page.frameLocator('#game');
    const canvas = frame.locator('#canvas');
    const screen = page.locator('#screen');
    const layer = key => page.locator(`[data-layer-path="${key}"]`);
    const selectLayer = async key => {
      await layer(key).click();
      await eventually(() => layer(key).getAttribute('aria-pressed'), value => value === 'true', `Layer ${key} was not selected.`);
    };
    const editMode = async () => {
      const control = page.locator('#edit');
      if (await control.getAttribute('aria-pressed') !== 'true') await control.click();
      await eventually(() => control.getAttribute('aria-pressed'), value => value === 'true', 'Editor has no active edit mode.');
    };
    const playMode = async id => {
      await page.locator('#play').click();
      await waitPage(`runner/${id}`);
      await eventually(() => page.locator('#edit').getAttribute('aria-pressed'), value => value === 'false', 'Play mode did not enter the selected runner.');
    };
    const fillField = async (id, value) => {
      const field = page.locator(`#${id}`);
      await field.fill(String(value));
      await field.press('Tab');
    };
    const confirm = async selector => {
      await page.locator(selector).click();
      const dialog = page.locator('dialog#confirm');
      await dialog.waitFor({ state: 'visible' });
      await dialog.locator('button[value=apply]').click();
    };
    const waitPage = async id => {
      await eventually(() => page.locator('#current').getAttribute('data-page-id'), value => value === id, `Game did not display ${id}.`);
    };
    const load = async () => {
      await page.goto(editor.base, { waitUntil: 'domcontentloaded' });
      await frame.locator('#status').waitFor({ state: 'detached', timeout: 65000 });
      await eventually(() => page.locator('[data-level-id]').count(), count => count === 59, '59 levels did not register.');
      assert.equal(await page.locator('[data-level-id="campus-canteen-check-v1"]').count(), 0);
    };
    const selectLevel = async id => {
      const control = page.locator(`[data-level-id="${id}"]`);
      await control.click();
      await waitPage(`runner/${id}`);
      assert.equal(await control.getAttribute('aria-current'), 'true');
    };
    await load();
    const preview = await canvas.boundingBox();
    assert.ok(Math.abs(preview.width / preview.height - 9 / 16) < 0.012, 'Editor uses a portrait game canvas.');
    await page.locator('#island').selectOption('campus');
    await page.locator('#search').fill(first);
    assert.equal(await page.locator('[data-level-id]').count(), 1);
    await selectLevel(first);
    await editMode();
    await layer('Design/Header').waitFor({ state: 'visible' });
    await screen.selectOption('intro');
    const pageId = `intro/${first}`;
    const key = 'Card/Start';
    await waitPage(pageId);
    await editMode();
    const inspector = await page.locator('#inspector').boundingBox();
    const canvasBox = await canvas.boundingBox();
    assert.ok(inspector && inspector.x >= canvasBox.x + canvasBox.width - 1, 'The inspector is beside the game canvas on desktop.');
    await page.screenshot({ path: path.join(output, 'editor-intro.png') });
    const mouse = await canvasMouse(page, canvas);
    await mouse.drag([370, 640], [414, 618]);
    await eventually(() => layer(key).getAttribute('aria-pressed'), value => value === 'true', 'Pointer drag did not select the actual start button.');
    await fillField('font-size', 34);
    await page.locator('#font-family').selectOption('display');
    const art = 'Card/Art';
    await selectLayer(art);
    const artWidth = Number(await page.locator('#width').inputValue());
    assert.ok(artWidth >= 300, 'Image element exposes its visible width.');
    await fillField('width', artWidth + 12);
    await selectLayer(key);
    await page.screenshot({ path: path.join(output, 'editor-dragged.png') });
    await page.locator('#save-draft').click();
    const saved = await eventually(() => layoutDocument(editor), value => value.document.pages[pageId]?.[key]?.offset, 'Dragged button did not reach the draft.');
    const moved = saved.document;
    const original = before.pages[pageId]?.[key]?.offset ?? { x: 0, y: 0 };
    assert.ok(Math.abs(moved.pages[pageId][key].offset.x - original.x - 44) <= 2, 'Saved horizontal position matches drag.');
    assert.ok(Math.abs(moved.pages[pageId][key].offset.y - original.y + 22) <= 2, 'Saved vertical position matches drag.');
    assert.equal(moved.pages[pageId][key].font_size, 34);
    assert.equal(moved.pages[pageId][key].font_family, 'display');
    assert.equal(moved.pages[pageId][art]?.size?.width, artWidth + 12, 'A non-text sprite can also be resized.');
    assert.deepEqual(Object.fromEntries(Object.entries(moved.pages).filter(([id]) => id !== pageId)),
      Object.fromEntries(Object.entries(before.pages).filter(([id]) => id !== pageId)));
    assert.deepEqual(await documentOnDisk(), before, 'Layout draft cannot change the actual game before approval.');
    const unauthenticatedSave = await page.request.post(new URL('api/layout', editor.base).href, {
      data: { pageId, baseline: moved.pages[pageId], draft: {} },
    });
    assert.equal(unauthenticatedSave.status(), 403);
    const staged = await stageAgentLayout(editor, pageId, baseline => ({
      ...baseline,
      [key]: { ...baseline[key], text: '审阅版开始' },
    }));
    assert.deepEqual(await documentOnDisk(), before, 'Agent draft also leaves the actual game untouched.');

    const topDocument = await page.evaluate(() => {
      window.__reviewTestDocument = crypto.randomUUID();
      return window.__reviewTestDocument;
    });
    const frameDocument = await canvas.evaluate(node => {
      node.ownerDocument.defaultView.__reviewTestFrame = crypto.randomUUID();
      return node.ownerDocument.defaultView.__reviewTestFrame;
    });
    await playMode(first);
    assert.equal(page.url(), editor.base);
    assert.equal(await page.evaluate(() => window.__reviewTestDocument), topDocument);
    assert.equal(await canvas.evaluate(node => node.ownerDocument.defaultView.__reviewTestFrame), frameDocument,
      'Layout-only review refreshes the running game without rebuilding or replacing the game iframe.');
    assert.deepEqual(await documentOnDisk(), before);
    const playable = await canvasMouse(page, canvas);
    await delay(1750);
    for (const [x, y, wait] of rainSteps) {
      await playable.click(x, y);
      if (wait) await delay(wait);
    }
    await waitPage(`settlement/${first}/success`);
    assert.ok(!(await page.evaluate(progress)).includes(`[${first}]`), 'Reviewing a level does not earn progress in the normal game.');
    await screen.selectOption('intro');
    await waitPage(pageId);
    await editMode();
    await selectLayer(key);
    assert.equal(await page.locator('#text').inputValue(), '审阅版开始');
    assert.equal(Number(await page.locator('#font-size').inputValue()), 34);
    assert.equal(await page.evaluate(() => window.__reviewTestDocument), topDocument);
    await page.screenshot({ path: path.join(output, 'editor-reloaded.png') });
    await page.locator('#apply-layout').click();
    const layoutDialog = page.locator('dialog#confirm');
    await layoutDialog.waitFor({ state: 'visible' });
    assert.deepEqual(await documentOnDisk(), before);
    await layoutDialog.locator('button[value=cancel]').click();
    assert.deepEqual(await documentOnDisk(), before, 'Cancelling confirmation leaves the original layout unchanged.');
    await confirm('#apply-layout');
    await eventually(documentOnDisk, value => value.pages[pageId]?.[key]?.text === '审阅版开始', 'Confirmed draft did not write game layout.');
    assert.deepEqual(await documentOnDisk(), staged.document);
    await page.locator('#search').fill('');
    await selectLevel(second);
    assert.ok((await page.locator('#current').textContent()).includes('实验室'));
    assert.equal(await screen.inputValue(), 'runner');
    await playMode(second);
    await page.screenshot({ path: path.join(output, 'editor-second-level.png') });
    report.checks.push('网页加载 59 关，右侧属性面板拖动按钮、调整字体字号和图片大小。手工和 Agent 草稿可在同一标签页试玩，确认前正式文件不变，确认后准确写回');

    if (godot) {
      await runReview(editor, 'init');
      const asset = 'assets/restored_ui/level-introductions.json';
      const realCopy = path.join(editor.gameRoot, asset);
      const stagedCopy = path.join(editor.gameRoot, '.layout-editor-review/project', asset);
      const official = await readFile(realCopy, 'utf8');
      const candidate = JSON.parse(await readFile(stagedCopy, 'utf8'));
      candidate[second] = { ...candidate[second], startLabel: '源文件审阅样例' };
      await writeFile(stagedCopy, JSON.stringify(candidate, null, 2) + '\n');
      await screen.selectOption('intro');
      await waitPage(`intro/${second}`);
      const frameBefore = await page.locator('#game').getAttribute('src');
      await runReview(editor, 'build');
      const revision = await fetch(new URL('api/review', editor.base)).then(response => response.json());
      assert.ok(revision.status.buildRevision, 'The sandbox generated a reviewed source version.');
      await page.locator('#play').click();
      await eventually(() => page.locator('#game').getAttribute('src'), src => src && src !== frameBefore, 'Editor did not detect the new exported review build.', 65000);
      await frame.locator('#status').waitFor({ state: 'detached', timeout: 65000 });
      await waitPage(`runner/${second}`);
      await screen.selectOption('intro');
      await waitPage(`intro/${second}`);
      await editMode();
      await selectLayer(key);
      assert.equal(await page.locator('#text').inputValue(), '源文件审阅样例');
      assert.equal(page.url(), editor.base);
      assert.equal(await page.evaluate(() => window.__reviewTestDocument), topDocument);
      assert.equal(await readFile(realCopy, 'utf8'), official, 'Building the source review cannot write into the actual game.');
      await page.screenshot({ path: path.join(output, 'editor-source-preview.png') });
      await confirm('#apply-source');
      await eventually(() => readFile(realCopy, 'utf8'), contents => JSON.parse(contents)[second]?.startLabel === '源文件审阅样例', 'Confirmed review build did not write source file.');
      const finalVersion = await fetch(new URL('api/review', editor.base)).then(response => response.json());
      assert.equal(finalVersion.status.buildRevision, revision.status.buildRevision, 'The approved game keeps serving the reviewed build.');
      assert.equal(await page.locator('#text').inputValue(), '源文件审阅样例');
      report.checks.push('真实 Godot 源文件从独立草稿构建 Web，预览更新后直返当前关卡，正式工程仅在确认写入后更新');
    }
  } catch (error) {
    await page?.screenshot({ path: path.join(output, 'editor-failure.png') });
    throw error;
  } finally {
    await context.close();
  }
}

let browser;
let editor;
try {
  await new Promise((resolve, reject) => {
    server.once('error', reject);
    server.listen(0, '127.0.0.1', resolve);
  });
  const gameUrl = `http://127.0.0.1:${server.address().port}/`;
  const files = ['index.html', 'index.js'];
  if (await stat(path.join(exported, 'index.wasm')).catch(() => null)) {
    files.push('index.wasm', 'index.pck');
  }
  report.sha256 = Object.fromEntries(await Promise.all(files.map(async file => [
    file, createHash('sha256').update(await readFile(path.join(exported, file))).digest('hex'),
  ])));
  browser = await chromium.launch({
    executablePath: process.env.BROWSER_EXECUTABLE,
    headless: true,
    args: ['--mute-audio', '--no-proxy-server', '--use-gl=angle', '--use-angle=swiftshader', '--enable-unsafe-swiftshader'],
  });
  if (mode === '--editor') {
    editor = await startTestEditor();
    await verifyGame(browser, new URL('play/', editor.base).href);
    await verifyEditor(browser, editor);
  } else {
    await verifyGame(browser, gameUrl);
  }
  assert.deepEqual(report.errors, []);
  report.status = 'passed';
} catch (error) {
  report.status = 'failed';
  report.failure = error.stack;
  process.exitCode = 1;
} finally {
  try {
    await browser?.close();
    report.browserClosed = true;
  } finally {
    await editor?.stop();
    server.closeAllConnections();
    await new Promise(resolve => server.close(resolve));
    await writeFile(path.join(output, 'layout-editor-web.json'), JSON.stringify(report, null, 2) + '\n');
  }
}
console.log(JSON.stringify(report, null, 2));
