const $ = id => document.getElementById(id);
const previewOnly = document.body.hasAttribute("data-preview-only");
const game = $("game");
const search = $("search");
const list = $("levels");
const island = $("island");
const screen = $("screen");
const current = $("current");
const edit = $("edit");
const play = $("play");
const layers = $("layer-list");
const layerSearch = $("layer-search");
const dialog = $("confirm");
const popupImageViewer = $("popup-image-viewer");

const publicPages = {
  home: "首页", archipelago: "群岛总览", map: "岛内地图",
  settings: "设置", progress: "守护档案", settlement: "结算",
};
const phaseLabels = {
  runner: "关内", intro: "开场", success: "成功结算", failure: "失败结算", map: "岛内地图",
};

let levels = [];
let mountedLevels = [];
let confirmedLevels = new Set();
let catalogRequest;
let levelId = "";
let pageId = "";
let phase = "runner";
let editing = false;
let inspector = { layers: [], selected: null, dirty: false };
let commands;
let navigation;
let initialSelection;
let afterStage;
let mountedBuild;
let review = { draftPages: [], sourceChanges: [] };
let token;
let waitingForReview = false;
let confirmation;
let busy = false;
let layerSignature = "";
let loadingNotice;
let popupEntries;
let popupRequest;

function report(message, error = false) {
  $("state").textContent = message;
  $("state").classList.toggle("error", error);
}

function reviewMessage(message, error = false) {
  $("review-message").textContent = message;
  $("review-message").classList.toggle("error", error);
}

async function api(url, payload) {
  let options = { cache: "no-store" };
  if (payload) {
    token ||= (await api("/api/review/session")).token;
    options = { ...options, method: "POST",
      headers: { "Content-Type": "application/json", "X-Layout-Token": token }, body: JSON.stringify(payload) };
  }
  const response = await fetch(url, options);
  const result = await response.json();
  if (!response.ok || !result.ok) throw new Error(result.message || "本地工作台请求失败。");
  return result;
}

async function readReview() {
  if (waitingForReview) return waitingForReview;
  waitingForReview = api("/api/review").then(result => {
    acceptReview(result.status);
    return review;
  }).finally(() => { waitingForReview = false; });
  return waitingForReview;
}

function acceptReview(status) {
  if (!status) return;
  review = status;
  renderReview();
  const build = review.buildRevision || null;
  if (!catalogRequest || catalogRequest.build !== build) {
    catalogRequest = { build, loaded: false };
    loadCatalog(catalogRequest);
  }
}

function previewUrl(build) {
  return build ? `/preview/${encodeURIComponent(build)}/` : "/preview/";
}

async function loadCatalog(request) {
  try {
    const response = await fetch(`${previewUrl(request.build)}index.levels.json`, { cache: "no-store" });
    if (response.status === 204 || response.status === 404) return; // Old exports register through the game.
    if (!response.ok) throw new Error("无法读取关卡列表。");
    const catalog = await response.json();
    if (!Array.isArray(catalog)) throw new Error("无法读取关卡列表。");
    if (catalogRequest !== request) return;
    request.loaded = true;
    setLevels(catalog);
  } catch {
    if (catalogRequest === request) catalogRequest = null; // Retry on the next review poll.
  }
}

function group(level) {
  return level.island_title || level.island_id || "其他关卡";
}

function setLevels(catalog) {
  levels = catalog;
  const groups = new Map(levels.map(level => [level.island_id, group(level)]));
  const filter = island.value;
  island.replaceChildren(new Option("所有岛屿", ""), ...Array.from(groups, ([id, label]) => new Option(label, id)));
  if (groups.has(filter)) island.value = filter;
  search.disabled = false;
  island.disabled = false;
  renderLevels();
}

