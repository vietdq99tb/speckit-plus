#!/usr/bin/env bash
set -euo pipefail

ADDON_ONLY=false
WITH_GRAPHIFY=false
TARGET="antigravity"
CONFIG_ROOT=""
WORKSPACE_PATH="$(pwd)"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --addon-only) ADDON_ONLY=true; shift ;;
    --with-graphify) WITH_GRAPHIFY=true; shift ;;
    --target) [[ $# -ge 2 ]] || { echo "Missing value for --target" >&2; exit 1; }; TARGET="$2"; shift 2 ;;
    --config-root) [[ $# -ge 2 ]] || { echo "Missing value for --config-root" >&2; exit 1; }; CONFIG_ROOT="$2"; shift 2 ;;
    --workspace-path) [[ $# -ge 2 ]] || { echo "Missing value for --workspace-path" >&2; exit 1; }; WORKSPACE_PATH="$2"; shift 2 ;;
    *) echo "Unknown argument: $1" >&2; exit 1 ;;
  esac
done

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

case "${TARGET}" in
  antigravity|agy)
    BASE_DIR="${CONFIG_ROOT:-${HOME}/.gemini/config}"
    SKILLS_DIR="${BASE_DIR}/skills"
    ;;
  codex)
    BASE_DIR="${CONFIG_ROOT:-${HOME}/.codex}"
    if [[ -n "${CONFIG_ROOT}" ]]; then
      SKILLS_DIR="${CONFIG_ROOT}/skills"
    else
      SKILLS_DIR="${HOME}/.agents/skills"
    fi
    ;;
  claude)
    BASE_DIR="${CONFIG_ROOT:-${HOME}/.claude}"
    SKILLS_DIR="${BASE_DIR}/skills"
    ;;
  cursor)
    BASE_DIR="${CONFIG_ROOT:-${HOME}/.cursor}"
    SKILLS_DIR="${BASE_DIR}/skills"
    ;;
  workspace)
    BASE_DIR="${WORKSPACE_PATH}/.agents"
    SKILLS_DIR="${BASE_DIR}/skills"
    ;;
  *)
    echo "Unsupported --target '${TARGET}'. Choose: antigravity, agy, codex, claude, cursor, workspace." >&2
    exit 1
    ;;
esac

mkdir -p "${SKILLS_DIR}"

for skill_path in "${REPO_ROOT}/skills/"speckit-*; do
  skill_name="$(basename "${skill_path}")"
  if [[ "${ADDON_ONLY}" == "true" ]]; then
    case "${skill_name}" in
      speckit-discuss|speckit-council|speckit-team-implement|speckit-autoloop) ;;
      *) echo "[SKIP] Core skill preserved: ${skill_name}"; continue ;;
    esac
  fi
  rm -rf "${SKILLS_DIR:?}/${skill_name}"
  cp -R "${skill_path}" "${SKILLS_DIR}/${skill_name}"
  echo "[OK] Installed skill: ${skill_name} -> ${SKILLS_DIR}/${skill_name}"
done

if [[ "${TARGET}" == "antigravity" || "${TARGET}" == "agy" ]]; then
  BRIDGE_DIR="${BASE_DIR}/plugins/speckit-bridge"
  mkdir -p "${BRIDGE_DIR}/rules"
  cat > "${BRIDGE_DIR}/plugin.json" <<'EOF'
{
  "$schema": "https://antigravity.google/schemas/v1/plugin.json",
  "name": "speckit-bridge",
  "displayName": "SpecKit Plus Workflow Bridge",
  "version": "1.6.1",
  "description": "Automatic cross-session context bridge, per-feature discussion binding, optional code-graph artifact consumption, open-task convergence deduplication, and implementation/autoloop recommender for SpecKit Plus.",
  "author": {
    "name": "vietdq99tb",
    "url": "https://github.com/vietdq99tb"
  },
  "repository": "https://github.com/vietdq99tb/speckit-plus",
  "license": "MIT"
}
EOF
  cp "${REPO_ROOT}/rules/AGENTS.md" "${BRIDGE_DIR}/rules/AGENTS.md"
  echo "[OK] Installed Antigravity bridge plugin -> ${BRIDGE_DIR}"
elif [[ "${TARGET}" == "claude" ]]; then
  mkdir -p "${BASE_DIR}/rules"
  cp "${REPO_ROOT}/rules/AGENTS.md" "${BASE_DIR}/rules/speckit-bridge.md"
  echo "[OK] Installed Claude Code bridge rule -> ${BASE_DIR}/rules/speckit-bridge.md"
elif [[ "${TARGET}" == "cursor" ]]; then
  mkdir -p "${BASE_DIR}/rules"
  {
    printf '%s\n' "---" "description: SpecKit Plus Workflow Bridge Rules" "alwaysApply: true" "---" ""
    cat "${REPO_ROOT}/rules/AGENTS.md"
  } > "${BASE_DIR}/rules/speckit-bridge.mdc"
  echo "[OK] Installed Cursor bridge rule -> ${BASE_DIR}/rules/speckit-bridge.mdc"
