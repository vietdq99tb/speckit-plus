#!/usr/bin/env bash
set -euo pipefail

ADDON_ONLY=false
WITH_GRAPHIFY=false
TARGET="antigravity"
CONFIG_ROOT=""
CONFIG_ROOT_SET=false
WORKSPACE_PATH="$(pwd)"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --addon-only) ADDON_ONLY=true; shift ;;
    --with-graphify) WITH_GRAPHIFY=true; shift ;;
    --target) [[ $# -ge 2 ]] || { echo "Missing value for --target" >&2; exit 1; }; TARGET="$2"; shift 2 ;;
    --config-root) [[ $# -ge 2 ]] || { echo "Missing value for --config-root" >&2; exit 1; }; CONFIG_ROOT_SET=true; CONFIG_ROOT="$2"; shift 2 ;;
    --workspace-path) [[ $# -ge 2 ]] || { echo "Missing value for --workspace-path" >&2; exit 1; }; WORKSPACE_PATH="$2"; shift 2 ;;
    *) echo "Unknown argument: $1" >&2; exit 1 ;;
  esac
done

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

PY_RT=""
PY_WIN32=false
if command -v python3 >/dev/null 2>&1 && python3 -c 'import sys; sys.exit(0 if sys.version_info[0] >= 3 else 1)' >/dev/null 2>&1; then
  PY_RT="python3"
elif command -v python >/dev/null 2>&1 && python -c 'import sys; sys.exit(0 if sys.version_info[0] >= 3 else 1)' >/dev/null 2>&1; then
  PY_RT="python"
fi
if [[ -n "${PY_RT}" ]] && command -v cygpath >/dev/null 2>&1 && "${PY_RT}" -c 'import sys; sys.exit(0 if sys.platform == "win32" else 1)' >/dev/null 2>&1; then
  PY_WIN32=true
fi

NODE_BIN=""
NODE_WIN32=false
if command -v node >/dev/null 2>&1; then
  NODE_BIN="node"
  if command -v cygpath >/dev/null 2>&1 && node -e 'process.exit(process.platform === "win32" ? 0 : 1)' >/dev/null 2>&1; then
    NODE_WIN32=true
  fi
fi

# BEGIN{BINMODE=3} prevents MSYS2/Git Bash gawk text-mode \r stripping and is harmlessly ignored on BSD awk/mawk.
_norm_one_posix() {
  local f="$1"
  chmod u+w "${f}" 2>/dev/null || true
  if [[ ! -s "${f}" ]]; then
    return 0
  fi
  local fsize last_hex ends_nl=0
  fsize="$(wc -c < "${f}" | tr -d '[:space:]')"
  last_hex="$(LC_ALL=C od -An -tx1 -j $((fsize - 1)) -N 1 "${f}" 2>/dev/null | tr -d '[:space:]')"
  if [[ "${last_hex}" == "0a" || "${last_hex}" == "0d" ]]; then
    ends_nl=1
  fi
  local tmp_f="${f}.tmp.$$"
  if LC_ALL=C awk -v ends_nl="${ends_nl}" 'BEGIN{BINMODE=3} NR==1{while (sub(/^\357\273\277/,"")) {}} {sub(/\r$/,""); gsub(/\r/,"\n"); printf "%s%s", (NR>1 ? "\n" : ""), $0} END{if (NR>0 && ends_nl==1) printf "\n"}' "${f}" > "${tmp_f}" && cat "${tmp_f}" > "${f}"; then
    rm -f "${tmp_f}"
  else
    rm -f "${tmp_f}"
    return 1
  fi
}

normalize_utf8_lf() {
  local target_path="$1"
  if [[ -n "${PY_RT}" ]]; then
    local py_target="${target_path}"
    if [[ "${PY_WIN32}" == "true" ]]; then
      py_target="$(cygpath -w "${py_target}")"
    fi
    "${PY_RT}" - "${py_target}" <<'PY'
import os, pathlib, sys
exts = {".md", ".mdc", ".ps1", ".psm1", ".sh", ".bash", ".py", ".js", ".mjs", ".cjs", ".json", ".yml", ".yaml", ".svg", ".txt"}
def write_inplace_or_create(path_obj, raw_bytes):
    if path_obj.exists():
        try:
            os.chmod(path_obj, path_obj.stat().st_mode | 0o600)
        except OSError:
            pass
        with path_obj.open("r+b") as fh:
            fh.seek(0)
            fh.write(raw_bytes)
            fh.truncate()
    else:
        path_obj.write_bytes(raw_bytes)
root = pathlib.Path(sys.argv[1])
files = [root] if root.is_file() else [p for p in root.rglob("*") if p.is_file() and p.suffix.lower() in exts]
for p in files:
    data = p.read_bytes()
    while data.startswith(b"\xef\xbb\xbf"):
        data = data[3:]
    data = data.replace(b"\r\n", b"\n").replace(b"\r", b"\n")
    write_inplace_or_create(p, data)
PY
  elif [[ -n "${NODE_BIN}" ]]; then
    local node_target="${target_path}"
    if [[ "${NODE_WIN32}" == "true" ]]; then
      node_target="$(cygpath -w "${node_target}")"
    fi
    "${NODE_BIN}" - "${node_target}" <<'JS'
const fs = require("fs");
const path = require("path");
const exts = new Set([".md", ".mdc", ".ps1", ".psm1", ".sh", ".bash", ".py", ".js", ".mjs", ".cjs", ".json", ".yml", ".yaml", ".svg", ".txt"]);
function writeInPlaceOrCreate(filePath, contentStr) {
  const buf = Buffer.from(contentStr, "utf8");
  if (fs.existsSync(filePath)) {
    try { fs.chmodSync(filePath, fs.statSync(filePath).mode | 0o600); } catch (_) {}
    const fd = fs.openSync(filePath, "r+");
    try {
      fs.ftruncateSync(fd, 0);
      let offset = 0;
      while (offset < buf.length) {
        offset += fs.writeSync(fd, buf, offset, buf.length - offset, offset);
      }
    } finally {
      fs.closeSync(fd);
    }
  } else {
    fs.writeFileSync(filePath, buf);
  }
}
function normFile(p) {
  let buf = fs.readFileSync(p);
  while (buf.length >= 3 && buf[0] === 0xef && buf[1] === 0xbb && buf[2] === 0xbf) {
    buf = buf.subarray(3);
  }
  const s = buf.toString("utf8").replace(/\r\n/g, "\n").replace(/\r/g, "\n");
  writeInPlaceOrCreate(p, s);
}
function walk(p) {
  const st = fs.statSync(p);
  if (st.isFile()) { normFile(p); return; }
  for (const ent of fs.readdirSync(p, { withFileTypes: true })) {
    const full = path.join(p, ent.name);
    if (ent.isDirectory()) walk(full);
    else if (ent.isFile() && exts.has(path.extname(ent.name).toLowerCase())) normFile(full);
  }
}
walk(process.argv[2]);
JS
  else
    if [[ -f "${target_path}" ]]; then
      _norm_one_posix "${target_path}"
    elif [[ -d "${target_path}" ]]; then
      local base ext_low
      while IFS= read -r -d '' f; do
        base="${f##*/}"
        if [[ "${base}" == *.* && "${base#.}" == *.* ]]; then
          ext_low="$(printf '%s' "${base##*.}" | LC_ALL=C tr '[:upper:]' '[:lower:]')"
          case "${ext_low}" in
            md|mdc|ps1|psm1|sh|bash|py|js|mjs|cjs|json|yml|yaml|svg|txt)
              _norm_one_posix "${f}"
              ;;
          esac
        fi
      done < <(find "${target_path}" -type f -print0)
    fi
  fi
}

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
    if [[ -z "${WORKSPACE_PATH//[[:space:]]/}" ]]; then
      echo "Error: --workspace-path cannot be empty or whitespace when --target is 'workspace'." >&2
      exit 1
    fi
    if [[ "${CONFIG_ROOT_SET}" == "true" && -n "${CONFIG_ROOT}" ]]; then
      echo "[WARN] --config-root is ignored when --target is 'workspace' (using --workspace-path)."
    fi
    BASE_DIR="${WORKSPACE_PATH}/.agents"
    SKILLS_DIR="${BASE_DIR}/skills"
    ;;
  *)
    echo "Unsupported --target '${TARGET}'. Choose: antigravity, agy, codex, claude, cursor, workspace." >&2
    exit 1
    ;;
esac

if [[ "${TARGET}" != "workspace" && "${CONFIG_ROOT_SET}" == "true" && -z "${CONFIG_ROOT//[[:space:]]/}" ]]; then
  echo "Error: --config-root cannot be empty or whitespace." >&2
  exit 1
fi

if [[ "${TARGET}" == "antigravity" || "${TARGET}" == "agy" ]]; then
  GRAPH_DEST_DIR="${BASE_DIR}/plugins/speckit-graph"
else
  GRAPH_DEST_DIR="${SKILLS_DIR}/speckit-graph"
fi
HAD_EXISTING_GRAPH=false
if [[ -d "${GRAPH_DEST_DIR}" ]]; then
  HAD_EXISTING_GRAPH=true
fi

[[ "${TARGET}" == "workspace" && -d "${WORKSPACE_PATH}" ]] && chmod u+w "${WORKSPACE_PATH}" 2>/dev/null || true
[ -d "${BASE_DIR}" ] && chmod u+w "${BASE_DIR}" 2>/dev/null || true
SKILLS_PARENT="$(dirname "${SKILLS_DIR}")"
[ -d "${SKILLS_PARENT}" ] && chmod u+w "${SKILLS_PARENT}" 2>/dev/null || true
[ -d "${SKILLS_DIR}" ] && chmod u+w "${SKILLS_DIR}" 2>/dev/null || true
mkdir -p "${SKILLS_DIR}"

for skill_path in "${REPO_ROOT}/skills/"speckit-*; do
  skill_name="$(basename "${skill_path}")"
  if [[ "${ADDON_ONLY}" == "true" ]]; then
    case "${skill_name}" in
      speckit-discuss|speckit-council|speckit-team-implement|speckit-autoloop|speckit-qa) ;;
      *) echo "[SKIP] Core skill preserved: ${skill_name}"; continue ;;
    esac
  fi
  [ -e "${SKILLS_DIR}/${skill_name}" ] && chmod -R u+w "${SKILLS_DIR}/${skill_name}" 2>/dev/null || true
  rm -rf "${SKILLS_DIR:?}/${skill_name}"
  cp -R "${skill_path}" "${SKILLS_DIR}/${skill_name}"
  chmod -R u+w "${SKILLS_DIR}/${skill_name}"
  normalize_utf8_lf "${SKILLS_DIR}/${skill_name}"
  echo "[OK] Installed skill: ${skill_name} -> ${SKILLS_DIR}/${skill_name}"