function renderLevels() {
  const query = search.value.trim().toLocaleLowerCase();
  const matches = levels.filter(level => (!island.value || level.island_id === island.value) &&
    `${level.title} ${level.id} ${level.number} ${group(level)}`.toLocaleLowerCase().includes(query));
  $("level-count").textContent = matches.length === levels.length
    ? `${levels.length} 关` : `${matches.length} / ${levels.length} 关`;
  list.replaceChildren();
  let lastIsland;
  for (const level of matches) {
    if (level.island_id !== lastIsland) {
      const heading = document.createElement("h2");
      heading.textContent = group(level);
      list.append(heading);
      lastIsland = level.island_id;
    }
    const button = document.createElement("button");
    button.type = "button";
    button.dataset.levelId = level.id;
    if (level.id === levelId) button.setAttribute("aria-current", "true");
    const number = document.createElement("span");
    number.className = "level-number";
    number.textContent = level.number;
    const label = document.createElement("span");
    label.className = "level-title";
    label.textContent = level.title;
    const tag = document.createElement("span");
    tag.className = "level-tag";
    tag.textContent = `${level.art_style || "画风待标注"} · ${level.gameplay_genre || "玩法待标注"}`;
    if (level.art_style === "混合风") tag.title = "写实场景搭配绘本角色";
    const tags = document.createElement("span");
    tags.className = "level-tags";
    tags.append(tag);
    if (confirmedLevels.has(level.id)) {
      const confirmed = document.createElement("span");
      confirmed.className = "level-confirmed";
      confirmed.textContent = "已确认";
      tags.append(confirmed);
    }
    button.append(number, label, tags);
    button.addEventListener("click", () => choose(level.id, "runner", editing));
    list.append(button);
  }
  if (!matches.length && levels.length) list.append(empty("未找到关卡"));
}

function empty(text) {
  const message = document.createElement("p");
  message.className = "empty";
  message.textContent = text;
  return message;
}

function stagedPages() {
  return (review.draftPages || []).map(entry => typeof entry === "string" ? entry : entry.pageId).filter(Boolean);
}

function pagesInScope() {
  return stagedPages().filter(id => id === pageId || (levelId && id.split("/")[1] === levelId));
}

function renderReview() {
  $("current-confirmed").hidden = !confirmedLevels.has(levelId);
  const preview = review.preview || {};
  const sources = preview.sources || [];
  const conflicts = preview.conflicts || [];
  const latestBuild = review.buildRevision || null;
  $("draft-count").textContent = String(sources.length);
  const parts = [];
  const names = sources.map(item => `${item.name}${item.uncommitted ? "（未提交）" : ""}`);
  parts.push(names.length
    ? `正在展示 ${preview.releaseBranch || "wechat-release"} + ${names.length} 个对话：${names.join("、")}。`
    : `正在展示 ${preview.releaseBranch || "wechat-release"}，暂无对话改动。`);
  for (const item of conflicts) {
    parts.push(`${item.name} 与其他对话改到同一处（${(item.conflictFiles || []).join("、")}），暂未拼入。`);
  }
  if (preview.error) parts.push(`上次合成失败：${preview.error}`);
  if (preview.building) parts.push("正在合成新预览，约半分钟。");
  else if (latestBuild && latestBuild !== mountedBuild && mountedBuild !== undefined) parts.push("新预览已就绪，点「试玩本关」载入。");
  $("review-summary").textContent = parts.join(" ");
  $("apply-layout").hidden = true;
  $("apply-source").hidden = true;
}

setInterval(() => {
  if (!previewOnly && document.visibilityState === "visible") readReview().catch(() => {});
}, 5000);

function command(name, data = {}) {
  commands?.inspect?.(name, JSON.stringify(data));
}

function stageThen(action) {
  if (!inspector.dirty) {
    action();
    return;
  }
  afterStage = action;
  command("stage");
}

function choose(id, target, editMode) {
  stageThen(async () => {
    const intent = { id, target, editMode };
    try {
      await readReview();
      if ((review.buildRevision || null) !== mountedBuild) {
        loadPreview(review.buildRevision || null, intent);
      } else if (!commands) {
        initialSelection = intent;
      } else {
        sendNavigation(intent);
      }
    } catch (error) {
      reviewMessage(error.message, true);
    }
  });
}

function sendNavigation(intent) {
  if (!commands) return;
  navigation = intent;
  commands.open(intent.id, intent.target);
  if (!intent.editMode) game.contentWindow.focus();
}

