(() => {
  const token = __LOCAL_LAYOUT_TOKEN__;
  const callbacks = window.parent === window ? null : window.parent.GoOutEditorShell;
  if (!callbacks) return;

  function request(method, data) {
    const xhr = new XMLHttpRequest();
    try {
      // Godot's bridge calls are synchronous. This reads or writes one local JSON file.
      xhr.open(method, "/api/layout", false);
      if (data) {
        xhr.setRequestHeader("Content-Type", "application/json");
        xhr.setRequestHeader("X-Layout-Token", token);
      }
      xhr.send(data && JSON.stringify(data));
      return JSON.parse(xhr.responseText);
    } catch {
      return { ok: false, message: "无法连接本机关卡编辑器。" };
    }
  }

  window.GoOutLayoutEditor = {
    getDocument() {
      const result = request("GET");
      if (!result.ok) callbacks.report(result.message, true);
      return result.ok ? JSON.stringify(result.document) : "";
    },
    savePage(pageId, baselineJson, draftJson) {
      const result = request("POST", {
        pageId,
        baseline: JSON.parse(baselineJson),
        draft: JSON.parse(draftJson),
      });
      if (result.status) callbacks.acceptReview(result.status);
      callbacks.report(result.ok ? "草稿已保存" : result.message, !result.ok);
      return JSON.stringify(result);
    },
    register(levelsJson, openLevel, setEditing, inspectorCommand) {
      callbacks.register(JSON.parse(levelsJson), openLevel, setEditing, inspectorCommand);
    },
    notifyPage(pageId) {
      callbacks.notifyPage(pageId);
    },
    notifyEditing(editing) {
      callbacks.notifyEditing(editing);
    },
    notifyInspector(stateJson) {
      callbacks.notifyInspector(JSON.parse(stateJson));
    },
  };
})();