else
  if [[ "${TARGET}" == "codex" ]]; then
    AGENTS_FILE="${BASE_DIR}/AGENTS.md"
  else
    AGENTS_FILE="${WORKSPACE_PATH}/AGENTS.md"
  fi
  mkdir -p "$(dirname "${AGENTS_FILE}")"
  PY_RT=""
  if command -v python3 >/dev/null 2>&1 && python3 -c 'import sys; sys.exit(0 if sys.version_info[0] >= 3 else 1)' >/dev/null 2>&1; then
    PY_RT="python3"
  elif command -v python >/dev/null 2>&1 && python -c 'import sys; sys.exit(0 if sys.version_info[0] >= 3 else 1)' >/dev/null 2>&1; then
    PY_RT="python"
  fi
  if [[ -n "${PY_RT}" ]]; then
    BRIDGE_SRC_PATH="${REPO_ROOT}/rules/AGENTS.md"
    AGENTS_TARGET_PATH="${AGENTS_FILE}"
    if command -v cygpath >/dev/null 2>&1 && "${PY_RT}" -c 'import sys; sys.exit(0 if sys.platform == "win32" else 1)' >/dev/null 2>&1; then
      BRIDGE_SRC_PATH="$(cygpath -w "${BRIDGE_SRC_PATH}")"
      AGENTS_TARGET_PATH="$(cygpath -w "${AGENTS_TARGET_PATH}")"
    fi
    "${PY_RT}" - "${BRIDGE_SRC_PATH}" "${AGENTS_TARGET_PATH}" <<'PY'
import pathlib, re, sys
bridge = pathlib.Path(sys.argv[1]).read_text(encoding="utf-8-sig").strip()
target = pathlib.Path(sys.argv[2])
start, end = "<!-- SPECKIT-PLUS-BRIDGE:START -->", "<!-- SPECKIT-PLUS-BRIDGE:END -->"
block = f"{start}\n{bridge}\n{end}\n"
if target.exists():
    existing = target.read_text(encoding="utf-8-sig")
    pat = re.compile(re.escape(start) + r".*?" + re.escape(end) + r"\r?\n?", re.S)
    if pat.search(existing):
        updated = pat.sub(lambda _: block, existing)
    elif not existing.strip():
        updated = block
    else:
        updated = existing.rstrip() + "\n\n" + block
else:
    updated = block
with target.open("w", encoding="utf-8", newline="\n") as fh:
    fh.write(updated)
PY
  elif command -v node >/dev/null 2>&1; then
    BRIDGE_SRC_PATH="${REPO_ROOT}/rules/AGENTS.md"
    AGENTS_TARGET_PATH="${AGENTS_FILE}"
    if command -v cygpath >/dev/null 2>&1 && node -e 'process.exit(process.platform === "win32" ? 0 : 1)' >/dev/null 2>&1; then
      BRIDGE_SRC_PATH="$(cygpath -w "${BRIDGE_SRC_PATH}")"
      AGENTS_TARGET_PATH="$(cygpath -w "${AGENTS_TARGET_PATH}")"
    fi
    node - "${BRIDGE_SRC_PATH}" "${AGENTS_TARGET_PATH}" <<'JS'
const fs = require("fs");
const bridge = fs.readFileSync(process.argv[2], "utf8").replace(/^\uFEFF/, "").trim();
const targetPath = process.argv[3];
const start = "<!-- SPECKIT-PLUS-BRIDGE:START -->";
const end = "<!-- SPECKIT-PLUS-BRIDGE:END -->";
const block = `${start}\n${bridge}\n${end}\n`;
let updated;
if (fs.existsSync(targetPath)) {
  const existing = fs.readFileSync(targetPath, "utf8").replace(/^\uFEFF/, "");
  const esc = (s) => s.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
  const pat = new RegExp(`${esc(start)}[\\s\\S]*?${esc(end)}\\r?\\n?`);
  if (pat.test(existing)) {
    updated = existing.replace(pat, () => block);
  } else if (existing.trim() === "") {
    updated = block;
  } else {
    updated = existing.replace(/\s+$/, "") + "\n\n" + block;
  }
} else {
  updated = block;
}
fs.writeFileSync(targetPath, updated, "utf8");
JS
  else
    echo "Error: python3, python (Python 3), or node is required to update ${AGENTS_FILE} for target '${TARGET}'." >&2
    exit 1
  fi
  echo "[OK] Installed bridge rules block -> ${AGENTS_FILE}"
fi

if [[ "${WITH_GRAPHIFY}" == "true" ]]; then
  GRAPH_ADDON_DIR="${REPO_ROOT}/addons/speckit-graph"
  if [[ ! -d "${GRAPH_ADDON_DIR}" ]]; then
    echo "Error: Optional Graphify addon directory not found: ${GRAPH_ADDON_DIR}" >&2
    exit 1
  fi
  if [[ "${TARGET}" == "antigravity" || "${TARGET}" == "agy" ]]; then
    GRAPH_PLUGIN_DIR="${BASE_DIR}/plugins/speckit-graph"
    mkdir -p "${BASE_DIR}/plugins"
    rm -rf "${GRAPH_PLUGIN_DIR:?}"
    cp -R "${GRAPH_ADDON_DIR}" "${GRAPH_PLUGIN_DIR}"
    echo "[OK] Installed Antigravity Graphify addon plugin -> ${GRAPH_PLUGIN_DIR}"
  else
    rm -rf "${SKILLS_DIR:?}/speckit-graph"
    cp -R "${GRAPH_ADDON_DIR}/skills/speckit-graph" "${SKILLS_DIR}/speckit-graph"
    echo "[OK] Installed optional Graphify skill: speckit-graph -> ${SKILLS_DIR}/speckit-graph"
  fi
fi

echo "SpecKit Plus v1.6.1 installation complete for target '${TARGET}'!"