function loadPreview(build, intent) {
  commands = null;
  mountedBuild = build;
  initialSelection = intent;
  navigation = null;
  updateMode(false);
  report("正在载入游戏预览");
  game.src = previewUrl(build);
  clearTimeout(loadingNotice);
  loadingNotice = setTimeout(() => report("预览正在读取素材，请稍等"), 12000);
  renderReview();
  updateButtons();
}

function updateMode(value) {
  editing = value;
  edit.setAttribute("aria-pressed", String(value));
  $("edit-controls").hidden = !editing;
  $("edit-hint").textContent = "工作台只用来试玩。要改画面，在 Paseo 新开对话说明即可。";
  $("save-draft").hidden = true;
  updateButtons();
}

function updateButtons() {
  edit.disabled = true; // 工作台只用来试玩，改动在各对话的 worktree 里做。
  play.disabled = !commands || !levelId;
  screen.disabled = !commands || !levelId;
  $("save-draft").disabled = !editing || !inspector.dirty || !commands;
}

function renderLayers(force = false) {
  const query = layerSearch.value.trim().toLocaleLowerCase();
  const layerData = inspector.layers || [];
  const signature = JSON.stringify(layerData);
  if (force || signature !== layerSignature) {
    const scroll = layers.scrollTop;
    layers.replaceChildren();
    for (const layer of layerData) {
      if (!`${layer.label} ${layer.path} ${layer.type}`.toLocaleLowerCase().includes(query)) continue;
      const button = document.createElement("button");
      button.type = "button";
      button.dataset.layerPath = layer.path;
      button.title = layer.path;
      const label = document.createElement("span");
      label.textContent = layer.label;
      const kind = document.createElement("small");
      kind.textContent = layer.type;
      button.append(label, kind);
      button.addEventListener("click", () => command("select", { path: layer.path }));
      layers.append(button);
    }
    if (!layers.children.length) layers.append(empty(query ? "未找到元素" : "当前画面没有可选元素"));
    layers.scrollTop = scroll;
    layerSignature = signature;
  }
  for (const button of layers.querySelectorAll("button")) {
    button.setAttribute("aria-pressed", String(button.dataset.layerPath === inspector.selected?.path));
  }
}

function syncField(id, value, force) {
  const input = $(id);
  if (force || input !== document.activeElement) input.value = value ?? "";
}

function renderProperties(newSelection) {
  const selected = inspector.selected;
  const label = inspector.layers?.find(layer => layer.path === selected?.path)?.label;
  $("properties").disabled = !selected;
  $("element-name").textContent = label || "选择元素";
  $("element-path").textContent = selected?.path || "";
  $("width").disabled = !selected?.canEditSize;
  $("height").disabled = !selected?.canEditSize;
  $("hidden").disabled = !selected?.canHide;
  $("hidden").checked = !!selected?.hidden;
  $("text-field").hidden = selected?.text == null;
  $("font-fields").hidden = !selected?.canEditFont;
  $("font-size").placeholder = selected?.originalFontSize ? `原字号 ${selected.originalFontSize}` : "原字号";
  $("restore").disabled = !inspector.dirty;
  $("reset-node").disabled = !selected?.hasOverride;
  syncField("offset-x", selected?.offset?.x, newSelection);
  syncField("offset-y", selected?.offset?.y, newSelection);
  syncField("width", selected?.size?.width, newSelection);
  syncField("height", selected?.size?.height, newSelection);
  syncField("tint", selected?.tint, newSelection);
  syncField("text", selected?.text, newSelection);
  syncField("font-size", selected?.font_size || "", newSelection);
  syncField("font-family", selected?.font_family, newSelection);
}

function changeProperty(field, value) {
  if (inspector.selected) command("change", { path: inspector.selected.path, [field]: value });
}