done

if [[ "${TARGET}" == "antigravity" || "${TARGET}" == "agy" ]]; then
  BRIDGE_DIR="${BASE_DIR}/plugins/speckit-bridge"
  [ -d "${BASE_DIR}/plugins" ] && chmod u+w "${BASE_DIR}/plugins" 2>/dev/null || true
  [ -e "${BRIDGE_DIR}" ] && chmod -R u+w "${BRIDGE_DIR}" 2>/dev/null || true
  mkdir -p "${BRIDGE_DIR}/rules" "${BRIDGE_DIR}/assets"
  if [[ ! -f "${REPO_ROOT}/assets/logo.svg" ]]; then
    echo "Error: Bridge logo file not found: ${REPO_ROOT}/assets/logo.svg" >&2
    exit 1
  fi
  rm -f "${BRIDGE_DIR}/assets/logo.svg" "${BRIDGE_DIR}/plugin.json" "${BRIDGE_DIR}/rules/AGENTS.md"
  cp "${REPO_ROOT}/assets/logo.svg" "${BRIDGE_DIR}/assets/logo.svg"
  cat > "${BRIDGE_DIR}/plugin.json" <<'EOF'
{
  "$schema": "https://antigravity.google/schemas/v1/plugin.json",
  "name": "speckit-bridge",
  "displayName": "SpecKit Plus Workflow Bridge",
  "version": "1.7.1",
  "description": "Automatic cross-session context bridge (Rules 1-5): per-feature discussion binding, optional code-graph artifact consumption, open-task convergence deduplication, implementation/autoloop recommender, and /speckit-qa session report intake & post-convergence verification hints for SpecKit Plus (14 bundled skills: 9 core + 5 Plus).",
  "logo": "assets/logo.svg",
  "author": {
    "name": "vietdq99tb",
    "url": "https://github.com/vietdq99tb"
  },
  "repository": "https://github.com/vietdq99tb/speckit-plus",
  "license": "MIT"
}
EOF
  cp "${REPO_ROOT}/rules/AGENTS.md" "${BRIDGE_DIR}/rules/AGENTS.md"
  chmod -R u+w "${BRIDGE_DIR}"
  normalize_utf8_lf "${BRIDGE_DIR}"
  echo "[OK] Installed Antigravity bridge plugin -> ${BRIDGE_DIR}"
