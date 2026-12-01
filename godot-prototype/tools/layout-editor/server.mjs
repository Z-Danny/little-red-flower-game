import { randomUUID } from "node:crypto";
import { createReadStream, lstatSync, readFileSync } from "node:fs";
import { createServer } from "node:http";
import { basename, extname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { fail, getLayoutReview, isObject, resolveLayoutPages, saveLayoutPage } from "./review-layout.mjs";
import { applySourceReview, getSourceReview, reviewExportRoot } from "./review-source.mjs";

const projectRoot = fileURLToPath(new URL("../../../", import.meta.url)).replace(/[\\/]$/, "");
const gameRoot = join(projectRoot, "godot-prototype");
const shellRoot = join(gameRoot, "tools", "layout-editor");
const exportRoot = join(gameRoot, ".layout-editor-web");
const entryHtml = "index.html";
const port = Number(process.env.GO_OUT_EDITOR_PORT || 8787);
const host = "127.0.0.1";
const origin = `http://${host}:${port}`;
const readOnly = process.env.GO_OUT_EDITOR_READ_ONLY === "1";
const previewHost = process.env.GO_OUT_EDITOR_PREVIEW_HOST;
const token = readOnly ? null : randomUUID();
const mime = {
  ".html": "text/html; charset=utf-8",
  ".css": "text/css; charset=utf-8",
  ".json": "application/json; charset=utf-8",
  ".js": "text/javascript; charset=utf-8",
  ".png": "image/png",
  ".webp": "image/webp",
  ".wasm": "application/wasm",
  ".pck": "application/octet-stream",
};
const shellFiles = new Set(["index.html", "editor.css", "editor.js", "bridge.js", "popup-catalog.json"]);
const maxRequestBytes = 2 * 1024 * 1024;

function respond(res, status, contentType, body) {
  res.writeHead(status, { "Content-Type": contentType, "Cache-Control": "no-store" });
  res.end(body);
}

function json(res, status, body) {
  respond(res, status, "application/json; charset=utf-8", JSON.stringify(body));
}

function reviewResponse(layout = getLayoutReview(gameRoot)) {
  const { document, layoutRevision, ...status } = layout;
  return {
    ok: true,
    document,
    status: { revision: layoutRevision, layoutRevision, ...status, ...getSourceReview(gameRoot) },
  };
}

async function readBody(req) {
  const parts = [];
  let size = 0;
  for await (const part of req) {
    size += part.length;
    if (size > maxRequestBytes) fail(413, "本次布局改动超出保存上限。");
    parts.push(part);
  }
  try {
    const body = JSON.parse(Buffer.concat(parts).toString("utf8"));
    if (isObject(body)) return body;
  } catch {
    // Return a readable error for invalid JSON.
  }
  fail(400, "无法读取保存请求。");
}

function sendFile(res, path, optional = false) {
  let info;
  try {
    info = lstatSync(path);
  } catch (error) {
    if (optional && error.code === "ENOENT") {
      res.writeHead(204, { "Cache-Control": "no-store" }).end();
      return;
    }
    if (error.code === "ENOENT") fail(404, "文件不存在。");
    throw error;
  }
  if (!info.isFile()) fail(404, "文件不存在。");
  res.writeHead(200, {
    "Content-Type": mime[extname(path)] ?? "application/octet-stream",
    "Content-Length": info.size,
    "Cache-Control": extname(path) === ".html" ? "no-store" : "no-cache",
  });
  const stream = createReadStream(path);
  stream.on("error", () => res.destroy());
  res.on("close", () => stream.destroy());
  stream.pipe(res);
}

function serveGodot(res, name, editing, folder = exportRoot) {
  if (!/^index(?:\.[\w-]+)+$/.test(name) || name !== basename(name)) {
    fail(404, "文件不存在。");
  }
  if (editing && name === entryHtml) {
    let html;
    try {
      const path = join(folder, entryHtml);
      if (!lstatSync(path).isFile()) fail(404, "文件不存在。");
      html = readFileSync(path, "utf8");
    } catch (error) {
      if (error.code === "ENOENT") fail(503, "缺少网页预览。请按工程说明重新导出。");
      throw error;
    }
    const bridge = '<script src="/editor/bridge.js"></script>';
    if (!html.includes("</head>")) fail(500, "无法识别 Godot 网页导出。");
    respond(res, 200, mime[".html"], html.replace("</head>", `${bridge}\n</head>`));
    return;
  }
  sendFile(res, join(folder, name), editing && name === "index.levels.json");
}

const server = createServer(async (req, res) => {
  res.setHeader("X-Content-Type-Options", "nosniff");
  res.setHeader("Referrer-Policy", "same-origin");
  res.setHeader("X-Frame-Options", "SAMEORIGIN");
  try {
    const localHost = req.headers.host === `${host}:${port}`;
    if (!localHost && !(readOnly && previewHost && req.headers.host === previewHost)) {
      fail(403, "请使用工作台提供的地址。");
    }
    const url = new URL(req.url, origin);
    if (url.origin !== origin) fail(403, "地址无效。");
    const path = url.pathname;
    if (readOnly && req.method !== "GET") fail(405, "手机入口仅供试玩。");
    if (req.method === "POST") {
      if (req.headers.origin !== origin || req.headers["x-layout-token"] !== token ||
          req.headers["content-type"] !== "application/json") fail(403, "保存请求未授权。");
      const body = await readBody(req);
      let layout;
      if (path === "/api/layout") {
        layout = saveLayoutPage(gameRoot, body);
      } else if (path === "/api/review/apply-layout" || path === "/api/review/discard-layout") {
        layout = resolveLayoutPages(gameRoot, body, path.endsWith("/apply-layout"));
      } else if (path === "/api/review/apply-source") {
        layout = getLayoutReview(gameRoot);
        applySourceReview(gameRoot, body.buildRevision);
      } else {
        fail(404, "页面不存在。");
      }
      json(res, 200, reviewResponse(layout));
      return;
    }
    if (req.method !== "GET") fail(405, "请求方法不支持。");
    if (path === "/health") {
      json(res, 200, readOnly
        ? { ok: true, editor: "go-out-layout-editor", readOnly }
        : { ok: true, editor: "go-out-layout-editor", projectRoot });
    } else if (path === "/favicon.ico") {
      res.writeHead(204).end();
    } else if (path === "/api/layout") {
      const { document, status } = reviewResponse();
      json(res, 200, { ok: true, document, ...(readOnly ? {} : { status }) });
    } else if (path === "/api/review") {
      const status = readOnly ? { buildRevision: getSourceReview(gameRoot).buildRevision } : reviewResponse().status;
      json(res, 200, { ok: true, status });
    } else if (path === "/api/review/session") {
      if (readOnly) fail(404, "页面不存在。");
      json(res, 200, { ok: true, token });
    } else if (path === "/editor/bridge.js") {
      const bridge = readFileSync(join(shellRoot, "bridge.js"), "utf8");
      respond(res, 200, mime[".js"], bridge.replace("__LOCAL_LAYOUT_TOKEN__", JSON.stringify(token)));
    } else if (readOnly && path === "/") {
      const html = readFileSync(join(shellRoot, "index.html"), "utf8");
      respond(res, 200, mime[".html"], html.replace("<body>", '<body data-preview-only>'));
    } else if (path === "/" || (path.startsWith("/editor/") && shellFiles.has(path.slice(8)))) {
      sendFile(res, join(shellRoot, path === "/" ? "index.html" : path.slice(8)));
    } else if (/^\/editor\/popup-screenshots\/[a-z0-9-]+\.webp$/.test(path)) {
      sendFile(res, join(shellRoot, "popup-screenshots", basename(path)));
    } else if (path.startsWith("/preview/") || path.startsWith("/play/")) {
      const editing = path.startsWith("/preview/");
      const suffix = path.slice(editing ? 9 : 6);
      const separator = suffix.indexOf("/");
      if (editing && separator >= 0) {
        const folder = reviewExportRoot(gameRoot, suffix.slice(0, separator));
        serveGodot(res, suffix.slice(separator + 1) || entryHtml, true, folder);
      } else {
        serveGodot(res, suffix || entryHtml, editing);
      }
    } else {
      fail(404, "页面不存在。");
    }
  } catch (error) {
    if (!error.status) console.error(error);
    json(res, error.status ?? 500, {
      ok: false,
      conflict: error.status === 409,
      message: error.status ? error.message : "无法读取或写入工程文件。",
    });
  }
});

server.on("error", error => {
  console.error(`关卡编辑器启动失败：${error.message}`);
  process.exitCode = 1;
});
for (const signal of ["SIGINT", "SIGTERM", "SIGHUP"]) {
  process.once(signal, () => {
    server.close();
    server.closeAllConnections();
  });
}
server.listen(port, host, () => console.log(`关卡编辑器  ${origin}/`));