for (const id of ["offset-x", "offset-y"]) {
  $(id).addEventListener("change", event => {
    if (!inspector.selected) return;
    if (!event.target.checkValidity() || !event.target.value) return renderProperties(true);
    const axis = id.endsWith("x") ? "x" : "y";
    changeProperty("offset", { ...inspector.selected.offset, [axis]: event.target.valueAsNumber });
  });
}
for (const id of ["width", "height"]) {
  $(id).addEventListener("change", event => {
    if (!inspector.selected) return;
    if (!event.target.value) return changeProperty("size", null);
    if (!event.target.checkValidity()) return renderProperties(true);
    changeProperty("size", { ...inspector.selected.size, [id]: event.target.valueAsNumber });
  });
}
$("tint").addEventListener("change", event => {
  const value = event.target.value.trim();
  if (!value || /^#[\da-f]{6}([\da-f]{2})?$/i.test(value)) changeProperty("tint", value);
  else { renderProperties(true); reviewMessage("色调格式应为 #RRGGBB 或 #RRGGBBAA。", true); }
});
$("hidden").addEventListener("change", event => changeProperty("hidden", event.target.checked));
$("text").addEventListener("input", event => changeProperty("text", event.target.value));
$("font-family").addEventListener("change", event => changeProperty("font_family", event.target.value));
$("font-size").addEventListener("change", event => {
  if (event.target.checkValidity()) changeProperty("font_size", event.target.valueAsNumber || 0);
  else renderProperties(true);
});

function confirmWrite(kind) {
  if (busy) return;
  const ids = pagesInScope();
  const isLayout = kind === "layout";
  const items = isLayout ? ids : review.sourceChanges.map(change => `${change.kind === "added" ? "新增 " : ""}${change.path}`);
  if (!items.length) return;
  $("confirm-title").textContent = isLayout ? "写入当前关卡布局" : "写入这批游戏源码";
  $("confirm-message").textContent = isLayout
    ? "确认试玩效果后，把下面的布局写入正式工程。"
    : "确认试玩效果后，把下面的文件写入正式工程。共享文件的改动也可能影响其他关卡。";
  $("confirm-items").replaceChildren(...items.map(name => {
    const item = document.createElement("li");
    item.textContent = name;
    return item;
  }));
  confirmation = isLayout
    ? { url: "/api/review/apply-layout", body: { pageIds: ids, revision: review.revision } }
    : { url: "/api/review/apply-source", body: { buildRevision: review.buildRevision } };
  dialog.returnValue = "cancel";
  dialog.showModal();
}

dialog.addEventListener("close", async () => {
  if (dialog.returnValue !== "apply" || !confirmation) return;
  busy = true;
  renderReview();
  try {
    const result = await api(confirmation.url, confirmation.body);
    acceptReview(result.status);
    reviewMessage("已写入正式工程。");
  } catch (error) {
    reviewMessage(error.message, true);
    await readReview().catch(() => {});
  } finally {
    busy = false;
    renderReview();
  }
});

search.addEventListener("input", renderLevels);
island.addEventListener("change", renderLevels);
layerSearch.addEventListener("input", () => renderLayers(true));
screen.addEventListener("change", () => choose(levelId, screen.value, editing));
$("global-screen").addEventListener("change", event => {
  if (event.target.value) choose("", event.target.value, editing);
  event.target.value = "";
});
edit.addEventListener("click", () => editing ? stageThen(() => commands.edit(false)) : commands.edit(true));
play.addEventListener("click", () => choose(levelId, "runner", false));
$("save-draft").addEventListener("click", () => command("stage"));
$("restore").addEventListener("click", () => command("restore"));
$("reset-node").addEventListener("click", () => command("reset", { path: inspector.selected?.path }));
$("apply-layout").addEventListener("click", () => stageThen(() => confirmWrite("layout")));
$("apply-source").addEventListener("click", () => stageThen(() => confirmWrite("source")));

window.GoOutEditorShell = {
  report,
  acceptReview,
  register(catalog, open, editMode, inspect) {
    clearTimeout(loadingNotice);
    mountedLevels = catalog;
    commands = { open, edit: previewOnly ? () => {} : editMode, inspect };
    if (!catalogRequest?.loaded) setLevels(mountedLevels);
    $("global-screen").disabled = false;
    report("预览已就绪");
    updateButtons();
    renderReview();
    const retained = mountedLevels.find(level => level.id === sessionStorage.getItem("red-flower-editor-level"));
    const requested = initialSelection;
    const available = requested && (requested.id
      ? mountedLevels.some(level => level.id === requested.id)
      : publicPages[requested.target]);
    const resume = available ? requested : { id: (retained || mountedLevels[0])?.id, target: "runner", editMode: false };
    initialSelection = null;
    if (resume.id || publicPages[resume.target]) queueMicrotask(() => sendNavigation(resume));
  },
  notifyEditing(value) {
    updateMode(value);
  },
  notifyInspector(next) {
    const newSelection = inspector.selected?.path !== next.selected?.path;
    inspector = next;
    renderLayers();
    renderProperties(newSelection);
    updateButtons();
    if (next.message) reviewMessage(next.message, next.dirty);
    if (afterStage && (!next.dirty || next.message)) {
      const action = afterStage;
      afterStage = null;
      if (!next.dirty) action();
    }
  },
  notifyPage(nextPage) {
    pageId = nextPage;
    current.dataset.pageId = nextPage;
    const [kind, id, outcome] = String(nextPage).split("/");
    const declared = mountedLevels.find(level => level.id === id);
    const mapped = mountedLevels.find(level => level.id === (navigation?.id || levelId));
    const level = declared || (kind === "map" && mapped?.island_id === id ? mapped : null);
    levelId = level?.id || "";
    phase = kind === "settlement" ? outcome : phaseLabels[kind] ? kind : "runner";
    current.textContent = level && kind !== "map" ? level.title : publicPages[kind] || "游戏画面";
    $("current-island").textContent = level ? `${group(level)} / ${phaseLabels[phase] || "关内"}` : "公共页面";
    screen.value = phaseLabels[phase] ? phase : "runner";
    if (levelId) sessionStorage.setItem("red-flower-editor-level", levelId);
    list.querySelector("[aria-current]")?.removeAttribute("aria-current");
    if (levelId) list.querySelector(`[data-level-id="${CSS.escape(levelId)}"]`)?.setAttribute("aria-current", "true");
    const requested = navigation;
    navigation = null;
    const reached = requested && (requested.id
      ? requested.id === levelId && requested.target === phase
      : requested.target === kind);
    if (reached && requested.editMode && commands) requestAnimationFrame(() => commands?.edit(true));
    updateButtons();
    renderReview();
  },
};

addEventListener("beforeunload", event => {
  if (!inspector.dirty) return;
  event.preventDefault();
  event.returnValue = "";
});

function renderPopupEntry(entry) {
  const item = document.createElement("article");
  item.className = "popup-entry";
  item.dataset.popupId = entry.id;
  const heading = document.createElement("header");
  const title = document.createElement("h3");
  title.textContent = entry.title;
  const position = document.createElement("p");
  position.className = "popup-location";
  position.textContent = entry.location;
  heading.append(title, position);
  item.append(heading);

  const info = document.createElement("div");
  info.className = "popup-info";
  const trigger = document.createElement("p");
  trigger.textContent = entry.trigger;
  const sources = document.createElement("dl");
  const label = document.createElement("dt");
  label.textContent = "样式源码（相对 Godot 工程）";
  sources.append(label);
  for (const source of entry.sources) {
    const row = document.createElement("dd");
    const code = document.createElement("code");
    code.textContent = source;
    row.append(code);
    sources.append(row);
  }
  info.append(trigger, sources);
  if (entry.preview) {
    const jump = document.createElement("button");
    jump.type = "button";
    jump.className = "button";
    jump.textContent = "定位到预览";
    jump.addEventListener("click", () => {
      location.hash = "";
      showPopupCatalog();
      choose(entry.preview.level || "", entry.preview.stage, false);
    });
    info.append(jump);
  }

  if (entry.screenshot) {
    const figure = document.createElement("figure");
    figure.className = "popup-shot";
    const caption = document.createElement("figcaption");
    caption.textContent = `参考截图 · 草稿 ${entry.screenshot.slice(0, 8)}`;
    const image = new Image();
    image.alt = `${entry.title}的工作台截图`;
    image.loading = "lazy";
    image.src = `/editor/popup-screenshots/${encodeURIComponent(entry.id)}.webp`;
    const enlarge = document.createElement("button");
    enlarge.type = "button";
    enlarge.setAttribute("aria-label", `放大查看${entry.title}截图`);
    enlarge.addEventListener("click", () => {
      $("popup-full-image").alt = image.alt;
      $("popup-full-image").src = image.src;
      popupImageViewer.showModal();
    });
    enlarge.append(image);
    figure.append(enlarge, caption);
    item.append(figure);
  } else {
    const note = document.createElement("p");
    note.className = "popup-note";
    note.textContent = "源码核对，暂无截图";
    item.append(note);
  }
  item.append(info);
  return item;
}

function renderPopupCatalog() {
  if (!popupEntries) return;
  const query = $("popup-search").value.trim().toLocaleLowerCase();
  const selected = $("popup-group").value;
  const matches = popupEntries.filter(entry =>
    (!selected || selected === entry.group) &&
    [entry.title, entry.location, entry.trigger, ...entry.sources].join(" ").toLocaleLowerCase().includes(query)
  );
  $("popup-count").textContent = matches.length === popupEntries.length
    ? `${matches.length} 项` : `${matches.length} / ${popupEntries.length} 项`;
  $("popup-status").textContent = matches.length ? "" : "未找到匹配的弹窗。";
  const sections = new Map();
  for (const entry of matches) {
    if (!sections.has(entry.group)) {
      const section = document.createElement("section");
      section.className = "popup-section";
      const heading = document.createElement("h2");
      heading.textContent = entry.group;
      const grid = document.createElement("div");
      grid.className = "popup-grid";
      section.append(heading, grid);
      sections.set(entry.group, section);
    }
    sections.get(entry.group).lastElementChild.append(renderPopupEntry(entry));
  }
  $("popup-list").replaceChildren(...sections.values());
}

function showPopupCatalog(focus = false) {
  const active = !previewOnly && location.hash === "#popups";
  $("workspace").hidden = active;
  $("popup-catalog").hidden = !active;
  $("state").hidden = active;
  if (active) {
    $("popup-nav").setAttribute("aria-current", "page");
    if (focus) $("popup-heading").focus();
    if (!popupEntries && !popupRequest) {
      $("popup-status").textContent = "正在载入弹窗目录。";
      popupRequest = fetch("/editor/popup-catalog.json", { cache: "no-store" }).then(async response => {
        if (!response.ok) throw new Error("弹窗目录加载失败。");
        popupEntries = await response.json();
        for (const group of new Set(popupEntries.map(entry => entry.group))) {
          $("popup-group").add(new Option(group, group));
        }
        renderPopupCatalog();
      }).catch(() => {
        popupEntries = null;
        $("popup-status").textContent = "弹窗目录加载失败，请刷新重试。";
      }).finally(() => { popupRequest = null; });
    }
  } else {
    popupImageViewer.close();
    $("popup-nav").removeAttribute("aria-current");
  }
}

popupImageViewer.addEventListener("click", event => {
  if (event.target === popupImageViewer) popupImageViewer.close();
});

$("popup-search").addEventListener("input", renderPopupCatalog);
$("popup-group").addEventListener("change", renderPopupCatalog);
addEventListener("hashchange", () => showPopupCatalog(true));
showPopupCatalog();
awaitInitialization();

async function loadLevelConfirmations() {
  const response = await fetch("/preview/index.level-confirmations.json", { cache: "no-store" });
  if (response.status === 404) return;
  if (!response.ok) throw new Error("无法读取关卡确认状态。");
  const ids = await response.json();
  if (!Array.isArray(ids) || ids.some(id => typeof id !== "string")) {
    throw new Error("无法读取关卡确认状态。");
  }
  confirmedLevels = new Set(ids);
  if (levels.length) renderLevels();
  renderReview();
}

async function awaitInitialization() {
  loadLevelConfirmations().catch(error => reviewMessage(error.message, true));
  try {
    await readReview();
    const requestedLevel = new URLSearchParams(location.search).get("level");
    loadPreview(review.buildRevision || null, requestedLevel
      ? { id: requestedLevel, target: "runner", editMode: false }
      : null);
    setInterval(() => {
      if (!document.hidden) readReview().catch(error => reviewMessage(error.message, true));
    }, 2500);
  } catch (error) {
    report(error.message, true);
  }
}
