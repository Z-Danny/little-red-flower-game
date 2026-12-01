#!/bin/bash

set -eu
set -o pipefail

cd -- "$(dirname -- "${BASH_SOURCE[0]}")"
project_root=$(pwd -P)
server_path="$project_root/godot-prototype/tools/layout-editor/server.mjs"
preview_path="$project_root/godot-prototype/.layout-editor-web/index.html"
port=${GO_OUT_EDITOR_PORT:-8787}

if [[ ! "$port" =~ ^[0-9]{1,5}$ ]]; then
  printf 'GO_OUT_EDITOR_PORT 请输入 1 到 65535 之间的端口。\n' >&2
  exit 1
fi
port=$((10#$port))
if (( port < 1 || port > 65535 )); then
  printf 'GO_OUT_EDITOR_PORT 请输入 1 到 65535 之间的端口。\n' >&2
  exit 1
fi

node_bin=
for candidate in "$(type -P node || true)" /opt/homebrew/bin/node /usr/local/bin/node \
  "$HOME/.nvm/versions/node/v24.11.1/bin/node" \
  "$HOME"/.nvm/versions/node/*/bin/node; do
  if [[ -x "$candidate" ]] && "$candidate" -e '
    const [major, minor] = process.versions.node.split(".").map(Number);
    process.exit(major > 22 || (major === 22 && minor >= 13) ? 0 : 1);
  '; then
    node_bin=$candidate
    break
  fi
done

if [[ -z "$node_bin" ]]; then
  printf '找不到 Node.js。请安装 Node.js 22.13 或更新版本后重试。\n' >&2
  exit 1
fi
export PATH="$(dirname -- "$node_bin"):$PATH"
export GO_OUT_EDITOR_PORT=$port

url="http://127.0.0.1:$port"
is_editor_running() {
  /usr/bin/curl --noproxy '*' -fsS --connect-timeout 1 --max-time 2 "$url/health" 2>/dev/null |
    "$node_bin" -e '
      try {
        const health = JSON.parse(require("node:fs").readFileSync(0, "utf8"));
        process.exit(health.ok === true &&
          health.editor === "go-out-layout-editor" &&
          health.projectRoot === process.argv[1] ? 0 : 1);
      } catch {
        process.exit(1);
      }
    ' "$project_root"
}

open_editor() {
  if ! /usr/bin/open "$url/"; then
    printf '在浏览器中打开 %s/\n' "$url"
  fi
}

if is_editor_running; then
  printf '关卡编辑器已在运行。关闭原来的终端窗口即可停止服务。\n'
  open_editor
  exit 0
fi

if [[ ! -f "$server_path" || ! -f "$preview_path" ]]; then
  printf '项目中的编辑器服务或预览文件缺失。请检查工程是否完整。\n' >&2
  exit 1
fi

server_pid=
stop_server() {
  if [[ -n "$server_pid" ]]; then
    kill "$server_pid" 2>/dev/null || true
    wait "$server_pid" 2>/dev/null || true
  fi
}
trap stop_server EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

"$node_bin" "$server_path" &
server_pid=$!

deadline=$((SECONDS + 30))
while (( SECONDS < deadline )); do
  if is_editor_running; then
    printf '关卡编辑器 %s/\n关闭此终端窗口即可停止服务。\n' "$url"
    open_editor
    exit_status=0
    wait "$server_pid" || exit_status=$?
    server_pid=
    exit "$exit_status"
  fi
  if ! kill -0 "$server_pid" 2>/dev/null; then
    server_pid=
    printf '编辑器服务启动失败，请查看上方错误。\n' >&2
    exit 1
  fi
  sleep 0.25
done

printf '编辑器启动超时，请查看上方错误。\n' >&2
exit 1
