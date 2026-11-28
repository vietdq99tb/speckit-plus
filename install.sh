#!/usr/bin/env bash
set -euo pipefail

ADDON_ONLY=false
CONFIG_ROOT="${HOME}/.gemini/config"

for arg in "$@"; do
  case "$arg" in
    --addon-only) ADDON_ONLY=true ;;
    *) echo "Unknown argument: $arg" >&2; exit 1 ;;
  esac
done

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SKILLS_DIR="${CONFIG_ROOT}/skills"
BRIDGE_DIR="${CONFIG_ROOT}/plugins/speckit-bridge"

mkdir -p "${SKILLS_DIR}" "${BRIDGE_DIR}/rules"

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

cat > "${BRIDGE_DIR}/plugin.json" <<'EOF'
{
  "name": "speckit-bridge",
  "displayName": "SpecKit Plus Workflow Bridge",
  "version": "1.1.0",
  "description": "Automatic cross-session context bridge and dual implementation recommender for SpecKit Plus."
}
EOF

cp "${REPO_ROOT}/rules/AGENTS.md" "${BRIDGE_DIR}/rules/AGENTS.md"
echo "[OK] Installed bridge rule plugin -> ${BRIDGE_DIR}"
echo "SpecKit Plus installation complete! Start a new Antigravity session to use all skills."
