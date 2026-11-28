#!/usr/bin/env bash
set -euo pipefail

ADDON_ONLY=false
TARGET="antigravity"
CONFIG_ROOT=""
WORKSPACE_PATH="$(pwd)"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --addon-only) ADDON_ONLY=true; shift ;;
    --target) TARGET="$2"; shift 2 ;;
    --config-root) CONFIG_ROOT="$2"; shift 2 ;;
    --workspace-path) WORKSPACE_PATH="$2"; shift 2 ;;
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
    SKILLS_DIR="${HOME}/.agents/skills"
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
    echo "Unsupported --target '${TARGET}'. Choose: antigravity, codex, claude, cursor, workspace." >&2
    exit 1
    ;;
esac

mkdir -p "${SKILLS_DIR}"

for skill_path in "${REPO_ROOT}/skills/"speckit-*; do
  skill_name="$(basename "${skill_path}")"
  if [[ "${ADDON_ONLY}" == "true" ]]; then
    case "${skill_name}" in
      speckit-discuss|speckit-council|speckit-team-implement) ;;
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
  "version": "1.2.0",
  "description": "Automatic cross-session context bridge, per-feature discussion binding, and dual implementation recommender for SpecKit Plus.",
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
  python3 - "${REPO_ROOT}/rules/AGENTS.md" "${AGENTS_FILE}" <<'PY'
import pathlib, re, sys
bridge = pathlib.Path(sys.argv[1]).read_text(encoding="utf-8").strip()
target = pathlib.Path(sys.argv[2])
start, end = "<!-- SPECKIT-PLUS-BRIDGE:START -->", "<!-- SPECKIT-PLUS-BRIDGE:END -->"
block = f"{start}\n{bridge}\n{end}\n"
if target.exists():
    existing = target.read_text(encoding="utf-8")
    pat = re.compile(re.escape(start) + r".*?" + re.escape(end) + r"\n?", re.S)
    updated = pat.sub(block, existing) if pat.search(existing) else existing.rstrip() + "\n\n" + block
else:
    updated = block
target.write_text(updated, encoding="utf-8")
PY
  echo "[OK] Installed bridge rules block -> ${AGENTS_FILE}"
fi

echo "SpecKit Plus v1.2.0 installation complete for target '${TARGET}'!"