elif [[ "${TARGET}" == "claude" ]]; then
  [ -d "${BASE_DIR}/rules" ] && chmod u+w "${BASE_DIR}/rules" 2>/dev/null || true
  mkdir -p "${BASE_DIR}/rules"
  [ -e "${BASE_DIR}/rules/speckit-bridge.md" ] && chmod u+w "${BASE_DIR}/rules/speckit-bridge.md" 2>/dev/null || true
  rm -f "${BASE_DIR}/rules/speckit-bridge.md"
  cp "${REPO_ROOT}/rules/AGENTS.md" "${BASE_DIR}/rules/speckit-bridge.md"
  chmod u+w "${BASE_DIR}/rules/speckit-bridge.md"
  normalize_utf8_lf "${BASE_DIR}/rules/speckit-bridge.md"
  echo "[OK] Installed Claude Code bridge rule -> ${BASE_DIR}/rules/speckit-bridge.md"
elif [[ "${TARGET}" == "cursor" ]]; then
  [ -d "${BASE_DIR}/rules" ] && chmod u+w "${BASE_DIR}/rules" 2>/dev/null || true
  mkdir -p "${BASE_DIR}/rules"
  [ -e "${BASE_DIR}/rules/speckit-bridge.mdc" ] && chmod u+w "${BASE_DIR}/rules/speckit-bridge.mdc" 2>/dev/null || true
  rm -f "${BASE_DIR}/rules/speckit-bridge.mdc"
  CURSOR_BODY_TMP="${BASE_DIR}/rules/.speckit-bridge.body.tmp.$$"
  trap 'rm -f "${CURSOR_BODY_TMP:-}"' EXIT
  cp "${REPO_ROOT}/rules/AGENTS.md" "${CURSOR_BODY_TMP}"
  chmod u+w "${CURSOR_BODY_TMP}"
  normalize_utf8_lf "${CURSOR_BODY_TMP}"
  {
    printf '%s\n' "---" "description: SpecKit Plus Workflow Bridge Rules" "alwaysApply: true" "---" ""
    cat "${CURSOR_BODY_TMP}"
  } > "${BASE_DIR}/rules/speckit-bridge.mdc"
  chmod u+w "${BASE_DIR}/rules/speckit-bridge.mdc"
  rm -f "${CURSOR_BODY_TMP}"
  trap - EXIT
  normalize_utf8_lf "${BASE_DIR}/rules/speckit-bridge.mdc"
  echo "[OK] Installed Cursor bridge rule -> ${BASE_DIR}/rules/speckit-bridge.mdc"
else
  if [[ "${TARGET}" == "codex" ]]; then
    AGENTS_FILE="${BASE_DIR}/AGENTS.md"
  else
    AGENTS_FILE="${WORKSPACE_PATH}/AGENTS.md"
  fi
  AGENTS_PARENT="$(dirname "${AGENTS_FILE}")"
  [ -d "${AGENTS_PARENT}" ] && chmod u+w "${AGENTS_PARENT}" 2>/dev/null || true
  mkdir -p "${AGENTS_PARENT}"
  [ -e "${AGENTS_FILE}" ] && chmod u+w "${AGENTS_FILE}" 2>/dev/null || true
  if [[ -n "${PY_RT}" ]]; then
    BRIDGE_SRC_PATH="${REPO_ROOT}/rules/AGENTS.md"
    AGENTS_TARGET_PATH="${AGENTS_FILE}"
    if [[ "${PY_WIN32}" == "true" ]]; then
      BRIDGE_SRC_PATH="$(cygpath -w "${BRIDGE_SRC_PATH}")"
      AGENTS_TARGET_PATH="$(cygpath -w "${AGENTS_TARGET_PATH}")"
    fi
    "${PY_RT}" - "${BRIDGE_SRC_PATH}" "${AGENTS_TARGET_PATH}" <<'PY'
import os, pathlib, re, sys
def write_inplace_or_create(path_obj, raw_bytes):
    if path_obj.exists():
        try:
            os.chmod(path_obj, path_obj.stat().st_mode | 0o600)
        except OSError:
            pass
        with path_obj.open("r+b") as fh:
            fh.seek(0)
            fh.write(raw_bytes)
            fh.truncate()
    else:
        path_obj.write_bytes(raw_bytes)
bridge = pathlib.Path(sys.argv[1]).read_text(encoding="utf-8-sig").lstrip("\ufeff").replace("\r\n", "\n").replace("\r", "\n").strip()
target = pathlib.Path(sys.argv[2])
start, end = "<!-- SPECKIT-PLUS-BRIDGE:START -->", "<!-- SPECKIT-PLUS-BRIDGE:END -->"
block = f"{start}\n{bridge}\n{end}\n"
if target.exists():
    existing = target.read_text(encoding="utf-8-sig").lstrip("\ufeff").replace("\r\n", "\n").replace("\r", "\n")
    pat = re.compile(re.escape(start) + r".*?" + re.escape(end) + r"[ \t]*\r?\n?", re.S)
    if pat.search(existing):
        occ = [0]
        def _replace(_):
            occ[0] += 1
            return block if occ[0] == 1 else ""
        updated = pat.sub(_replace, existing)
        updated = re.sub(r"\n{3,}", "\n\n", updated).rstrip("\n") + "\n"
    elif not existing.strip():
        updated = block
    else:
        updated = existing.rstrip() + "\n\n" + block
else:
    updated = block
updated = updated.lstrip("\ufeff").replace("\r\n", "\n").replace("\r", "\n")
write_inplace_or_create(target, updated.encode("utf-8"))
PY
  elif [[ -n "${NODE_BIN}" ]]; then
    BRIDGE_SRC_PATH="${REPO_ROOT}/rules/AGENTS.md"
    AGENTS_TARGET_PATH="${AGENTS_FILE}"
    if [[ "${NODE_WIN32}" == "true" ]]; then
      BRIDGE_SRC_PATH="$(cygpath -w "${BRIDGE_SRC_PATH}")"
      AGENTS_TARGET_PATH="$(cygpath -w "${AGENTS_TARGET_PATH}")"
    fi
    "${NODE_BIN}" - "${BRIDGE_SRC_PATH}" "${AGENTS_TARGET_PATH}" <<'JS'
const fs = require("fs");
function writeInPlaceOrCreate(filePath, contentStr) {
  const buf = Buffer.from(contentStr, "utf8");
  if (fs.existsSync(filePath)) {
    try { fs.chmodSync(filePath, fs.statSync(filePath).mode | 0o600); } catch (_) {}
    const fd = fs.openSync(filePath, "r+");
    try {
      fs.ftruncateSync(fd, 0);
      let offset = 0;
      while (offset < buf.length) {
        offset += fs.writeSync(fd, buf, offset, buf.length - offset, offset);
      }
    } finally {
      fs.closeSync(fd);
    }
  } else {
    fs.writeFileSync(filePath, buf);
  }
}
const norm = (s) => s.replace(/^\uFEFF+/, "").replace(/\r\n?/g, "\n");
const bridge = norm(fs.readFileSync(process.argv[2], "utf8")).trim();
const targetPath = process.argv[3];
const start = "<!-- SPECKIT-PLUS-BRIDGE:START -->";
const end = "<!-- SPECKIT-PLUS-BRIDGE:END -->";
const block = `${start}\n${bridge}\n${end}\n`;
let updated;
if (fs.existsSync(targetPath)) {
  const existing = norm(fs.readFileSync(targetPath, "utf8"));
  const esc = (s) => s.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
  const pat = new RegExp(`${esc(start)}[\\s\\S]*?${esc(end)}[ \\t]*\\r?\\n?`, "g");
  if (pat.test(existing)) {
    pat.lastIndex = 0;
    let occ = 0;
    updated = existing.replace(pat, () => (++occ === 1 ? block : ""));
    updated = norm(updated).replace(/\n{3,}/g, "\n\n").replace(/\n+$/, "") + "\n";
  } else if (existing.trim() === "") {
    updated = block;
  } else {
    updated = existing.replace(/\s+$/, "") + "\n\n" + block;
  }
} else {
  updated = block;
}
writeInPlaceOrCreate(targetPath, norm(updated));
JS
  else
    echo "Error: python3, python (Python 3), or node is required to update ${AGENTS_FILE} for target '${TARGET}'." >&2
    exit 1
  fi
  echo "[OK] Installed bridge rules block -> ${AGENTS_FILE}"
fi

if [[ "${WITH_GRAPHIFY}" == "true" || "${HAD_EXISTING_GRAPH}" == "true" ]]; then
  GRAPH_ADDON_DIR="${REPO_ROOT}/addons/speckit-graph"
  if [[ ! -d "${GRAPH_ADDON_DIR}" ]]; then
    echo "Error: Optional Graphify addon directory not found: ${GRAPH_ADDON_DIR}" >&2
    exit 1
  fi
  if [[ "${WITH_GRAPHIFY}" == "true" ]]; then
    GRAPH_VERB="Installed"
  else
    GRAPH_VERB="Upgraded existing"
  fi
  GRAPH_PARENT="$(dirname "${GRAPH_DEST_DIR}")"
  [ -d "${GRAPH_PARENT}" ] && chmod u+w "${GRAPH_PARENT}" 2>/dev/null || true
  [ -e "${GRAPH_DEST_DIR}" ] && chmod -R u+w "${GRAPH_DEST_DIR}" 2>/dev/null || true
  if [[ "${TARGET}" == "antigravity" || "${TARGET}" == "agy" ]]; then
    mkdir -p "${BASE_DIR}/plugins"
    rm -rf "${GRAPH_DEST_DIR:?}"
    cp -R "${GRAPH_ADDON_DIR}" "${GRAPH_DEST_DIR}"
    chmod -R u+w "${GRAPH_DEST_DIR}"
    normalize_utf8_lf "${GRAPH_DEST_DIR}"
    echo "[OK] ${GRAPH_VERB} Antigravity Graphify addon plugin -> ${GRAPH_DEST_DIR}"
  else
    if [[ ! -d "${GRAPH_ADDON_DIR}/skills/speckit-graph" ]]; then
      echo "Error: Optional Graphify skill directory not found: ${GRAPH_ADDON_DIR}/skills/speckit-graph" >&2
      exit 1
    fi
    rm -rf "${GRAPH_DEST_DIR:?}"
    cp -R "${GRAPH_ADDON_DIR}/skills/speckit-graph" "${GRAPH_DEST_DIR}"
    chmod -R u+w "${GRAPH_DEST_DIR}"
    normalize_utf8_lf "${GRAPH_DEST_DIR}"
    echo "[OK] ${GRAPH_VERB} optional Graphify skill: speckit-graph -> ${GRAPH_DEST_DIR}"
  fi
fi

echo "SpecKit Plus v1.7.1 installation complete for target '${TARGET}'!"
