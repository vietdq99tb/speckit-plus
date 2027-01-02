#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ORCH_MD="${REPO_ROOT}/skills/speckit-team-implement/references/teamwork-orchestration.md"
AUTO_PROTO_MD="${REPO_ROOT}/skills/speckit-autoloop/references/autoloop-protocol.md"
GRAPH_PROTO_MD="${REPO_ROOT}/addons/speckit-graph/skills/speckit-graph/references/graph-protocol.md"
QA_PROTO_MD="${REPO_ROOT}/skills/speckit-qa/references/qa-protocol.md"

# Extract Bash helper functions directly from teamwork-orchestration.md
PY_BIN=""
if command -v python3 >/dev/null 2>&1 && python3 -c "import sys" >/dev/null 2>&1; then
  PY_BIN="python3"
elif command -v python >/dev/null 2>&1 && python -c "import sys" >/dev/null 2>&1; then
  PY_BIN="python"
else
  echo "ERROR: python3 or python is required to run verify_bash.sh" >&2
  exit 1
fi
PY_EXE="$(command -v "$PY_BIN")"
HAS_NODE=0
if command -v node >/dev/null 2>&1; then
  HAS_NODE=1
fi

IS_WIN_PY=0
if command -v cygpath >/dev/null 2>&1 && "$PY_BIN" -c 'import sys; sys.exit(0 if sys.platform=="win32" else 1)' 2>/dev/null; then
  IS_WIN_PY=1
fi

host_path() {
  if [ "$IS_WIN_PY" -eq 1 ]; then
    cygpath -w "$1"
  else
    printf '%s' "$1"
  fi
}

ORCH_MD_PY="$(host_path "$ORCH_MD")"
AUTO_PROTO_MD_PY="$(host_path "$AUTO_PROTO_MD")"
GRAPH_PROTO_MD_PY="$(host_path "$GRAPH_PROTO_MD")"
QA_PROTO_MD_PY="$(host_path "$QA_PROTO_MD")"

HELPERS_SH="$(mktemp)"
AUTO_HELPERS_SH="$(mktemp)"
GRAPH_HELPERS_SH="$(mktemp)"
QA_HELPERS_SH="$(mktemp)"
TMP_BASE="$(mktemp -d)"
cleanup() {
  chmod -R u+w "${TMP_BASE}" 2>/dev/null || true
  rm -f "${HELPERS_SH}" "${AUTO_HELPERS_SH}" "${GRAPH_HELPERS_SH}" "${QA_HELPERS_SH}"
  rm -rf "${TMP_BASE}"
}
trap cleanup EXIT

"$PY_BIN" - "$ORCH_MD_PY" <<'PY' > "${HELPERS_SH}"
import pathlib, re, sys
text = pathlib.Path(sys.argv[1]).read_text(encoding="utf-8")
blocks = re.findall(r"```bash\r?\n(.*?)```", text, re.S)
wanted_tokens = ("wave_review_snapshot()", "capture_verified_trace()", "integrate_wave_workers()")
selected = [b for b in blocks if any(tok in b for tok in wanted_tokens)]
if len(selected) < 3:
    raise SystemExit(f"Expected 3 bash helper blocks in teamwork-orchestration.md, found {len(selected)}")
sys.stdout.write("\n".join(selected) + "\n")
PY

"$PY_BIN" - "$AUTO_PROTO_MD_PY" <<'PY' > "${AUTO_HELPERS_SH}"
import pathlib, re, sys
text = pathlib.Path(sys.argv[1]).read_text(encoding="utf-8")
blocks = re.findall(r"```bash\r?\n(.*?)```", text, re.S)
wanted_tokens = (
    "autoloop_workspace_status()",
    "autoloop_init_state()",
    "autoloop_step_state()",
    "autoloop_graph_impact_decision()",
    "autoloop_stamp_impact_hash()",
)
selected = [b for b in blocks if any(tok in b for tok in wanted_tokens)]
if len(selected) < 2:
    raise SystemExit(f"Expected at least 2 bash helper blocks in autoloop-protocol.md, found {len(selected)}")
sys.stdout.write("\n".join(selected) + "\n")
PY

"$PY_BIN" - "$GRAPH_PROTO_MD_PY" <<'PY' > "${GRAPH_HELPERS_SH}"
import pathlib, re, sys
text = pathlib.Path(sys.argv[1]).read_text(encoding="utf-8")
blocks = re.findall(r"^```bash\r?\n(.*?)^```[ \t]*\r?$", text, re.S | re.M)
wanted_tokens = (
    "speckit_graph_resolve_mode()",
    "speckit_graph_resolve_path()",
    "speckit_graph_git_drift()",
    "speckit_graph_local_scout()",
    "speckit_graph_local_impact()",
    "speckit_graph_apply_tasks()",
    "speckit_graph_hooks()",
)
selected = [b for b in blocks if any(tok in b for tok in wanted_tokens)]
if len(selected) < 1:
    raise SystemExit(f"Expected bash helper block in graph-protocol.md, found {len(selected)}")
sys.stdout.write("\n".join(selected) + "\n")
PY

"$PY_BIN" - "$QA_PROTO_MD_PY" <<'PY' > "${QA_HELPERS_SH}"
import pathlib, re, sys
text = pathlib.Path(sys.argv[1]).read_text(encoding="utf-8")
blocks = re.findall(r"^```bash\r?\n(.*?)^```[ \t]*\r?$", text, re.S | re.M)
wanted_tokens = (
    "qa_sut_seal()",
    "qa_resolve_report_target()",
    "qa_redact_secrets()",
    "qa_check_url_safety()",
    "qa_gate0_firewall()",
    "qa_write_context_digest()",
)
selected = [b for b in blocks if any(tok in b for tok in wanted_tokens)]
if len(selected) < 3:
    raise SystemExit(f"Expected at least 3 bash helper blocks in qa-protocol.md, found {len(selected)}")
sys.stdout.write("\n".join(selected) + "\n")
PY
bash -n "${QA_HELPERS_SH}"

# shellcheck source=/dev/null
source "${HELPERS_SH}"
# shellcheck source=/dev/null
source "${AUTO_HELPERS_SH}"
# shellcheck source=/dev/null
source "${GRAPH_HELPERS_SH}"
# shellcheck source=/dev/null
source "${QA_HELPERS_SH}"

for req_fn in autoloop_graph_impact_decision autoloop_stamp_impact_hash speckit_graph_resolve_path speckit_graph_git_drift speckit_graph_code_tasks_sha256 speckit_graph_hooks qa_sut_seal qa_new_workload_dir qa_remove_workload_dir qa_free_loopback_port qa_wait_endpoint_ready qa_stop_process_tree qa_resolve_report_target qa_redact_secrets qa_check_url_safety qa_gate0_firewall qa_write_context_digest; do
  if ! declare -F "$req_fn" >/dev/null 2>&1; then
    echo "ASSERT FAILED: expected helper function $req_fn to be defined" >&2
    exit 1
  fi
done

assert_eq() {
  local actual="$1" expected="$2" msg="$3"
  if [ "$actual" != "$expected" ]; then
    echo "ASSERT FAILED: ${msg}" >&2
    echo "  Expected: ${expected}" >&2
    echo "  Actual:   ${actual}" >&2
    exit 1
  fi
}

assert_dir_utf8_no_bom_lf() {
  local dir_path="$1" label="$2"
  "$PY_BIN" - "$(host_path "$dir_path")" "$label" <<'PY'
import pathlib, sys
root = pathlib.Path(sys.argv[1])
label = sys.argv[2]
exts = {".md", ".mdc", ".ps1", ".psm1", ".sh", ".bash", ".py", ".js", ".mjs", ".cjs", ".json", ".yml", ".yaml", ".svg", ".txt"}
files = [root] if root.is_file() else [p for p in root.rglob("*") if p.is_file() and p.suffix.lower() in exts]
assert len(files) > 0, f"{label}: expected at least 1 text file under {root}"
for p in files:
    raw = p.read_bytes()
    assert b"\xef\xbb\xbf" not in raw, f"{label}: UTF-8 BOM found in {p}"
    raw.decode("utf-8")
    assert b"\r" not in raw, f"{label}: CR/CRLF byte found in {p}"
PY
}

echo "[Bash] Testing R5 GIT|NONE snapshot, un-scoped detection, cache exclusions, and --exclude-tasks..."
NONGIT_DIR="${TMP_BASE}/nongit"
mkdir -p "${NONGIT_DIR}/specs/001" "${NONGIT_DIR}/src"
printf 'print("app")\n' > "${NONGIT_DIR}/src/app.py"
printf 'print("other_v1")\n' > "${NONGIT_DIR}/src/other.py"
printf '# Tasks\n- [ ] T001\n' > "${NONGIT_DIR}/specs/001/tasks.md"

(
  cd "${NONGIT_DIR}"
  snap1="$(wave_review_snapshot "" "specs/001/tasks.md" "src/app.py")"
  printf '%s\n' "$snap1" | grep -q '^GIT|NONE$'
  printf '%s\n' "$snap1" | grep -q '^FILE|src/other.py|'
  printf '%s\n' "$snap1" | grep -q '^FILE|src/app.py|'

  # Creating cache/runtime artifacts + graphify-out/ MUST NOT change snapshot (AUD-016)
  mkdir -p __pycache__ src/__pycache__ .pytest_cache/v/cache .mypy_cache/3.14 .ruff_cache/0.1 node_modules/pkg .venv venv .specify/.worktrees/w1 graphify-out/deep
  printf 'x' > __pycache__/a.cpython-314.pyc
  printf 'x' > src/__pycache__/b.pyc
  printf 'x' > stray.pyc
  printf 'x' > stray.PYC
  printf 'x' > .pytest_cache/v/cache/nodeids
  printf 'x' > .mypy_cache/3.14/meta.json
  printf 'x' > .ruff_cache/0.1/cache
  printf 'x' > node_modules/pkg/index.js
  printf 'x' > .venv/pyvenv.cfg
  printf 'x' > venv/pyvenv.cfg
  printf '{}' > .specify/.team-implement-state.json
  printf '{}' > .specify/.autoloop-state.json
  printf 'x' > .specify/.worktrees/w1/scratch.py
  printf '{"v":1}\n' > graphify-out/graph.json
  printf '{"v":2}\n' > graphify-out/deep/sub.json

  snap2="$(wave_review_snapshot "" "specs/001/tasks.md" "src/app.py")"
  assert_eq "$snap2" "$snap1" "GIT|NONE ignores __pycache__, *.pyc, caches, node_modules, .venv, venv, state json, worktrees, and graphify-out/ (AUD-016)"

  # Modifying an un-scoped file MUST change snapshot
  printf 'print("other_v2")\n' > "${NONGIT_DIR}/src/other.py"
  snap3="$(wave_review_snapshot "" "specs/001/tasks.md" "src/app.py")"
  if [ "$snap3" = "$snap1" ]; then
    echo "ASSERT FAILED: Modifying un-scoped src/other.py did not change GIT|NONE snapshot" >&2
    exit 1
  fi

  # --exclude-tasks must be immune to tasks.md edits
  excl1="$(wave_review_snapshot --exclude-tasks "" "specs/001/tasks.md" "src/app.py")"
  if printf '%s\n' "$excl1" | grep -qE '^(TASKS\||DIR\|specs/001/tasks\.md$|FILE\|specs/001/tasks\.md\|)'; then
    echo "ASSERT FAILED: --exclude-tasks leaked tasks.md into snapshot" >&2
    exit 1
  fi
  printf '# Tasks\n- [X] T001\n' > "${NONGIT_DIR}/specs/001/tasks.md"
  excl2="$(wave_review_snapshot --exclude-tasks "" "specs/001/tasks.md" "src/app.py")"
  assert_eq "$excl2" "$excl1" "--exclude-tasks snapshot remains unchanged when tasks.md is updated"
)

echo "[Bash] Testing R1 verified trace & resume downgrade (branch + inherit)..."
R1_GIT="${TMP_BASE}/r1_git"
mkdir -p "${R1_GIT}/specs/001" "${R1_GIT}/src"
(
  cd "${R1_GIT}"
  git init -b main >/dev/null
  git config user.email "test@example.com"
  git config user.name "Test"
  printf '.specify/.team-implement-state.json\n.specify/.worktrees/\n' > .gitignore
  printf 'def f(): return 1\n' > src/mod.py
  printf '# Tasks\n- [ ] T001\n' > specs/001/tasks.md
  git add .
  git commit -m "base" >/dev/null
  base_sha="$(git rev-parse HEAD)"

  git checkout -b speckit/wave-1-w1 >/dev/null 2>&1
  printf 'def f(): return 2\n' > src/mod.py
  git add src/mod.py
  git commit -m "w1" >/dev/null
  git checkout main >/dev/null 2>&1
  git cherry-pick speckit/wave-1-w1 >/dev/null 2>&1
  int_sha="$(git rev-parse HEAD)"

  trace_json="$(capture_verified_trace "$base_sha" "specs/001/tasks.md" "src/mod.py")"
  # AUD-003: capture_verified_trace accepts --exclude-tasks before AND after positional args
  trace_excl_before="$(capture_verified_trace --exclude-tasks "$base_sha" "specs/001/tasks.md" "src/mod.py")"
  trace_excl_after="$(capture_verified_trace "$base_sha" "specs/001/tasks.md" "src/mod.py" --exclude-tasks)"
  assert_eq "$trace_excl_before" "$trace_json" "AUD-003: capture_verified_trace --exclude-tasks before positional args matches default"
  assert_eq "$trace_excl_after" "$trace_json" "AUD-003: capture_verified_trace --exclude-tasks after positional args matches default"

  # AUD-004: Pure-Bash wave_review_snapshot & capture_verified_trace with POSIX /tmp/... and lowercase c:/... paths
  posix_tasks="${R1_GIT}/specs/001/tasks.md"
  snap_rel_ex="$(wave_review_snapshot --exclude-tasks "$base_sha" "specs/001/tasks.md" "src/mod.py")"
  snap_posix_ex="$(wave_review_snapshot --exclude-tasks "$base_sha" "$posix_tasks" "src/mod.py")"
  assert_eq "$snap_posix_ex" "$snap_rel_ex" "AUD-004: wave_review_snapshot --exclude-tasks handles POSIX absolute path (${posix_tasks})"
  trace_posix="$(capture_verified_trace --exclude-tasks "$base_sha" "$posix_tasks" "src/mod.py")"
  assert_eq "$trace_posix" "$trace_json" "AUD-004: capture_verified_trace handles POSIX absolute path"
  if command -v cygpath >/dev/null 2>&1; then
    lower_m_tasks="$(cygpath -m "$posix_tasks" | sed 's/^\([A-Z]\):/\L\1:/')"
    snap_lower_ex="$(wave_review_snapshot --exclude-tasks "$base_sha" "$lower_m_tasks" "src/mod.py")"
    assert_eq "$snap_lower_ex" "$snap_rel_ex" "AUD-004: wave_review_snapshot --exclude-tasks handles lowercase drive c:/... path (${lower_m_tasks})"
    trace_lower="$(capture_verified_trace --exclude-tasks "$base_sha" "$lower_m_tasks" "src/mod.py")"
    assert_eq "$trace_lower" "$trace_json" "AUD-004: capture_verified_trace handles lowercase drive c:/... path"
  fi
  printf '# Tasks\n- [ ] T001\n# AUD-004 edit\n' > specs/001/tasks.md
  assert_eq "$(wave_review_snapshot --exclude-tasks "$base_sha" "$posix_tasks" "src/mod.py")" "$snap_rel_ex" "AUD-004: editing tasks.md does not mutate POSIX --exclude-tasks snapshot"
  assert_eq "$(capture_verified_trace "$base_sha" "$posix_tasks" "src/mod.py")" "$trace_json" "AUD-004: editing tasks.md does not mutate POSIX capture_verified_trace"
  printf '# Tasks\n- [ ] T001\n' > specs/001/tasks.md

  state_file="${R1_GIT}/.specify/.team-implement-state.json"
  state_file_py="$(host_path "$state_file")"
  mkdir -p "${R1_GIT}/.specify"
  "$PY_BIN" - "$state_file_py" "$base_sha" "$int_sha" "$trace_json" <<'PY'
import json, sys
sp, base_sha, int_sha, trace_str = sys.argv[1:]
tr = json.loads(trace_str)
st = {
    "version": "1.3.2",
    "feature_dir": "specs/001",
    "tasks_file": "specs/001/tasks.md",
    "isolation_mode": "branch",
    "updated_at": "2026-11-29T04:00:00Z",
    "waves": [{
        "wave_id": "wave-1",
        "task_ids": ["T001"],
        "base_sha": base_sha,
        "integrated_sha": int_sha,
        "status": "verified",
        "worker_branches": ["speckit/wave-1-w1"],
        "worker_commits": {},
        "integrated_workers": ["speckit/wave-1-w1"],
        "wave_files": tr["wave_files"],
        "verified_head_sha": tr["verified_head_sha"],
        "verified_fingerprint": tr["verified_fingerprint"],
        "verified_uncommitted": tr["verified_uncommitted"],
        "fix_round": 0,
        "updated_at": "2026-11-29T04:00:00Z"
    }]
}
with open(sp, "w", encoding="utf-8", newline="\n") as fh:
    json.dump(st, fh, indent=2)
PY

  # Matching trace + tasks.md edit -> still passes!
  printf '# Tasks\n- [ ] T001\n- [X] T000\n' > specs/001/tasks.md
  res_ok="$(resolve_verified_resume "$state_file" "wave-1" "specs/001/tasks.md")"
  printf '%s\n' "$res_ok" | grep -q '"valid":true'

  # Reset HEAD back to base_sha -> must downgrade to dispatched & clear verified_* / integrated_workers
  git reset --hard "$base_sha" >/dev/null
  if resolve_verified_resume "$state_file" "wave-1" "specs/001/tasks.md" >/dev/null; then
    echo "ASSERT FAILED: expected resolve_verified_resume to fail after git reset" >&2
    exit 1
  fi
  st_after="$("$PY_BIN" -c 'import json,sys; st=json.load(open(sys.argv[1])); w=st["waves"][0]; print(w["status"], w["verified_fingerprint"], w["integrated_sha"], len(w["integrated_workers"]))' "$state_file_py" | tr -d '\r')"
  assert_eq "$st_after" "dispatched None None 0" "branch mode git reset downgrades to dispatched and clears verified_*/integrated_sha/integrated_workers"

  # inherit mode untracked file deletion detection
  printf 'untracked v1\n' > src/new_file.py
  trace_inh="$(capture_verified_trace "$base_sha" "specs/001/tasks.md" "src/new_file.py")"
  "$PY_BIN" - "$state_file_py" "$base_sha" "$trace_inh" <<'PY'
import json, sys
sp, base_sha, trace_str = sys.argv[1:]
tr = json.loads(trace_str)
st = {
    "version": "1.3.2",
    "feature_dir": "specs/001",
    "tasks_file": "specs/001/tasks.md",
    "isolation_mode": "inherit",
    "updated_at": "2026-11-29T04:00:00Z",
    "waves": [{
        "wave_id": "wave-1",
        "task_ids": ["T001"],
        "base_sha": base_sha,
        "integrated_sha": None,
        "status": "verified",
        "worker_branches": [],
        "worker_commits": {},
        "integrated_workers": [],
        "wave_files": tr["wave_files"],
        "verified_head_sha": tr["verified_head_sha"],
        "verified_fingerprint": tr["verified_fingerprint"],
        "verified_uncommitted": tr["verified_uncommitted"],
        "fix_round": 0,
        "updated_at": "2026-11-29T04:00:00Z"
    }]
}
with open(sp, "w", encoding="utf-8", newline="\n") as fh:
    json.dump(st, fh, indent=2)
PY
  resolve_verified_resume "$state_file" "wave-1" "specs/001/tasks.md" >/dev/null
  rm -f src/new_file.py
  if resolve_verified_resume "$state_file" "wave-1" "specs/001/tasks.md" >/dev/null; then
    echo "ASSERT FAILED: expected resolve_verified_resume to detect deleted untracked file in inherit mode" >&2
    exit 1
  fi
  st_inh="$("$PY_BIN" -c 'import json,sys; st=json.load(open(sys.argv[1])); w=st["waves"][0]; print(w["status"], w["verified_fingerprint"])' "$state_file_py" | tr -d '\r')"
  assert_eq "$st_inh" "integrated None" "inherit mode deleted untracked file downgrades to integrated"

  # (b) Committed Git inherit mode (integrated_sha: null) with empty wave_files: []
  printf 'def f(): return 3\n' > src/mod.py
  trace_inh_empty="$(capture_verified_trace "$base_sha" "specs/001/tasks.md")"
  "$PY_BIN" - "$state_file_py" "$base_sha" "$trace_inh_empty" <<'PY'
import json, sys
sp, base_sha, trace_str = sys.argv[1:]
tr = json.loads(trace_str)
assert tr["wave_files"] == [], tr["wave_files"]
st = {
    "version": "1.3.2",
    "feature_dir": "specs/001",
    "tasks_file": "specs/001/tasks.md",
    "isolation_mode": "inherit",
    "updated_at": "2026-11-29T04:00:00Z",
    "waves": [{
        "wave_id": "wave-1",
        "task_ids": ["T001"],
        "base_sha": base_sha,
        "integrated_sha": None,
        "status": "verified",
        "worker_branches": [],
        "worker_commits": {},
        "integrated_workers": [],
        "wave_files": tr["wave_files"],
        "verified_head_sha": tr["verified_head_sha"],
        "verified_fingerprint": tr["verified_fingerprint"],
        "verified_uncommitted": tr["verified_uncommitted"],
        "fix_round": 0,
        "updated_at": "2026-11-29T04:00:00Z"
    }]
}
with open(sp, "w", encoding="utf-8", newline="\n") as fh:
    json.dump(st, fh, indent=2)
PY
  printf '# Tasks\n- [X] T000\n- [ ] T001\n' > specs/001/tasks.md
  res_inh_empty="$(resolve_verified_resume "$state_file" "wave-1" "specs/001/tasks.md")"
  printf '%s\n' "$res_inh_empty" | grep -q '"valid":true'
  printf 'def f(): return 4\n' > src/mod.py
  if resolve_verified_resume "$state_file" "wave-1" "specs/001/tasks.md" >/dev/null; then
    echo "ASSERT FAILED: expected resolve_verified_resume to detect WT edit in empty-wave_files inherit mode" >&2
    exit 1
  fi
  st_inh_empty="$("$PY_BIN" -c 'import json,sys; st=json.load(open(sys.argv[1])); w=st["waves"][0]; print(w["status"], w["verified_fingerprint"])' "$state_file_py" | tr -d '\r')"
  assert_eq "$st_inh_empty" "integrated None" "inherit mode empty wave_files WT edit downgrades to integrated"
)

echo "[Bash] Testing R1 Non-Git (GIT|NONE) trace & resume (0 and 1 wave_files + spaces)..."
R1_NONGIT="${TMP_BASE}/r1_nongit"
mkdir -p "${R1_NONGIT}/specs/001" "${R1_NONGIT}/src"
printf 'print("other_v1")\n' > "${R1_NONGIT}/src/other.py"
printf '# Tasks\n- [ ] T001\n' > "${R1_NONGIT}/specs/001/tasks.md"
(
  cd "${R1_NONGIT}"
  mkdir -p .specify
  state_ng="${R1_NONGIT}/.specify/.team-implement-state.json"
  state_ng_py="$(host_path "$state_ng")"

  # 0 wave_files
  trace_ng0="$(capture_verified_trace "" "specs/001/tasks.md")"
  "$PY_BIN" - "$state_ng_py" "$trace_ng0" <<'PY'
import json, sys
sp, trace_str = sys.argv[1:]
tr = json.loads(trace_str)
assert tr["wave_files"] == []
assert tr["verified_head_sha"] is None
st = {
    "version": "1.3.2",
    "feature_dir": "specs/001",
    "tasks_file": "specs/001/tasks.md",
    "isolation_mode": "inherit",
    "updated_at": "2026-11-29T04:00:00Z",
    "waves": [{
        "wave_id": "wave-1",
        "task_ids": ["T001"],
        "base_sha": None,
        "integrated_sha": None,
        "status": "verified",
        "worker_branches": [],
        "worker_commits": {},
        "integrated_workers": [],
        "wave_files": tr["wave_files"],
        "verified_head_sha": tr["verified_head_sha"],
        "verified_fingerprint": tr["verified_fingerprint"],
        "verified_uncommitted": tr["verified_uncommitted"],
        "fix_round": 0,
        "updated_at": "2026-11-29T04:00:00Z"
    }]
}
with open(sp, "w", encoding="utf-8", newline="\n") as fh:
    json.dump(st, fh, indent=2)
PY
  printf '# Tasks\n- [X] T000\n- [ ] T001\n' > specs/001/tasks.md
  res_ng0="$(resolve_verified_resume "$state_ng" "wave-1" "specs/001/tasks.md")"
  printf '%s\n' "$res_ng0" | grep -q '"valid":true'

  printf 'print("other_v2")\n' > src/other.py
  if resolve_verified_resume "$state_ng" "wave-1" "specs/001/tasks.md" >/dev/null; then
    echo "ASSERT FAILED: expected GIT|NONE 0-wave_files to fail after editing src/other.py" >&2
    exit 1
  fi
  st_ng0="$("$PY_BIN" -c 'import json,sys; st=json.load(open(sys.argv[1])); w=st["waves"][0]; print(w["status"], w["verified_fingerprint"])' "$state_ng_py" | tr -d '\r')"
  assert_eq "$st_ng0" "integrated None" "GIT|NONE 0-wave_files edit downgrades to integrated"

  # 1 wave_file with spaces in path
  printf 'print("spaced_v1")\n' > "src/my file.py"
  trace_ng1="$(capture_verified_trace "" "specs/001/tasks.md" "src/my file.py")"
  "$PY_BIN" - "$state_ng_py" "$trace_ng1" <<'PY'
import json, sys
sp, trace_str = sys.argv[1:]
tr = json.loads(trace_str)
assert tr["wave_files"] == ["src/my file.py"], tr["wave_files"]
st = {
    "version": "1.3.2",
    "feature_dir": "specs/001",
    "tasks_file": "specs/001/tasks.md",
    "isolation_mode": "inherit",
    "updated_at": "2026-11-29T04:00:00Z",
    "waves": [{
        "wave_id": "wave-1",
        "task_ids": ["T001"],
        "base_sha": None,
        "integrated_sha": None,
        "status": "verified",
        "worker_branches": [],
        "worker_commits": {},
        "integrated_workers": [],
        "wave_files": tr["wave_files"],
        "verified_head_sha": tr["verified_head_sha"],
        "verified_fingerprint": tr["verified_fingerprint"],
        "verified_uncommitted": tr["verified_uncommitted"],
        "fix_round": 0,
        "updated_at": "2026-11-29T04:00:00Z"
    }]
}
with open(sp, "w", encoding="utf-8", newline="\n") as fh:
    json.dump(st, fh, indent=2)
PY
  res_ng1="$(resolve_verified_resume "$state_ng" "wave-1" "specs/001/tasks.md")"
  printf '%s\n' "$res_ng1" | grep -q '"valid":true'

  rm -f "src/my file.py"
  if resolve_verified_resume "$state_ng" "wave-1" "specs/001/tasks.md" >/dev/null; then
    echo "ASSERT FAILED: expected GIT|NONE 1-wave_file to fail after deleting src/my file.py" >&2
    exit 1
  fi
  st_ng1="$("$PY_BIN" -c 'import json,sys; st=json.load(open(sys.argv[1])); w=st["waves"][0]; print(w["status"], w["verified_fingerprint"])' "$state_ng_py" | tr -d '\r')"
  assert_eq "$st_ng1" "integrated None" "GIT|NONE 1-wave_file deletion downgrades to integrated"
)

echo "[Bash] Testing R1 Unborn Git repo trace & resume..."
R1_UNBORN="${TMP_BASE}/r1_unborn"
mkdir -p "${R1_UNBORN}/specs/001" "${R1_UNBORN}/src"
(
  cd "${R1_UNBORN}"
  git init -b main >/dev/null
  printf '.specify/.team-implement-state.json\n.specify/.worktrees/\n' > .gitignore
  printf 'x = 1\n' > src/unborn.py
  printf '# Tasks\n- [ ] T001\n' > specs/001/tasks.md
  git add src/unborn.py

  trace_ub="$(capture_verified_trace "" "specs/001/tasks.md" "src/unborn.py")"
  mkdir -p .specify
  state_ub="${R1_UNBORN}/.specify/.team-implement-state.json"
  state_ub_py="$(host_path "$state_ub")"
  "$PY_BIN" - "$state_ub_py" "$trace_ub" <<'PY'
import json, sys
sp, trace_str = sys.argv[1:]
tr = json.loads(trace_str)
assert tr["verified_head_sha"] == "UNBORN", tr["verified_head_sha"]
st = {
    "version": "1.3.2",
    "feature_dir": "specs/001",
    "tasks_file": "specs/001/tasks.md",
    "isolation_mode": "inherit",
    "updated_at": "2026-11-29T04:00:00Z",
    "waves": [{
        "wave_id": "wave-1",
        "task_ids": ["T001"],
        "base_sha": None,
        "integrated_sha": None,
        "status": "verified",
        "worker_branches": [],
        "worker_commits": {},
        "integrated_workers": [],
        "wave_files": tr["wave_files"],
        "verified_head_sha": tr["verified_head_sha"],
        "verified_fingerprint": tr["verified_fingerprint"],
        "verified_uncommitted": tr["verified_uncommitted"],
        "fix_round": 0,
        "updated_at": "2026-11-29T04:00:00Z"
    }]
}
with open(sp, "w", encoding="utf-8", newline="\n") as fh:
    json.dump(st, fh, indent=2)
PY
  res_ub="$(resolve_verified_resume "$state_ub" "wave-1" "specs/001/tasks.md")"
  printf '%s\n' "$res_ub" | grep -q '"valid":true'

  printf 'x = 2\n' > src/unborn.py
  if resolve_verified_resume "$state_ub" "wave-1" "specs/001/tasks.md" >/dev/null; then
    echo "ASSERT FAILED: expected unborn Git repo to fail after modifying src/unborn.py" >&2
    exit 1
  fi
  st_ub="$("$PY_BIN" -c 'import json,sys; st=json.load(open(sys.argv[1])); w=st["waves"][0]; print(w["status"], w["verified_fingerprint"])' "$state_ub_py" | tr -d '\r')"
  assert_eq "$st_ub" "integrated None" "unborn Git repo edit downgrades to integrated"
)

echo "[Bash] Testing R2 per-worker integration & empty cherry-pick prevention..."
R2_GIT="${TMP_BASE}/r2_git"
mkdir -p "${R2_GIT}/src"
(
  cd "${R2_GIT}"
  git init -b main >/dev/null
  git config user.email "test@example.com"
  git config user.name "Test"
  printf '.specify/.team-implement-state.json\n' > .gitignore
  printf 'base\n' > src/a.txt
  printf 'base\n' > src/b.txt
  git add .
  git commit -m "base" >/dev/null
  base_sha="$(git rev-parse HEAD)"

  git checkout -b speckit/wave-1-w1 >/dev/null 2>&1
  printf 'w1_c1\n' > src/a.txt
  git add src/a.txt
  git commit -m "w1 commit 1" >/dev/null
  printf 'w1_c2\n' >> src/a.txt
  git add src/a.txt
  git commit -m "w1 commit 2" >/dev/null

  git checkout -b speckit/wave-1-w2 "$base_sha" >/dev/null 2>&1
  printf 'w2_c1\n' > src/b.txt
  git add src/b.txt
  git commit -m "w2 commit 1" >/dev/null

  git checkout main >/dev/null 2>&1
  # Simulate crash: w1 commit 1 already cherry-picked, w2 already merged, state still "dispatched"
  c1="$(git rev-list --reverse "${base_sha}..speckit/wave-1-w1" | head -n 1)"
  git cherry-pick "$c1" >/dev/null 2>&1
  git merge --no-ff -m "merge w2" speckit/wave-1-w2 >/dev/null 2>&1

  mkdir -p "${R2_GIT}/.specify"
  state_r2="${R2_GIT}/.specify/.team-implement-state.json"
  state_r2_py="$(host_path "$state_r2")"
  "$PY_BIN" - "$state_r2_py" "$base_sha" <<'PY'
import json, sys
sp, base_sha = sys.argv[1:]
st = {
    "version": "1.3.2",
    "feature_dir": "specs/001",
    "tasks_file": "specs/001/tasks.md",
    "isolation_mode": "branch",
    "updated_at": "2026-11-29T04:00:00Z",
    "waves": [{
        "wave_id": "wave-1",
        "task_ids": ["T001", "T002"],
        "base_sha": base_sha,
        "integrated_sha": None,
        "status": "dispatched",
        "worker_branches": ["speckit/wave-1-w1", "speckit/wave-1-w2"],
        "worker_commits": {},
        "integrated_workers": [],
        "fix_round": 0,
        "updated_at": "2026-11-29T04:00:00Z"
    }]
}
with open(sp, "w", encoding="utf-8", newline="\n") as fh:
    json.dump(st, fh, indent=2)
PY

  integrate_wave_workers "$state_r2" "wave-1"
  summary_r2="$("$PY_BIN" -c 'import json,sys; w=json.load(open(sys.argv[1]))["waves"][0]; print(w["status"], len(w["integrated_workers"]), len(w["worker_commits"]["speckit/wave-1-w1"]), len(w["worker_commits"]["speckit/wave-1-w2"]))' "$state_r2_py" | tr -d '\r')"
  assert_eq "$summary_r2" "integrated 2 2 1" "R2 integrate_wave_workers reconciles partial cherry-pick + merge without empty cherry-pick error"
  grep -q 'w1_c2' src/a.txt
  grep -q 'w2_c1' src/b.txt
)

echo "[Bash] Testing Node.js JSON runtime fallback (_speckit_json_runtime -> node)..."
if [ "$HAS_NODE" -eq 1 ]; then
NODE_RT_DIR="${TMP_BASE}/node_rt"
mkdir -p "${NODE_RT_DIR}/nongit/specs/001" "${NODE_RT_DIR}/nongit/src" "${NODE_RT_DIR}/git/src" "${NODE_RT_DIR}/git/specs/001"
(
  # Mask python3/python so _speckit_json_runtime selects node
  python3() { return 127; }
  python() { return 127; }
  assert_eq "$(_speckit_json_runtime)" "node" "_speckit_json_runtime selects node when python3/python are unavailable"

  # Node fallback R1 on Non-Git (0 wave_files)
  cd "${NODE_RT_DIR}/nongit"
  printf 'print("ng")\n' > src/app.py
  printf '# Tasks\n- [ ] T001\n' > specs/001/tasks.md
  mkdir -p .specify
  state_nng="${NODE_RT_DIR}/nongit/.specify/.team-implement-state.json"
  state_nng_js="$(host_path "$state_nng")"
  trace_nng="$(capture_verified_trace "" "specs/001/tasks.md")"
  "$PY_EXE" - "$state_nng_js" "$trace_nng" <<'PY'
import json, pathlib, sys
sp, trace_str = sys.argv[1:]
tr = json.loads(trace_str)
st = {
    "version": "1.3.2",
    "feature_dir": "specs/001",
    "tasks_file": "specs/001/tasks.md",
    "isolation_mode": "inherit",
    "updated_at": "2026-11-29T04:00:00Z",
    "waves": [{
        "wave_id": "wave-1",
        "task_ids": ["T001"],
        "base_sha": None,
        "integrated_sha": None,
        "status": "verified",
        "worker_branches": [],
        "worker_commits": {},
        "integrated_workers": [],
        "wave_files": tr["wave_files"],
        "verified_head_sha": tr["verified_head_sha"],
        "verified_fingerprint": tr["verified_fingerprint"],
        "verified_uncommitted": tr["verified_uncommitted"],
        "fix_round": 0,
        "updated_at": "2026-11-29T04:00:00Z",
    }],
}
pathlib.Path(sp).write_text(json.dumps(st, indent=2) + "\n", encoding="utf-8", newline="\n")
PY
  res_nng="$(resolve_verified_resume "$state_nng" "wave-1" "specs/001/tasks.md")"
  printf '%s\n' "$res_nng" | grep -q '"valid":true'
  printf 'print("ng_mutated")\n' > src/app.py
  if resolve_verified_resume "$state_nng" "wave-1" "specs/001/tasks.md" >/dev/null; then
    echo "ASSERT FAILED: expected node fallback GIT|NONE to downgrade on file edit" >&2
    exit 1
  fi
  st_nng_after="$("$PY_EXE" -c 'import json,sys; w=json.load(open(sys.argv[1], encoding="utf-8"))["waves"][0]; print(w["status"], "null" if w["verified_fingerprint"] is None else w["verified_fingerprint"])' "$state_nng_js" | tr -d '\r')"
  assert_eq "$st_nng_after" "integrated null" "node fallback GIT|NONE edit downgrades to integrated"

  # Node fallback R2 + R1 on Git repo
  cd "${NODE_RT_DIR}/git"
  git init -b main >/dev/null
  git config user.email "test@example.com"
  git config user.name "Test"
  printf '.specify/.team-implement-state.json\n' > .gitignore
  printf 'base\n' > src/a.txt
  printf '# Tasks\n- [ ] T001\n' > specs/001/tasks.md
  git add .
  git commit -m "base" >/dev/null
  base_n="$(git rev-parse HEAD)"

  git checkout -b speckit/wave-1-w1 >/dev/null 2>&1
  printf 'w1\n' > src/a.txt
  git add src/a.txt
  git commit -m "w1" >/dev/null
  git checkout main >/dev/null 2>&1
  git cherry-pick speckit/wave-1-w1 >/dev/null 2>&1

  mkdir -p .specify
  state_ngit="${NODE_RT_DIR}/git/.specify/.team-implement-state.json"
  state_ngit_js="$(host_path "$state_ngit")"
  "$PY_EXE" - "$state_ngit_js" "$base_n" <<'PY'
import json, pathlib, sys
sp, base_sha = sys.argv[1:]
st = {
    "version": "1.3.2",
    "feature_dir": "specs/001",
    "tasks_file": "specs/001/tasks.md",
    "isolation_mode": "branch",
    "updated_at": "2026-11-29T04:00:00Z",
    "waves": [{
        "wave_id": "wave-1",
        "task_ids": ["T001"],
        "base_sha": base_sha,
        "integrated_sha": None,
        "status": "dispatched",
        "worker_branches": ["speckit/wave-1-w1"],
        "worker_commits": {},
        "integrated_workers": [],
        "fix_round": 0,
        "updated_at": "2026-11-29T04:00:00Z",
    }],
}
pathlib.Path(sp).write_text(json.dumps(st, indent=2) + "\n", encoding="utf-8", newline="\n")
PY
  integrate_wave_workers "$state_ngit" "wave-1"
  int_n="$(git rev-parse HEAD)"
  trace_ngit="$(capture_verified_trace "$base_n" "specs/001/tasks.md" "src/a.txt")"
  "$PY_EXE" - "$state_ngit_js" "$int_n" "$trace_ngit" <<'PY'
import json, pathlib, sys
sp, int_sha, trace_str = sys.argv[1:]
st = json.loads(pathlib.Path(sp).read_text(encoding="utf-8"))
tr = json.loads(trace_str)
w = st["waves"][0]
w["status"] = "verified"
w["integrated_sha"] = int_sha
w["wave_files"] = tr["wave_files"]
w["verified_head_sha"] = tr["verified_head_sha"]
w["verified_fingerprint"] = tr["verified_fingerprint"]
w["verified_uncommitted"] = tr["verified_uncommitted"]
pathlib.Path(sp).write_text(json.dumps(st, indent=2) + "\n", encoding="utf-8", newline="\n")
PY
  res_ngit="$(resolve_verified_resume "$state_ngit" "wave-1" "specs/001/tasks.md")"
  printf '%s\n' "$res_ngit" | grep -q '"valid":true'
  git reset --hard "$base_n" >/dev/null
  if resolve_verified_resume "$state_ngit" "wave-1" "specs/001/tasks.md" >/dev/null; then
    echo "ASSERT FAILED: expected node fallback git reset to fail" >&2
    exit 1
  fi
  st_ngit_after="$("$PY_EXE" -c 'import json,sys; w=json.load(open(sys.argv[1], encoding="utf-8"))["waves"][0]; print(w["status"], len(w["integrated_workers"]), "null" if w["integrated_sha"] is None else w["integrated_sha"])' "$state_ngit_js" | tr -d '\r')"
  assert_eq "$st_ngit_after" "dispatched 0 null" "node fallback integrates idempotently and cleans integrated_workers on git reset downgrade"
)
else
  echo "[INFO] node not on PATH; skipping Node.js JSON runtime fallback sub-suite."
fi

echo "[Bash] Testing v1.3.2 R1+R3: Guarded abort, set -e inside if, and conflict state preservation..."
V132_R1_GIT="${TMP_BASE}/v132_r1_git"
mkdir -p "${V132_R1_GIT}/src"
(
  cd "${V132_R1_GIT}"
  git init -b main >/dev/null
  git config user.email "test@example.com"
  git config user.name "Test"
  git config core.autocrlf false
  printf '.specify/.team-implement-state.json\n' > .gitignore
  printf 'base\n' > src/shared.txt
  printf 'base\n' > src/clean.txt
  git add .
  git commit -m "base" >/dev/null
  r1_base="$(git rev-parse HEAD)"

  git checkout -b speckit/wave-1-w1 "$r1_base" >/dev/null 2>&1
  printf 'w1\n' > src/shared.txt
  git add src/shared.txt
  git commit -m "w1 conflict" >/dev/null
  w1_sha="$(git rev-parse HEAD)"

  git checkout -b speckit/wave-1-w2 "$r1_base" >/dev/null 2>&1
  printf 'w2\n' > src/clean.txt
  git add src/clean.txt
  git commit -m "w2 clean" >/dev/null

  git checkout -b user/external "$r1_base" >/dev/null 2>&1
  printf 'ext\n' > src/shared.txt
  git add src/shared.txt
  git commit -m "external commit" >/dev/null

  git checkout main >/dev/null 2>&1
  printf 'main_edit\n' > src/shared.txt
  git add src/shared.txt
  git commit -m "main edit" >/dev/null

  mkdir -p "${V132_R1_GIT}/.specify"
  state_v132_r1="${V132_R1_GIT}/.specify/.team-implement-state.json"
  state_v132_r1_py="$(host_path "$state_v132_r1")"
  "$PY_BIN" - "$state_v132_r1_py" "$r1_base" <<'PY'
import json, sys
sp, base_sha = sys.argv[1:]
st = {
    "version": "1.3.2",
    "feature_dir": "specs/001",
    "tasks_file": "specs/001/tasks.md",
    "isolation_mode": "branch",
    "updated_at": "2026-11-29T07:00:00Z",
    "waves": [{
        "wave_id": "wave-1",
        "task_ids": ["T001", "T002"],
        "base_sha": base_sha,
        "integrated_sha": None,
        "status": "dispatched",
        "worker_branches": ["speckit/wave-1-w2", "speckit/wave-1-w1"],
        "worker_commits": {},
        "integrated_workers": [],
        "fix_round": 0,
        "updated_at": "2026-11-29T07:00:00Z"
    }]
}
with open(sp, "w", encoding="utf-8", newline="\n") as fh:
    json.dump(st, fh, indent=2)
PY

  # (a) External MERGE_HEAD + missing wave_id under set -e inside if -> must NOT abort
  git merge user/external >/dev/null 2>&1 || true
  [ -f .git/MERGE_HEAD ]
  if integrate_wave_workers "$state_v132_r1" "missing-wave" >/dev/null 2>&1; then
    echo "ASSERT FAILED: missing wave_id should fail" >&2
    exit 1
  fi
  [ -f .git/MERGE_HEAD ] || { echo "ASSERT FAILED: missing wave_id aborted MERGE_HEAD" >&2; exit 1; }
  if integrate_wave_workers "$state_v132_r1" "wave-1" >/dev/null 2>&1; then
    echo "ASSERT FAILED: external MERGE_HEAD should fail" >&2
    exit 1
  fi
  [ -f .git/MERGE_HEAD ] || { echo "ASSERT FAILED: external MERGE_HEAD was aborted" >&2; exit 1; }
  git merge --abort >/dev/null 2>&1

  # (b) Resolved + staged wave CHERRY_PICK_HEAD -> must NOT abort
  git cherry-pick speckit/wave-1-w1 >/dev/null 2>&1 || true
  [ -f .git/CHERRY_PICK_HEAD ]
  printf 'user_staged\n' > src/shared.txt
  git add src/shared.txt
  if integrate_wave_workers "$state_v132_r1" "wave-1" >/dev/null 2>&1; then
    echo "ASSERT FAILED: staged wave CHERRY_PICK_HEAD should fail without aborting" >&2
    exit 1
  fi
  [ -f .git/CHERRY_PICK_HEAD ] || { echo "ASSERT FAILED: staged wave CHERRY_PICK_HEAD was aborted" >&2; exit 1; }
  assert_eq "$(cat src/shared.txt)" "user_staged" "staged conflict resolution preserved"
  git cherry-pick --abort >/dev/null 2>&1

  # (c) Unresolved wave CHERRY_PICK_HEAD -> aborts cleanly, integrates w2, then hits w1 conflict inside `if` under `set -e`
  git cherry-pick speckit/wave-1-w1 >/dev/null 2>&1 || true
  [ -f .git/CHERRY_PICK_HEAD ]
  err_file="${TMP_BASE}/r3_conflict_err.txt"
  rc_r3=0
  set -e
  if integrate_wave_workers "$state_v132_r1" "wave-1" 2>"$err_file"; then
    echo "ASSERT FAILED: expected integrate_wave_workers to fail on w1 conflict" >&2
    exit 1
  else
    rc_r3=$?
  fi
  assert_eq "$rc_r3" "1" "R3: integrate_wave_workers inside if under set -e returns 1 on conflict"
  grep -q "$w1_sha" "$err_file" || { echo "ASSERT FAILED: stderr missing failing SHA $w1_sha" >&2; cat "$err_file" >&2; exit 1; }
  grep -q "src/shared.txt" "$err_file" || { echo "ASSERT FAILED: stderr missing conflicted file src/shared.txt" >&2; cat "$err_file" >&2; exit 1; }
  assert_eq "$(cat src/clean.txt)" "w2" "R1: w2 integrated after unresolved wave CHERRY_PICK_HEAD aborted"
  r3_summary="$("$PY_BIN" -c 'import json,sys; w=json.load(open(sys.argv[1]))["waves"][0]; print(w["status"], ",".join(w["integrated_workers"]))' "$state_v132_r1_py" | tr -d '\r')"
  assert_eq "$r3_summary" "dispatched speckit/wave-1-w2" "R3: status remains dispatched and failing w1 excluded from integrated_workers"
  git cherry-pick --abort >/dev/null 2>&1
)

echo "[Bash] Testing v1.3.2 R2: Fix-round commit re-check & partial downgrade cleanup..."
V132_R2_GIT="${TMP_BASE}/v132_r2_git"
mkdir -p "${V132_R2_GIT}/src" "${V132_R2_GIT}/specs/001"
(
  cd "${V132_R2_GIT}"
  git init -b main >/dev/null
  git config user.email "test@example.com"
  git config user.name "Test"
  git config core.autocrlf false
  printf '.specify/.team-implement-state.json\n' > .gitignore
  printf 'base\n' > src/w1.txt
  printf 'base\n' > src/w2.txt
  printf '# Tasks\n- [ ] T001\n- [ ] T002\n' > specs/001/tasks.md
  git add .
  git commit -m "base" >/dev/null
  r2_base="$(git rev-parse HEAD)"

  git checkout -b speckit/wave-1-w1 "$r2_base" >/dev/null 2>&1
  printf 'w1_v1\n' > src/w1.txt
  git add src/w1.txt
  git commit -m "w1 v1" >/dev/null

  git checkout -b speckit/wave-1-w2 "$r2_base" >/dev/null 2>&1
  printf 'w2_v1\n' > src/w2.txt
  git add src/w2.txt
  git commit -m "w2 v1" >/dev/null

  git checkout main >/dev/null 2>&1
  mkdir -p .specify
  state_v132_r2="${V132_R2_GIT}/.specify/.team-implement-state.json"
  state_v132_r2_py="$(host_path "$state_v132_r2")"
  "$PY_BIN" - "$state_v132_r2_py" "$r2_base" <<'PY'
import json, sys
sp, base_sha = sys.argv[1:]
st = {
    "version": "1.3.2",
    "feature_dir": "specs/001",
    "tasks_file": "specs/001/tasks.md",
    "isolation_mode": "branch",
    "updated_at": "2026-11-29T07:00:00Z",
    "waves": [{
        "wave_id": "wave-1",
        "task_ids": ["T001", "T002"],
        "base_sha": base_sha,
        "integrated_sha": None,
        "status": "dispatched",
        "worker_branches": ["speckit/wave-1-w1", "speckit/wave-1-w2"],
        "worker_commits": {},
        "integrated_workers": [],
        "fix_round": 0,
        "updated_at": "2026-11-29T07:00:00Z"
    }]
}
with open(sp, "w", encoding="utf-8", newline="\n") as fh:
    json.dump(st, fh, indent=2)
PY

  integrate_wave_workers "$state_v132_r2" "wave-1"
  after_w1_head="$(git rev-parse HEAD~1)"

  # Add fix-round commit to w1 while w1 is already in integrated_workers & HEAD != base_sha
  git checkout speckit/wave-1-w1 >/dev/null 2>&1
  printf 'w1_v2_fix\n' > src/w1.txt
  git add src/w1.txt
  git commit -m "w1 fix" >/dev/null
  git checkout main >/dev/null 2>&1

  integrate_wave_workers "$state_v132_r2" "wave-1"
  assert_eq "$(cat src/w1.txt)" "w1_v2_fix" "R2: fix-round commit applied even though w1 was already in integrated_workers"

  # Partial reset test (Python runtime): keep w1_v1 at HEAD, drop w2_v1
  git branch -f speckit/wave-1-w1 "$after_w1_head" >/dev/null 2>&1
  git reset --hard "$after_w1_head" >/dev/null 2>&1
  integrate_wave_workers "$state_v132_r2" "wave-1"
  int_r2="$(git rev-parse HEAD)"
  tr_r2="$(capture_verified_trace "$r2_base" "specs/001/tasks.md" "src/w1.txt" "src/w2.txt")"
  "$PY_BIN" - "$state_v132_r2_py" "$int_r2" "$tr_r2" <<'PY'
import json, sys
sp, int_sha, tr_str = sys.argv[1:]
with open(sp, "r", encoding="utf-8") as fh:
    st = json.load(fh)
tr = json.loads(tr_str)
w = st["waves"][0]
w["status"] = "verified"
w["integrated_sha"] = int_sha
w["wave_files"] = tr["wave_files"]
w["verified_head_sha"] = tr["verified_head_sha"]
w["verified_fingerprint"] = tr["verified_fingerprint"]
w["verified_uncommitted"] = tr["verified_uncommitted"]
with open(sp, "w", encoding="utf-8", newline="\n") as fh:
    json.dump(st, fh, indent=2)
PY
  git reset --hard "$after_w1_head" >/dev/null 2>&1
  if resolve_verified_resume "$state_v132_r2" "wave-1" "specs/001/tasks.md" >/dev/null; then
    echo "ASSERT FAILED: expected resolve_verified_resume to fail after partial reset" >&2
    exit 1
  fi
  r2_partial="$("$PY_BIN" -c 'import json,sys; w=json.load(open(sys.argv[1]))["waves"][0]; print(w["status"], ",".join(w["integrated_workers"]), "speckit/wave-1-w2" in w["worker_commits"])' "$state_v132_r2_py" | tr -d '\r')"
  assert_eq "$r2_partial" "dispatched speckit/wave-1-w1 False" "R2(Python): partial reset keeps applied w1 and drops unapplied w2"
)

echo "[Bash] Testing v1.3.2 R4: Verbatim whitespace-sensitive patch-id ('a b' vs 'ab')..."
V132_R4_GIT="${TMP_BASE}/v132_r4_git"
mkdir -p "${V132_R4_GIT}/src"
(
  cd "${V132_R4_GIT}"
  git init -b main >/dev/null
  git config user.email "test@example.com"
  git config user.name "Test"
  git config core.autocrlf false
  printf '.specify/.team-implement-state.json\n' > .gitignore
  printf 'val=old\n' > src/ws.txt
  printf 'c1\nc2\nc3\nold_line\n' > src/shift.txt
  git add .
  git commit -m "base" >/dev/null
  r4_base="$(git rev-parse HEAD)"

  git checkout -b speckit/wave-1-w1 "$r4_base" >/dev/null 2>&1
  printf 'val=a b\n' > src/ws.txt
  git add src/ws.txt
  git commit -m "w1 space change" >/dev/null
  w1_space_sha="$(git rev-parse HEAD)"

  git checkout -b speckit/wave-1-w2 "$r4_base" >/dev/null 2>&1
  printf 'c1\nc2\nc3\na b\n' > src/shift.txt
  git add src/shift.txt
  git commit -m "w2 shiftable" >/dev/null

  git checkout main >/dev/null 2>&1
  printf 'val=ab\n' > src/ws.txt
  git add src/ws.txt
  git commit -m "main ab" >/dev/null
  printf 'header\nc1\nc2\nc3\nold_line\n' > src/shift.txt
  git add src/shift.txt
  git commit -m "shift header" >/dev/null
  printf 'header\nc1\nc2\nc3\na b\n' > src/shift.txt
  git add src/shift.txt
  git commit -m "shifted w2 cherry-pick" >/dev/null

  git cherry -v HEAD speckit/wave-1-w1 "$r4_base" | grep -q "^- ${w1_space_sha}"

  mkdir -p .specify
  state_v132_r4="${V132_R4_GIT}/.specify/.team-implement-state.json"
  state_v132_r4_py="$(host_path "$state_v132_r4")"
  "$PY_BIN" - "$state_v132_r4_py" "$r4_base" <<'PY'
import json, sys
sp, base_sha = sys.argv[1:]
st = {
    "version": "1.3.2",
    "feature_dir": "specs/001",
    "tasks_file": "specs/001/tasks.md",
    "isolation_mode": "branch",
    "updated_at": "2026-11-29T07:00:00Z",
    "waves": [{
        "wave_id": "wave-1",
        "task_ids": ["T001", "T002"],
        "base_sha": base_sha,
        "integrated_sha": None,
        "status": "dispatched",
        "worker_branches": ["speckit/wave-1-w2", "speckit/wave-1-w1"],
        "worker_commits": {},
        "integrated_workers": [],
        "fix_round": 0,
        "updated_at": "2026-11-29T07:00:00Z"
    }]
}
with open(sp, "w", encoding="utf-8", newline="\n") as fh:
    json.dump(st, fh, indent=2)
PY

  # (a) w1 MUST NOT be skipped despite '-' in git cherry -v; cherry-pick catches conflict
  r4_err="${TMP_BASE}/r4_err.txt"
  if integrate_wave_workers "$state_v132_r4" "wave-1" 2>"$r4_err"; then
    echo "ASSERT FAILED: expected 'a b' vs 'ab' to attempt cherry-pick and fail on conflict" >&2
    exit 1
  fi
  grep -q "$w1_space_sha" "$r4_err"
  grep -q "src/ws.txt" "$r4_err"
  git cherry-pick --abort >/dev/null 2>&1

  # (b) Revert ws.txt to val=old -> git cherry STILL marks w1 with '-', verbatim check applies w1 cleanly
  printf 'val=old\n' > src/ws.txt
  git add src/ws.txt
  git commit -m "revert ws" >/dev/null
  git cherry -v HEAD speckit/wave-1-w1 "$r4_base" | grep -q "^- ${w1_space_sha}"
  integrate_wave_workers "$state_v132_r4" "wave-1"
  assert_eq "$(cat src/ws.txt)" "val=a b" "R4: 'a b' applied cleanly when base reverted after 'ab' commit"
)

echo "[Bash] Testing v1.3.2 R4-empty: --allow-empty worker commits in integrate_wave_workers & resolve_verified_resume..."
V132_EMPTY_GIT="${TMP_BASE}/v132_empty_git"
mkdir -p "${V132_EMPTY_GIT}/src" "${V132_EMPTY_GIT}/specs/001"
(
  cd "${V132_EMPTY_GIT}"
  git init -b main >/dev/null
  git config user.email "test@example.com"
  git config user.name "Test"
  git config core.autocrlf false
  printf '.specify/.team-implement-state.json\n' > .gitignore
  printf 'base\n' > src/a.txt
  printf 'base\n' > src/b.txt
  printf '# Tasks\n- [ ] T001\n- [ ] T002\n- [ ] T003\n' > specs/001/tasks.md
  git add .
  git commit -m "base" >/dev/null
  empty_base="$(git rev-parse HEAD)"

  git checkout -b speckit/wave-1-w-empty "$empty_base" >/dev/null 2>&1
  git commit --allow-empty -m "empty marker" >/dev/null
  empty_sha="$(git rev-parse HEAD)"

  git checkout -b speckit/wave-1-w-mixed "$empty_base" >/dev/null 2>&1
  printf 'real_v1\n' > src/a.txt
  git add src/a.txt
  git commit -m "mixed real" >/dev/null
  git commit --allow-empty -m "mixed empty" >/dev/null

  git checkout -b speckit/wave-1-w-drop "$empty_base" >/dev/null 2>&1
  printf 'drop_v1\n' > src/b.txt
  git add src/b.txt
  git commit -m "drop real" >/dev/null

  git checkout main >/dev/null 2>&1
  git cherry -v HEAD speckit/wave-1-w-empty "$empty_base" | grep -q "^+ ${empty_sha}"

  mkdir -p .specify
  state_empty="${V132_EMPTY_GIT}/.specify/.team-implement-state.json"
  state_empty_py="$(host_path "$state_empty")"
  "$PY_BIN" - "$state_empty_py" "$empty_base" <<'PY'
import json, sys
sp, base_sha = sys.argv[1:]
st = {
    "version": "1.3.2",
    "feature_dir": "specs/001",
    "tasks_file": "specs/001/tasks.md",
    "isolation_mode": "branch",
    "updated_at": "2026-11-29T07:00:00Z",
    "waves": [{
        "wave_id": "wave-1",
        "task_ids": ["T001", "T002", "T003"],
        "base_sha": base_sha,
        "integrated_sha": None,
        "status": "dispatched",
        "worker_branches": ["speckit/wave-1-w-empty", "speckit/wave-1-w-mixed", "speckit/wave-1-w-drop"],
        "worker_commits": {},
        "integrated_workers": [],
        "fix_round": 0,
        "updated_at": "2026-11-29T07:00:00Z"
    }]
}
with open(sp, "w", encoding="utf-8", newline="\n") as fh:
    json.dump(st, fh, indent=2)
PY

  integrate_wave_workers "$state_empty" "wave-1"
  [ ! -f .git/CHERRY_PICK_HEAD ] || { echo "ASSERT FAILED: dangling CHERRY_PICK_HEAD after --allow-empty" >&2; exit 1; }
  assert_eq "$(cat src/a.txt)" "real_v1" "R4-empty: mixed real commit applied"
  assert_eq "$(cat src/b.txt)" "drop_v1" "R4-empty: drop commit applied"
  empty_int_summary="$("$PY_BIN" -c 'import json,sys; w=json.load(open(sys.argv[1]))["waves"][0]; print(w["status"], len(w["integrated_workers"]))' "$state_empty_py" | tr -d '\r')"
  assert_eq "$empty_int_summary" "integrated 3" "R4-empty: status=integrated and all 3 workers recorded"

  int_empty_head="$(git rev-parse HEAD)"
  tr_empty="$(capture_verified_trace "$empty_base" "specs/001/tasks.md" "src/a.txt" "src/b.txt")"
  "$PY_BIN" - "$state_empty_py" "$int_empty_head" "$tr_empty" <<'PY'
import json, sys
sp, int_sha, tr_str = sys.argv[1:]
with open(sp, "r", encoding="utf-8") as fh:
    st = json.load(fh)
tr = json.loads(tr_str)
w = st["waves"][0]
w["status"] = "verified"
w["integrated_sha"] = int_sha
w["wave_files"] = tr["wave_files"]
w["verified_head_sha"] = tr["verified_head_sha"]
w["verified_fingerprint"] = tr["verified_fingerprint"]
w["verified_uncommitted"] = tr["verified_uncommitted"]
with open(sp, "w", encoding="utf-8", newline="\n") as fh:
    json.dump(st, fh, indent=2)
PY

  git reset --hard HEAD~1 >/dev/null 2>&1
  if resolve_verified_resume "$state_empty" "wave-1" "specs/001/tasks.md" >/dev/null; then
    echo "ASSERT FAILED: expected resolve_verified_resume to fail after reset" >&2
    exit 1
  fi
  empty_down_summary="$("$PY_BIN" -c 'import json,sys; w=json.load(open(sys.argv[1]))["waves"][0]; iw=w["integrated_workers"]; print(w["status"], "speckit/wave-1-w-empty" in iw, "speckit/wave-1-w-mixed" in iw, "speckit/wave-1-w-drop" in iw)' "$state_empty_py" | tr -d '\r')"
  assert_eq "$empty_down_summary" "dispatched True True False" "R4-empty: resolve_verified_resume retains empty & mixed-empty branches as applied and drops unapplied branch"

  integrate_wave_workers "$state_empty" "wave-1"
  [ ! -f .git/CHERRY_PICK_HEAD ] || { echo "ASSERT FAILED: dangling CHERRY_PICK_HEAD on re-integration" >&2; exit 1; }
  assert_eq "$(cat src/b.txt)" "drop_v1" "R4-empty: dropped branch re-integrated cleanly after downgrade"
)

echo "[Bash] Testing AUD-031 git worktree + binary commit worker integration & AUD-024 UTF-8 conflict path..."
WT_BIN_GIT="${TMP_BASE}/wt_bin_git"
mkdir -p "${WT_BIN_GIT}/assets"
(
  cd "${WT_BIN_GIT}"
  git init -b main >/dev/null
  git config user.email "test@example.com"
  git config user.name "Test"
  git config core.autocrlf false
  printf '.specify/.team-implement-state.json\n.specify/.worktrees/\n' > .gitignore
  printf 'base\n' > README.txt
  git add .
  git commit -m "base" >/dev/null
  wt_base="$(git rev-parse HEAD)"

  git worktree add -b speckit/wave-1-wt .specify/.worktrees/w1 "$wt_base" >/dev/null 2>&1
  mkdir -p .specify/.worktrees/w1/assets
  printf '\x89PNG\r\n\x1a\n\x00\x01\x02\xfe\xffB' > .specify/.worktrees/w1/assets/sample.bin
  (
    cd .specify/.worktrees/w1
    git add assets/sample.bin
    git commit -m "add binary asset in worktree" >/dev/null
  )

  mkdir -p .specify
  wt_state="${WT_BIN_GIT}/.specify/.team-implement-state.json"
  wt_state_py="$(host_path "$wt_state")"
  "$PY_BIN" - "$wt_state_py" "$wt_base" <<'PY'
import json, sys
sp, base_sha = sys.argv[1:]
st = {
    "version": "1.7.0",
    "feature_dir": "specs/001",
    "tasks_file": "specs/001/tasks.md",
    "isolation_mode": "branch",
    "updated_at": "2026-12-25T00:00:00Z",
    "waves": [{
        "wave_id": "wave-1",
        "task_ids": ["T001"],
        "base_sha": base_sha,
        "integrated_sha": None,
        "status": "dispatched",
        "worker_branches": ["speckit/wave-1-wt"],
        "worker_commits": {},
        "integrated_workers": [],
        "fix_round": 0,
        "updated_at": "2026-12-25T00:00:00Z"
    }]
}
with open(sp, "w", encoding="utf-8", newline="\n") as fh:
    json.dump(st, fh, indent=2)
PY

  integrate_wave_workers "$wt_state" "wave-1"
  cmp -s assets/sample.bin .specify/.worktrees/w1/assets/sample.bin || { echo "ASSERT FAILED: AUD-031 binary asset bytes differ after worktree integration" >&2; exit 1; }
  integrate_wave_workers "$wt_state" "wave-1"
  wt_st_after="$("$PY_BIN" -c 'import json,sys; print(json.load(open(sys.argv[1]))["waves"][0]["status"])' "$wt_state_py" | tr -d '\r')"
  assert_eq "$wt_st_after" "integrated" "AUD-031(worktree+bin): worktree binary commit integrates idempotently"
  git worktree remove --force .specify/.worktrees/w1 >/dev/null 2>&1

  # AUD-024: UTF-8 filename conflict preserves UTF-8 diagnostics without mojibake
  utf8_name="$(printf 'src/t\xc3\xa0i_li\xe1\xbb\x87u.txt')"
  mkdir -p src
  printf 'v0\n' > "$utf8_name"
  git add "$utf8_name"
  git commit -m "add utf8 file" >/dev/null
  u_base="$(git rev-parse HEAD)"
  git checkout -b speckit/wave-2-utf8 "$u_base" >/dev/null 2>&1
  printf 'worker_utf8\n' > "$utf8_name"
  git add "$utf8_name"
  git commit -m "worker utf8 edit" >/dev/null
  git checkout main >/dev/null 2>&1
  printf 'main_utf8\n' > "$utf8_name"
  git add "$utf8_name"
  git commit -m "main utf8 edit" >/dev/null
  "$PY_BIN" - "$wt_state_py" "$u_base" <<'PY'
import json, sys
sp, base_sha = sys.argv[1:]
st = {
    "version": "1.7.0",
    "feature_dir": "specs/001",
    "tasks_file": "specs/001/tasks.md",
    "isolation_mode": "branch",
    "updated_at": "2026-12-25T00:00:00Z",
    "waves": [{
        "wave_id": "wave-2",
        "task_ids": ["T002"],
        "base_sha": base_sha,
        "integrated_sha": None,
        "status": "dispatched",
        "worker_branches": ["speckit/wave-2-utf8"],
        "worker_commits": {},
        "integrated_workers": [],
        "fix_round": 0,
        "updated_at": "2026-12-25T00:00:00Z"
    }]
}
with open(sp, "w", encoding="utf-8", newline="\n") as fh:
    json.dump(st, fh, indent=2)
PY
  u_err="${TMP_BASE}/utf8_conflict_err.txt"
  if integrate_wave_workers "$wt_state" "wave-2" 2>"$u_err"; then
    echo "ASSERT FAILED: AUD-024 expected UTF-8 conflict to fail" >&2
    exit 1
  fi
  grep -Fq "$utf8_name" "$u_err" || { echo "ASSERT FAILED: AUD-024 UTF-8 conflict path missing from diagnostics" >&2; cat "$u_err" >&2; exit 1; }
  git cherry-pick --abort >/dev/null 2>&1
)

echo "[Bash] Testing v1.4.0 Autoloop helpers (Python + Node fallback)..."
AUTO_DIR="${TMP_BASE}/autoloop_bash"
mkdir -p "${AUTO_DIR}/git/specs/001/checklists" "${AUTO_DIR}/git/src" "${AUTO_DIR}/git/.specify" "${AUTO_DIR}/nongit/specs/001" "${AUTO_DIR}/nongit/src" "${AUTO_DIR}/nongit/.specify"

run_autoloop_bash_suite() {
  local label="$1"
  local base="$2"
  local git_d="${base}/git"
  local ng_d="${base}/nongit"

  (
    cd "$git_d"
    local ws1 ws2 ws3 fp1 fp2 fp3
    ws1="$(autoloop_workspace_status "specs/001/tasks.md" "$git_d")"
    fp1="$("$PY_EXE" -c 'import json,sys; o=json.loads(sys.argv[1]); print("|".join([",".join(o["open_task_ids"]),",".join(o["checked_task_ids"]),str(o["max_task_num"]),str(o["max_phase_num"]),o["code_fingerprint"]]))' "$ws1" | tr -d '\r')"
    printf '%s\n' "$fp1" | grep -q '^T002,T003|T001|3|2|'
    local hash1="${fp1##*|}"

    printf '## Phase 1\n- [X] T001 Init\n## Phase 2\n- [X] T002 Build\n- [ ] T003 Test\n## Phase 3: Convergence\n- [ ] T004 Fix\n' > specs/001/tasks.md
    printf '%s\n' '- [ ] Reopen' > specs/001/checklists/ux.md
    printf '{"k":1}\n' > .specify/.autoloop-state.json
    ws2="$(autoloop_workspace_status "specs/001/tasks.md" "$git_d")"
    fp2="$("$PY_EXE" -c 'import json,sys; print(json.loads(sys.argv[1])["code_fingerprint"])' "$ws2" | tr -d '\r')"
    assert_eq "$fp2" "$hash1" "${label}(Git): tasks.md and .autoloop-state.json do not change code_fingerprint"
    tsha_diff="$("$PY_EXE" -c 'import json,sys; a=json.loads(sys.argv[1]); b=json.loads(sys.argv[2]); print(str(a["tasks_sha256"]!=b["tasks_sha256"]).lower()+"|"+str(a["checklists_sha256"]!=b["checklists_sha256"]).lower())' "$ws1" "$ws2" | tr -d '\r')"
    assert_eq "$tsha_diff" "true|true" "${label}(Git): tasks_sha256 and checklists_sha256 detect edits to tasks.md and checklists"

    printf 'def f(): return 99\n' > src/app.py
    ws3="$(autoloop_workspace_status "specs/001/tasks.md" "$git_d")"
    fp3="$("$PY_EXE" -c 'import json,sys; print(json.loads(sys.argv[1])["code_fingerprint"])' "$ws3" | tr -d '\r')"
    if [ "$fp3" = "$hash1" ]; then
      echo "ASSERT FAILED: ${label}(Git): editing src/app.py did not change code_fingerprint" >&2
      exit 1
    fi

    # Non-Git check
    local nws1 nws2 nws3 nh1 nh2 nh3
    nws1="$(autoloop_workspace_status "specs/001/tasks.md" "$ng_d")"
    nh1="$("$PY_EXE" -c 'import json,sys; print(json.loads(sys.argv[1])["code_fingerprint"])' "$nws1" | tr -d '\r')"
    printf '{"a":1}\n' > "${ng_d}/.specify/.autoloop-state.json"
    printf '## Phase 1\n- [X] T001 Done\n' > "${ng_d}/specs/001/tasks.md"
    nws2="$(autoloop_workspace_status "specs/001/tasks.md" "$ng_d")"
    nh2="$("$PY_EXE" -c 'import json,sys; print(json.loads(sys.argv[1])["code_fingerprint"])' "$nws2" | tr -d '\r')"
    assert_eq "$nh2" "$nh1" "${label}(Non-Git): tasks.md and .autoloop-state.json ignored in code_fingerprint"
    printf 'x = 42\n' > "${ng_d}/src/app.py"
    nws3="$(autoloop_workspace_status "specs/001/tasks.md" "$ng_d")"
    nh3="$("$PY_EXE" -c 'import json,sys; print(json.loads(sys.argv[1])["code_fingerprint"])' "$nws3" | tr -d '\r')"
    if [ "$nh3" = "$nh1" ]; then
      echo "ASSERT FAILED: ${label}(Non-Git): editing src/app.py did not change code_fingerprint" >&2
      exit 1
    fi

    # State machine: default 2-pass confirmation gate, --fast mode, missed-gap recovery, mutation reset, 4-field narrowing, & circuit breakers
    local st_h="${base}/st_happy.json"
    autoloop_init_state "$st_h" "specs/001" "specs/001/tasks.md" "single" 5 >/dev/null
    assert_eq "$(autoloop_step_state "$st_h" "tasks_appended" '["T001"]' '[]' '["T002"]' "fp1" "fp2" '["missing|HIGH|FR-001|missing-guard"]')" "continue" "${label}: happy pass 1 continues"
    assert_eq "$(autoloop_step_state "$st_h" "converged" '["T002"]' '[]' '[]' "fp2" "fp3" '[]')" "confirm_required" "${label}: happy primary clean audit requires confirmation pass"
    assert_eq "$(autoloop_step_state "$st_h" "converged" '[]' '[]' '[]' "fp3" "fp3" '[]')" "converged" "${label}: happy 2nd blind audit on same fp converges"

    local st_fast="${base}/st_fast.json"
    autoloop_init_state "$st_fast" "specs/001f" "specs/001f/tasks.md" "single" 5 --fast >/dev/null
    assert_eq "$(autoloop_step_state "$st_fast" "converged" '["T001"]' '[]' '[]' "fp1" "fp2" '[]')" "converged" "${label}: --fast converges on first clean audit"

    local st_heal="${base}/st_heal.json"
    autoloop_init_state "$st_heal" "specs/001h" "specs/001h/tasks.md" "single" 5 >/dev/null
    assert_eq "$(autoloop_step_state "$st_heal" "converged" '["T001"]' '[]' '[]' "fp1" "fp2" '[]')" "confirm_required" "${label}: heal primary clean returns confirm_required"
    assert_eq "$(autoloop_step_state "$st_heal" "tasks_appended" '[]' '[]' '["T002"]' "fp2" "fp2" '["missing|HIGH|FR-008|missing-edge"]')" "continue" "${label}: confirmation pass catching missed gap continues without false stall"

    local st_mut="${base}/st_mut.json"
    autoloop_init_state "$st_mut" "specs/001m" "specs/001m/tasks.md" "single" 2 >/dev/null
    assert_eq "$(autoloop_step_state "$st_mut" "tasks_appended" '["T001"]' '[]' '["T002"]' "fp1" "fp2" '["partial|HIGH|FR-003|missing-retry"]')" "continue" "${label}: mut iter 1 continues"
    assert_eq "$(autoloop_step_state "$st_mut" "converged" '["T002"]' '[]' '[]' "fp2" "fp3" '[]')" "confirm_required" "${label}: mut iter 2 primary clean requests confirm without max_iter halt"
    assert_eq "$(autoloop_step_state "$st_mut" "converged" '[]' '[]' '[]' "fp3" "fp4" '[]')" "confirm_required" "${label}: mut code change fp3->fp4 resets confirmation count"
    assert_eq "$(autoloop_step_state "$st_mut" "converged" '[]' '[]' '[]' "fp4" "fp4" '[]')" "converged" "${label}: mut 2nd clean pass on fp4 converges on max_iter boundary"

    local st_nar="${base}/st_narrow.json"
    autoloop_init_state "$st_nar" "specs/001n" "specs/001n/tasks.md" "single" 5 >/dev/null
    assert_eq "$(autoloop_step_state "$st_nar" "tasks_appended" '["T001"]' '[]' '["T002"]' "fp1" "fp2" '["partial|HIGH|FR-003|missing-retry"]')" "continue" "${label}: 4-field iter 1 continues"
    assert_eq "$(autoloop_step_state "$st_nar" "tasks_appended" '["T002"]' '[]' '["T003"]' "fp2" "fp3" '["partial|HIGH|FR-003|missing-backoff"]')" "continue" "${label}: 4-field narrowed gap-key continues"
    assert_eq "$(autoloop_step_state "$st_nar" "converged" '["T003"]' '[]' '[]' "fp3" "fp4" '[]')" "confirm_required" "${label}: 4-field iter 3 primary clean requests confirmation"
    assert_eq "$(autoloop_step_state "$st_nar" "tasks_appended" '[]' '[]' '["T004"]' "fp4" "fp4" '["partial|HIGH|FR-003|missing-backoff"]')" "halt:repeated_findings_oscillation" "${label}: confirmation catching repeated iter 2 gap halts oscillation"

    local st_ff="${base}/st_ff.json"
    autoloop_init_state "$st_ff" "specs/002" "specs/002/tasks.md" "team" 5 >/dev/null
    assert_eq "$(autoloop_step_state "$st_ff" "tasks_appended" '[]' '[]' '["T010"]' "fpA" "fpA" '["partial|HIGH|US1/AC1"]')" "continue" "${label}: iter-1 zero-open fast-forward continues"
    if autoloop_step_state "$st_ff" "converged" '["T010"]' '["T010"]' '["T010"]' "fpA" "fpB" '[]' >/dev/null 2>&1; then
      echo "ASSERT FAILED: ${label}: expected converged with open tasks to fail" >&2
      exit 1
    fi

    local st_cb1="${base}/st_cb1.json"
    autoloop_init_state "$st_cb1" "specs/003" "specs/003/tasks.md" "single" 5 >/dev/null
    assert_eq "$(autoloop_step_state "$st_cb1" "tasks_appended" '["T001"]' '[]' '["T002"]' "fp1" "fp2" '["unrequested|MEDIUM|src/extra.py"]')" "halt:human_decision_required" "${label}: CB1 human_decision_required"

    local st_cb2="${base}/st_cb2.json"
    autoloop_init_state "$st_cb2" "specs/004" "specs/004/tasks.md" "single" 5 >/dev/null
    assert_eq "$(autoloop_step_state "$st_cb2" "open_tasks_pending" '["T001"]' '["T001"]' '["T001"]' "fpS" "fpS" '["missing|HIGH|FR-001"]')" "halt:stalled_no_progress" "${label}: CB2 stalled_no_progress"

    local st_cb3="${base}/st_cb3.json"
    autoloop_init_state "$st_cb3" "specs/005" "specs/005/tasks.md" "single" 5 >/dev/null
    assert_eq "$(autoloop_step_state "$st_cb3" "tasks_appended" '["T001"]' '[]' '["T002"]' "fp1" "fp2" '["missing|HIGH|FR-009"]')" "continue" "${label}: CB3 iter 1 continues"
    assert_eq "$(autoloop_step_state "$st_cb3" "tasks_appended" '["T002"]' '[]' '["T003"]' "fp2" "fp3" '["missing|HIGH|FR-009"]')" "halt:repeated_findings_oscillation" "${label}: CB3 repeated_findings_oscillation"

    # AUD-005: 2-cycle A -> B -> A oscillation halts on iteration 3
    local st_osc2="${base}/st_osc2.json"
    autoloop_init_state "$st_osc2" "specs/005b" "specs/005b/tasks.md" "single" 5 >/dev/null
    assert_eq "$(autoloop_step_state "$st_osc2" "tasks_appended" '["T001"]' '[]' '["T002"]' "fp1" "fp2" '["partial|HIGH|FR-001|gap-a"]')" "continue" "${label}(AUD-005): 2-cycle iter 1 (A) continues"
    assert_eq "$(autoloop_step_state "$st_osc2" "tasks_appended" '["T002"]' '[]' '["T003"]' "fp2" "fp3" '["partial|HIGH|FR-002|gap-b"]')" "continue" "${label}(AUD-005): 2-cycle iter 2 (B) continues"
    assert_eq "$(autoloop_step_state "$st_osc2" "tasks_appended" '["T003"]' '[]' '["T004"]' "fp3" "fp4" '["partial|HIGH|FR-001|gap-a"]')" "halt:repeated_findings_oscillation" "${label}(AUD-005): 2-cycle iter 3 (A->B->A) halts oscillation"

    local st_cb4="${base}/st_cb4.json"
    autoloop_init_state "$st_cb4" "specs/006" "specs/006/tasks.md" "single" 2 >/dev/null
    assert_eq "$(autoloop_step_state "$st_cb4" "tasks_appended" '["T001"]' '[]' '["T002"]' "fp1" "fp2" '["missing|HIGH|FR-001"]')" "continue" "${label}: CB4 iter 1 continues"
    assert_eq "$(autoloop_step_state "$st_cb4" "tasks_appended" '["T002"]' '[]' '["T003"]' "fp2" "fp3" '["partial|MEDIUM|FR-002"]')" "halt:max_iterations_reached" "${label}: CB4 max_iterations_reached"
    # AUD-033: unchanged --max-iterations resume without --reset MUST fail with MAX_ITERATIONS_ALREADY_REACHED
    local max_err="${base}/max_reached_err.txt"
    if autoloop_init_state "$st_cb4" "specs/006" "specs/006/tasks.md" "single" 2 >/dev/null 2>"$max_err"; then
      echo "ASSERT FAILED: ${label}(AUD-033): expected unchanged max_iterations resume to fail" >&2
      exit 1
    fi
    grep -q "MAX_ITERATIONS_ALREADY_REACHED" "$max_err" || { echo "ASSERT FAILED: ${label}(AUD-033): missing MAX_ITERATIONS_ALREADY_REACHED" >&2; cat "$max_err" >&2; exit 1; }
    local resumed_json
    resumed_json="$(autoloop_init_state "$st_cb4" "specs/006" "specs/006/tasks.md" "single" 4)"
    assert_eq "$("$PY_EXE" -c 'import json,sys; print(json.loads(sys.argv[1])["current_iteration"])' "$resumed_json" | tr -d '\r')" "3" "${label}: resume from max_iterations_reached advances to 3"
    # AUD-024: ACTIVE_OTHER_FEATURE blocks switching while active
    local other_err="${base}/other_feat_err.txt"
    if autoloop_init_state "$st_cb4" "specs/999-other" "specs/999-other/tasks.md" "single" 4 >/dev/null 2>"$other_err"; then
      echo "ASSERT FAILED: ${label}(AUD-024): expected ACTIVE_OTHER_FEATURE to block switching" >&2
      exit 1
    fi
    grep -q "ACTIVE_OTHER_FEATURE" "$other_err" || { echo "ASSERT FAILED: ${label}(AUD-024): missing ACTIVE_OTHER_FEATURE" >&2; cat "$other_err" >&2; exit 1; }
    local reset_json
    reset_json="$(autoloop_init_state "$st_cb4" "specs/006" "specs/006/tasks.md" "single" 2 --reset)"
    assert_eq "$("$PY_EXE" -c 'import json,sys; print(json.loads(sys.argv[1])["current_iteration"])' "$reset_json" | tr -d '\r')" "1" "${label}(AUD-033): --reset resets current_iteration to 1"

    # AUD-018: MaxIterations > 20, 0, and non-ASCII digit '²' rejected with INVALID_MAX_ITERATIONS
    local st_b="${base}/st_bounds.json"
    local b_err="${base}/bounds_err.txt"
    local sup2
    sup2="$(printf '\xc2\xb2')"
    for bad_m in "0" "21" "100" "$sup2"; do
      if autoloop_init_state "$st_b" "specs/007" "specs/007/tasks.md" "single" "$bad_m" >/dev/null 2>"$b_err"; then
        echo "ASSERT FAILED: ${label}(AUD-018): expected max_iterations=${bad_m} to fail" >&2
        exit 1
      fi
      grep -q "INVALID_MAX_ITERATIONS" "$b_err" || { echo "ASSERT FAILED: ${label}(AUD-018): missing INVALID_MAX_ITERATIONS for ${bad_m}" >&2; cat "$b_err" >&2; exit 1; }
    done

    # AUD-019: awaiting_confirmation resets to running on external --code-fingerprint change OR --open-count > 0
    local st_aw="${base}/st_await.json"
    autoloop_init_state "$st_aw" "specs/008" "specs/008/tasks.md" "single" 5 >/dev/null
    assert_eq "$(autoloop_step_state "$st_aw" "converged" '["T001"]' '[]' '[]' "fp1" "fpClean" '[]')" "confirm_required" "${label}(AUD-019): enters awaiting_confirmation"
    local aw_keep aw_fp aw_open
    aw_keep="$(autoloop_init_state "$st_aw" "specs/008" "specs/008/tasks.md" "single" 5 --code-fingerprint "fpClean" --open-count 0)"
    assert_eq "$("$PY_EXE" -c 'import json,sys; o=json.loads(sys.argv[1]); print("|".join([str(o["status"]),str(o["consecutive_clean_audits"]),str(o["confirmed_code_fingerprint"])]))' "$aw_keep" | tr -d '\r')" "awaiting_confirmation|1|fpClean" "${label}(AUD-019): unchanged fp + open_count=0 preserves awaiting_confirmation"
    aw_fp="$(autoloop_init_state "$st_aw" "specs/008" "specs/008/tasks.md" "single" 5 --code-fingerprint "fpChanged" --open-count 0)"
    assert_eq "$("$PY_EXE" -c 'import json,sys; o=json.loads(sys.argv[1]); cf="null" if o["confirmed_code_fingerprint"] is None else str(o["confirmed_code_fingerprint"]); print("|".join([str(o["status"]),str(o["consecutive_clean_audits"]),cf]))' "$aw_fp" | tr -d '\r')" "running|0|null" "${label}(AUD-019): external code_fingerprint change resets awaiting_confirmation -> running"
    assert_eq "$(autoloop_step_state "$st_aw" "converged" '[]' '[]' '[]' "fpChanged" "fpClean2" '[]')" "confirm_required" "${label}(AUD-019): re-enters awaiting_confirmation"
    aw_open="$(autoloop_init_state "$st_aw" "specs/008" "specs/008/tasks.md" "single" 5 --code-fingerprint "fpClean2" --open-count 1)"
    assert_eq "$("$PY_EXE" -c 'import json,sys; o=json.loads(sys.argv[1]); cf="null" if o["confirmed_code_fingerprint"] is None else str(o["confirmed_code_fingerprint"]); print("|".join([str(o["status"]),str(o["consecutive_clean_audits"]),cf]))' "$aw_open" | tr -d '\r')" "running|0|null" "${label}(AUD-019): open_count > 0 resets awaiting_confirmation -> running"

    # AUD-023/AUD-029: Unicode path & non-ASCII JSON round-trip check
    local vi_slug
    vi_slug="$(printf '\xc4\x90\xc4\x83ng_nh\xe1\xba\xadp')"
    local st_uni="${base}/st_uni.json"
    local uni_json
    uni_json="$(autoloop_init_state "$st_uni" "specs/009-${vi_slug}" "specs/009-${vi_slug}/tasks.md" "single" 3 --fast)"
    "$PY_EXE" -c 'import json,sys; o=json.loads(sys.argv[1]); assert o["feature_dir"]=="specs/009-"+sys.argv[2]; assert o["tasks_file"]=="specs/009-"+sys.argv[2]+"/tasks.md"' "$uni_json" "$vi_slug"

    # v1.7.0 R2: --graph state, graph exclusions, $GRAPHIFY_OUT safety, Non-Git pruning, cache decision & hash stamping
    local st_gr="${base}/st_graph.json"
    local st_gr_json
    st_gr_json="$(autoloop_init_state "$st_gr" "specs/001" "specs/001/tasks.md" "team" 5 --graph)"
    assert_eq "$("$PY_EXE" -c 'import json,sys; o=json.loads(sys.argv[1]); print(o["version"]+"|"+str(o["graph_enabled"]).lower())' "$st_gr_json" | tr -d '\r')" "1.7.2|true" "${label}(R2): --graph sets version=1.7.2 and graph_enabled=true"
    assert_eq "$(autoloop_step_state "$st_gr" "tasks_appended" '["T001"]' '[]' '["T002"]' "fp1" "fp2" '["missing|HIGH|FR-1|k1"]')" "continue" "${label}(R2): step continues with graph_enabled"
    local st_gr_res
    st_gr_res="$(autoloop_init_state "$st_gr" "specs/001" "specs/001/tasks.md" "team" 5)"
    assert_eq "$("$PY_EXE" -c 'import json,sys; print(str(json.loads(sys.argv[1])["graph_enabled"]).lower())' "$st_gr_res" | tr -d '\r')" "true" "${label}(R2): resume without --graph preserves graph_enabled=true"
    local st_nogr="${base}/st_nograph.json"
    local st_nogr_json
    st_nogr_json="$(autoloop_init_state "$st_nogr" "specs/001" "specs/001/tasks.md" "single" 5)"
    assert_eq "$("$PY_EXE" -c 'import json,sys; o=json.loads(sys.argv[1]); print(o["version"]+"|"+str(o["graph_enabled"]).lower())' "$st_nogr_json" | tr -d '\r')" "1.7.2|false" "${label}(R2): default sets version=1.7.2 and graph_enabled=false"

    # Git exclusions + impact_report_sha256 + code_tasks_sha256 + GRAPHIFY_OUT guard
    mkdir -p "${git_d}/graphify-out" "${git_d}/custom_graph" "${git_d}/.specify/discussions"
    local g_base_ws g_after_ws g_edit_ws
    g_base_ws="$(autoloop_workspace_status "specs/001/tasks.md" "$git_d")"
    printf '# Impact v1\n' > "${git_d}/specs/001/impact-report.md"
    printf '# Context v1\n' > "${git_d}/specs/001/graph-context.md"
    printf '# Latest v1\n' > "${git_d}/.specify/discussions/graph-context-latest.md"
    printf '{"v":1}\n' > "${git_d}/graphify-out/graph.json"
    printf '{"c":1}\n' > "${git_d}/custom_graph/sub.json"
    g_after_ws="$(GRAPHIFY_OUT="custom_graph" autoloop_workspace_status "specs/001/tasks.md" "$git_d")"
    "$PY_EXE" -c 'import json,re,sys; b=json.loads(sys.argv[1]); c=json.loads(sys.argv[2]); assert b["impact_report_sha256"]=="MISSING"; assert c["code_fingerprint"]==b["code_fingerprint"]; assert c["code_tasks_sha256"]==b["code_tasks_sha256"]; assert re.fullmatch(r"[0-9a-f]{64}", c["impact_report_sha256"])' "$g_base_ws" "$g_after_ws"
    rm -rf "${git_d}/custom_graph"
    printf '# Impact v2\n' > "${git_d}/specs/001/impact-report.md"
    g_edit_ws="$(GRAPHIFY_OUT=".." autoloop_workspace_status "specs/001/tasks.md" "$git_d")"
    "$PY_EXE" -c 'import json,sys; b=json.loads(sys.argv[1]); c=json.loads(sys.argv[2]); d=json.loads(sys.argv[3]); assert d["code_fingerprint"]==b["code_fingerprint"]; assert d["code_tasks_sha256"]==b["code_tasks_sha256"]; assert d["impact_report_sha256"]!=c["impact_report_sha256"]; assert d["code_fingerprint"]!="EMPTY"' "$g_base_ws" "$g_after_ws" "$g_edit_ws"

    # Non-Git directory pruning & cache decision + stamp
    mkdir -p "${ng_d}/graphify-out/deep"
    printf '{"huge":true}\n' > "${ng_d}/graphify-out/deep/graph.json"
    printf '## Phase 1\n- [ ] T001 [P] A\n- [ ] T002 [P] B\n- [ ] T003 [P] C\n' > "${ng_d}/specs/001/tasks.md"
    rm -f "${ng_d}/specs/001/impact-report.md"
    local ng_d1 ng_h1 ng_d2 ng_d3 ng_d4 ng_l2s ng_l2t
    ng_d1="$(autoloop_graph_impact_decision "specs/001/tasks.md" "$ng_d" "single" 1 "running")"
    ng_h1="$("$PY_EXE" -c 'import json,sys; o=json.loads(sys.argv[1]); assert o["should_run"] is True; assert o["action"]=="run_impact"; print(o["current_hash"])' "$ng_d1" | tr -d '\r')"
    printf '# Change Impact Report (001)\n\n## Snapshot & Scope Metadata\n\n- **Target Files**: src/app.py\n' > "${ng_d}/specs/001/impact-report.md"
    autoloop_stamp_impact_hash "${ng_d}/specs/001/impact-report.md" "$ng_h1" >/dev/null
    ng_d2="$(autoloop_graph_impact_decision "specs/001/tasks.md" "$ng_d" "single" 1 "running")"
    "$PY_EXE" -c 'import json,sys; o=json.loads(sys.argv[1]); assert o["should_run"] is False; assert o["action"]=="reuse"; assert o["recorded_hash"]==o["current_hash"]' "$ng_d2"

    # 1-byte code edit invalidates cache; re-stamp & fallback stamp
    printf 'x = 43\n' > "${ng_d}/src/app.py"
    ng_d3="$(autoloop_graph_impact_decision "specs/001/tasks.md" "$ng_d" "single" 1 "running")"
    ng_h2="$("$PY_EXE" -c 'import json,sys; o=json.loads(sys.argv[1]); assert o["should_run"] is True; assert o["action"]=="run_impact"; print(o["current_hash"])' "$ng_d3" | tr -d '\r')"
    printf '# Minimal Report\n\nBody.\n' > "${ng_d}/specs/001/impact-report.md"
    autoloop_stamp_impact_hash "${ng_d}/specs/001/impact-report.md" "$ng_h2" >/dev/null
    ng_d4="$(autoloop_graph_impact_decision "specs/001/tasks.md" "$ng_d" "single" 1 "running")"
    "$PY_EXE" -c 'import json,sys; o=json.loads(sys.argv[1]); assert o["should_run"] is False; assert o["action"]=="reuse"' "$ng_d4"

    # 1-byte tasks.md edit invalidates cache
    printf '## Phase 1\n- [ ] T001 [P] A\n- [ ] T002 [P] B\n- [ ] T003 [P] C!\n' > "${ng_d}/specs/001/tasks.md"
    local ng_d5
    ng_d5="$(autoloop_graph_impact_decision "specs/001/tasks.md" "$ng_d" "single" 1 "running")"
    "$PY_EXE" -c 'import json,sys; o=json.loads(sys.argv[1]); assert o["should_run"] is True; assert o["action"]=="run_impact"' "$ng_d5"

    # Loop 2+ gating & awaiting_confirmation
    ng_l2s="$(autoloop_graph_impact_decision "specs/001/tasks.md" "$ng_d" "single" 2 "running")"
    "$PY_EXE" -c 'import json,sys; o=json.loads(sys.argv[1]); assert o["should_run"] is False; assert o["action"]=="skip_loop2_gate"' "$ng_l2s"
    ng_l2t="$(autoloop_graph_impact_decision "specs/001/tasks.md" "$ng_d" "team" 2 "running")"
    "$PY_EXE" -c 'import json,sys; o=json.loads(sys.argv[1]); assert o["should_run"] is True; assert o["action"]=="run_impact"' "$ng_l2t"
    local ng_conf
    ng_conf="$(autoloop_graph_impact_decision "specs/001/tasks.md" "$ng_d" "team" 2 "awaiting_confirmation")"
    "$PY_EXE" -c 'import json,sys; o=json.loads(sys.argv[1]); assert o["should_run"] is False; assert o["action"]=="skip_confirmation"' "$ng_conf"
    printf '## Phase 1\n- [ ] T001 [P] One\n- [ ] T002 Two\n' > "${ng_d}/specs/001/tasks.md"
    local ng_1p
    ng_1p="$(autoloop_graph_impact_decision "specs/001/tasks.md" "$ng_d" "team" 2 "running")"
    "$PY_EXE" -c 'import json,sys; o=json.loads(sys.argv[1]); assert o["should_run"] is False; assert o["action"]=="skip_loop2_gate"' "$ng_1p"
    printf '## Phase 1\n- [X] T001 Done\n' > "${ng_d}/specs/001/tasks.md"
    local ng_done
    ng_done="$(autoloop_graph_impact_decision "specs/001/tasks.md" "$ng_d" "team" 1 "running")"
    "$PY_EXE" -c 'import json,sys; o=json.loads(sys.argv[1]); assert o["should_run"] is False; assert o["action"]=="skip_no_open_tasks"' "$ng_done"

    # NEW-001: HTML comment-only hash reuse & stale HTML comment stripping (Python & Node)
    printf '## Phase 1\n- [ ] T001 [P] A\n- [ ] T002 [P] B\n' > "${ng_d}/specs/001/tasks.md"
    local n1_ws n1_cur_h n1_html_d n1_old_h n1_new_h n1_imp_host
    n1_ws="$(autoloop_workspace_status "specs/001/tasks.md" "$ng_d")"
    n1_cur_h="$("$PY_EXE" -c 'import json,sys; print(json.loads(sys.argv[1])["code_tasks_sha256"])' "$n1_ws" | tr -d '\r')"
    printf '# Impact Report\n\n<!-- speckit-graph-impact-sha256: %s -->\n' "$n1_cur_h" > "${ng_d}/specs/001/impact-report.md"
    n1_html_d="$(autoloop_graph_impact_decision "specs/001/tasks.md" "$ng_d" "single" 1 "running")"
    "$PY_EXE" -c 'import json,sys; o=json.loads(sys.argv[1]); h=sys.argv[2]; assert o["should_run"] is False, "NEW-001 HTML comment reuse"; assert o["action"]=="reuse"; assert o["recorded_hash"]==h' "$n1_html_d" "$n1_cur_h"
    n1_old_h="aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
    n1_new_h="bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
    printf '# Impact Report\n<!-- speckit-graph-impact-sha256: %s -->\nBody line <!-- speckit-graph-impact-sha256: %s -->\n' "$n1_old_h" "$n1_old_h" > "${ng_d}/specs/001/impact-report.md"
    autoloop_stamp_impact_hash "${ng_d}/specs/001/impact-report.md" "$n1_new_h" >/dev/null
    n1_imp_host="$(host_path "${ng_d}/specs/001/impact-report.md")"
    "$PY_EXE" -c 'import pathlib,sys; t=pathlib.Path(sys.argv[1]).read_text(encoding="utf-8"); assert "speckit-graph-impact-sha256" not in t, "NEW-001 stale HTML comment stripped"; assert sys.argv[2] not in t, "NEW-001 old hex stripped"; assert ("- **Code + Tasks SHA-256**: "+sys.argv[3]) in t, "NEW-001 new hash stamped"' "$n1_imp_host" "$n1_old_h" "$n1_new_h"

    # NEW-163-002: Fenced code block comment/hash ignored & preserved verbatim; stamp outside fence
    local f163_dir f163_fake f163_imp f163_imp_host f163_d1 f163_real f163_d2
    f163_dir="${base}/new163_002_fence"
    mkdir -p "${f163_dir}/specs/001-f"
    printf '## Phase 1\n- [ ] T001 [P] A\n- [ ] T002 [P] B\n' > "${f163_dir}/specs/001-f/tasks.md"
    f163_fake="ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff"
    f163_imp="${f163_dir}/specs/001-f/impact-report.md"
    printf '```bash\n# shell comment heading\n- **Code + Tasks SHA-256**: %s\n<!-- speckit-graph-impact-sha256: %s -->\necho hello\n```\n\nBody text without H1.\n' "$f163_fake" "$f163_fake" > "$f163_imp"
    f163_d1="$(autoloop_graph_impact_decision "specs/001-f/tasks.md" "$f163_dir" "team" 1 "running")"
    f163_real="$("$PY_EXE" -c 'import json,sys; o=json.loads(sys.argv[1]); tag=sys.argv[2]; assert o["recorded_hash"] is None, tag+" recorded_hash must be null"; assert o["should_run"] is True, tag+" should_run must be true"; assert o["action"]=="run_impact", tag+" action must be run_impact"; print(o["current_hash"])' "$f163_d1" "${label}(NEW-163-002)" | tr -d '\r')"
    autoloop_stamp_impact_hash "$f163_imp" "$f163_real" >/dev/null
    f163_imp_host="$(host_path "$f163_imp")"
    "$PY_EXE" - "$f163_imp_host" "$f163_fake" "$f163_real" "${label}(NEW-163-002)" <<'PY'
import pathlib, sys
p, fake, real, tag = sys.argv[1:]
fence = f"```bash\n# shell comment heading\n- **Code + Tasks SHA-256**: {fake}\n<!-- speckit-graph-impact-sha256: {fake} -->\necho hello\n```"
t = pathlib.Path(p).read_text(encoding="utf-8")
assert t.startswith(fence + "\n"), tag + ": fenced block must stay verbatim untouched"
assert "\n## Snapshot & Scope Metadata\n" in t, tag + ": Snapshot & Scope Metadata heading must be appended"
assert f"- **Code + Tasks SHA-256**: {real}" in t, tag + ": real hash must be stamped"
assert t.index("## Snapshot & Scope Metadata") > t.index("echo hello"), tag + ": metadata section must be strictly outside fence"
PY
    f163_d2="$(autoloop_graph_impact_decision "specs/001-f/tasks.md" "$f163_dir" "team" 1 "running")"
    "$PY_EXE" -c 'import json,sys; o=json.loads(sys.argv[1]); h=sys.argv[2]; tag=sys.argv[3]; assert o["should_run"] is False, tag+" reuse should_run=false"; assert o["action"]=="reuse", tag+" reuse action=reuse"; assert o["recorded_hash"]==h, tag+" reuse recorded_hash==real_hex"' "$f163_d2" "$f163_real" "${label}(NEW-163-002)"

    # NEW-164-003: Markdown fence/indented/inline-backtick edge cases (Python & Node)
    local f164_dir f164_fake f164_imp f164_imp_host f164_case f164_d1 f164_real f164_d2
    f164_dir="${base}/new164_003_md"
    mkdir -p "${f164_dir}/specs/001-m"
    printf '## Phase 1\n- [ ] T001 [P] A\n- [ ] T002 [P] B\n' > "${f164_dir}/specs/001-m/tasks.md"
    f164_fake="eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee"
    f164_imp="${f164_dir}/specs/001-m/impact-report.md"
    f164_imp_host="$(host_path "$f164_imp")"
    for f164_case in 01_tilde_fence 02_four_backtick_fence 06_unclosed_fence 08_4space_indented 09_4space_comment_nofence 10_inline_backtick_comment; do
      "$PY_EXE" - "$f164_imp_host" "$f164_case" "$f164_fake" <<'PY'
import pathlib, sys
p, name, fake = sys.argv[1:]
bodies = {
    "01_tilde_fence": "\n".join([
        "~~~bash",
        "# tilde heading",
        "- **Code + Tasks SHA-256**: " + fake,
        "<!-- speckit-graph-impact-sha256: " + fake + " -->",
        "echo tilde",
        "~~~",
        "",
        "Body after tilde fence.",
    ]) + "\n",
    "02_four_backtick_fence": "\n".join([
        "````markdown",
        "```bash",
        "- **Code + Tasks SHA-256**: " + fake,
        "<!-- speckit-graph-impact-sha256: " + fake + " -->",
        "```",
        "````",
        "",
        "Body after 4-backtick fence.",
    ]) + "\n",
    "06_unclosed_fence": "\n".join([
        "```bash",
        "- **Code + Tasks SHA-256**: " + fake,
        "<!-- speckit-graph-impact-sha256: " + fake + " -->",
        "echo unclosed",
    ]) + "\n",
    "08_4space_indented": "\n".join([
        "Example indented block:",
        "",
        "    ```bash",
        "    - **Code + Tasks SHA-256**: " + fake,
        "    <!-- speckit-graph-impact-sha256: " + fake + " -->",
        "    ```",
        "",
        "Trailing text.",
    ]) + "\n",
    "09_4space_comment_nofence": "\n".join([
        "Example indented comment without fence:",
        "",
        "    - **Code + Tasks SHA-256**: " + fake,
        "    <!-- speckit-graph-impact-sha256: " + fake + " -->",
        "",
        "Trailing text.",
    ]) + "\n",
    "10_inline_backtick_comment": "\n".join([
        "# Impact Report",
        "",
        "Example: `<!-- speckit-graph-impact-sha256: " + fake + " -->` inline",
    ]) + "\n",
}
pathlib.Path(p).write_bytes(bodies[name].encode("utf-8"))
PY
      f164_d1="$(autoloop_graph_impact_decision "specs/001-m/tasks.md" "$f164_dir" "team" 1 "running")"
      f164_real="$("$PY_EXE" -c 'import json,sys; o=json.loads(sys.argv[1]); tag=sys.argv[2]; assert o["recorded_hash"] is None, tag+" recorded_hash=null"; assert o["should_run"] is True, tag+" should_run=true"; assert o["action"]=="run_impact", tag+" action=run_impact"; print(o["current_hash"])' "$f164_d1" "${label}(NEW-164-003 ${f164_case})" | tr -d '\r')"
      autoloop_stamp_impact_hash "$f164_imp" "$f164_real" >/dev/null
      "$PY_EXE" - "$f164_imp_host" "$f164_case" "$f164_fake" "$f164_real" "${label}(NEW-164-003 ${f164_case})" <<'PY'
import pathlib, sys
p, name, fake, real, tag = sys.argv[1:]
raw = pathlib.Path(p).read_bytes()
assert b"\r" not in raw, tag + ": pure LF"
t = raw.decode("utf-8")
assert ("- **Code + Tasks SHA-256**: " + real) in t, tag + ": real hash stamped"
preserves = {
    "01_tilde_fence": "\n".join(["~~~bash", "# tilde heading", "- **Code + Tasks SHA-256**: " + fake, "<!-- speckit-graph-impact-sha256: " + fake + " -->", "echo tilde", "~~~"]),
    "02_four_backtick_fence": "\n".join(["````markdown", "```bash", "- **Code + Tasks SHA-256**: " + fake, "<!-- speckit-graph-impact-sha256: " + fake + " -->", "```", "````"]),
    "06_unclosed_fence": "\n".join(["```bash", "- **Code + Tasks SHA-256**: " + fake, "<!-- speckit-graph-impact-sha256: " + fake + " -->", "echo unclosed"]),
    "08_4space_indented": "\n".join(["    ```bash", "    - **Code + Tasks SHA-256**: " + fake, "    <!-- speckit-graph-impact-sha256: " + fake + " -->", "    ```"]),
    "09_4space_comment_nofence": "\n".join(["    - **Code + Tasks SHA-256**: " + fake, "    <!-- speckit-graph-impact-sha256: " + fake + " -->"]),
    "10_inline_backtick_comment": "Example: `<!-- speckit-graph-impact-sha256: " + fake + " -->` inline",
}
assert preserves[name] in t, tag + ": original snippet preserved untouched"
if name == "06_unclosed_fence":
    s_pos = t.find("## Snapshot & Scope Metadata")
    f_pos = t.find("```bash")
    assert s_pos >= 0 and f_pos > s_pos, tag + ": stamped strictly BEFORE unclosed fence"
PY
      f164_d2="$(autoloop_graph_impact_decision "specs/001-m/tasks.md" "$f164_dir" "team" 1 "running")"
      "$PY_EXE" -c 'import json,sys; o=json.loads(sys.argv[1]); h=sys.argv[2]; tag=sys.argv[3]; assert o["should_run"] is False, tag+" reuse should_run=false"; assert o["action"]=="reuse", tag+" reuse action=reuse"; assert o["recorded_hash"]==h, tag+" recorded_hash==current_hash"; assert o["recorded_hash"]==o["current_hash"], tag+" dec2 recorded==current"' "$f164_d2" "$f164_real" "${label}(NEW-164-003 ${f164_case})"
    done

    # NEW-165-002: Standalone CR-only (\r) line endings parity in autoloop-protocol.md (Python & Node)
    local f165_ws f165_cur f165_d1 f165_d2
    f165_ws="$(autoloop_workspace_status "specs/001-m/tasks.md" "$f164_dir")"
    f165_cur="$("$PY_EXE" -c 'import json,sys; print(json.loads(sys.argv[1])["code_tasks_sha256"])' "$f165_ws" | tr -d '\r')"
    "$PY_EXE" - "$f164_imp_host" "$f165_cur" <<'PY'
import pathlib, sys
pathlib.Path(sys.argv[1]).write_bytes(("# Impact Report\r- **Code + Tasks SHA-256**: " + sys.argv[2] + "\r").encode("utf-8"))
PY
    f165_d1="$(autoloop_graph_impact_decision "specs/001-m/tasks.md" "$f164_dir" "team" 1 "running")"
    "$PY_EXE" -c 'import json,sys; o=json.loads(sys.argv[1]); h=sys.argv[2]; tag=sys.argv[3]; assert o["action"]=="reuse", tag+" action"; assert o["recorded_hash"]==h, tag+" recorded_hash"; assert o["should_run"] is False, tag+" should_run"' "$f165_d1" "$f165_cur" "${label}(NEW-165-002 CR-only reuse)"

    "$PY_EXE" - "$f164_imp_host" "$f164_fake" <<'PY'
import pathlib, sys
pathlib.Path(sys.argv[1]).write_bytes(("# Impact Report\r```bash\r- **Code + Tasks SHA-256**: " + sys.argv[2] + "\r```\r").encode("utf-8"))
PY
    f165_d1="$(autoloop_graph_impact_decision "specs/001-m/tasks.md" "$f164_dir" "team" 1 "running")"
    "$PY_EXE" -c 'import json,sys; o=json.loads(sys.argv[1]); tag=sys.argv[2]; assert o["recorded_hash"] is None, tag+" recorded_hash=null"; assert o["action"]=="run_impact", tag+" action=run_impact"; assert o["should_run"] is True, tag+" should_run=true"' "$f165_d1" "${label}(NEW-165-002 CR-only fence)"
    autoloop_stamp_impact_hash "$f164_imp" "$f165_cur" >/dev/null
    "$PY_EXE" - "$f164_imp_host" "$f164_fake" "$f165_cur" "${label}(NEW-165-002 CR-only fence stamped)" <<'PY'
import pathlib, sys
p, fake, cur, tag = sys.argv[1:]
buf = pathlib.Path(p).read_bytes()
assert not buf.startswith(b"\xef\xbb\xbf"), tag + ": BOM-free"
assert b"\r" not in buf, tag + ": pure LF (0 CR bytes)"
t = buf.decode("utf-8")
assert ("```bash\n- **Code + Tasks SHA-256**: " + fake + "\n```") in t, tag + ": preserves fenced fake hash"
assert ("- **Code + Tasks SHA-256**: " + cur) in t, tag + ": stamps real hash"
PY
    f165_d2="$(autoloop_graph_impact_decision "specs/001-m/tasks.md" "$f164_dir" "team" 1 "running")"
    "$PY_EXE" -c 'import json,sys; o=json.loads(sys.argv[1]); h=sys.argv[2]; tag=sys.argv[3]; assert o["action"]=="reuse", tag+" action"; assert o["recorded_hash"]==h, tag+" recorded_hash"; assert o["should_run"] is False, tag+" should_run"' "$f165_d2" "$f165_cur" "${label}(NEW-165-002 CR-only fence dec2)"

    # NEW-165-003: Multiline HTML comments (<!-- ... -->) in autoloop-protocol.md (Python & Node)
    # (a) Multiline general comment containing current hash
    "$PY_EXE" - "$f164_imp_host" "$f165_cur" <<'PY'
import pathlib, sys
pathlib.Path(sys.argv[1]).write_bytes(("# Impact Report\n\n<!--\n- **Code + Tasks SHA-256**: " + sys.argv[2] + "\n-->\n").encode("utf-8"))
PY
    f165_d1="$(autoloop_graph_impact_decision "specs/001-m/tasks.md" "$f164_dir" "team" 1 "running")"
    "$PY_EXE" -c 'import json,sys; o=json.loads(sys.argv[1]); tag=sys.argv[2]; assert o["recorded_hash"] is None, tag+" recorded_hash=null"; assert o["action"]=="run_impact", tag+" action=run_impact"; assert o["should_run"] is True, tag+" should_run=true"' "$f165_d1" "${label}(NEW-165-003 ml-general)"
    autoloop_stamp_impact_hash "$f164_imp" "$f165_cur" >/dev/null
    "$PY_EXE" - "$f164_imp_host" "$f165_cur" "${label}(NEW-165-003 ml-general stamped)" <<'PY'
import pathlib, re, sys
p, cur, tag = sys.argv[1:]
buf = pathlib.Path(p).read_bytes()
assert b"\r" not in buf, tag + ": pure LF"
t = buf.decode("utf-8")
assert ("<!--\n- **Code + Tasks SHA-256**: " + cur + "\n-->") in t, tag + ": comment preserved untouched"
outside = re.sub(r"<!--[\s\S]*?-->", "", t)
assert ("- **Code + Tasks SHA-256**: " + cur) in outside, tag + ": real hash stamped OUTSIDE HTML comment"
PY
    f165_d2="$(autoloop_graph_impact_decision "specs/001-m/tasks.md" "$f164_dir" "team" 1 "running")"
    "$PY_EXE" -c 'import json,sys; o=json.loads(sys.argv[1]); h=sys.argv[2]; tag=sys.argv[3]; assert o["action"]=="reuse", tag; assert o["recorded_hash"]==h, tag; assert o["should_run"] is False, tag' "$f165_d2" "$f165_cur" "${label}(NEW-165-003 ml-general dec2)"

    # (b) Unclosed <!-- comment with no # heading
    "$PY_EXE" - "$f164_imp_host" "$f164_fake" <<'PY'
import pathlib, sys
pathlib.Path(sys.argv[1]).write_bytes(("<!--\n- **Code + Tasks SHA-256**: " + sys.argv[2] + "\n").encode("utf-8"))
PY
    f165_d1="$(autoloop_graph_impact_decision "specs/001-m/tasks.md" "$f164_dir" "team" 1 "running")"
    "$PY_EXE" -c 'import json,sys; o=json.loads(sys.argv[1]); tag=sys.argv[2]; assert o["recorded_hash"] is None, tag; assert o["action"]=="run_impact", tag; assert o["should_run"] is True, tag' "$f165_d1" "${label}(NEW-165-003 unclosed)"
    autoloop_stamp_impact_hash "$f164_imp" "$f165_cur" >/dev/null
    "$PY_EXE" - "$f164_imp_host" "$f164_fake" "$f165_cur" "${label}(NEW-165-003 unclosed stamped)" <<'PY'
import pathlib, sys
p, fake, cur, tag = sys.argv[1:]
buf = pathlib.Path(p).read_bytes()
assert b"\r" not in buf, tag + ": pure LF"
t = buf.decode("utf-8")
snap_pos = t.find("## Snapshot & Scope Metadata")
real_pos = t.find("- **Code + Tasks SHA-256**: " + cur)
open_pos = t.find("<!--")
assert snap_pos >= 0 and real_pos > snap_pos and open_pos > real_pos, tag + ": Snapshot & Scope Metadata + real hash strictly BEFORE <!--"
assert ("<!--\n- **Code + Tasks SHA-256**: " + fake) in t, tag + ": unclosed comment preserved"
PY
    f165_d2="$(autoloop_graph_impact_decision "specs/001-m/tasks.md" "$f164_dir" "team" 1 "running")"
    "$PY_EXE" -c 'import json,sys; o=json.loads(sys.argv[1]); h=sys.argv[2]; tag=sys.argv[3]; assert o["action"]=="reuse", tag; assert o["recorded_hash"]==h, tag; assert o["should_run"] is False, tag' "$f165_d2" "$f165_cur" "${label}(NEW-165-003 unclosed dec2)"

    # (c) Multiline legacy stamp <!-- \n  speckit-graph-impact-sha256: <fake>\n-->
    "$PY_EXE" - "$f164_imp_host" "$f164_fake" <<'PY'
import pathlib, sys
pathlib.Path(sys.argv[1]).write_bytes(("# Impact Report\n\n<!--\n  speckit-graph-impact-sha256: " + sys.argv[2] + "\n-->\n").encode("utf-8"))
PY
    f165_d1="$(autoloop_graph_impact_decision "specs/001-m/tasks.md" "$f164_dir" "team" 1 "running")"
    "$PY_EXE" -c 'import json,sys; o=json.loads(sys.argv[1]); f=sys.argv[2]; tag=sys.argv[3]; assert o["recorded_hash"]==f, tag+" recorded_hash==fake"; assert o["action"]=="run_impact", tag; assert o["should_run"] is True, tag' "$f165_d1" "$f164_fake" "${label}(NEW-165-003 ml-legacy)"
    autoloop_stamp_impact_hash "$f164_imp" "$f165_cur" >/dev/null
    "$PY_EXE" - "$f164_imp_host" "$f164_fake" "$f165_cur" "${label}(NEW-165-003 ml-legacy stamped)" <<'PY'
import pathlib, sys
p, fake, cur, tag = sys.argv[1:]
buf = pathlib.Path(p).read_bytes()
assert b"\r" not in buf, tag + ": pure LF"
t = buf.decode("utf-8")
assert "speckit-graph-impact-sha256" not in t and fake not in t, tag + ": multiline legacy comment cleanly stripped"
assert ("- **Code + Tasks SHA-256**: " + cur) in t, tag + ": real hash stamped"
PY
    f165_d2="$(autoloop_graph_impact_decision "specs/001-m/tasks.md" "$f164_dir" "team" 1 "running")"
    "$PY_EXE" -c 'import json,sys; o=json.loads(sys.argv[1]); h=sys.argv[2]; tag=sys.argv[3]; assert o["action"]=="reuse", tag; assert o["recorded_hash"]==h, tag; assert o["should_run"] is False, tag' "$f165_d2" "$f165_cur" "${label}(NEW-165-003 ml-legacy dec2)"

    # NEW-165-006: List-item 4-space indented fence in autoloop-protocol.md (Python & Node)
    "$PY_EXE" - "$f164_imp_host" "$f164_fake" <<'PY'
import pathlib, sys
pathlib.Path(sys.argv[1]).write_bytes(("# Impact Report\n\n- Example:\n    ```bash\n- **Code + Tasks SHA-256**: " + sys.argv[2] + "\n    ```\n").encode("utf-8"))
PY
    f165_d1="$(autoloop_graph_impact_decision "specs/001-m/tasks.md" "$f164_dir" "team" 1 "running")"
    "$PY_EXE" -c 'import json,sys; o=json.loads(sys.argv[1]); tag=sys.argv[2]; assert o["recorded_hash"] is None, tag; assert o["action"]=="run_impact", tag; assert o["should_run"] is True, tag' "$f165_d1" "${label}(NEW-165-006 list-item fence)"
    autoloop_stamp_impact_hash "$f164_imp" "$f165_cur" >/dev/null
    "$PY_EXE" - "$f164_imp_host" "$f164_fake" "$f165_cur" "${label}(NEW-165-006 list-item fence stamped)" <<'PY'
import pathlib, sys
p, fake, cur, tag = sys.argv[1:]
buf = pathlib.Path(p).read_bytes()
assert b"\r" not in buf, tag + ": pure LF"
t = buf.decode("utf-8")
assert ("- Example:\n    ```bash\n- **Code + Tasks SHA-256**: " + fake + "\n    ```") in t, tag + ": entire - Example: block preserved untouched"
assert ("- **Code + Tasks SHA-256**: " + cur) in t, tag + ": real hash stamped outside list-item fence"
PY
    f165_d2="$(autoloop_graph_impact_decision "specs/001-m/tasks.md" "$f164_dir" "team" 1 "running")"
    "$PY_EXE" -c 'import json,sys; o=json.loads(sys.argv[1]); h=sys.argv[2]; tag=sys.argv[3]; assert o["action"]=="reuse", tag; assert o["recorded_hash"]==h, tag; assert o["should_run"] is False, tag' "$f165_d2" "$f165_cur" "${label}(NEW-165-006 list-item fence dec2)"

    # NEW-167-001: CR-only & mixed-EOL + UTF-8 BOM tasks.md in autoloop_workspace_status & autoloop_graph_impact_decision (0-byte mutation)
    local eol167_dir="${base}/new167_001_eol"
    mkdir -p "${eol167_dir}/src" "${eol167_dir}/specs/001-eol"
    printf 'def main(): return 1\n' > "${eol167_dir}/src/app.py"
    local eol167_tasks="${eol167_dir}/specs/001-eol/tasks.md"
    local eol167_tasks_host
    eol167_tasks_host="$(host_path "$eol167_tasks")"
    local eol167_kind eol167_sha_before eol167_ws eol167_dec eol167_sha_after
    for eol167_kind in cr_only mixed_eol; do
      rm -f "${eol167_dir}/specs/001-eol/impact-report.md"
      "$PY_EXE" - "$eol167_tasks_host" "$eol167_kind" <<'PY'
import pathlib, sys
p, kind = sys.argv[1:]
if kind == "cr_only":
    raw = b"\xef\xbb\xbf## Phase 1: Setup\r- [X] T001 Init\r## Phase 2: Core\r- [ ] T002 [P] Auth\r- [ ] T003 [P] Billing\r- [ ] T004 Docs\r"
else:
    raw = b"\xef\xbb\xbf## Phase 1: Setup\r\n- [X] T001 Init\r## Phase 2: Core\n- [ ] T002 [P] Auth\r- [ ] T003 [P] Billing\r\n- [ ] T004 Docs\r"
pathlib.Path(p).write_bytes(raw)
PY
      eol167_sha_before="$("$PY_EXE" -c 'import hashlib,pathlib,sys; print(hashlib.sha256(pathlib.Path(sys.argv[1]).read_bytes()).hexdigest())' "$eol167_tasks_host" | tr -d '\r')"
      eol167_ws="$(autoloop_workspace_status "specs/001-eol/tasks.md" "$eol167_dir" | tr -d '\r')"
      eol167_dec="$(autoloop_graph_impact_decision "specs/001-eol/tasks.md" "$eol167_dir" "team" 1 "running" | tr -d '\r')"
      eol167_sha_after="$("$PY_EXE" -c 'import hashlib,pathlib,sys; print(hashlib.sha256(pathlib.Path(sys.argv[1]).read_bytes()).hexdigest())' "$eol167_tasks_host" | tr -d '\r')"
      "$PY_EXE" - "$eol167_ws" "$eol167_dec" "$eol167_sha_before" "$eol167_sha_after" "${label}(NEW-167-001 ${eol167_kind})" <<'PY'
import json, sys
ws, dec, sha_before, sha_after, tag = sys.argv[1:]
w = json.loads(ws)
d = json.loads(dec)
assert w["open_task_ids"] == ["T002", "T003", "T004"], f"{tag}: open_task_ids={w['open_task_ids']}"
assert w["checked_task_ids"] == ["T001"], f"{tag}: checked_task_ids={w['checked_task_ids']}"
assert w["open_count"] == 3 and w["checked_count"] == 1, f"{tag}: counts={w['open_count']}/{w['checked_count']}"
assert w["max_task_num"] == 4 and w["max_phase_num"] == 2, f"{tag}: max={w['max_task_num']}/{w['max_phase_num']}"
assert d["should_run"] is True and d["action"] == "run_impact", f"{tag}: decision={d}"
assert d["open_count"] == 3 and d["open_parallel_count"] == 2, f"{tag}: dec counts={d['open_count']}/{d['open_parallel_count']}"
assert sha_after == sha_before, f"{tag}: tasks.md mutated on disk!"
PY
    done

    # NEW-167-007: 2nd-level (8-space) & 3rd-level (12-space) nested sub-list fenced code blocks + post-list 08_4space_indented (Python & Node)
    local f167_case f167_d1 f167_d2
    for f167_case in nested_8sp_bt nested_8sp_tilde nested_12sp_bt nested_8sp_unclosed nested_12sp_unclosed_tilde post_list_4sp_indented; do
      "$PY_EXE" - "$f164_imp_host" "$f167_case" "$f164_fake" <<'PY'
import pathlib, sys
p, name, fake = sys.argv[1:]
bodies = {
    "nested_8sp_bt": "\n".join([
        "# Impact Report",
        "",
        "- Outer item:",
        "    - Inner item:",
        "        ```bash",
        "        - **Code + Tasks SHA-256**: " + fake,
        "        <!-- speckit-graph-impact-sha256: " + fake + " -->",
        "        ```",
    ]) + "\n",
    "nested_8sp_tilde": "\n".join([
        "# Impact Report",
        "",
        "- Outer item:",
        "    - Inner item:",
        "        ~~~bash",
        "        - **Code + Tasks SHA-256**: " + fake,
        "        <!-- speckit-graph-impact-sha256: " + fake + " -->",
        "        ~~~",
    ]) + "\n",
    "nested_12sp_bt": "\n".join([
        "# Impact Report",
        "",
        "- Level 1:",
        "    - Level 2:",
        "        - Level 3:",
        "            ```bash",
        "            - **Code + Tasks SHA-256**: " + fake,
        "            <!-- speckit-graph-impact-sha256: " + fake + " -->",
        "            ```",
    ]) + "\n",
    "nested_8sp_unclosed": "\n".join([
        "- Level 1:",
        "    - Level 2:",
        "        ```bash",
        "        - **Code + Tasks SHA-256**: " + fake,
        "        <!-- speckit-graph-impact-sha256: " + fake + " -->",
        "        echo still_open",
    ]) + "\n",
    "nested_12sp_unclosed_tilde": "\n".join([
        "- Level 1:",
        "    - Level 2:",
        "        - Level 3:",
        "            ~~~bash",
        "            - **Code + Tasks SHA-256**: " + fake,
        "            <!-- speckit-graph-impact-sha256: " + fake + " -->",
    ]) + "\n",
    "post_list_4sp_indented": "\n".join([
        "- Level 1:",
        "    - Level 2:",
        "        nested item text",
        "",
        "Top-level paragraph exiting nested list:",
        "",
        "    ```bash",
        "    - **Code + Tasks SHA-256**: " + fake,
        "    <!-- speckit-graph-impact-sha256: " + fake + " -->",
        "    ```",
        "",
        "Trailing text.",
    ]) + "\n",
}
pathlib.Path(p).write_bytes(bodies[name].encode("utf-8"))
PY
      f167_d1="$(autoloop_graph_impact_decision "specs/001-m/tasks.md" "$f164_dir" "team" 1 "running")"
      "$PY_EXE" -c 'import json,sys; o=json.loads(sys.argv[1]); tag=sys.argv[2]; assert o["recorded_hash"] is None, tag+" recorded_hash must be null"; assert o["should_run"] is True, tag+" should_run=true"; assert o["action"]=="run_impact", tag+" action=run_impact"' "$f167_d1" "${label}(NEW-167-007 ${f167_case})"
      autoloop_stamp_impact_hash "$f164_imp" "$f165_cur" >/dev/null
      "$PY_EXE" - "$f164_imp_host" "$f167_case" "$f164_fake" "$f165_cur" "${label}(NEW-167-007 ${f167_case} stamped)" <<'PY'
import pathlib, sys
p, name, fake, cur, tag = sys.argv[1:]
raw = pathlib.Path(p).read_bytes()
assert b"\r" not in raw, tag + ": pure LF"
t = raw.decode("utf-8")
assert ("- **Code + Tasks SHA-256**: " + cur) in t, tag + ": real hash stamped"
if name == "nested_8sp_bt":
    assert ("        ```bash\n        - **Code + Tasks SHA-256**: " + fake + "\n        <!-- speckit-graph-impact-sha256: " + fake + " -->\n        ```") in t, tag + ": 8-space fence preserved"
elif name == "nested_8sp_tilde":
    assert ("        ~~~bash\n        - **Code + Tasks SHA-256**: " + fake + "\n        <!-- speckit-graph-impact-sha256: " + fake + " -->\n        ~~~") in t, tag + ": 8-space tilde preserved"
elif name == "nested_12sp_bt":
    assert ("            ```bash\n            - **Code + Tasks SHA-256**: " + fake + "\n            <!-- speckit-graph-impact-sha256: " + fake + " -->\n            ```") in t, tag + ": 12-space fence preserved"
elif name == "nested_8sp_unclosed":
    s_pos = t.find("## Snapshot & Scope Metadata")
    f_pos = t.find("        ```bash")
    assert s_pos >= 0 and f_pos > s_pos, tag + ": stamped strictly BEFORE 8-space unclosed fence"
    assert ("        ```bash\n        - **Code + Tasks SHA-256**: " + fake) in t, tag + ": unclosed fence preserved"
elif name == "nested_12sp_unclosed_tilde":
    s_pos = t.find("## Snapshot & Scope Metadata")
    f_pos = t.find("            ~~~bash")
    assert s_pos >= 0 and f_pos > s_pos, tag + ": stamped strictly BEFORE 12-space unclosed tilde fence"
    assert ("            ~~~bash\n            - **Code + Tasks SHA-256**: " + fake) in t, tag + ": unclosed tilde preserved"
elif name == "post_list_4sp_indented":
    assert ("    ```bash\n    - **Code + Tasks SHA-256**: " + fake + "\n    <!-- speckit-graph-impact-sha256: " + fake + " -->\n    ```") in t, tag + ": 08_4space_indented block preserved after nested list exit"
PY
      f167_d2="$(autoloop_graph_impact_decision "specs/001-m/tasks.md" "$f164_dir" "team" 1 "running")"
      "$PY_EXE" -c 'import json,sys; o=json.loads(sys.argv[1]); h=sys.argv[2]; tag=sys.argv[3]; assert o["should_run"] is False, tag+" reuse should_run=false"; assert o["action"]=="reuse", tag+" reuse action=reuse"; assert o["recorded_hash"]==h, tag+" recorded_hash==cur"' "$f167_d2" "$f165_cur" "${label}(NEW-167-007 ${f167_case} dec2)"
    done

    # NEW-168-002 + NEW-168-005 (bare '-'): CommonMark 4-column tab-stop & bare-marker code masking (TAB-01..04, BARE-01, Python & Node)
    local t168_h1="1111111111111111111111111111111111111111111111111111111111111111"
    local t168_case t168_d1 t168_d2
    for t168_case in TAB-01 TAB-02 TAB-03 TAB-04 BARE-01_dash BARE-01_ord; do
      "$PY_EXE" - "$f164_imp_host" "$t168_case" "$t168_h1" "$f164_fake" "$f165_cur" <<'PY'
import pathlib, sys
p, name, h1, fake, cur = sys.argv[1:]
bodies = {
    "TAB-01": f"- top\n\t- **Code + Tasks SHA-256**: {h1}\n",
    "TAB-02": f"- item1\n\t- sub\n\t  ```bash\n- **Code + Tasks SHA-256**: {fake}\n\t  ```\n- **Code + Tasks SHA-256**: {h1}\n",
    "TAB-03": f"  \t```bash\n  \t- **Code + Tasks SHA-256**: {fake}\n  \t```\n\n## Snapshot & Scope Metadata\n- **Code + Tasks SHA-256**: {cur}\n",
    "TAB-04": f"\t- **Code + Tasks SHA-256**: {fake}\n",
    "BARE-01_dash": f"-\n    - sub\n        ```bash\n- **Code + Tasks SHA-256**: {fake}\n        ```\n",
    "BARE-01_ord": f"1.\n    - sub\n        ~~~bash\n- **Code + Tasks SHA-256**: {fake}\n        ~~~\n",
}
pathlib.Path(p).write_bytes(bodies[name].encode("utf-8"))
PY
      t168_d1="$(autoloop_graph_impact_decision "specs/001-m/tasks.md" "$f164_dir" "team" 1 "running")"
      if [ "$t168_case" = "TAB-03" ]; then
        "$PY_EXE" -c 'import json,sys; o=json.loads(sys.argv[1]); cur=sys.argv[2]; tag=sys.argv[3]; assert o["recorded_hash"]==cur and o["should_run"] is False and o["action"]=="reuse", f"{tag}: {o}"' "$t168_d1" "$f165_cur" "${label}(NEW-168-002 ${t168_case})"
        continue
      fi
      if [ "$t168_case" = "TAB-01" ] || [ "$t168_case" = "TAB-02" ]; then
        "$PY_EXE" -c 'import json,sys; o=json.loads(sys.argv[1]); h1=sys.argv[2]; tag=sys.argv[3]; assert o["recorded_hash"]==h1 and o["should_run"] is True and o["action"]=="run_impact", f"{tag}: {o}"' "$t168_d1" "$t168_h1" "${label}(NEW-168-002 ${t168_case})"
      else
        "$PY_EXE" -c 'import json,sys; o=json.loads(sys.argv[1]); tag=sys.argv[2]; assert o["recorded_hash"] is None and o["should_run"] is True and o["action"]=="run_impact", f"{tag}: {o}"' "$t168_d1" "${label}(NEW-168-002 ${t168_case})"
      fi
      autoloop_stamp_impact_hash "$f164_imp" "$f165_cur" >/dev/null
      "$PY_EXE" - "$f164_imp_host" "$t168_case" "$f164_fake" "$f165_cur" "${label}(NEW-168-002 ${t168_case} stamped)" <<'PY'
import pathlib, re, sys
p, name, fake, cur, tag = sys.argv[1:]
raw = pathlib.Path(p).read_bytes()
assert b"\r" not in raw and not raw.startswith(b"\xef\xbb\xbf"), tag + ": strict UTF-8 No-BOM LF"
t = raw.decode("utf-8")
assert ("- **Code + Tasks SHA-256**: " + cur) in t, tag + ": stamped real hash missing"
if name == "TAB-01":
    assert ("\t- **Code + Tasks SHA-256**: " + cur) in t, tag + ": tab-indented metadata updated in place"
    assert len(re.findall(r"^## Snapshot & Scope Metadata$", t, re.M)) == 0, tag + ": 0 duplicate Snapshot headers"
elif name == "TAB-02":
    assert ("\t  ```bash\n- **Code + Tasks SHA-256**: " + fake + "\n\t  ```") in t, tag + ": tab nested fence preserved"
elif name == "TAB-04":
    assert ("\t- **Code + Tasks SHA-256**: " + fake) in t, tag + ": top-level tab line preserved"
elif name == "BARE-01_dash":
    assert ("        ```bash\n- **Code + Tasks SHA-256**: " + fake + "\n        ```") in t, tag + ": bare dash nested fence preserved"
elif name == "BARE-01_ord":
    assert ("        ~~~bash\n- **Code + Tasks SHA-256**: " + fake + "\n        ~~~") in t, tag + ": bare ordered nested fence preserved"
PY
      t168_d2="$(autoloop_graph_impact_decision "specs/001-m/tasks.md" "$f164_dir" "team" 1 "running")"
      "$PY_EXE" -c 'import json,sys; o=json.loads(sys.argv[1]); cur=sys.argv[2]; tag=sys.argv[3]; assert o["should_run"] is False and o["action"]=="reuse" and o["recorded_hash"]==cur, f"{tag}: {o}"' "$t168_d2" "$f165_cur" "${label}(NEW-168-002 ${t168_case} dec2)"
    done
  )
}

(
  cd "${AUTO_DIR}/git"
  git init -b main >/dev/null 2>&1
  git config user.email "test@example.com"
  git config user.name "Test"
  printf '.specify/.autoloop-state.json\n.specify/.team-implement-state.json\n' > .gitignore
  printf 'def f(): return 1\n' > src/app.py
  printf '## Phase 1: Setup\n- [X] T001 Init\n## Phase 2: Core\n- [ ] T002 Build\n- [ ] T003 Test\n' > specs/001/tasks.md
  printf '%s\n' '- [x] Ready' > specs/001/checklists/ux.md
  git add .
  git commit -m "init" >/dev/null 2>&1
  printf 'x = 1\n' > "${AUTO_DIR}/nongit/src/app.py"
  printf '## Phase 1\n- [ ] T001 Open\n' > "${AUTO_DIR}/nongit/specs/001/tasks.md"
  run_autoloop_bash_suite "Bash(Python)" "${AUTO_DIR}"
)

# Re-run with python3/python masked to verify pure Node.js fallback parity
if [ "$HAS_NODE" -eq 1 ]; then
  AUTO_NODE_DIR="${TMP_BASE}/autoloop_node"
  mkdir -p "${AUTO_NODE_DIR}/git/specs/001/checklists" "${AUTO_NODE_DIR}/git/src" "${AUTO_NODE_DIR}/git/.specify" "${AUTO_NODE_DIR}/nongit/specs/001" "${AUTO_NODE_DIR}/nongit/src" "${AUTO_NODE_DIR}/nongit/.specify"
  (
    python3() { return 127; }
    python() { return 127; }
    cd "${AUTO_NODE_DIR}/git"
    git init -b main >/dev/null 2>&1
    git config user.email "test@example.com"
    git config user.name "Test"
    printf '.specify/.autoloop-state.json\n.specify/.team-implement-state.json\n' > .gitignore
    printf 'def f(): return 1\n' > src/app.py
    printf '## Phase 1: Setup\n- [X] T001 Init\n## Phase 2: Core\n- [ ] T002 Build\n- [ ] T003 Test\n' > specs/001/tasks.md
    printf '%s\n' '- [x] Ready' > specs/001/checklists/ux.md
    git add .
    git commit -m "init" >/dev/null 2>&1
    printf 'x = 1\n' > "${AUTO_NODE_DIR}/nongit/src/app.py"
    printf '## Phase 1\n- [ ] T001 Open\n' > "${AUTO_NODE_DIR}/nongit/specs/001/tasks.md"
    run_autoloop_bash_suite "Bash(Node)" "${AUTO_NODE_DIR}"
  )
else
  echo "[INFO] node not on PATH; skipping Autoloop(Node) fallback sub-suite."
fi

echo "[Bash] Testing v1.5.0 UTF-8 BOM tolerance (Python + Node) across autoloop, teamwork, and install.sh..."
BOM_DIR="${TMP_BASE}/bom_v150"
mkdir -p "${BOM_DIR}/py/specs/001" "${BOM_DIR}/py/src" "${BOM_DIR}/py/.specify" "${BOM_DIR}/node/specs/001" "${BOM_DIR}/node/src" "${BOM_DIR}/node/.specify" "${BOM_DIR}/ws_py" "${BOM_DIR}/ws_node"

run_bom_suite() {
  local label="$1"
  local base="$2"
  local tasks_f="${base}/specs/001/tasks.md"
  local auto_st="${base}/.specify/.autoloop-state.json"
  local team_st="${base}/.specify/.team-implement-state.json"
  printf 'x = 1\n' > "${base}/src/app.py"
  # Write UTF-8 BOM (EF BB BF) at start of tasks.md (Phase 1 on line 1)
  printf '\xef\xbb\xbf## Phase 1: Setup\n- [ ] T001 Init\n' > "${tasks_f}"
  local ws_out
  ws_out="$(autoloop_workspace_status "specs/001/tasks.md" "${base}")"
  assert_eq "$("$PY_EXE" -c 'import json,sys; o=json.loads(sys.argv[1]); print(str(o["max_phase_num"])+"|"+",".join(o["open_task_ids"]))' "$ws_out" | tr -d '\r')" "1|T001" "${label}: autoloop_workspace_status strips UTF-8 BOM on line 1"

  # Write UTF-8 BOM autoloop state (with required_confirmations=1), then step it -> must parse and emit version 1.7.2 without BOM
  printf '\xef\xbb\xbf{"version":"1.7.2","feature_dir":"specs/001","tasks_file":"specs/001/tasks.md","impl_mode":"single","max_iterations":3,"required_confirmations":1,"consecutive_clean_audits":0,"confirmed_code_fingerprint":null,"current_iteration":1,"status":"running","halt_reason":null,"updated_at":"2026-12-18T00:00:00Z","history":[]}\n' > "${auto_st}"
  assert_eq "$(autoloop_step_state "$auto_st" "converged" '["T001"]' '[]' '[]' "fp1" "fp2" '[]')" "converged" "${label}: autoloop_step_state reads BOM state JSON"
  assert_eq "$("$PY_EXE" -c 'import json,pathlib,sys; b=pathlib.Path(sys.argv[1]).read_bytes(); bom=b.startswith(b"\xef\xbb\xbf"); print(str(bom).lower()+"|"+json.loads(b.decode("utf-8"))["version"])' "$(host_path "$auto_st")" | tr -d '\r')" "false|1.7.2" "${label}: autoloop_step_state rewrites BOM-free version 1.7.2"

  # Write UTF-8 BOM teamwork state, then run resolve_verified_resume in Non-Git repo + AUD-002/015 omitted fields test
  (
    cd "${base}"
    local tr_bom
    tr_bom="$(capture_verified_trace "" "specs/001/tasks.md" "src/app.py")"
    "$PY_EXE" - "$(host_path "$team_st")" "$tr_bom" <<'PY'
import json, pathlib, sys
sp, tr_str = sys.argv[1:]
tr = json.loads(tr_str)
st = {
    "version": "1.7.0",
    "feature_dir": "specs/001",
    "tasks_file": "specs/001/tasks.md",
    "isolation_mode": "inherit",
    "updated_at": "2026-12-15T00:00:00Z",
    "waves": [{
        "wave_id": "wave-1",
        "task_ids": ["T001"],
        "base_sha": None,
        "integrated_sha": None,
        "status": "verified",
        "worker_branches": [],
        "worker_commits": {},
        "integrated_workers": [],
        "wave_files": tr["wave_files"],
        "verified_head_sha": tr["verified_head_sha"],
        "verified_fingerprint": tr["verified_fingerprint"],
        "verified_uncommitted": tr["verified_uncommitted"],
        "fix_round": 0,
        "updated_at": "2026-12-15T00:00:00Z",
    }],
}
pathlib.Path(sp).write_bytes(b"\xef\xbb\xbf" + (json.dumps(st, indent=2) + "\n").encode("utf-8"))
PY
    local res_bom
    res_bom="$(resolve_verified_resume "$team_st" "wave-1" "specs/001/tasks.md")"
    printf '%s\n' "$res_bom" | grep -q '"valid":true'

    # AUD-002/AUD-015: BOM state JSON with omitted updated_at and verified_* downgrades cleanly
    "$PY_EXE" - "$(host_path "$team_st")" <<'PY'
import json, pathlib, sys
st = {
    "version": "1.7.0",
    "feature_dir": "specs/001",
    "tasks_file": "specs/001/tasks.md",
    "isolation_mode": "inherit",
    "waves": [{
        "wave_id": "wave-1",
        "task_ids": ["T001"],
        "base_sha": None,
        "status": "verified",
        "worker_branches": [],
        "worker_commits": {},
        "integrated_workers": [],
        "wave_files": ["src/app.py"],
        "fix_round": 0,
    }],
}
pathlib.Path(sys.argv[1]).write_bytes(b"\xef\xbb\xbf" + (json.dumps(st, indent=2) + "\n").encode("utf-8"))
PY
    if resolve_verified_resume "$team_st" "wave-1" "specs/001/tasks.md" >/dev/null; then
      echo "ASSERT FAILED: ${label}(AUD-002/015): omitted verified_* should downgrade" >&2
      exit 1
    fi
    "$PY_EXE" - "$(host_path "$team_st")" "$label" <<'PY'
import json, pathlib, sys
b = pathlib.Path(sys.argv[1]).read_bytes()
assert not b.startswith(b"\xef\xbb\xbf"), sys.argv[2] + ": BOM stripped on rewrite"
st = json.loads(b.decode("utf-8"))
assert st["waves"][0]["status"] == "integrated"
assert isinstance(st.get("updated_at"), str) and len(st["updated_at"]) > 0
assert isinstance(st["waves"][0].get("updated_at"), str) and len(st["waves"][0]["updated_at"]) > 0
PY
  )
}

run_bom_suite "Bash(Python BOM)" "${BOM_DIR}/py"
if [ "$HAS_NODE" -eq 1 ]; then
  (
    python3() { return 127; }
    python() { return 127; }
    run_bom_suite "Bash(Node BOM)" "${BOM_DIR}/node"
  )
else
  echo "[INFO] node not on PATH; skipping Bash(Node BOM) fallback sub-suite."
fi

# BOM AGENTS.md test for install.sh (genuinely isolated Python AND Node paths, incl. AUD-025 duplicate managed blocks!)
printf '\xef\xbb\xbf# Existing Rules Python\n' > "${BOM_DIR}/ws_py/AGENTS.md"
(
  # Remove node from PATH so install.sh MUST execute the Python branch (python3 or python)
  CLEAN_NO_NODE_PATH="$(printf '%s' "${PATH}" | tr ':' '\n' | grep -vi 'nodejs' | paste -sd: -)"
  NO_NODE_BIN="${TMP_BASE}/no_node_bin"
  mkdir -p "${NO_NODE_BIN}"
  printf '#!/usr/bin/env bash\nexit 127\n' > "${NO_NODE_BIN}/node"
  chmod +x "${NO_NODE_BIN}/node"
  PATH="${NO_NODE_BIN}:${CLEAN_NO_NODE_PATH}" "${REPO_ROOT}/install.sh" --addon-only --target workspace --workspace-path "${BOM_DIR}/ws_py" >/dev/null
)
assert_eq "$("$PY_EXE" -c 'import pathlib,sys; b=pathlib.Path(sys.argv[1]).read_bytes(); bom=b.startswith(b"\xef\xbb\xbf"); t=b.decode("utf-8"); print("|".join(str(x).lower() for x in (bom,"# Existing Rules Python" in t,"v1.7.2" in t)))' "$(host_path "${BOM_DIR}/ws_py/AGENTS.md")" | tr -d '\r')" "false|true|true" "install.sh (Python forced, no node) strips UTF-8 BOM from existing AGENTS.md and writes v1.7.2 bridge"

# AUD-025: Node-only fallback replaces duplicate managed blocks (/g flag) AND strips BOM + CRLF
if [ "$HAS_NODE" -eq 1 ]; then
  printf '\xef\xbb\xbf# Existing Rules Node\r\n\r\n<!-- SPECKIT-PLUS-BRIDGE:START -->\r\nSTALE_BLOCK_1\r\n<!-- SPECKIT-PLUS-BRIDGE:END -->\r\n\r\n<!-- SPECKIT-PLUS-BRIDGE:START -->\r\nSTALE_BLOCK_2\r\n<!-- SPECKIT-PLUS-BRIDGE:END -->\r\n' > "${BOM_DIR}/ws_node/AGENTS.md"
  (
    # Mask BOTH python3 AND python via PATH shims so install.sh MUST use Node fallback
    NO_PY_BIN="${TMP_BASE}/no_py_bin"
    mkdir -p "${NO_PY_BIN}"
    printf '#!/usr/bin/env bash\nexit 127\n' > "${NO_PY_BIN}/python3"
    printf '#!/usr/bin/env bash\nexit 127\n' > "${NO_PY_BIN}/python"
    chmod +x "${NO_PY_BIN}/python3" "${NO_PY_BIN}/python"
    PATH="${NO_PY_BIN}:${PATH}" "${REPO_ROOT}/install.sh" --addon-only --target workspace --workspace-path "${BOM_DIR}/ws_node" >/dev/null
  )
  assert_eq "$("$PY_EXE" -c 'import pathlib,sys; b=pathlib.Path(sys.argv[1]).read_bytes(); bom=b.startswith(b"\xef\xbb\xbf"); t=b.decode("utf-8"); cr=b"\r" in b; print("|".join(str(x).lower() for x in (bom,cr,"# Existing Rules Node" in t,"v1.7.2" in t,"STALE_BLOCK_1" in t,"STALE_BLOCK_2" in t)))' "$(host_path "${BOM_DIR}/ws_node/AGENTS.md")" | tr -d '\r')" "false|false|true|true|false|false" "AUD-025: install.sh (Node forced) strips BOM/CRLF and replaces ALL duplicate managed blocks"
else
  echo "[INFO] node not on PATH; skipping install.sh Node.js fallback sub-suite."
fi

# NEW-167-008: Idempotent duplicate SPECKIT-PLUS-BRIDGE collapse across codex & workspace (2 & 3 duplicate blocks, Python & Node parity)
echo "[Bash] Testing NEW-167-008 duplicate SPECKIT-PLUS-BRIDGE block collapse (codex + workspace, 2 & 3 blocks, Python + Node)..."
DUP167_DIR="${TMP_BASE}/new167_008_dup_bridge"
mkdir -p "${DUP167_DIR}"
NO_NODE_BIN_167="${TMP_BASE}/no_node_bin_167"
mkdir -p "${NO_NODE_BIN_167}"
printf '#!/usr/bin/env bash\nexit 127\n' > "${NO_NODE_BIN_167}/node"
chmod +x "${NO_NODE_BIN_167}/node"
NO_PY_BIN_167="${TMP_BASE}/no_py_bin_167"
mkdir -p "${NO_PY_BIN_167}"
printf '#!/usr/bin/env bash\nexit 127\n' > "${NO_PY_BIN_167}/python3"
printf '#!/usr/bin/env bash\nexit 127\n' > "${NO_PY_BIN_167}/python"
chmod +x "${NO_PY_BIN_167}/python3" "${NO_PY_BIN_167}/python"
CLEAN_NO_NODE_167="$(printf '%s' "${PATH}" | tr ':' '\n' | grep -vi 'nodejs' | paste -sd: -)"

for dup_tgt in codex workspace; do
  for dup_cnt in 2 3; do
    for dup_rt in py node; do
      if [ "$dup_rt" = "node" ] && [ "$HAS_NODE" -ne 1 ]; then
        continue
      fi
      dup_root="${DUP167_DIR}/${dup_tgt}_${dup_cnt}_${dup_rt}"
      mkdir -p "${dup_root}"
      dup_agents="${dup_root}/AGENTS.md"
      "$PY_EXE" - "$(host_path "$dup_agents")" "$dup_cnt" <<'PY'
import pathlib, sys
p, cnt = pathlib.Path(sys.argv[1]), int(sys.argv[2])
if cnt == 2:
    body = (
        "# Custom Header\r\n\r\n"
        "<!-- SPECKIT-PLUS-BRIDGE:START -->\r\nSTALE_DUP_1\r\n<!-- SPECKIT-PLUS-BRIDGE:END -->\r\n\r\n"
        "# Custom Middle Section\r\nKeep middle verbatim.\r\n\r\n"
        "<!-- SPECKIT-PLUS-BRIDGE:START -->\r\nSTALE_DUP_2\r\n<!-- SPECKIT-PLUS-BRIDGE:END -->\r\n\r\n"
        "# Custom Footer Section\r\nKeep footer verbatim.\r\n"
    )
else:
    body = (
        "# Custom Header\r\n\r\n"
        "<!-- SPECKIT-PLUS-BRIDGE:START -->\r\nSTALE_DUP_1\r\n<!-- SPECKIT-PLUS-BRIDGE:END -->\r\n\r\n"
        "# Custom Middle 1\r\nKeep mid1 verbatim.\r\n\r\n"
        "<!-- SPECKIT-PLUS-BRIDGE:START -->\r\nSTALE_DUP_2\r\n<!-- SPECKIT-PLUS-BRIDGE:END -->\r\n\r\n"
        "# Custom Middle 2\r\nKeep mid2 verbatim.\r\n\r\n"
        "<!-- SPECKIT-PLUS-BRIDGE:START -->\r\nSTALE_DUP_3\r\n<!-- SPECKIT-PLUS-BRIDGE:END -->\r\n\r\n"
        "# Custom Footer Section\r\nKeep footer verbatim.\r\n"
    )
p.write_bytes(b"\xef\xbb\xbf" + body.encode("utf-8"))
PY
      if [ "$dup_rt" = "py" ]; then
        dup_path="${NO_NODE_BIN_167}:${CLEAN_NO_NODE_167}"
      else
        dup_path="${NO_PY_BIN_167}:${PATH}"
      fi
      if [ "$dup_tgt" = "codex" ]; then
        PATH="${dup_path}" "${REPO_ROOT}/install.sh" --addon-only --target codex --config-root "${dup_root}" >/dev/null
      else
        PATH="${dup_path}" "${REPO_ROOT}/install.sh" --addon-only --target workspace --workspace-path "${dup_root}" >/dev/null
      fi
      dup_sha_pass1="$("$PY_EXE" - "$(host_path "$dup_agents")" "$(host_path "${REPO_ROOT}/rules/AGENTS.md")" "${dup_tgt}/${dup_cnt}/${dup_rt}" "$dup_cnt" <<'PY'
import hashlib, pathlib, re, sys
p, canon_p, tag, cnt = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2]), sys.argv[3], int(sys.argv[4])
raw = p.read_bytes()
assert not raw.startswith(b"\xef\xbb\xbf"), f"NEW-167-008({tag}): BOM found"
assert b"\r" not in raw, f"NEW-167-008({tag}): CR found"
txt = raw.decode("utf-8")
start = "<!-- SPECKIT-PLUS-BRIDGE:START -->"
end = "<!-- SPECKIT-PLUS-BRIDGE:END -->"
assert txt.count(start) == 1 and txt.count(end) == 1, f"NEW-167-008({tag}): managed_block_count != 1 ({txt.count(start)}/{txt.count(end)})"
assert "STALE_DUP_" not in txt, f"NEW-167-008({tag}): stale duplicate block content leaked"
assert "\n\n\n" not in txt, f"NEW-167-008({tag}): triple-newline gap found"
assert "# Custom Header" in txt and "# Custom Footer Section\nKeep footer verbatim." in txt, f"NEW-167-008({tag}): header/footer lost"
if cnt == 2:
    assert "# Custom Middle Section\nKeep middle verbatim." in txt, f"NEW-167-008({tag}): middle text lost"
else:
    assert "# Custom Middle 1\nKeep mid1 verbatim." in txt and "# Custom Middle 2\nKeep mid2 verbatim." in txt, f"NEW-167-008({tag}): mid1/mid2 lost"
m = re.search(re.escape(start) + r"\n(.*?)\n" + re.escape(end), txt, re.S)
assert m is not None, f"NEW-167-008({tag}): managed block extraction failed"
inner = m.group(1).strip()
canon = canon_p.read_text(encoding="utf-8").replace("\r\n", "\n").replace("\r", "\n").strip()
assert hashlib.sha256(inner.encode("utf-8")).hexdigest() == hashlib.sha256(canon.encode("utf-8")).hexdigest(), f"NEW-167-008({tag}): canonical SHA-256 mismatch"
assert inner == canon, f"NEW-167-008({tag}): inner body mismatch"
print(hashlib.sha256(raw).hexdigest())
PY
)"
      # Idempotency re-run check
      if [ "$dup_tgt" = "codex" ]; then
        PATH="${dup_path}" "${REPO_ROOT}/install.sh" --addon-only --target codex --config-root "${dup_root}" >/dev/null
      else
        PATH="${dup_path}" "${REPO_ROOT}/install.sh" --addon-only --target workspace --workspace-path "${dup_root}" >/dev/null
      fi
      dup_sha_pass2="$("$PY_EXE" -c 'import hashlib,pathlib,sys; print(hashlib.sha256(pathlib.Path(sys.argv[1]).read_bytes()).hexdigest())' "$(host_path "$dup_agents")" | tr -d '\r')"
      assert_eq "$dup_sha_pass2" "$(printf '%s' "$dup_sha_pass1" | tr -d '\r')" "NEW-167-008(${dup_tgt}/${dup_cnt}/${dup_rt}): re-run is byte-for-byte idempotent"
    done
    if [ "$HAS_NODE" -eq 1 ]; then
      cmp -s "${DUP167_DIR}/${dup_tgt}_${dup_cnt}_py/AGENTS.md" "${DUP167_DIR}/${dup_tgt}_${dup_cnt}_node/AGENTS.md" || { echo "ASSERT FAILED: NEW-167-008(${dup_tgt}/${dup_cnt}): Python and Node outputs differ" >&2; exit 1; }
    fi
  done
done

# Bash .gitignore preflight UTF-8 BOM line-1 test (autoloop + teamwork)
GI_BOM_REPO="${TMP_BASE}/gi_bom_repo"
mkdir -p "${GI_BOM_REPO}"
(
  cd "${GI_BOM_REPO}"
  git init -q
  git config user.name "SpecKit Test"
  git config user.email "test@example.com"
  printf '\357\273\277.specify/.autoloop-state.json\r\n!.specify/.autoloop-state.json\r\n' > .gitignore
  bom="$(printf '\357\273\277')"
  LC_ALL=C sed "1s/^${bom}//" .gitignore | tr -d '\r' | grep -qxF -- '.specify/.autoloop-state.json'
  # Also test real autoloop Bash preflight block against BOM .gitignore containing only *.log (no trailing LF)
  printf '\357\273\277*.log' > .gitignore
  IMPL_MODE=team bash -c "$(awk '/^- \*\*Bash \(Linux \/ macOS \/ Git Bash\)\*\*:/{f=1;next} f && /^  ```bash$/{c=1;next} c && /^  ```$/{exit} c{sub(/^  /,""); print}' "${AUTO_PROTO_MD}")"
  git check-ignore -q -- '.specify/.autoloop-state.json'
  git check-ignore -q -- '.specify/.team-implement-state.json'
  git check-ignore -q -- '.specify/.worktrees/'
)

# Test install.sh across ALL 6 targets (antigravity, agy, codex, claude, cursor, workspace) with bracketed paths [v1.6]
BRACKET_SH="${TMP_BASE}/bracket_targets[v1.6]"
mkdir -p "${BRACKET_SH}/ws[v1.6]"
"${REPO_ROOT}/install.sh" --addon-only --target agy --config-root "${BRACKET_SH}/cfg_agy[v1.6]" >/dev/null
grep -q '"version": "1.7.2"' "${BRACKET_SH}/cfg_agy[v1.6]/plugins/speckit-bridge/plugin.json"
grep -q '"logo": "assets/logo.svg"' "${BRACKET_SH}/cfg_agy[v1.6]/plugins/speckit-bridge/plugin.json"
[ -f "${BRACKET_SH}/cfg_agy[v1.6]/plugins/speckit-bridge/assets/logo.svg" ]
assert_dir_utf8_no_bom_lf "${BRACKET_SH}/cfg_agy[v1.6]" "AUD-001(install.sh agy)"

"${REPO_ROOT}/install.sh" --addon-only --target codex --config-root "${BRACKET_SH}/cfg_codex[v1.6]" >/dev/null
grep -q 'v1.7.2' "${BRACKET_SH}/cfg_codex[v1.6]/AGENTS.md"
assert_dir_utf8_no_bom_lf "${BRACKET_SH}/cfg_codex[v1.6]" "AUD-001(install.sh codex)"

"${REPO_ROOT}/install.sh" --addon-only --target claude --config-root "${BRACKET_SH}/cfg_claude[v1.6]" >/dev/null
grep -q 'v1.7.2' "${BRACKET_SH}/cfg_claude[v1.6]/rules/speckit-bridge.md"
assert_dir_utf8_no_bom_lf "${BRACKET_SH}/cfg_claude[v1.6]" "AUD-001(install.sh claude)"

"${REPO_ROOT}/install.sh" --addon-only --target cursor --config-root "${BRACKET_SH}/cfg_cursor[v1.6]" >/dev/null
grep -q 'alwaysApply: true' "${BRACKET_SH}/cfg_cursor[v1.6]/rules/speckit-bridge.mdc"
grep -q 'v1.7.2' "${BRACKET_SH}/cfg_cursor[v1.6]/rules/speckit-bridge.mdc"
assert_dir_utf8_no_bom_lf "${BRACKET_SH}/cfg_cursor[v1.6]" "AUD-001(install.sh cursor)"

"${REPO_ROOT}/install.sh" --addon-only --target workspace --workspace-path "${BRACKET_SH}/ws[v1.6]" >/dev/null
grep -q 'v1.7.2' "${BRACKET_SH}/ws[v1.6]/AGENTS.md"
assert_dir_utf8_no_bom_lf "${BRACKET_SH}/ws[v1.6]" "AUD-001(install.sh workspace)"

# AUD-014: Reject empty/whitespace --workspace-path and warn when --config-root is passed with --target workspace
for bad_ws in "" "   "; do
  if "${REPO_ROOT}/install.sh" --addon-only --target workspace --workspace-path "$bad_ws" >/dev/null 2>&1; then
    echo "ASSERT FAILED: AUD-014 install.sh should reject --workspace-path '${bad_ws}'" >&2
    exit 1
  fi
done
mkdir -p "${BRACKET_SH}/ws_warn"
ws_warn_out="$("${REPO_ROOT}/install.sh" --addon-only --target workspace --workspace-path "${BRACKET_SH}/ws_warn" --config-root "${BRACKET_SH}/ignored_cfg")"
printf '%s\n' "$ws_warn_out" | grep -q '\[WARN\].*--config-root'
[ -f "${BRACKET_SH}/ws_warn/AGENTS.md" ]
[ ! -e "${BRACKET_SH}/ignored_cfg" ]

# NEW-005: Reject empty/whitespace --config-root on non-workspace targets without creating whitespace directories
for bad_cfg in "" "   "; do
  if "${REPO_ROOT}/install.sh" --addon-only --target antigravity --config-root "$bad_cfg" >/dev/null 2>&1; then
    echo "ASSERT FAILED: NEW-005 install.sh should reject --config-root '${bad_cfg}' on antigravity" >&2
    exit 1
  fi
done
ws_dir_cnt="$("$PY_BIN" - "$(host_path "${BRACKET_SH}")" <<'PY'
import pathlib, sys
print(sum(1 for p in pathlib.Path(sys.argv[1]).iterdir() if p.name.strip() == ""))
PY
)"
assert_eq "$ws_dir_cnt" "0" "NEW-005: whitespace --config-root did NOT create whitespace directory"

# AUD-013: Re-running install.sh WITHOUT --with-graphify auto-upgrades pre-existing speckit-graph
UPG_SH="${TMP_BASE}/upg_sh"
"${REPO_ROOT}/install.sh" --addon-only --target antigravity --config-root "${UPG_SH}/ag" --with-graphify >/dev/null
printf 'STALE_SH_AG\n' > "${UPG_SH}/ag/plugins/speckit-graph/skills/speckit-graph/SKILL.md"
upg_ag_out="$("${REPO_ROOT}/install.sh" --addon-only --target antigravity --config-root "${UPG_SH}/ag")"
printf '%s\n' "$upg_ag_out" | grep -q '\[OK\] Upgraded existing'
! grep -q 'STALE_SH_AG' "${UPG_SH}/ag/plugins/speckit-graph/skills/speckit-graph/SKILL.md"

"${REPO_ROOT}/install.sh" --addon-only --target codex --config-root "${UPG_SH}/codex" --with-graphify >/dev/null
printf 'STALE_SH_CODEX\n' > "${UPG_SH}/codex/skills/speckit-graph/SKILL.md"
upg_codex_out="$("${REPO_ROOT}/install.sh" --addon-only --target codex --config-root "${UPG_SH}/codex")"
printf '%s\n' "$upg_codex_out" | grep -q '\[OK\] Upgraded existing'
! grep -q 'STALE_SH_CODEX' "${UPG_SH}/codex/skills/speckit-graph/SKILL.md"

# AUD-001: Install from a CRLF-converted temp copy of rules/AGENTS.md, assets/logo.svg, a skill, and speckit-graph -> strict LF & 0 BOM across all 6 targets
CRLF_SRC="${TMP_BASE}/crlf_src_sh"
mkdir -p "${CRLF_SRC}/rules" "${CRLF_SRC}/assets" "${CRLF_SRC}/skills" "${CRLF_SRC}/addons"
cp "${REPO_ROOT}/install.sh" "${CRLF_SRC}/install.sh"
chmod +x "${CRLF_SRC}/install.sh"
for psk in speckit-discuss speckit-council speckit-team-implement speckit-autoloop speckit-qa; do
  cp -R "${REPO_ROOT}/skills/${psk}" "${CRLF_SRC}/skills/${psk}"
done
cp -R "${REPO_ROOT}/addons/speckit-graph" "${CRLF_SRC}/addons/speckit-graph"
cp "${REPO_ROOT}/rules/AGENTS.md" "${CRLF_SRC}/rules/AGENTS.md"
cp "${REPO_ROOT}/assets/logo.svg" "${CRLF_SRC}/assets/logo.svg"
"$PY_BIN" - "$(host_path "${CRLF_SRC}")" <<'PY'
import pathlib, sys
root = pathlib.Path(sys.argv[1])
for rel in ("rules/AGENTS.md", "assets/logo.svg", "skills/speckit-discuss/SKILL.md", "addons/speckit-graph/plugin.json"):
    p = root / rel
    txt = p.read_text(encoding="utf-8").replace("\r\n", "\n").replace("\n", "\r\n")
    prefix = b"\xef\xbb\xbf" if rel.endswith(".md") else b""
    p.write_bytes(prefix + txt.encode("utf-8"))
PY
CRLF_OUT="${TMP_BASE}/crlf_out_sh"
mkdir -p "${CRLF_OUT}/workspace"
for tgt in antigravity agy codex claude cursor; do
  "${CRLF_SRC}/install.sh" --addon-only --with-graphify --target "${tgt}" --config-root "${CRLF_OUT}/${tgt}" >/dev/null
  assert_dir_utf8_no_bom_lf "${CRLF_OUT}/${tgt}" "AUD-001(CRLF-src install.sh ${tgt})"
done
printf '\xef\xbb\xbf# Existing CRLF\r\n' > "${CRLF_OUT}/workspace/AGENTS.md"
"${CRLF_SRC}/install.sh" --addon-only --with-graphify --target workspace --workspace-path "${CRLF_OUT}/workspace" >/dev/null
assert_dir_utf8_no_bom_lf "${CRLF_OUT}/workspace" "AUD-001(CRLF-src install.sh workspace)"

# NEW-004: Cursor speckit-bridge.mdc must contain 0 occurrences of EF BB BF anywhere (byte 0 or mid-file) and 0 CR bytes
"$PY_BIN" - "$(host_path "${CRLF_OUT}/cursor/rules/speckit-bridge.mdc")" <<'PY'
import pathlib, sys
raw = pathlib.Path(sys.argv[1]).read_bytes()
assert b"\xef\xbb\xbf" not in raw, f"NEW-004: BOM byte sequence found in {sys.argv[1]}"
assert b"\r" not in raw, f"NEW-004: CR byte found in {sys.argv[1]}"
PY

# NEW-006: POSIX awk-only install.sh test (masking python3, python, and node) on CRLF+BOM temp repo copy
POSIX_PATH="/usr/bin:/bin"
if PATH="${POSIX_PATH}" bash -c 'command -v python3 >/dev/null 2>&1 || command -v python >/dev/null 2>&1 || command -v node >/dev/null 2>&1'; then
  POSIX_MASK_DIR="${TMP_BASE}/posix_mask_bin"
  mkdir -p "${POSIX_MASK_DIR}"
  for mbin in python3 python node; do
    printf '#!/usr/bin/env bash\nexit 127\n' > "${POSIX_MASK_DIR}/${mbin}"
    chmod +x "${POSIX_MASK_DIR}/${mbin}"
  done
  POSIX_PATH="${POSIX_MASK_DIR}:/usr/bin:/bin"
fi
POSIX_OUT="${TMP_BASE}/posix_awk_out"
mkdir -p "${POSIX_OUT}"
(
  export PATH="${POSIX_PATH}"
  if python3 -c "import sys" >/dev/null 2>&1 || python -c "import sys" >/dev/null 2>&1 || node -e "process.exit(0)" >/dev/null 2>&1; then
    echo "ASSERT FAILED: NEW-006 restricted PATH still exposes working python or node" >&2
    exit 1
  fi
  for tgt in antigravity claude cursor; do
    "${CRLF_SRC}/install.sh" --addon-only --with-graphify --target "${tgt}" --config-root "${POSIX_OUT}/${tgt}" >/dev/null
  done
)
"$PY_BIN" - "$(host_path "${POSIX_OUT}")" <<'PY'
import pathlib, sys
root = pathlib.Path(sys.argv[1])
exts = {".md", ".mdc", ".ps1", ".psm1", ".sh", ".bash", ".py", ".js", ".mjs", ".cjs", ".json", ".yml", ".yaml", ".svg", ".txt"}
for tgt in ("antigravity", "claude", "cursor"):
    files = [p for p in (root / tgt).rglob("*") if p.is_file() and p.suffix.lower() in exts]
    assert files, f"NEW-006(POSIX): no files under {tgt}"
    for p in files:
        raw = p.read_bytes()
        assert b"\xef\xbb\xbf" not in raw, f"NEW-006(POSIX): BOM found in {p}"
        assert b"\r" not in raw, f"NEW-006(POSIX): CR found in {p}"
mdc = (root / "cursor/rules/speckit-bridge.mdc").read_bytes()
assert mdc.endswith(b"\n"), "NEW-006(POSIX): cursor speckit-bridge.mdc lost trailing newline"
PY

# NEW-163-005: cursor install.sh with rules/AGENTS.md having BOM + CRLF + NO trailing newline (Python & POSIX awk)
CUR_NONL_SRC="${TMP_BASE}/cursor_nonl_src"
CUR_NONL_OUT="${TMP_BASE}/cursor_nonl_out"
cp -R "${REPO_ROOT}" "${CUR_NONL_SRC}"
rm -rf "${CUR_NONL_SRC}/.git"
"$PY_BIN" - "$(host_path "${CUR_NONL_SRC}/rules/AGENTS.md")" <<'PY'
import pathlib, sys
p = pathlib.Path(sys.argv[1])
txt = p.read_text(encoding="utf-8").replace("\r\n", "\n").rstrip("\n")
p.write_bytes(b"\xef\xbb\xbf" + txt.replace("\n", "\r\n").encode("utf-8"))
PY
mkdir -p "${CUR_NONL_OUT}/py" "${CUR_NONL_OUT}/posix"
"${CUR_NONL_SRC}/install.sh" --addon-only --target cursor --config-root "${CUR_NONL_OUT}/py" >/dev/null
(
  export PATH="${POSIX_PATH}"
  "${CUR_NONL_SRC}/install.sh" --addon-only --target cursor --config-root "${CUR_NONL_OUT}/posix" >/dev/null
)
"$PY_BIN" - "$(host_path "${CUR_NONL_OUT}/py/rules/speckit-bridge.mdc")" "$(host_path "${CUR_NONL_OUT}/posix/rules/speckit-bridge.mdc")" <<'PY'
import pathlib, sys
for label, fp in (("Python", sys.argv[1]), ("POSIX-awk", sys.argv[2])):
    raw = pathlib.Path(fp).read_bytes()
    assert b"\xef\xbb\xbf" not in raw, f"NEW-163-005({label}): BOM found in {fp}"
    assert b"\r" not in raw, f"NEW-163-005({label}): CR found in {fp}"
    assert not raw.endswith(b"\n"), f"NEW-163-005({label}): expected NO trailing newline (ends_nl=False) in {fp}"
assert pathlib.Path(sys.argv[1]).read_bytes() == pathlib.Path(sys.argv[2]).read_bytes(), "NEW-163-005: Python and POSIX awk cursor outputs must match byte-for-byte"
PY

# NEW-007: Byte-for-byte parity of normalize_utf8_lf across Python, Node, and POSIX awk
NORM_PAR_DIR="${TMP_BASE}/norm_parity_sh"
mkdir -p "${NORM_PAR_DIR}"
NORM_HELPER_SH="${TMP_BASE}/norm_helper_extracted.sh"
"$PY_BIN" - "$(host_path "${REPO_ROOT}/install.sh")" "$(host_path "${NORM_HELPER_SH}")" <<'PY'
import pathlib, sys
src = pathlib.Path(sys.argv[1]).read_text(encoding="utf-8")
s = src.index("_norm_one_posix() {")
e = src.index('\ncase "${TARGET}"', s)
pathlib.Path(sys.argv[2]).write_text("#!/usr/bin/env bash\nset -euo pipefail\n" + src[s:e] + "\n", encoding="utf-8", newline="\n")
PY
"$PY_BIN" - "$(host_path "${NORM_PAR_DIR}")" <<'PY'
import pathlib, sys
base = pathlib.Path(sys.argv[1])
bom = b"\xef\xbb\xbf"
fixtures = {
    "a.js": bom + b"const x = 1;\r\nconst y = 2;\r\n",
    "b.txt": bom + b"no trailing nl\r\nline2",
    "c.psm1": bom + b"a\r\r\nb\rc",
    "d.bash": b"echo hi\r",
    "e.Md": bom + b"# Title\r\n",
    "f.Json": bom + b'{"k":1}\r\n',
    "g.mjs": b"export default 1;\r\n",
    "h.cjs": b"module.exports = 1;\r\n",
    "bomonly.md": bom,
    "empty.txt": b"",
    ".md": bom + b"dotfile\r\n",
}
for mode in ("py", "node", "posix"):
    d = base / mode
    d.mkdir(parents=True, exist_ok=True)
    for name, data in fixtures.items():
        (d / name).write_bytes(data)
PY
bash -c 'source "$1"; PY_RT="$2"; PY_WIN32="$3"; NODE_BIN=""; NODE_WIN32="false"; normalize_utf8_lf "$4"' _ "$NORM_HELPER_SH" "$PY_BIN" "$([ "$IS_WIN_PY" -eq 1 ] && echo true || echo false)" "${NORM_PAR_DIR}/py"
if [ "$HAS_NODE" -eq 1 ]; then
  bash -c '
    source "$1"
    PY_RT=""; PY_WIN32="false"
    NODE_BIN="$(command -v node)"
    NODE_WIN32="false"
    if command -v cygpath >/dev/null 2>&1 && "$NODE_BIN" -e "process.exit(process.platform===\"win32\"?0:1)" 2>/dev/null; then
      NODE_WIN32="true"
    fi
    normalize_utf8_lf "$2"
  ' _ "$NORM_HELPER_SH" "${NORM_PAR_DIR}/node"
else
  echo "[INFO] node not on PATH; skipping normalize_utf8_lf Node.js parity branch."
fi
bash -c '
  source "$1"
  PY_RT=""; PY_WIN32="false"; NODE_BIN=""; NODE_WIN32="false"
  normalize_utf8_lf "$2"
' _ "$NORM_HELPER_SH" "${NORM_PAR_DIR}/posix"
"$PY_BIN" - "$(host_path "${NORM_PAR_DIR}")" "$HAS_NODE" <<'PY'
import pathlib, sys
base = pathlib.Path(sys.argv[1])
has_node = sys.argv[2] == "1"
bom = b"\xef\xbb\xbf"
expected = {
    "a.js": b"const x = 1;\nconst y = 2;\n",
    "b.txt": b"no trailing nl\nline2",
    "c.psm1": b"a\n\nb\nc",
    "d.bash": b"echo hi\n",
    "e.Md": b"# Title\n",
    "f.Json": b'{"k":1}\n',
    "g.mjs": b"export default 1;\n",
    "h.cjs": b"module.exports = 1;\n",
    "bomonly.md": b"",
    "empty.txt": b"",
    ".md": bom + b"dotfile\r\n",
}
modes = ("py", "node", "posix") if has_node else ("py", "posix")
for mode in modes:
    for name, exp in expected.items():
        act = (base / mode / name).read_bytes()
        assert act == exp, f"NEW-007({mode}) {name}: {act!r} != {exp!r}"
PY

# AUD-031: Default codex layout without --config-root under temp HOME
TEMP_HOME_CODEX="${TMP_BASE}/temp_home_codex"
mkdir -p "${TEMP_HOME_CODEX}"
HOME="${TEMP_HOME_CODEX}" "${REPO_ROOT}/install.sh" --addon-only --target codex >/dev/null
[ -f "${TEMP_HOME_CODEX}/.codex/AGENTS.md" ]
[ -f "${TEMP_HOME_CODEX}/.agents/skills/speckit-discuss/SKILL.md" ]
assert_dir_utf8_no_bom_lf "${TEMP_HOME_CODEX}" "AUD-031(default codex layout)"

echo "[Bash] Testing R6 install.sh into isolated temp --config-root (default 14 skills & --addon-only)..."
INST_FULL="${TMP_BASE}/inst_full"
"${REPO_ROOT}/install.sh" --target antigravity --config-root "${INST_FULL}" >/dev/null
skill_count_full="$(find "${INST_FULL}/skills" -mindepth 1 -maxdepth 1 -type d -name 'speckit-*' | wc -l | tr -d ' ')"
assert_eq "$skill_count_full" "14" "install.sh default installs all 14 skills"
[ -f "${INST_FULL}/skills/speckit-qa/SKILL.md" ]
[ -f "${INST_FULL}/skills/speckit-qa/references/qa-protocol.md" ]
[ ! -e "${INST_FULL}/plugins/speckit-graph" ]
[ ! -e "${INST_FULL}/skills/speckit-graph" ]
grep -q '"version": "1.7.2"' "${INST_FULL}/plugins/speckit-bridge/plugin.json"
grep -q '"logo": "assets/logo.svg"' "${INST_FULL}/plugins/speckit-bridge/plugin.json"
[ -f "${INST_FULL}/plugins/speckit-bridge/assets/logo.svg" ]
assert_dir_utf8_no_bom_lf "${INST_FULL}" "AUD-001(install.sh antigravity full)"

INST_ADDON="${TMP_BASE}/inst_addon"
mkdir -p "${INST_ADDON}/skills/speckit-specify"
printf 'CORE_PRESERVED\n' > "${INST_ADDON}/skills/speckit-specify/SKILL.md"
"${REPO_ROOT}/install.sh" --addon-only --target antigravity --config-root "${INST_ADDON}" >/dev/null
assert_eq "$(cat "${INST_ADDON}/skills/speckit-specify/SKILL.md")" "CORE_PRESERVED" "install.sh --addon-only preserves core skills"
[ -d "${INST_ADDON}/skills/speckit-team-implement" ]
[ -d "${INST_ADDON}/skills/speckit-discuss" ]
[ -d "${INST_ADDON}/skills/speckit-council" ]
[ -d "${INST_ADDON}/skills/speckit-autoloop" ]
[ -f "${INST_ADDON}/skills/speckit-autoloop/references/autoloop-protocol.md" ]
[ -d "${INST_ADDON}/skills/speckit-qa" ]
[ -f "${INST_ADDON}/skills/speckit-qa/SKILL.md" ]
[ -f "${INST_ADDON}/skills/speckit-qa/references/qa-protocol.md" ]
assert_eq "$(find "${INST_ADDON}/skills" -mindepth 1 -maxdepth 1 -type d -name 'speckit-*' | wc -l | tr -d ' ')" "6" "install.sh --addon-only keeps 1 core + 5 Plus skills"
[ ! -e "${INST_ADDON}/plugins/speckit-graph" ]
[ ! -e "${INST_ADDON}/skills/speckit-graph" ]
grep -q '"version": "1.7.2"' "${INST_ADDON}/plugins/speckit-bridge/plugin.json"
grep -q '"logo": "assets/logo.svg"' "${INST_ADDON}/plugins/speckit-bridge/plugin.json"
[ -f "${INST_ADDON}/plugins/speckit-bridge/assets/logo.svg" ]

echo "[Bash] Testing v1.6.0 speckit-graph helpers (Python 3 + Node fallback parity, BOM, bracketed paths)..."
GRAPH_SUITE_BASE="${TMP_BASE}/graph_v160"
mkdir -p "${GRAPH_SUITE_BASE}"

run_graph_bash_suite() {
  local label="$1"
  local root_dir="$2"
  local out_summary_file="$3"
  local proj="${root_dir}/proj[v1.6]"
  local mode_dir="${root_dir}/modes_proj[v1.6]"
  local unborn="${root_dir}/unborn[v1.6]"
  local nongit="${root_dir}/nongit[v1.6]"
  mkdir -p "${proj}/src" "${proj}/tests" "${proj}/specs/001-demo" "${proj}/graphify-out" "${proj}/.specify" "${mode_dir}/specs/002-mode"

  # 1. speckit_graph_resolve_mode (incl. AUD-031 0-checkbox tasks.md)
  assert_eq "$(speckit_graph_resolve_mode "" | tr -d '\r')" "scout" "${label}: empty dir arg -> scout"
  assert_eq "$(speckit_graph_resolve_mode "${mode_dir}/specs/missing" | tr -d '\r')" "scout" "${label}: missing dir -> scout"
  assert_eq "$(speckit_graph_resolve_mode "${mode_dir}/specs/002-mode" | tr -d '\r')" "scout" "${label}: empty feature dir -> scout"
  printf '\xef\xbb\xbf# Tasks\n\nNo checkboxes yet.\n' > "${mode_dir}/specs/002-mode/tasks.md"
  assert_eq "$(speckit_graph_resolve_mode "${mode_dir}/specs/002-mode" | tr -d '\r')" "impact" "${label}(AUD-031): 0-checkbox tasks.md without plan.md -> impact"
  rm -f "${mode_dir}/specs/002-mode/tasks.md"
  printf '\xef\xbb\xbf# Plan\n' > "${mode_dir}/specs/002-mode/plan.md"
  assert_eq "$(speckit_graph_resolve_mode "${mode_dir}/specs/002-mode" | tr -d '\r')" "impact" "${label}: plan.md only -> impact"
  printf '\xef\xbb\xbf## Phase 1\n- [ ] T001 Init\n' > "${mode_dir}/specs/002-mode/tasks.md"
  assert_eq "$(speckit_graph_resolve_mode "${mode_dir}/specs/002-mode" | tr -d '\r')" "impact" "${label}: BOM tasks.md with open task -> impact"
  printf '\xef\xbb\xbf## Phase 1\n- [X] T001 Init\n- [x] T002 Done\n' > "${mode_dir}/specs/002-mode/tasks.md"
  assert_eq "$(speckit_graph_resolve_mode "${mode_dir}/specs/002-mode" | tr -d '\r')" "sync" "${label}: BOM tasks.md all done -> sync"
  assert_eq "$(speckit_graph_resolve_mode "${mode_dir}/specs/002-mode" "SCOUT" | tr -d '\r')" "scout" "${label}: explicit override -> scout"
  if speckit_graph_resolve_mode "${mode_dir}/specs/002-mode" "invalid_mode" >/dev/null 2>&1; then
    echo "ASSERT FAILED: ${label}: invalid mode should fail" >&2
    exit 1
  fi

  # 1b. AUD-022: speckit_graph_resolve_path rejects ./, ., .., sub/.., and directories; unsafe GRAPHIFY_OUT falls back safely
  local rp_dir="${root_dir}/rp_proj[v1.6.3]"
  mkdir -p "${rp_dir}/sub" "${rp_dir}/custom_out"
  local rp_err="${root_dir}/rp_err.txt"
  for bad_gp in "./" "." ".." "sub/.." "sub/" "sub"; do
    if speckit_graph_resolve_path "${rp_dir}" "${bad_gp}" >/dev/null 2>"$rp_err"; then
      echo "ASSERT FAILED: ${label}(AUD-022): expected resolve_path to reject '${bad_gp}'" >&2
      exit 1
    fi
    grep -q "INVALID_GRAPH_PATH" "$rp_err" || { echo "ASSERT FAILED: ${label}(AUD-022): missing INVALID_GRAPH_PATH for '${bad_gp}'" >&2; cat "$rp_err" >&2; exit 1; }
  done
  local def_gp custom_gp
  def_gp="$(speckit_graph_resolve_path "${rp_dir}" "" "" | tr -d '\r')"
  for bad_go in "./" "sub/.." "." ".." "../outside"; do
    assert_eq "$(speckit_graph_resolve_path "${rp_dir}" "" "${bad_go}" | tr -d '\r')" "$def_gp" "${label}(AUD-022): unsafe GRAPHIFY_OUT='${bad_go}' falls back to default"
  done
  custom_gp="$(speckit_graph_resolve_path "${rp_dir}" "" "custom_out" | tr -d '\r')"
  printf '%s\n' "$custom_gp" | grep -q '/custom_out/graph\.json$'

  # 1b-ext. NEW-165-007 (Part 1): speckit_graph_resolve_path CWD fallback symmetry (no sibling/child-subdir decoy across abs & relative RepoRoot; parent-CWD no doubling)
  local rp165_par="${root_dir}/rp165_007_par"
  local rp165_repo="${rp165_par}/proj[v1.6]"
  local rp165_sib="${root_dir}/rp165_007_sib"
  local rp165_sub="${rp165_repo}/sub"
  mkdir -p "${rp165_repo}/graphify-out" "${rp165_sib}/custom" "${rp165_sub}/custom"
  printf '{}\n' > "${rp165_repo}/graphify-out/graph.json"
  printf '{"decoy":"sib"}\n' > "${rp165_sib}/custom/graph.json"
  printf '{"decoy":"sub"}\n' > "${rp165_sub}/custom/graph.json"
  local rp165_got_sib rp165_got_sub rp165_got_par rp165_got_sib_rel rp165_got_sub_rel
  rp165_got_sib="$(cd "$rp165_sib" && speckit_graph_resolve_path "$rp165_repo" "custom/graph.json" | tr -d '\r')"
  rp165_got_sub="$(cd "$rp165_sub" && speckit_graph_resolve_path "$rp165_repo" "custom/graph.json" | tr -d '\r')"
  rp165_got_sib_rel="$(cd "$rp165_sib" && speckit_graph_resolve_path "../rp165_007_par/proj[v1.6]" "custom/graph.json" | tr -d '\r')"
  rp165_got_sub_rel="$(cd "$rp165_sub" && speckit_graph_resolve_path ".." "custom/graph.json" | tr -d '\r')"
  rp165_got_par="$(cd "$rp165_par" && speckit_graph_resolve_path "proj[v1.6]" "proj[v1.6]/graphify-out/graph.json" | tr -d '\r')"
  "$PY_EXE" - "$(host_path "$rp165_repo")" "$rp165_got_sib" "$rp165_got_sub" "$rp165_got_sib_rel" "$rp165_got_sub_rel" "$rp165_got_par" "${label}(NEW-165-007 Part 1)" <<'PY'
import os, sys
repo_host, got_sib, got_sub, got_sib_rel, got_sub_rel, got_par, tag = sys.argv[1:]
def norm(p):
    s = p.replace("\\", "/")
    return s.lower() if sys.platform == "win32" else s
exp_custom = os.path.abspath(os.path.join(repo_host, "custom/graph.json")).replace("\\", "/")
exp_par = os.path.abspath(os.path.join(repo_host, "graphify-out/graph.json")).replace("\\", "/")
assert norm(got_sib) == norm(exp_custom), f"{tag} sib: expected {exp_custom}, got {got_sib}"
assert norm(got_sub) == norm(exp_custom), f"{tag} sub: expected {exp_custom}, got {got_sub}"
assert norm(got_sib_rel) == norm(exp_custom), f"{tag} sib_rel(../proj[v1.6]): expected {exp_custom}, got {got_sib_rel}"
assert norm(got_sub_rel) == norm(exp_custom), f"{tag} sub_rel(..): expected {exp_custom}, got {got_sub_rel}"
assert norm(got_par) == norm(exp_par), f"{tag} parent: expected {exp_par}, got {got_par}"
assert "proj[v1.6]/proj[v1.6]" not in got_par, f"{tag} parent: doubled proj[v1.6]"
PY

  # 1c. AUD-030: --graph-path src/graph.json excludes src/graph.json without hiding drifted src/app.py
  local gp_drift="${root_dir}/src_drift[v1.6.3]"
  mkdir -p "${gp_drift}/src"
  printf 'def f(): return 1\n' > "${gp_drift}/src/app.py"
  local sd_base sd_out
  (
    cd "${gp_drift}"
    git init -b main >/dev/null 2>&1
    git config user.name "SpecKit Test"
    git config user.email "test@example.com"
    git add src/app.py
    git commit -q -m "base src"
  )
  sd_base="$(cd "${gp_drift}" && git rev-parse HEAD | tr -d '\r')"
  printf '{"built_at_commit":"%s","nodes":[],"edges":[]}\n' "$sd_base" > "${gp_drift}/src/graph.json"
  printf 'def f(): return 2\n' > "${gp_drift}/src/app.py"
  sd_out="$(speckit_graph_git_drift "${gp_drift}" "src/graph.json" "$sd_base" | tr -d '\r')"
  "$PY_EXE" -c 'import json,sys; o=json.loads(sys.argv[1]); assert ",".join(o["stale_files"])=="src/app.py", sys.argv[2]' "$sd_out" "${label}(AUD-030): --graph-path src/graph.json drift"

  # 2. Setup Git repo with deterministic commit hashes and UTF-8 BOM fixtures
  printf 'def verify_token(): return True\n' > "${proj}/src/auth.py"
  printf 'def handle_login(): return True\n' > "${proj}/src/api.py"
  printf 'def run_cli(): return True\n' > "${proj}/src/cli.py"
  printf 'def run_worker(): return True\n' > "${proj}/src/worker.py"
  printf 'def charge_card(): return True\n' > "${proj}/src/billing.py"
  printf 'def test_verify_token(): assert True\n' > "${proj}/tests/test_auth.py"
  printf '# Demo Spec\n' > "${proj}/specs/001-demo/spec.md"

  local base_sha head_sha
  (
    cd "${proj}"
    git init -b main >/dev/null 2>&1
    git config user.name "SpecKit Test"
    git config user.email "test@example.com"
    git add src tests specs/001-demo/spec.md
    GIT_AUTHOR_DATE="2026-12-24T00:00:00Z" GIT_COMMITTER_DATE="2026-12-24T00:00:00Z" git commit -q -m "base commit"
    printf 'def verify_token(): return 2\n' > src/auth.py
    git add src/auth.py
    GIT_AUTHOR_DATE="2026-12-24T00:01:00Z" GIT_COMMITTER_DATE="2026-12-24T00:01:00Z" git commit -q -m "update auth"
  )
  base_sha="$(cd "${proj}" && git rev-parse HEAD~1 | tr -d '\r')"
  head_sha="$(cd "${proj}" && git rev-parse HEAD | tr -d '\r')"
  printf 'x = 1\n' > "${proj}/src/untracked.py"
  printf '{}\n' > "${proj}/.specify/state.json"
  printf '# Temp\n' > "${proj}/specs/001-demo/impact-report.md"

  "$PY_EXE" - "$(host_path "${proj}/graphify-out/graph.json")" "$(host_path "${proj}/graphify-out/graph_unreach.json")" "$(host_path "${proj}/graphify-out/graph_edges.json")" "$base_sha" <<'PY'
import json, pathlib, sys
p_links, p_unreach, p_edges, base_sha = sys.argv[1:]
nodes = [
    {"id": "f_auth", "label": "auth.py", "source_file": "src/auth.py", "source_location": "L1", "file_type": "code"},
    {"id": "n_verify", "label": "verify_token()", "source_file": "src/auth.py", "source_location": "L10", "file_type": "code"},
    {"id": "f_api", "label": "src/api.py", "source_file": "src/api.py", "source_location": "L5", "file_type": "code"},
    {"id": "n_login", "label": "handle_login()", "source_file": "src/api.py", "source_location": "L12", "file_type": "code"},
    {"id": "n_cli", "label": "run_cli()", "source_file": "src/cli.py", "source_location": "L8", "file_type": "code"},
    {"id": "n_worker", "label": "run_worker()", "source_file": "src/worker.py", "source_location": "L4", "file_type": "code"},
    {"id": "n_charge", "label": "charge_card()", "source_file": "src/billing.py", "source_location": "L9", "file_type": "code"},
    {"id": "n_tauth", "label": "test_verify_token()", "source_file": "tests/test_auth.py", "source_location": "L3", "file_type": "code"},
    {"id": "n_ext1", "label": "jwt.decode()", "source_file": "jwt.py", "external": True, "file_type": "code"},
    {"id": "n_ext2", "label": "os.getenv()", "source_file": "os.py", "type": "external", "file_type": "code"},
    {"id": "n_doc", "label": "Spec Doc", "source_file": "specs/001-demo/spec.md", "file_type": "document"},
    {"id": "n_concept", "label": "Auth Concept", "source_file": "src/auth.py", "file_type": "concept"},
    {"id": "n_mdcode", "label": "Readme Sym", "source_file": "README.md", "file_type": "code"},
]
links = [
    {"source": "f_auth", "target": "n_verify", "relation": "defines"},
    {"source": "f_api", "target": "n_login", "relation": "defines"},
    {"source": "n_login", "target": "n_verify", "relation": "calls", "source_location": "L14"},
    {"source": "n_verify", "target": "n_cli", "relation": "calls", "reverse_call": {"source_location": "L9"}},
    {"source": "n_worker", "target": "n_verify", "relation": "calls", "source_location": "L6"},
    {"source": "n_tauth", "target": "n_verify", "relation": "calls", "source_location": "L4"},
    {"source": "n_verify", "target": "n_ext1", "relation": "calls"},
    {"source": "n_verify", "target": "n_ext2", "relation": "calls"},
]
pathlib.Path(p_links).write_bytes(b"\xef\xbb\xbf" + (json.dumps({"built_at_commit": base_sha, "nodes": nodes, "links": links}, indent=2) + "\n").encode("utf-8"))
pathlib.Path(p_unreach).write_bytes((json.dumps({"built_at_commit": "deadbeefdeadbeefdeadbeefdeadbeefdeadbeef", "nodes": nodes, "links": links}, indent=2) + "\n").encode("utf-8"))
pathlib.Path(p_edges).write_bytes((json.dumps({
    "nodes": nodes,
    "edges": [
        {"source": "n_login", "target": "n_verify", "relation": "calls", "source_location": "L14"},
        {"source": "n_cli", "target": "n_verify", "relation": "imports", "source_location": "L2"},
        {"source": "n_worker", "target": "n_verify", "relation": "calls", "source_location": "L6"},
        {"source": "n_tauth", "target": "n_verify", "relation": "calls", "source_location": "L4"},
    ],
}, indent=2) + "\n").encode("utf-8"))
PY

  # Unborn HEAD + Non-Git fixtures
  mkdir -p "${unborn}/src" "${unborn}/graphify-out" "${nongit}/graphify-out"
  printf 'a = 1\n' > "${unborn}/src/seed.py"
  ( cd "${unborn}" && git init -b main >/dev/null 2>&1 )
  printf '{"nodes":[{"id":"n_seed","label":"seed_fn()","source_file":"src/seed.py","source_location":"L1","file_type":"code"}],"edges":[]}\n' > "${unborn}/graphify-out/graph.json"
  cp "${unborn}/graphify-out/graph.json" "${nongit}/graphify-out/graph.json"

  # 3. Run scout, impact (links+reverse_call AND edges), and apply_tasks from root_dir using relative bracketed paths proj[v1.6]/...
  local scout_json scout_unreach_json scout_unborn_json scout_nongit_json
  local imp_links_json imp_edges_json findings_json
  local app_empty_json app_ro_json app_do_json app_idemp_json
  (
    cd "${root_dir}"
    scout_json="$(speckit_graph_local_scout "proj[v1.6]/graphify-out/graph.json" "proj[v1.6]" "auth token" "proj[v1.6]/specs/001-demo/graph-context.md" "15" "Auth Hardening" "specs/001-demo" | tr -d '\r')"
    scout_unreach_json="$(speckit_graph_local_scout "proj[v1.6]/graphify-out/graph_unreach.json" "proj[v1.6]" "" "" | tr -d '\r')"
    scout_unborn_json="$(speckit_graph_local_scout "unborn[v1.6]/graphify-out/graph.json" "unborn[v1.6]" "" "" | tr -d '\r')"
    scout_nongit_json="$(speckit_graph_local_scout "nongit[v1.6]/graphify-out/graph.json" "nongit[v1.6]" "" "" | tr -d '\r')"

    printf '\xef\xbb\xbf# Plan\nValidate User.email max 254 on Node.js v1.6.0 per specs/001-demo/spec.md.\nTouchpoints: `src/auth.py`, `src/api.py`.\n' > "proj[v1.6]/specs/001-demo/plan.md"
    cat <<'EOF' > "proj[v1.6]/specs/001-demo/tasks_body.tmp"
## Phase 1: Setup
- [X] T001 Review addressed caller `src/worker.py` and `specs/001-demo/spec.md` for `User.email` on `Node.js` `v1.6.0`

## Phase 2: Core
- [ ] T100 [P] Harden token expiry in `src/auth.py` for `User.email`
- [ ] T010 [P] Update login handler in `src/api.py` per `specs/001-demo/spec.md` (`v1.6.0`, `Node.js`)
- [ ] T002 [P] Validate token claims in `src/auth.py`
- [ ] T050 [P] Add independent billing logic in `src/billing.py`

## Phase 3: Follow-up
- [ ] T110 [P] Cross-phase follow-up cleanup in `src/api.py`
EOF
    printf '\xef\xbb\xbf' > "proj[v1.6]/specs/001-demo/tasks.md"
    cat "proj[v1.6]/specs/001-demo/tasks_body.tmp" >> "proj[v1.6]/specs/001-demo/tasks.md"
    rm -f "proj[v1.6]/specs/001-demo/tasks_body.tmp"

    imp_links_json="$(speckit_graph_local_impact "proj[v1.6]/graphify-out/graph.json" "proj[v1.6]/specs/001-demo/tasks.md" "proj[v1.6]/specs/001-demo/plan.md" "" "proj[v1.6]" "proj[v1.6]/specs/001-demo/impact-report.md" | tr -d '\r')"
    imp_edges_json="$(speckit_graph_local_impact "proj[v1.6]/graphify-out/graph_edges.json" "proj[v1.6]/specs/001-demo/tasks.md" "proj[v1.6]/specs/001-demo/plan.md" "" "proj[v1.6]" "" | tr -d '\r')"
    findings_json="$("$PY_EXE" -c 'import json,sys; sys.stdout.write(json.dumps(json.loads(sys.argv[1])["recommended_findings"]))' "$imp_links_json")"

    cat <<'EOF' > "proj[v1.6]/specs/001-demo/tasks_apply.md"
## Phase 1: Setup
- [X] T001 Verify and update impacted caller 'src/cli.py' for changes in 'src/auth.py' per impact:caller:src/cli.py->src/auth.py

## Phase 2: Core
- [ ] T010 Implement login handler in `src/api.py`
EOF
    local sha_init sha_after_empty sha_after_ro sha_after_apply sha_after_idemp
    sha_init="$("$PY_EXE" -c 'import hashlib,pathlib,sys; sys.stdout.write(hashlib.sha256(pathlib.Path(sys.argv[1]).read_bytes()).hexdigest())' "$(host_path "${proj}/specs/001-demo/tasks_apply.md")")"

    app_empty_json="$(speckit_graph_apply_tasks "proj[v1.6]/specs/001-demo/tasks_apply.md" '[]' | tr -d '\r')"
    sha_after_empty="$("$PY_EXE" -c 'import hashlib,pathlib,sys; sys.stdout.write(hashlib.sha256(pathlib.Path(sys.argv[1]).read_bytes()).hexdigest())' "$(host_path "${proj}/specs/001-demo/tasks_apply.md")")"
    assert_eq "$sha_after_empty" "$sha_init" "${label}: empty findings leaves tasks_apply.md 0-byte unchanged"

    app_ro_json="$(speckit_graph_apply_tasks "proj[v1.6]/specs/001-demo/tasks_apply.md" "$findings_json" | tr -d '\r')"
    sha_after_ro="$("$PY_EXE" -c 'import hashlib,pathlib,sys; sys.stdout.write(hashlib.sha256(pathlib.Path(sys.argv[1]).read_bytes()).hexdigest())' "$(host_path "${proj}/specs/001-demo/tasks_apply.md")")"
    assert_eq "$sha_after_ro" "$sha_init" "${label}: Read-Only preview leaves tasks_apply.md 0-byte unchanged"

    app_do_json="$(speckit_graph_apply_tasks "proj[v1.6]/specs/001-demo/tasks_apply.md" "$findings_json" --apply | tr -d '\r')"
    sha_after_apply="$("$PY_EXE" -c 'import hashlib,pathlib,sys; sys.stdout.write(hashlib.sha256(pathlib.Path(sys.argv[1]).read_bytes()).hexdigest())' "$(host_path "${proj}/specs/001-demo/tasks_apply.md")")"
    if [ "$sha_after_apply" = "$sha_init" ]; then
      echo "ASSERT FAILED: ${label}: --apply did not append tasks" >&2
      exit 1
    fi

    app_idemp_json="$(speckit_graph_apply_tasks "proj[v1.6]/specs/001-demo/tasks_apply.md" "$findings_json" --apply | tr -d '\r')"
    sha_after_idemp="$("$PY_EXE" -c 'import hashlib,pathlib,sys; sys.stdout.write(hashlib.sha256(pathlib.Path(sys.argv[1]).read_bytes()).hexdigest())' "$(host_path "${proj}/specs/001-demo/tasks_apply.md")")"
    assert_eq "$sha_after_idemp" "$sha_after_apply" "${label}: idempotent --apply with open covering tasks leaves tasks_apply.md 0-byte unchanged"

    "$PY_EXE" - "$label" "$base_sha" "$head_sha" "$(host_path "${proj}/specs/001-demo/graph-context.md")" "$(host_path "${proj}/specs/001-demo/impact-report.md")" "$(host_path "${proj}/specs/001-demo/tasks_apply.md")" "$(host_path "$out_summary_file")" "$scout_json" "$scout_unreach_json" "$scout_unborn_json" "$scout_nongit_json" "$imp_links_json" "$imp_edges_json" "$app_empty_json" "$app_ro_json" "$app_do_json" "$app_idemp_json" <<'PY'
import json, pathlib, sys
label, base_sha, head_sha, ctx_path, imp_path, tasks_app_path, out_path, s_str, s_un_str, s_ub_str, s_ng_str, i_links_str, i_edges_str, a_emp_str, a_ro_str, a_do_str, a_id_str = sys.argv[1:]
s, s_un, s_ub, s_ng = json.loads(s_str), json.loads(s_un_str), json.loads(s_ub_str), json.loads(s_ng_str)
i_l, i_e = json.loads(i_links_str), json.loads(i_edges_str)
a_emp, a_ro, a_do, a_id = json.loads(a_emp_str), json.loads(a_ro_str), json.loads(a_do_str), json.loads(a_id_str)

assert s["backend"] == "local_graph_json", label + ": scout backend"
assert s["graph_commit"] == base_sha, label + ": scout graph_commit"
assert s["head_sha"] == head_sha, label + ": scout head_sha"
assert s["graph_commit_reachable"] is True, label + ": scout reachable"
assert ",".join(s["stale_files"]) == "src/auth.py,src/untracked.py", label + ": scout stale_files exclusions"
assert s["ranked_files"][0]["file"] == "src/auth.py", label + ": scout ranked_files[0]"
sym_labels = [x["label"] for x in s["reusable_symbols"]]
assert "verify_token()" in sym_labels, label + ": scout includes verify_token()"
for bad in ("auth.py", "src/api.py", "jwt.decode()", "os.getenv()", "Spec Doc", "Auth Concept", "Readme Sym"):
    assert bad not in sym_labels, label + ": scout filters " + bad
assert s_un["graph_commit_reachable"] is False, label + ": unreachable SHA"
assert s_ub["graph_commit"] is None, label + ": unborn missing SHA"
assert s_ub["head_sha"] is None, label + ": unborn HEAD null"
assert ",".join(s_ub["stale_files"]) == "src/seed.py", label + ": unborn untracked stale"
assert s_ng["head_sha"] is None, label + ": nongit HEAD null"
assert len(s_ng["stale_files"]) == 0, label + ": nongit stale empty"

assert ",".join(i_l["target_files"]) == "src/api.py,src/auth.py,src/billing.py", label + ": impact links targets (Entity.field & spec.md guard)"
assert ",".join(f"{c['caller_file']}:{c['relation']}" for c in i_l["unaddressed_callers"]) == "src/cli.py:calls", label + ": impact links reverse_call caller"
assert ",".join(t["test_file"] for t in i_l["linked_tests"]) == "tests/test_auth.py", label + ": impact links linked_tests"
assert ",".join(t["target_file"] for t in i_l["missing_tests"]) == "src/api.py,src/billing.py", label + ": impact links missing_tests"
assert ",".join(f"{c['task_a']}<->{c['task_b']}:{c['relation']}" for c in i_l["parallel_collisions"]) == "T002<->T010:calls,T002<->T100:same_file,T010<->T100:calls", label + ": impact links numeric [P] collisions"

assert i_e["graph_commit"] is None, label + ": impact edges missing built_at_commit"
assert ",".join(f"{c['caller_file']}:{c['relation']}" for c in i_e["unaddressed_callers"]) == "src/cli.py:imports", label + ": impact edges caller"
assert ",".join(f"{c['task_a']}<->{c['task_b']}:{c['relation']}" for c in i_e["parallel_collisions"]) == "T002<->T010:calls,T002<->T100:same_file,T010<->T100:calls", label + ": impact edges collisions"

assert a_emp["outcome"] == "no_gaps", label + ": apply empty"
assert a_emp["tasks_modified"] is False, label + ": apply empty unmodified"
assert a_ro["outcome"] == "preview_ready", label + ": apply preview"
assert a_ro["net_new_count"] == 3, label + ": completed - [X] does not suppress"
assert a_do["outcome"] == "tasks_appended", label + ": apply appended"
assert a_do["appended_count"] == 3, label + ": apply count 3"
assert a_id["outcome"] == "open_tasks_pending", label + ": apply idempotent"
assert ",".join(a_id["covering_open_tasks"]) == "T011,T012,T013", label + ": covering open tasks"

for fp in (ctx_path, imp_path, tasks_app_path):
    buf = pathlib.Path(fp).read_bytes()
    assert not buf.startswith(b"\xef\xbb\xbf"), label + ": BOM-free " + fp
    assert b"\r" not in buf, label + ": LF-only " + fp
ctx_txt = pathlib.Path(ctx_path).read_text(encoding="utf-8")
for h in ("# Graph Context (Auth Hardening)", "## Snapshot & Integrity Metadata", "- **Feature / Topic**: Auth Hardening", "- **Bound Feature**: specs/001-demo", "## Relevant Touchpoints & Ranked Files", "## Reuse Map (Existing Utilities, Patterns & Contracts)", "## Prior Workspace Memory & Gotchas"):
    assert h in ctx_txt, label + ": ctx section " + h
imp_txt = pathlib.Path(imp_path).read_text(encoding="utf-8")
for h in ("# Change Impact Report (001-demo)", "## Snapshot & Scope Metadata", "## Unaddressed Callers & Cross-Repository Consumers", "## Linked Tests & Missing Test Coverage Gaps", "## Parallel [P] Task Dependency Collisions & Safe Wave Splitting", "## Recommended Remediation Tasks"):
    assert h in imp_txt, label + ": imp section " + h
tasks_txt = pathlib.Path(tasks_app_path).read_text(encoding="utf-8")
pathlib.Path(out_path).write_text(json.dumps({"s": s, "sUn": s_un, "sUb": s_ub, "sNg": s_ng, "iL": i_l, "iE": i_e, "aEmp": a_emp, "aRo": a_ro, "aDo": a_do, "aId": a_id, "ctxTxt": ctx_txt, "impTxt": imp_txt, "tasksTxt": tasks_txt}, indent=2) + "\n", encoding="utf-8", newline="\n")
PY

    # M2 Regression tests inside both Python & Node runtimes: Defect #1, Defect #2, Gap #3, and space+bracket 'my proj[v1.6]'
    local m2_dir="${root_dir}/m2_reg[v1.6]"
    mkdir -p "${m2_dir}/src" "${m2_dir}/tests" "${m2_dir}/specs/001-reg" "${m2_dir}/graphify-out"
    for cf in src/auth.py src/api.py src/id.py src/b.py src/a.py tests/test_id.py tests/test_validation.py tests/test_identity.py tests/test_a.py tests/test_ab.py tests/ba_test.py; do
      printf 'x = 1\n' > "${m2_dir}/${cf}"
    done
    cat <<'JSON' > "${m2_dir}/graphify-out/graph.json"
{
  "nodes": [
    { "id": "n_auth", "label": "auth_fn()", "source_file": "src/auth.py", "source_location": "L1", "file_type": "code" },
    { "id": "n_api", "label": "api_fn()", "source_file": "src/api.py", "source_location": "L1", "file_type": "code" },
    { "id": "n_id", "label": "get_id()", "source_file": "src/id.py", "source_location": "L1", "file_type": "code" },
    { "id": "n_b", "label": "b_fn()", "source_file": "src/b.py", "source_location": "L1", "file_type": "code" },
    { "id": "n_a", "label": "a_fn()", "source_file": "src/a.py", "source_location": "L1", "file_type": "code" }
  ],
  "edges": []
}
JSON

    # Defect #1: impl tasks citing specs/001/spec.md or Verify + spec.md must NOT suppress missing_test
    cat <<'EOF' > "${m2_dir}/specs/001-reg/tasks_def1.md"
## Phase 1: Core
- [ ] T001 Implement login handler in `src/api.py` per specs/001/spec.md
- [ ] T002 Verify login handler in `src/api.py` per spec.md
EOF
    local f_api='[{"source_ref":"impact:test:src/api.py","category":"missing_test","target_file":"src/api.py","caller_file":"","summary":"Add or update automated tests covering '\''src/api.py'\''"}]'
    local f_a='[{"source_ref":"impact:test:src/a.py","category":"missing_test","target_file":"src/a.py","caller_file":"","summary":"Add or update automated tests covering '\''src/a.py'\''"}]'
    local d1_prev d1_app
    d1_prev="$(speckit_graph_apply_tasks "m2_reg[v1.6]/specs/001-reg/tasks_def1.md" "$f_api" | tr -d '\r')"
    d1_app="$(speckit_graph_apply_tasks "m2_reg[v1.6]/specs/001-reg/tasks_def1.md" "$f_api" --apply | tr -d '\r')"
    "$PY_EXE" -c 'import json,sys; p=json.loads(sys.argv[1]); q=json.loads(sys.argv[2]); assert p["outcome"]=="preview_ready" and p["net_new_count"]==1; assert q["outcome"]=="tasks_appended" and q["appended_count"]==1' "$d1_prev" "$d1_app"

    local gen_idx=0
    for gen_line in \
      '- [ ] T010 Add tests in tests/test_api.py' \
      '- [ ] T010 Add root test api_test.py' \
      '- [ ] T010 Add verification script tests/verify_api.sh' \
      '- [ ] T010 Add pytest unit tests for `src/api.py`'; do
      gen_idx=$((gen_idx + 1))
      printf '## Phase 1: Tests\n%s\n' "$gen_line" > "${m2_dir}/specs/001-reg/tasks_gen_${gen_idx}.md"
      local g_out
      g_out="$(speckit_graph_apply_tasks "m2_reg[v1.6]/specs/001-reg/tasks_gen_${gen_idx}.md" "$f_api" --apply | tr -d '\r')"
      "$PY_EXE" -c 'import json,sys; o=json.loads(sys.argv[1]); assert o["outcome"]=="open_tasks_pending", sys.argv[2]; assert ",".join(o["covering_open_tasks"])=="T010"' "$g_out" "${label}: genuine test case ${gen_idx}"
    done

    for bad1 in 'tests/test_ab.py' 'tests/ba_test.py'; do
      printf '## Phase 1: Tests\n- [ ] T010 Add tests in %s\n' "$bad1" > "${m2_dir}/specs/001-reg/tasks_1c_bad.md"
      local o_bad1
      o_bad1="$(speckit_graph_apply_tasks "m2_reg[v1.6]/specs/001-reg/tasks_1c_bad.md" "$f_a" | tr -d '\r')"
      "$PY_EXE" -c 'import json,sys; o=json.loads(sys.argv[1]); assert o["outcome"]=="preview_ready", sys.argv[2]' "$o_bad1" "${label}: 1-char bad ${bad1}"
    done
    for good1 in 'tests/test_a.py' 'a_test.py'; do
      printf '## Phase 1: Tests\n- [ ] T010 Add tests in %s\n' "$good1" > "${m2_dir}/specs/001-reg/tasks_1c_good.md"
      local o_good1
      o_good1="$(speckit_graph_apply_tasks "m2_reg[v1.6]/specs/001-reg/tasks_1c_good.md" "$f_a" --apply | tr -d '\r')"
      "$PY_EXE" -c 'import json,sys; o=json.loads(sys.argv[1]); assert o["outcome"]=="open_tasks_pending", sys.argv[2]' "$o_good1" "${label}: 1-char good ${good1}"
    done

    # Defect #2: punctuated file:line citations preserved in target_files
    cat <<'EOF' > "${m2_dir}/specs/001-reg/tasks_def2.md"
## Phase 1: Core
- [ ] T001 Touch `src/auth.py:10`, src/api.py:L20., (src/id.py:10-20), "src/b.py:3";
EOF
    local d2_imp
    d2_imp="$(speckit_graph_local_impact "m2_reg[v1.6]/graphify-out/graph.json" "m2_reg[v1.6]/specs/001-reg/tasks_def2.md" "" "" "m2_reg[v1.6]" "" | tr -d '\r')"
    "$PY_EXE" -c 'import json,sys; o=json.loads(sys.argv[1]); assert ",".join(o["target_files"])=="src/api.py,src/auth.py,src/b.py,src/id.py", sys.argv[2]' "$d2_imp" "${label}: Defect #2 punctuated file:line"

    # Gap #3: short-stem paired test isolation in local_impact
    cat <<'EOF' > "${m2_dir}/specs/001-reg/tasks_gap3_false.md"
## Phase 1: Core
- [ ] T001 Update `src/id.py` and `src/a.py`
- [ ] T002 Run `tests/test_validation.py`, `tests/test_identity.py`, `tests/test_ab.py`, and `tests/ba_test.py`
EOF
    local g3_false
    g3_false="$(speckit_graph_local_impact "m2_reg[v1.6]/graphify-out/graph.json" "m2_reg[v1.6]/specs/001-reg/tasks_gap3_false.md" "" "" "m2_reg[v1.6]" "" | tr -d '\r')"
    "$PY_EXE" -c 'import json,sys; o=json.loads(sys.argv[1]); assert ",".join(x["target_file"] for x in o["missing_tests"])=="src/a.py,src/id.py", sys.argv[2]' "$g3_false" "${label}: Gap #3 false pair rejected"

    cat <<'EOF' > "${m2_dir}/specs/001-reg/tasks_gap3_true.md"
## Phase 1: Core
- [ ] T001 Update `src/id.py` and `src/a.py`
- [ ] T002 Add `tests/test_id.py` and `tests/test_a.py`
EOF
    local g3_true
    g3_true="$(speckit_graph_local_impact "m2_reg[v1.6]/graphify-out/graph.json" "m2_reg[v1.6]/specs/001-reg/tasks_gap3_true.md" "" "" "m2_reg[v1.6]" "" | tr -d '\r')"
    "$PY_EXE" -c 'import json,sys; o=json.loads(sys.argv[1]); assert len(o["missing_tests"])==0, sys.argv[2]' "$g3_true" "${label}: Gap #3 true pair accepted"

    # Gate 2 regressions (items 2-5) in both Python & Node runtimes
    local g2_dir="${root_dir}/gate2_reg[v1.6]"
    mkdir -p "${g2_dir}/src" "${g2_dir}/spec" "${g2_dir}/specs/001-g2" "${g2_dir}/graphify-out"
    for gf in src/api.py src/caller.py 'src/[id].tsx' src/foo.rb spec/foo.rb; do
      printf 'x = 1\n' > "${g2_dir}/${gf}"
    done
    cat <<'JSON' > "${g2_dir}/graphify-out/graph.json"
{
  "nodes": [
    { "id": "n_api", "label": "handle_login()", "source_file": "src/api.py", "source_location": "L1", "file_type": "code" },
    { "id": "n_caller", "label": "call_login()", "source_file": "src/caller.py", "source_location": "L1", "file_type": "code" },
    { "id": "n_idtsx", "label": "IdPage()", "source_file": "src/[id].tsx", "source_location": "L1", "file_type": "code" },
    { "id": "n_foo", "label": "foo_fn()", "source_file": "src/foo.rb", "source_location": "L1", "file_type": "code" }
  ],
  "links": [],
  "edges": [
    { "source": "n_caller", "target": "n_api", "relation": "calls", "source_location": "L1" }
  ]
}
JSON

    # Gate 2(5): "links": [] + "edges": [...] fallback
    local g2_s
    g2_s="$(speckit_graph_local_scout "gate2_reg[v1.6]/graphify-out/graph.json" "gate2_reg[v1.6]" "" "" | tr -d '\r')"
    "$PY_EXE" -c 'import json,sys; s=json.loads(sys.argv[1]); assert s["edge_count"]==1, sys.argv[2]; sym=next(x for x in s["reusable_symbols"] if x["file"]=="src/api.py"); assert sym["in_degree"]==1' "$g2_s" "${label}: Gate 2(5) links:[] + edges[]"

    # Gate 2(2): Markdown links & #L fragments + src/[id].tsx preservation
    cat <<'EOF' > "${g2_dir}/specs/001-g2/tasks_mdlinks.md"
## Phase 1: Core
- [ ] T001 Edit [src/api.py](src/api.py), [src/api.py:42](src/api.py#L42), [login](src/api.py#L10-L20), and src/[id].tsx
EOF
    local g2_md
    g2_md="$(speckit_graph_local_impact "gate2_reg[v1.6]/graphify-out/graph.json" "gate2_reg[v1.6]/specs/001-g2/tasks_mdlinks.md" "" "" "gate2_reg[v1.6]" "" | tr -d '\r')"
    "$PY_EXE" -c 'import json,sys; o=json.loads(sys.argv[1]); assert ",".join(o["target_files"])=="src/[id].tsx,src/api.py", sys.argv[2]; assert o["unaddressed_callers"][0]["caller_file"]=="src/caller.py"' "$g2_md" "${label}: Gate 2(2+5) markdown links & src/[id].tsx"

    # Gate 2(3): Uppercase path canonicalization (SRC/API.PY -> src/api.py)
    printf '## Phase 1: Core\n- [ ] T001 Update SRC/API.PY\n' > "${g2_dir}/specs/001-g2/tasks_upper.md"
    local g2_up1 g2_up2
    g2_up1="$(speckit_graph_local_impact "gate2_reg[v1.6]/graphify-out/graph.json" "gate2_reg[v1.6]/specs/001-g2/tasks_upper.md" "" "" "gate2_reg[v1.6]" "" | tr -d '\r')"
    g2_up2="$(speckit_graph_local_impact "gate2_reg[v1.6]/graphify-out/graph.json" "" "" "SRC/API.PY" "gate2_reg[v1.6]" "" | tr -d '\r')"
    "$PY_EXE" -c 'import json,sys; o1=json.loads(sys.argv[1]); o2=json.loads(sys.argv[2]); assert ",".join(o1["target_files"])=="src/api.py", sys.argv[3]; assert o1["unaddressed_callers"][0]["caller_file"]=="src/caller.py"; assert ",".join(o2["target_files"])=="src/api.py"; assert o2["unaddressed_callers"][0]["caller_file"]=="src/caller.py"' "$g2_up1" "$g2_up2" "${label}: Gate 2(3) uppercase canonicalization"

    # Gate 2(4): spec/ directory parity (spec/foo.rb vs specs/001/spec.md & spec.md)
    local f_foo='[{"source_ref":"impact:test:src/foo.rb","category":"missing_test","target_file":"src/foo.rb","caller_file":"","summary":"Add or update automated tests covering '\''src/foo.rb'\''"}]'
    printf '## Phase 1: Tests\n- [ ] T010 Add spec/foo.rb\n' > "${g2_dir}/specs/001-g2/tasks_spec_ok.md"
    local g2_sp_ok
    g2_sp_ok="$(speckit_graph_apply_tasks "gate2_reg[v1.6]/specs/001-g2/tasks_spec_ok.md" "$f_foo" | tr -d '\r')"
    "$PY_EXE" -c 'import json,sys; o=json.loads(sys.argv[1]); assert o["outcome"]=="open_tasks_pending", sys.argv[2]; assert ",".join(o["covering_open_tasks"])=="T010"' "$g2_sp_ok" "${label}: Gate 2(4) spec/foo.rb suppresses"

    for bad_spec in 'specs/001/spec.md' 'spec.md'; do
      printf '## Phase 1: Core\n- [ ] T010 Implement src/foo.rb per %s\n' "$bad_spec" > "${g2_dir}/specs/001-g2/tasks_spec_bad.md"
      local g2_sp_bad
      g2_sp_bad="$(speckit_graph_apply_tasks "gate2_reg[v1.6]/specs/001-g2/tasks_spec_bad.md" "$f_foo" | tr -d '\r')"
      "$PY_EXE" -c 'import json,sys; o=json.loads(sys.argv[1]); assert o["outcome"]=="preview_ready", sys.argv[2]' "$g2_sp_bad" "${label}: Gate 2(4) ${bad_spec} does not suppress"
    done
    printf '## Phase 1: Core\n- [ ] T001 Implement src/foo.rb\n- [ ] T002 Add spec/foo.rb\n' > "${g2_dir}/specs/001-g2/tasks_spec_imp.md"
    local g2_sp_imp
    g2_sp_imp="$(speckit_graph_local_impact "gate2_reg[v1.6]/graphify-out/graph.json" "gate2_reg[v1.6]/specs/001-g2/tasks_spec_imp.md" "" "" "gate2_reg[v1.6]" "" | tr -d '\r')"
    "$PY_EXE" -c 'import json,sys; o=json.loads(sys.argv[1]); assert len(o["missing_tests"])==0, sys.argv[2]' "$g2_sp_imp" "${label}: Gate 2(4) spec/foo.rb paired in local_impact"

    # Space + bracket path fixture ('my proj[v1.6]') for scout, impact, and apply_tasks
    local sp_br="${root_dir}/my proj[v1.6]"
    mkdir -p "${sp_br}/src" "${sp_br}/tests" "${sp_br}/specs/001-sp" "${sp_br}/graphify-out"
    printf 'def core_fn(): return 1\n' > "${sp_br}/src/core.py"
    printf 'def caller_fn(): return core_fn()\n' > "${sp_br}/src/caller.py"
    printf 'def test_core(): assert True\n' > "${sp_br}/tests/test_core.py"
    printf '# Plan\nUpdate `src/core.py`.\n' > "${sp_br}/specs/001-sp/plan.md"
    printf '## Phase 1: Core\n- [ ] T001 Harden `src/core.py`\n' > "${sp_br}/specs/001-sp/tasks.md"
    (
      cd "${sp_br}"
      git init -b main >/dev/null 2>&1
      git config user.name "SpecKit Test"
      git config user.email "test@example.com"
      git add src tests specs/001-sp/plan.md specs/001-sp/tasks.md
      git commit -q -m "sp br init"
      local sp_sha
      sp_sha="$(git rev-parse HEAD | tr -d '\r')"
      cat <<JSON > graphify-out/graph.json
{
  "built_at_commit": "${sp_sha}",
  "nodes": [
    { "id": "n_core", "label": "core_fn()", "source_file": "src/core.py", "source_location": "L1", "file_type": "code" },
    { "id": "n_caller", "label": "caller_fn()", "source_file": "src/caller.py", "source_location": "L1", "file_type": "code" },
    { "id": "n_tcore", "label": "test_core()", "source_file": "tests/test_core.py", "source_location": "L1", "file_type": "code" }
  ],
  "links": [
    { "source": "n_caller", "target": "n_core", "relation": "calls", "source_location": "L1" },
    { "source": "n_tcore", "target": "n_core", "relation": "calls", "source_location": "L1" }
  ]
}
JSON
      assert_eq "$(speckit_graph_resolve_mode "specs/001-sp" | tr -d '\r')" "impact" "${label}: space+bracket resolve_mode"
      local sp_s sp_i sp_f sp_a
      sp_s="$(speckit_graph_local_scout "graphify-out/graph.json" "." "core" "specs/001-sp/graph-context.md" "15" "Space Bracket" "specs/001-sp" | tr -d '\r')"
      sp_i="$(speckit_graph_local_impact "graphify-out/graph.json" "specs/001-sp/tasks.md" "specs/001-sp/plan.md" "" "." "specs/001-sp/impact-report.md" | tr -d '\r')"
      sp_f="$("$PY_EXE" -c 'import json,sys; sys.stdout.write(json.dumps(json.loads(sys.argv[1])["recommended_findings"]))' "$sp_i")"
      sp_a="$(speckit_graph_apply_tasks "specs/001-sp/tasks.md" "$sp_f" --apply | tr -d '\r')"
      "$PY_EXE" -c 'import json,sys; s=json.loads(sys.argv[1]); i=json.loads(sys.argv[2]); ap=json.loads(sys.argv[3]); assert s["backend"]=="local_graph_json"; assert i["unaddressed_callers"][0]["caller_file"]=="src/caller.py"; assert ap["outcome"]=="tasks_appended"' "$sp_s" "$sp_i" "$sp_a"
      [ -f "specs/001-sp/graph-context.md" ]
      [ -f "specs/001-sp/impact-report.md" ]
    )

    # AUD-007, AUD-008, AUD-030: Adversarial local_impact & speckit_graph_apply_tasks tests
    local adv_dir="${root_dir}/adv_reg[v1.6.3]"
    mkdir -p "${adv_dir}/src/v1" "${adv_dir}/src/v2" "${adv_dir}/src/routes" "${adv_dir}/tests/v1" "${adv_dir}/specs/001-adv" "${adv_dir}/graphify-out"
    for af in src/api.py src/auth.py src/cli.py src/worker.py src/v1/auth.py src/v2/auth.py src/routes/index.ts 'src/[id].tsx' tests/test_api.py tests/v1/test_auth.py; do
      printf 'x = 1\n' > "${adv_dir}/${af}"
    done
    cat <<'JSON' > "${adv_dir}/graphify-out/graph.json"
{
  "nodes": [
    { "id": "n_api", "label": "handle_api()", "source_file": "src/api.py", "source_location": "L1", "file_type": "code" },
    { "id": "n_auth", "label": "verify_auth()", "source_file": "src/auth.py", "source_location": "L1", "file_type": "code" },
    { "id": "n_cli", "label": "run_cli()", "source_file": "src/cli.py", "source_location": "L1", "file_type": "code" },
    { "id": "n_worker", "label": "run_worker()", "source_file": "src/worker.py", "source_location": "L1", "file_type": "code" },
    { "id": "n_v1auth", "label": "v1_auth()", "source_file": "src/v1/auth.py", "source_location": "L1", "file_type": "code" },
    { "id": "n_v2auth", "label": "v2_auth()", "source_file": "src/v2/auth.py", "source_location": "L1", "file_type": "code" },
    { "id": "n_idx", "label": "index_route()", "source_file": "src/routes/index.ts", "source_location": "L1", "file_type": "code" },
    { "id": "n_idtsx", "label": "IdPage()", "source_file": "src/[id].tsx", "source_location": "L1", "file_type": "code" }
  ],
  "links": [
    { "source": "n_cli", "target": "n_auth", "relation": "calls", "source_location": "L5" },
    { "source": "n_worker", "target": "n_auth", "relation": "calls", "source_location": "L6" },
    { "source": "n_api", "target": "n_auth", "relation": "calls", "source_location": "L7" }
  ]
}
JSON

    cat <<'EOF' > "${adv_dir}/specs/001-adv/tasks_aud007.md"
## Phase 1: Prior
- [X] T001 Add `tests/test_api.py` and review addressed caller `src/worker.py`
> Note: `tests/test_api.py` is deferred until follow-up.

## Phase 2: Active
- [ ] [P] T002 Refactor `src/api.py:10:5` and `[src/[id].tsx](src/[id].tsx#L12)`
- [ ] T003 [P][US1] Harden `src/auth.py:L12:3-L20:8`
EOF
    local adv_imp7
    adv_imp7="$(speckit_graph_local_impact "adv_reg[v1.6.3]/graphify-out/graph.json" "adv_reg[v1.6.3]/specs/001-adv/tasks_aud007.md" "" "" "adv_reg[v1.6.3]" "" | tr -d '\r')"
    "$PY_EXE" -c 'import json,sys; o=json.loads(sys.argv[1]); tag=sys.argv[2]; assert ",".join(o["target_files"])=="src/[id].tsx,src/api.py,src/auth.py", tag+" targets"; assert ",".join(x["target_file"] for x in o["missing_tests"])=="src/[id].tsx,src/api.py,src/auth.py", tag+" missing_tests"; assert ",".join(x["caller_file"] for x in o["unaddressed_callers"])=="src/cli.py", tag+" callers"; assert ",".join(c["task_a"]+"<->"+c["task_b"]+":"+c["relation"] for c in o["parallel_collisions"])=="T002<->T003:calls", tag+" [P] collisions"' "$adv_imp7" "${label}(AUD-007/030)"

    cat <<'EOF' > "${adv_dir}/specs/001-adv/tasks_aud008.md"
## Phase 1: Core
- [ ] T010 Add unit tests for `src/v1/auth.py`
- [ ] T011 Update `src/v2/auth.py` token signing
- [ ] T012 Add tests for search index behavior
- [ ] T013 Refactor `src/routes/index.ts` routing
- [ ] T014 Implement `src/auth.py` (no tests yet)
- [ ] T015 Format logging messages in `src/cli.py`
EOF
    local adv_imp8 adv_imp8_v1 adv_f8 adv_p8 adv_cov8
    adv_imp8="$(speckit_graph_local_impact "adv_reg[v1.6.3]/graphify-out/graph.json" "adv_reg[v1.6.3]/specs/001-adv/tasks_aud008.md" "" "" "adv_reg[v1.6.3]" "" | tr -d '\r')"
    "$PY_EXE" -c 'import json,sys; o=json.loads(sys.argv[1]); m=[x["target_file"] for x in o["missing_tests"]]; tag=sys.argv[2]; assert "src/v2/auth.py" in m, tag+" v2/auth"; assert "src/routes/index.ts" in m, tag+" routes/index.ts"; assert "src/auth.py" in m, tag+" no tests yet"' "$adv_imp8" "${label}(AUD-008 local_impact)"

    cat <<'EOF' > "${adv_dir}/specs/001-adv/tasks_aud008_v1.md"
## Phase 1: Core
- [ ] T010 Add unit tests for `src/v1/auth.py` in `tests/v1/test_auth.py`
- [ ] T011 Update `src/v2/auth.py` token signing
EOF
    adv_imp8_v1="$(speckit_graph_local_impact "adv_reg[v1.6.3]/graphify-out/graph.json" "adv_reg[v1.6.3]/specs/001-adv/tasks_aud008_v1.md" "" "" "adv_reg[v1.6.3]" "" | tr -d '\r')"
    "$PY_EXE" -c 'import json,sys; o=json.loads(sys.argv[1]); m=[x["target_file"] for x in o["missing_tests"]]; tag=sys.argv[2]; assert "src/v1/auth.py" not in m, tag+" v1 covered"; assert "src/v2/auth.py" in m, tag+" v2 not suppressed"' "$adv_imp8_v1" "${label}(AUD-008 v1 vs v2)"

    adv_f8='[{"source_ref":"impact:test:src/v2/auth.py","category":"missing_test","target_file":"src/v2/auth.py","caller_file":"","summary":"Add tests for src/v2/auth.py"},{"source_ref":"impact:test:src/routes/index.ts","category":"missing_test","target_file":"src/routes/index.ts","caller_file":"","summary":"Add tests for src/routes/index.ts"},{"source_ref":"impact:test:src/auth.py","category":"missing_test","target_file":"src/auth.py","caller_file":"","summary":"Add tests for src/auth.py"},{"source_ref":"impact:caller:src/cli.py->src/auth.py","category":"unaddressed_caller","target_file":"src/auth.py","caller_file":"src/cli.py","summary":"Verify caller src/cli.py for src/auth.py"}]'
    adv_p8="$(speckit_graph_apply_tasks "adv_reg[v1.6.3]/specs/001-adv/tasks_aud008.md" "$adv_f8" | tr -d '\r')"
    "$PY_EXE" -c 'import json,sys; o=json.loads(sys.argv[1]); assert o["outcome"]=="preview_ready" and o["net_new_count"]==4, sys.argv[2]' "$adv_p8" "${label}(AUD-008 apply)"

    printf '## Phase 1: Core\n- [ ] T020 Update call site in `src/cli.py` for `src/auth.py` contract change\n' > "${adv_dir}/specs/001-adv/tasks_aud008_cov.md"
    adv_cov8="$(speckit_graph_apply_tasks "adv_reg[v1.6.3]/specs/001-adv/tasks_aud008_cov.md" '[{"source_ref":"impact:caller:src/cli.py->src/auth.py","category":"unaddressed_caller","target_file":"src/auth.py","caller_file":"src/cli.py","summary":"Verify caller src/cli.py for src/auth.py"}]' | tr -d '\r')"
    "$PY_EXE" -c 'import json,sys; o=json.loads(sys.argv[1]); assert o["outcome"]=="open_tasks_pending", sys.argv[2]; assert ",".join(o["covering_open_tasks"])=="T020"' "$adv_cov8" "${label}(AUD-008 genuine caller)"

    # NEW-003: Caller refactor & negated test gerund regression checks (Python & Node)
    printf '## Phase 1: Core\n- [ ] T015 Refactor `src/cli.py`\n' > "${adv_dir}/specs/001-adv/tasks_new003_ref_only.md"
    local n3_ref_only n3_ref_for n3_imp_caller n3_neg_imp n3_neg_apply
    n3_ref_only="$(speckit_graph_apply_tasks "adv_reg[v1.6.3]/specs/001-adv/tasks_new003_ref_only.md" '[{"source_ref":"impact:caller:src/cli.py->src/auth.py","category":"unaddressed_caller","target_file":"src/auth.py","caller_file":"src/cli.py","summary":"Verify caller src/cli.py for src/auth.py"}]' | tr -d '\r')"
    "$PY_EXE" -c 'import json,sys; o=json.loads(sys.argv[1]); assert o["outcome"]=="preview_ready" and o["net_new_count"]==1, sys.argv[2]+" refactor only"' "$n3_ref_only" "${label}(NEW-003)"

    printf '## Phase 1: Core\n- [ ] T015 Refactor `src/cli.py` for `src/auth.py`\n' > "${adv_dir}/specs/001-adv/tasks_new003_ref_for.md"
    n3_ref_for="$(speckit_graph_apply_tasks "adv_reg[v1.6.3]/specs/001-adv/tasks_new003_ref_for.md" '[{"source_ref":"impact:caller:src/cli.py->src/auth.py","category":"unaddressed_caller","target_file":"src/auth.py","caller_file":"src/cli.py","summary":"Verify caller src/cli.py for src/auth.py"}]' | tr -d '\r')"
    "$PY_EXE" -c 'import json,sys; o=json.loads(sys.argv[1]); assert o["outcome"]=="open_tasks_pending", sys.argv[2]+" refactor for"; assert ",".join(o["covering_open_tasks"])=="T015"' "$n3_ref_for" "${label}(NEW-003)"

    printf '## Phase 1: Core\n- [ ] T015 Update impacted caller `src/cli.py`\n' > "${adv_dir}/specs/001-adv/tasks_new003_imp_caller.md"
    n3_imp_caller="$(speckit_graph_apply_tasks "adv_reg[v1.6.3]/specs/001-adv/tasks_new003_imp_caller.md" '[{"source_ref":"impact:caller:src/cli.py->src/auth.py","category":"unaddressed_caller","target_file":"src/auth.py","caller_file":"src/cli.py","summary":"Verify caller src/cli.py for src/auth.py"}]' | tr -d '\r')"
    "$PY_EXE" -c 'import json,sys; o=json.loads(sys.argv[1]); assert o["outcome"]=="open_tasks_pending", sys.argv[2]+" impacted caller"; assert ",".join(o["covering_open_tasks"])=="T015"' "$n3_imp_caller" "${label}(NEW-003)"

    printf '## Phase 1: Core\n- [ ] T014 Implement `src/auth.py` (without adding tests)\n- [ ] T016 Implement `src/api.py` (without writing unit tests)\n' > "${adv_dir}/specs/001-adv/tasks_new003_neg.md"
    n3_neg_imp="$(speckit_graph_local_impact "adv_reg[v1.6.3]/graphify-out/graph.json" "adv_reg[v1.6.3]/specs/001-adv/tasks_new003_neg.md" "" "" "adv_reg[v1.6.3]" "" | tr -d '\r')"
    "$PY_EXE" -c 'import json,sys; o=json.loads(sys.argv[1]); m=[x["target_file"] for x in o["missing_tests"]]; assert "src/auth.py" in m and "src/api.py" in m, sys.argv[2]+" negated gerunds"' "$n3_neg_imp" "${label}(NEW-003)"
    n3_neg_apply="$(speckit_graph_apply_tasks "adv_reg[v1.6.3]/specs/001-adv/tasks_new003_neg.md" '[{"source_ref":"impact:test:src/auth.py","category":"missing_test","target_file":"src/auth.py","caller_file":"","summary":"Add tests for src/auth.py"},{"source_ref":"impact:test:src/api.py","category":"missing_test","target_file":"src/api.py","caller_file":"","summary":"Add tests for src/api.py"}]' | tr -d '\r')"
    "$PY_EXE" -c 'import json,sys; o=json.loads(sys.argv[1]); assert o["outcome"]=="preview_ready" and o["net_new_count"]==2, sys.argv[2]+" apply negated gerunds"' "$n3_neg_apply" "${label}(NEW-003)"

    # NEW-163-003: Full 8 negative + 4 positive test-coverage classification matrix (Python & Node)
    local n163_f='[{"source_ref":"impact:test:src/auth.py","category":"missing_test","target_file":"src/auth.py","caller_file":"","summary":"Add tests for src/auth.py"}]'
    local n163_i=0 n163_line n163_res n163_tf
    while IFS= read -r n163_line; do
      n163_i=$((n163_i + 1))
      n163_tf="${adv_dir}/specs/001-adv/tasks_new163_neg_${n163_i}.md"
      printf '## Phase 1: Core\n%s\n' "$n163_line" > "$n163_tf"
      n163_res="$(speckit_graph_apply_tasks "$n163_tf" "$n163_f" | tr -d '\r')"
      "$PY_EXE" -c 'import json,sys; o=json.loads(sys.argv[1]); assert o["outcome"]=="preview_ready", sys.argv[2]+": must NOT cover -> "+sys.argv[3]; assert o["net_new_count"]==1, sys.argv[2]+": net_new_count=1"' "$n163_res" "${label}(NEW-163-003 neg#${n163_i})" "$n163_line"
    done <<'EOF_N163_NEG'
- [ ] T003 Edit src/auth.py (without implementing tests)
- [ ] T006 Edit src/auth.py (tests not added)
- [ ] T010 Edit src/auth.py (do not add tests)
- [ ] T011 Edit src/auth.py (excluding tests)
- [ ] T012 Edit src/auth.py (without testing)
- [ ] T013 Edit src/auth.py (no new tests)
- [ ] T008 Edit src/auth.py (without tests; add unit tests for src/other.py)
- [ ] T014 Edit src/auth.py and add unit tests for src/other.py
EOF_N163_NEG
    local n163_tid
    while IFS='|' read -r n163_tid n163_line; do
      n163_tf="${adv_dir}/specs/001-adv/tasks_new163_pos_${n163_tid}.md"
      printf '## Phase 1: Core\n%s\n' "$n163_line" > "$n163_tf"
      n163_res="$(speckit_graph_apply_tasks "$n163_tf" "$n163_f" | tr -d '\r')"
      "$PY_EXE" -c 'import json,sys; o=json.loads(sys.argv[1]); assert o["outcome"]=="open_tasks_pending", sys.argv[2]+": MUST cover -> "+sys.argv[3]; assert ",".join(o["covering_open_tasks"])==sys.argv[4], sys.argv[2]+": covering id"' "$n163_res" "${label}(NEW-163-003 pos ${n163_tid})" "$n163_line" "$n163_tid"
    done <<'EOF_N163_POS'
T020|- [ ] T020 Add unit tests for src/auth.py
T021|- [ ] T021 Edit src/auth.py and add unit tests
T022|- [ ] T022 Add unit tests for src/auth.py and src/other.py
T023|- [ ] T023 Write tests/test_auth.py for src/auth.py
EOF_N163_POS

    # NEW-164-004: Rule 3 reverse-order clauses & negations (8 negative + 2 positive, apply + local_impact, Python & Node)
    local n164_i=0 n164_line n164_res n164_imp n164_tf
    while IFS= read -r n164_line; do
      n164_i=$((n164_i + 1))
      n164_tf="${adv_dir}/specs/001-adv/tasks_new164_neg_${n164_i}.md"
      printf '## Phase 1: Core\n%s\n' "$n164_line" > "$n164_tf"
      n164_res="$(speckit_graph_apply_tasks "$n164_tf" "$n163_f" | tr -d '\r')"
      n164_imp="$(speckit_graph_local_impact "adv_reg[v1.6.3]/graphify-out/graph.json" "$n164_tf" "" "" "adv_reg[v1.6.3]" "" | tr -d '\r')"
      "$PY_EXE" - "$n164_res" "$n164_imp" "${label}(NEW-164-004 neg#${n164_i})" "$n164_line" <<'PY'
import json, sys
ap_s, imp_s, tag, line = sys.argv[1:]
ap, imp = json.loads(ap_s), json.loads(imp_s)
assert ap["outcome"] == "preview_ready", tag + " apply must NOT cover -> " + line
assert ap["net_new_count"] == 1, tag + " apply net_new_count=1"
assert "src/auth.py" in [x["target_file"] for x in imp["missing_tests"]], tag + " local_impact must flag src/auth.py -> " + line
PY
    done <<'EOF_N164_NEG'
- [ ] T101 Add unit tests for src/other.py, and refactor src/auth.py
- [ ] T102 While adding unit tests for src/other.py, edit src/auth.py
- [ ] T103 Add unit tests (for src/other.py), edit src/auth.py
- [ ] T104 Edit src/auth.py and update tests/test_other.py
- [ ] T105 Edit src/auth.py (tests will not be written)
- [ ] T106 Edit src/auth.py (do not test src/auth.py)
- [ ] T107 Edit src/auth.py (tests to be added later)
- [ ] T108 Edit src/auth.py (no regression tests)
EOF_N164_NEG
    local n164_tid
    while IFS='|' read -r n164_tid n164_line; do
      n164_tf="${adv_dir}/specs/001-adv/tasks_new164_pos_${n164_tid}.md"
      printf '## Phase 1: Core\n%s\n' "$n164_line" > "$n164_tf"
      n164_res="$(speckit_graph_apply_tasks "$n164_tf" "$n163_f" | tr -d '\r')"
      n164_imp="$(speckit_graph_local_impact "adv_reg[v1.6.3]/graphify-out/graph.json" "$n164_tf" "" "" "adv_reg[v1.6.3]" "" | tr -d '\r')"
      "$PY_EXE" - "$n164_res" "$n164_imp" "${label}(NEW-164-004 pos ${n164_tid})" "$n164_line" "$n164_tid" <<'PY'
import json, sys
ap_s, imp_s, tag, line, tid = sys.argv[1:]
ap, imp = json.loads(ap_s), json.loads(imp_s)
assert ap["outcome"] == "open_tasks_pending", tag + " apply MUST cover -> " + line
assert ",".join(ap["covering_open_tasks"]) == tid, tag + " covering id"
assert "src/auth.py" not in [x["target_file"] for x in imp["missing_tests"]], tag + " local_impact must suppress src/auth.py -> " + line
PY
    done <<'EOF_N164_POS'
T120|- [ ] T120 Add unit tests for src/update.py, src/other.py, and src/auth.py
T121|- [ ] T121 Edit src/auth.py and update tests/test_auth.py
EOF_N164_POS

    # NEW-165-004: Rule 3 negations, unlisted/clause verbs, trailing (unit tests) & multi-intent T302 (11 negative + 3 positive, apply + local_impact, Python & Node)
    local n165_i=0 n165_line n165_res n165_imp n165_tf
    while IFS= read -r n165_line; do
      n165_i=$((n165_i + 1))
      n165_tf="${adv_dir}/specs/001-adv/tasks_new165_neg_${n165_i}.md"
      printf '## Phase 1: Core\n%s\n' "$n165_line" > "$n165_tf"
      n165_res="$(speckit_graph_apply_tasks "$n165_tf" "$n163_f" | tr -d '\r')"
      n165_imp="$(speckit_graph_local_impact "adv_reg[v1.6.3]/graphify-out/graph.json" "$n165_tf" "" "" "adv_reg[v1.6.3]" "" | tr -d '\r')"
      "$PY_EXE" - "$n165_res" "$n165_imp" "${label}(NEW-165-004 neg#${n165_i})" "$n165_line" <<'PY'
import json, sys
ap_s, imp_s, tag, line = sys.argv[1:]
ap, imp = json.loads(ap_s), json.loads(imp_s)
assert ap["outcome"] == "preview_ready", tag + " apply must NOT cover -> " + line
assert ap["net_new_count"] == 1, tag + " apply net_new_count=1"
assert "src/auth.py" in [x["target_file"] for x in imp["missing_tests"]], tag + " local_impact must flag src/auth.py -> " + line
PY
    done <<'EOF_N165_NEG'
- [ ] T201 Add unit tests for src/other.py then patch src/auth.py
- [ ] T202 Add unit tests for src/other.py, also configure src/auth.py
- [ ] T203 Add unit tests for src/other.py, and document src/auth.py
- [ ] T204 Add tests/test_other.py and patch src/auth.py
- [ ] T205 Add unit tests for src/other.py then frobnicate src/auth.py
- [ ] T206 Edit src/auth.py (won't add tests yet)
- [ ] T207 Edit src/auth.py (tests won't be written in this wave)
- [ ] T208 Edit src/auth.py (doesn't test src/auth.py)
- [ ] T209 Edit src/auth.py (shouldn't write unit tests)
- [ ] T210 Edit src/auth.py and avoid testing src/auth.py
- [ ] T211 Edit src/auth.py and update tests/test_other.py (unit tests)
EOF_N165_NEG
    local n165_tid
    while IFS='|' read -r n165_tid n165_line; do
      n165_tf="${adv_dir}/specs/001-adv/tasks_new165_pos_${n165_tid}.md"
      printf '## Phase 1: Core\n%s\n' "$n165_line" > "$n165_tf"
      n165_res="$(speckit_graph_apply_tasks "$n165_tf" "$n163_f" | tr -d '\r')"
      n165_imp="$(speckit_graph_local_impact "adv_reg[v1.6.3]/graphify-out/graph.json" "$n165_tf" "" "" "adv_reg[v1.6.3]" "" | tr -d '\r')"
      "$PY_EXE" - "$n165_res" "$n165_imp" "${label}(NEW-165-004 pos ${n165_tid})" "$n165_line" "$n165_tid" <<'PY'
import json, sys
ap_s, imp_s, tag, line, tid = sys.argv[1:]
ap, imp = json.loads(ap_s), json.loads(imp_s)
assert ap["outcome"] == "open_tasks_pending", tag + " apply MUST cover -> " + line
assert ",".join(ap["covering_open_tasks"]) == tid, tag + " covering id"
assert "src/auth.py" not in [x["target_file"] for x in imp["missing_tests"]], tag + " local_impact must suppress src/auth.py -> " + line
PY
    done <<'EOF_N165_POS'
T302|- [ ] T302 Add unit tests for src/other.py (fix edge cases) and add unit tests for src/auth.py
T303|- [ ] T303 Update src/auth.py and src/other.py with unit tests
T304|- [ ] T304 Add unit tests for src/other.py and also src/auth.py
EOF_N165_POS

    # NEW-167-006: Passive test negation with intervening target phrase (T111/T117/T118 negative, T112-T116 positive multi-clause boundaries, Python & Node)
    local n167_t111="${adv_dir}/specs/001-adv/tasks_new167_t111.md"
    local n167_t112="${adv_dir}/specs/001-adv/tasks_new167_t112.md"
    local n167_t113="${adv_dir}/specs/001-adv/tasks_new167_t113.md"
    local n167_t114="${adv_dir}/specs/001-adv/tasks_new167_t114.md"
    local n167_t115="${adv_dir}/specs/001-adv/tasks_new167_t115.md"
    local n167_t116="${adv_dir}/specs/001-adv/tasks_new167_t116.md"
    local n167_t117="${adv_dir}/specs/001-adv/tasks_new167_t117.md"
    local n167_t118="${adv_dir}/specs/001-adv/tasks_new167_t118.md"
    printf '## Phase 1: Core\n- [ ] T111 Update src/auth.py (tests for src/auth.py are not needed)\n' > "$n167_t111"
    printf '## Phase 1: Core\n- [ ] T112 Update src/auth.py and add unit tests for src/auth.py (e2e tests for legacy UI are not needed)\n' > "$n167_t112"
    printf '## Phase 1: Core\n- [ ] T113 Add unit tests for src/auth.py, manual smoke tests for legacy UI are not needed\n' > "$n167_t113"
    printf '## Phase 1: Core\n- [ ] T114 Add unit tests for src/auth.py -- e2e tests for legacy UI are not needed\n' > "$n167_t114"
    "$PY_EXE" - "$(host_path "$n167_t115")" <<'PY'
import pathlib, sys
pathlib.Path(sys.argv[1]).write_bytes("## Phase 1: Core\n- [ ] T115 Add unit tests for src/auth.py \u2014 e2e tests for legacy UI are not needed\n".encode("utf-8"))
PY
    printf '## Phase 1: Core\n- [ ] T116 Add unit tests for src/auth.py and e2e tests for legacy UI are not needed\n' > "$n167_t116"
    printf '## Phase 1: Core\n- [ ] T117 Update src/app_tests_cfg.py (tests for src/tests/auth.py are not needed)\n' > "$n167_t117"
    printf '## Phase 1: Core\n- [ ] T118 Update src/auth.py (tests for src/tests/auth.py are not needed)\n' > "$n167_t118"
    local n167_f_cfg='[{"source_ref":"impact:test:src/app_tests_cfg.py","category":"missing_test","target_file":"src/app_tests_cfg.py","caller_file":"","summary":"Add tests for src/app_tests_cfg.py"}]'
    local n167_a111 n167_i111 n167_a112 n167_i112 n167_a113 n167_i113 n167_a114 n167_i114 n167_a115 n167_i115 n167_a116 n167_i116 n167_a117_auth n167_a117_cfg n167_i117 n167_a118 n167_i118
    n167_a111="$(speckit_graph_apply_tasks "$n167_t111" "$n163_f" | tr -d '\r')"
    n167_i111="$(speckit_graph_local_impact "adv_reg[v1.6.3]/graphify-out/graph.json" "$n167_t111" "" "" "adv_reg[v1.6.3]" "" | tr -d '\r')"
    n167_a112="$(speckit_graph_apply_tasks "$n167_t112" "$n163_f" | tr -d '\r')"
    n167_i112="$(speckit_graph_local_impact "adv_reg[v1.6.3]/graphify-out/graph.json" "$n167_t112" "" "" "adv_reg[v1.6.3]" "" | tr -d '\r')"
    n167_a113="$(speckit_graph_apply_tasks "$n167_t113" "$n163_f" | tr -d '\r')"
    n167_i113="$(speckit_graph_local_impact "adv_reg[v1.6.3]/graphify-out/graph.json" "$n167_t113" "" "" "adv_reg[v1.6.3]" "" | tr -d '\r')"
    n167_a114="$(speckit_graph_apply_tasks "$n167_t114" "$n163_f" | tr -d '\r')"
    n167_i114="$(speckit_graph_local_impact "adv_reg[v1.6.3]/graphify-out/graph.json" "$n167_t114" "" "" "adv_reg[v1.6.3]" "" | tr -d '\r')"
    n167_a115="$(speckit_graph_apply_tasks "$n167_t115" "$n163_f" | tr -d '\r')"
    n167_i115="$(speckit_graph_local_impact "adv_reg[v1.6.3]/graphify-out/graph.json" "$n167_t115" "" "" "adv_reg[v1.6.3]" "" | tr -d '\r')"
    n167_a116="$(speckit_graph_apply_tasks "$n167_t116" "$n163_f" | tr -d '\r')"
    n167_i116="$(speckit_graph_local_impact "adv_reg[v1.6.3]/graphify-out/graph.json" "$n167_t116" "" "" "adv_reg[v1.6.3]" "" | tr -d '\r')"
    n167_a117_auth="$(speckit_graph_apply_tasks "$n167_t117" "$n163_f" | tr -d '\r')"
    n167_a117_cfg="$(speckit_graph_apply_tasks "$n167_t117" "$n167_f_cfg" | tr -d '\r')"
    n167_i117="$(speckit_graph_local_impact "adv_reg[v1.6.3]/graphify-out/graph.json" "$n167_t117" "" "" "adv_reg[v1.6.3]" "" | tr -d '\r')"
    n167_a118="$(speckit_graph_apply_tasks "$n167_t118" "$n163_f" | tr -d '\r')"
    n167_i118="$(speckit_graph_local_impact "adv_reg[v1.6.3]/graphify-out/graph.json" "$n167_t118" "" "" "adv_reg[v1.6.3]" "" | tr -d '\r')"
    "$PY_EXE" - "$n167_a111" "$n167_i111" "$n167_a112" "$n167_i112" "$n167_a113" "$n167_i113" "$n167_a114" "$n167_i114" "$n167_a115" "$n167_i115" "$n167_a116" "$n167_i116" "$n167_a117_auth" "$n167_a117_cfg" "$n167_i117" "$n167_a118" "$n167_i118" "${label}(NEW-167-006)" <<'PY'
import json, sys
a111, i111, a112, i112, a113, i113, a114, i114, a115, i115, a116, i116, a117_auth, a117_cfg, i117, a118, i118, tag = sys.argv[1:]
a1, i1 = json.loads(a111), json.loads(i111)
a2, i2 = json.loads(a112), json.loads(i112)
a3, i3 = json.loads(a113), json.loads(i113)
a4, i4 = json.loads(a114), json.loads(i114)
a5, i5 = json.loads(a115), json.loads(i115)
a6, i6 = json.loads(a116), json.loads(i116)
a7_auth, a7_cfg, i7 = json.loads(a117_auth), json.loads(a117_cfg), json.loads(i117)
a8, i8 = json.loads(a118), json.loads(i118)
assert a1["outcome"] == "preview_ready" and a1["net_new_count"] == 1, f"{tag} T111 apply={a1}"
assert "src/auth.py" in [x["target_file"] for x in i1["missing_tests"]], f"{tag} T111 local_impact={i1['missing_tests']}"
assert a2["outcome"] == "open_tasks_pending" and a2["covering_open_tasks"] == ["T112"], f"{tag} T112 apply={a2}"
assert "src/auth.py" not in [x["target_file"] for x in i2["missing_tests"]], f"{tag} T112 local_impact={i2['missing_tests']}"
assert a3["outcome"] == "open_tasks_pending" and a3["covering_open_tasks"] == ["T113"], f"{tag} T113 apply={a3}"
assert "src/auth.py" not in [x["target_file"] for x in i3["missing_tests"]], f"{tag} T113 local_impact={i3['missing_tests']}"
assert a4["outcome"] == "open_tasks_pending" and a4["covering_open_tasks"] == ["T114"], f"{tag} T114 apply={a4}"
assert "src/auth.py" not in [x["target_file"] for x in i4["missing_tests"]], f"{tag} T114 local_impact={i4['missing_tests']}"
assert a5["outcome"] == "open_tasks_pending" and a5["covering_open_tasks"] == ["T115"], f"{tag} T115 apply={a5}"
assert "src/auth.py" not in [x["target_file"] for x in i5["missing_tests"]], f"{tag} T115 local_impact={i5['missing_tests']}"
assert a6["outcome"] == "open_tasks_pending" and a6["covering_open_tasks"] == ["T116"], f"{tag} T116 apply={a6}"
assert "src/auth.py" not in [x["target_file"] for x in i6["missing_tests"]], f"{tag} T116 local_impact={i6['missing_tests']}"
assert a7_auth["outcome"] == "preview_ready" and a7_auth["net_new_count"] == 1, f"{tag} T117 apply(auth)={a7_auth}"
assert a7_cfg["outcome"] == "preview_ready" and a7_cfg["net_new_count"] == 1, f"{tag} T117 apply(cfg)={a7_cfg}"
assert "src/app_tests_cfg.py" in [x["target_file"] for x in i7["missing_tests"]], f"{tag} T117 local_impact={i7['missing_tests']}"
assert a8["outcome"] == "preview_ready" and a8["net_new_count"] == 1, f"{tag} T118 apply={a8}"
assert "src/auth.py" in [x["target_file"] for x in i8["missing_tests"]], f"{tag} T118 local_impact={i8['missing_tests']}"
PY

    # NEW-168-003: Passive test negation 3-pattern contract (NEG-PAREN-1, NEG-NOTYET-1, NEG-SUBJ-1/2, NEG-QUAL-1, POS-SUBJ-1, POS-PAREN-1, Python & Node)
    local n168_case_id n168_case_line n168_expect_cov n168_tf n168_app n168_imp
    while IFS='|' read -r n168_case_id n168_expect_cov n168_case_line; do
      [ -n "$n168_case_id" ] || continue
      n168_tf="${adv_dir}/specs/001-adv/tasks_new168_${n168_case_id}.md"
      printf '## Phase 1: Core\n%s\n' "$n168_case_line" > "$n168_tf"
      n168_app="$(speckit_graph_apply_tasks "$n168_tf" "$n163_f" | tr -d '\r')"
      n168_imp="$(speckit_graph_local_impact "adv_reg[v1.6.3]/graphify-out/graph.json" "$n168_tf" "" "" "adv_reg[v1.6.3]" "" | tr -d '\r')"
      "$PY_EXE" - "$n168_app" "$n168_imp" "$n168_expect_cov" "${label}(NEW-168-003 ${n168_case_id})" <<'PY'
import json, sys
app, imp, exp_cov, tag = json.loads(sys.argv[1]), json.loads(sys.argv[2]), sys.argv[3], sys.argv[4]
missing = [x["target_file"] for x in imp["missing_tests"]]
if exp_cov == "neg":
    assert app["outcome"] == "preview_ready" and app["net_new_count"] == 1, f"{tag}: expected preview_ready, got {app}"
    assert "src/auth.py" in missing, f"{tag}: expected src/auth.py in missing_tests, got {missing}"
else:
    assert app["outcome"] == "open_tasks_pending" and app["covering_open_tasks"] == [exp_cov], f"{tag}: expected open_tasks_pending [{exp_cov}], got {app}"
    assert "src/auth.py" not in missing, f"{tag}: expected src/auth.py covered, got {missing}"
PY
    done <<'EOF_N168_003'
NEG-PAREN-1|neg|- [ ] T111 Update src/auth.py (tests for src/auth.py (legacy module) are not needed)
NEG-NOTYET-1|neg|- [ ] T111 Update src/auth.py (tests for src/auth.py are not yet planned)
NEG-SUBJ-1|neg|- [ ] T902 Update src/auth.py (tests/test_auth.py is not needed)
NEG-SUBJ-2|neg|- [ ] T902b Update src/auth.py (`tests/test_auth.py` is not yet required)
NEG-QUAL-1|neg|- [ ] T905 Update src/auth.py (tests/test_auth.py (legacy) is not needed)
POS-SUBJ-1|T903|- [ ] T903 Add tests/test_auth.py (tests/legacy_test.py is not needed)
POS-PAREN-1|T904|- [ ] T904 Add tests for src/auth.py (unit tests for src/auth.py) and manual tests are not needed
POS-SEP-1|T906|- [ ] T906 Add tests for src/auth.py (unit -- core) and e2e tests are not needed
EOF_N168_003

    # NEW-167-001: CR-only & mixed-EOL + UTF-8 BOM tasks.md & plan.md across resolve_mode, local_impact, and apply_tasks (Python & Node)
    local ge167_dir="${root_dir}/new167_001_eol[v1.6]"
    mkdir -p "${ge167_dir}/src" "${ge167_dir}/specs/001-eol" "${ge167_dir}/graphify-out"
    printf 'def verify_auth(): return True\n' > "${ge167_dir}/src/auth.py"
    printf 'def handle_api(): return True\n' > "${ge167_dir}/src/api.py"
    printf 'def run_cli(): return True\n' > "${ge167_dir}/src/cli.py"
    cat <<'JSON' > "${ge167_dir}/graphify-out/graph.json"
{
  "nodes": [
    { "id": "n_auth", "label": "verify_auth()", "source_file": "src/auth.py", "source_location": "L1", "file_type": "code" },
    { "id": "n_api", "label": "handle_api()", "source_file": "src/api.py", "source_location": "L1", "file_type": "code" },
    { "id": "n_cli", "label": "run_cli()", "source_file": "src/cli.py", "source_location": "L1", "file_type": "code" }
  ],
  "links": [
    { "source": "n_api", "target": "n_auth", "relation": "calls", "source_location": "L5" },
    { "source": "n_cli", "target": "n_auth", "relation": "calls", "source_location": "L9" }
  ]
}
JSON
    local ge167_tasks="${ge167_dir}/specs/001-eol/tasks.md"
    local ge167_plan="${ge167_dir}/specs/001-eol/plan.md"
    local ge167_tasks_host ge167_plan_host
    ge167_tasks_host="$(host_path "$ge167_tasks")"
    ge167_plan_host="$(host_path "$ge167_plan")"
    # (a) resolve_mode: CR-only + BOM all checked -> sync; mixed-EOL + BOM open -> impact
    "$PY_EXE" - "$ge167_tasks_host" <<'PY'
import pathlib, sys
pathlib.Path(sys.argv[1]).write_bytes(b"\xef\xbb\xbf## Phase 1: Setup\r- [X] T001 Init\r- [x] T002 Done\r")
PY
    assert_eq "$(speckit_graph_resolve_mode "${ge167_dir}/specs/001-eol" | tr -d '\r')" "sync" "${label}(NEW-167-001): CR-only + BOM all checked -> sync"
    "$PY_EXE" - "$ge167_tasks_host" "$ge167_plan_host" <<'PY'
import pathlib, sys
pathlib.Path(sys.argv[1]).write_bytes(b"\xef\xbb\xbf## Phase 1: Core\r- [ ] T001 [P] Harden `src/auth.py`\r- [ ] T002 [P] Update `src/api.py`\r")
pathlib.Path(sys.argv[2]).write_bytes(b"\xef\xbb\xbf# Plan\rTouchpoints: `src/auth.py`, `src/api.py`.\r")
PY
    assert_eq "$(speckit_graph_resolve_mode "${ge167_dir}/specs/001-eol" | tr -d '\r')" "impact" "${label}(NEW-167-001): CR-only + BOM open -> impact"
    local ge167_t_sha0 ge167_p_sha0 ge167_imp ge167_t_sha1 ge167_p_sha1
    ge167_t_sha0="$("$PY_EXE" -c 'import hashlib,pathlib,sys; print(hashlib.sha256(pathlib.Path(sys.argv[1]).read_bytes()).hexdigest())' "$ge167_tasks_host" | tr -d '\r')"
    ge167_p_sha0="$("$PY_EXE" -c 'import hashlib,pathlib,sys; print(hashlib.sha256(pathlib.Path(sys.argv[1]).read_bytes()).hexdigest())' "$ge167_plan_host" | tr -d '\r')"
    ge167_imp="$(speckit_graph_local_impact "${ge167_dir}/graphify-out/graph.json" "$ge167_tasks" "$ge167_plan" "" "$ge167_dir" "" | tr -d '\r')"
    ge167_t_sha1="$("$PY_EXE" -c 'import hashlib,pathlib,sys; print(hashlib.sha256(pathlib.Path(sys.argv[1]).read_bytes()).hexdigest())' "$ge167_tasks_host" | tr -d '\r')"
    ge167_p_sha1="$("$PY_EXE" -c 'import hashlib,pathlib,sys; print(hashlib.sha256(pathlib.Path(sys.argv[1]).read_bytes()).hexdigest())' "$ge167_plan_host" | tr -d '\r')"
    assert_eq "$ge167_t_sha1" "$ge167_t_sha0" "${label}(NEW-167-001): local_impact leaves CR-only tasks.md 0-byte untouched"
    assert_eq "$ge167_p_sha1" "$ge167_p_sha0" "${label}(NEW-167-001): local_impact leaves CR-only plan.md 0-byte untouched"
    "$PY_EXE" - "$ge167_imp" "${label}(NEW-167-001 CR-only local_impact)" <<'PY'
import json, sys
o, tag = json.loads(sys.argv[1]), sys.argv[2]
assert o["target_files"] == ["src/api.py", "src/auth.py"], f"{tag}: target_files={o['target_files']}"
assert [c["caller_file"] for c in o["unaddressed_callers"]] == ["src/cli.py"], f"{tag}: callers={o['unaddressed_callers']}"
assert [f"{c['task_a']}<->{c['task_b']}:{c['relation']}" for c in o["parallel_collisions"]] == ["T001<->T002:calls"], f"{tag}: collisions={o['parallel_collisions']}"
assert [m["target_file"] for m in o["missing_tests"]] == ["src/api.py", "src/auth.py"], f"{tag}: missing_tests={o['missing_tests']}"
PY
    # (b) apply_tasks preview on CR-only + BOM tasks.md with covering open task -> open_tasks_pending & raw CR untouched
    "$PY_EXE" - "$ge167_tasks_host" <<'PY'
import pathlib, sys
pathlib.Path(sys.argv[1]).write_bytes(b"\xef\xbb\xbf## Phase 1: Tests\r- [ ] T010 Add unit tests for `src/auth.py`\r")
PY
    local ge167_cov_sha0 ge167_cov_res ge167_cov_sha1
    ge167_cov_sha0="$("$PY_EXE" -c 'import hashlib,pathlib,sys; print(hashlib.sha256(pathlib.Path(sys.argv[1]).read_bytes()).hexdigest())' "$ge167_tasks_host" | tr -d '\r')"
    ge167_cov_res="$(speckit_graph_apply_tasks "$ge167_tasks" "$n163_f" | tr -d '\r')"
    ge167_cov_sha1="$("$PY_EXE" -c 'import hashlib,pathlib,sys; print(hashlib.sha256(pathlib.Path(sys.argv[1]).read_bytes()).hexdigest())' "$ge167_tasks_host" | tr -d '\r')"
    assert_eq "$ge167_cov_sha1" "$ge167_cov_sha0" "${label}(NEW-167-001): apply_tasks preview leaves raw CR bytes untouched"
    "$PY_EXE" - "$ge167_cov_res" "$ge167_tasks_host" "${label}(NEW-167-001 CR-only apply_tasks)" <<'PY'
import json, pathlib, sys
o, p, tag = json.loads(sys.argv[1]), pathlib.Path(sys.argv[2]), sys.argv[3]
assert o["outcome"] == "open_tasks_pending", f"{tag}: outcome={o['outcome']}"
assert o["covering_open_tasks"] == ["T010"] and o["skipped_count"] == 1 and o["net_new_count"] == 0 and o["tasks_modified"] is False, f"{tag}: {o}"
raw = p.read_bytes()
assert raw.startswith(b"\xef\xbb\xbf") and b"\r" in raw and b"\n" not in raw, f"{tag}: raw CR/BOM bytes altered"
PY
    # (c) Mixed-EOL + BOM tasks.md in local_impact & apply_tasks preview
    "$PY_EXE" - "$ge167_tasks_host" <<'PY'
import pathlib, sys
pathlib.Path(sys.argv[1]).write_bytes(b"\xef\xbb\xbf## Phase 1: Core\r\n- [ ] T001 [P] Harden `src/auth.py`\r- [ ] T002 [P] Update `src/api.py`\n")
PY
    local ge167_mix_sha0 ge167_mix_imp ge167_mix_app ge167_mix_sha1
    ge167_mix_sha0="$("$PY_EXE" -c 'import hashlib,pathlib,sys; print(hashlib.sha256(pathlib.Path(sys.argv[1]).read_bytes()).hexdigest())' "$ge167_tasks_host" | tr -d '\r')"
    ge167_mix_imp="$(speckit_graph_local_impact "${ge167_dir}/graphify-out/graph.json" "$ge167_tasks" "$ge167_plan" "" "$ge167_dir" "" | tr -d '\r')"
    ge167_mix_app="$(speckit_graph_apply_tasks "$ge167_tasks" "$n163_f" | tr -d '\r')"
    ge167_mix_sha1="$("$PY_EXE" -c 'import hashlib,pathlib,sys; print(hashlib.sha256(pathlib.Path(sys.argv[1]).read_bytes()).hexdigest())' "$ge167_tasks_host" | tr -d '\r')"
    assert_eq "$ge167_mix_sha1" "$ge167_mix_sha0" "${label}(NEW-167-001): mixed-EOL tasks.md 0-byte untouched"
    "$PY_EXE" - "$ge167_mix_imp" "$ge167_mix_app" "${label}(NEW-167-001 mixed-EOL)" <<'PY'
import json, sys
imp, app, tag = json.loads(sys.argv[1]), json.loads(sys.argv[2]), sys.argv[3]
assert imp["target_files"] == ["src/api.py", "src/auth.py"], f"{tag}: target_files={imp['target_files']}"
assert [f"{c['task_a']}<->{c['task_b']}:{c['relation']}" for c in imp["parallel_collisions"]] == ["T001<->T002:calls"], f"{tag}: collisions"
assert app["outcome"] == "preview_ready" and app["net_new_count"] == 1 and app["tasks_modified"] is False, f"{tag}: app={app}"
PY

    # NEW-001: End-to-end hooks.after_tasks -> /speckit-autoloop --graph cache interop (Non-Git + Git, Python & Node)
    local n1_mode n1_dir n1_imp_res n1_auto_ws n1_dec
    for n1_mode in nongit git; do
      n1_dir="${root_dir}/new001_interop_${n1_mode}[v1.6.3]"
      mkdir -p "${n1_dir}/src" "${n1_dir}/specs/001-n1" "${n1_dir}/graphify-out"
      printf 'def hello(): return 1\n' > "${n1_dir}/src/app.py"
      printf '## Phase 1\n- [ ] T001 [P] Update `src/app.py`\n- [ ] T002 [P] Document API\n' > "${n1_dir}/specs/001-n1/tasks.md"
      printf '{"nodes":[{"id":"n_app","label":"hello()","source_file":"src/app.py","source_location":"L1","file_type":"code"}],"links":[]}\n' > "${n1_dir}/graphify-out/graph.json"
      if [ "$n1_mode" = "git" ]; then
        (
          cd "$n1_dir"
          git init -b main >/dev/null 2>&1
          git config user.email "test@example.com"
          git config user.name "Test"
          git add .
          git commit -m "init" >/dev/null 2>&1
        )
      fi
      n1_imp_res="$(speckit_graph_local_impact "${n1_dir}/graphify-out/graph.json" "${n1_dir}/specs/001-n1/tasks.md" "" "" "$n1_dir" "${n1_dir}/specs/001-n1/impact-report.md" | tr -d '\r')"
      n1_auto_ws="$(autoloop_workspace_status "specs/001-n1/tasks.md" "$n1_dir" | tr -d '\r')"
      n1_dec="$(autoloop_graph_impact_decision "specs/001-n1/tasks.md" "$n1_dir" "team" 1 "running" | tr -d '\r')"
      "$PY_EXE" - "$n1_imp_res" "$n1_auto_ws" "$n1_dec" "$(host_path "${n1_dir}/specs/001-n1/impact-report.md")" "${label}(NEW-001 ${n1_mode})" <<'PY'
import json, pathlib, sys
imp_s, ws_s, dec_s, imp_path, tag = sys.argv[1:]
imp, ws, dec = json.loads(imp_s), json.loads(ws_s), json.loads(dec_s)
assert imp["code_tasks_sha256"] == ws["code_tasks_sha256"], tag + ": code_tasks_sha256 mismatch"
txt = pathlib.Path(imp_path).read_text(encoding="utf-8")
assert ("- **Code + Tasks SHA-256**: " + ws["code_tasks_sha256"]) in txt, tag + ": impact-report.md missing stamped hash"
assert dec["should_run"] is False, tag + ": should_run must be false"
assert dec["action"] == "reuse", tag + ": action must be reuse"
assert dec["recorded_hash"] == dec["current_hash"], tag + ": recorded_hash must equal current_hash"
PY
    done

    # NEW-163-001: speckit_graph_local_impact from PWD != RepoRoot with decoy specs/ in CWD (Python & Node)
    local x163_repo="${root_dir}/new163_001_repo[v1.6.8]"
    local x163_decoy="${root_dir}/new163_001_decoy_cwd"
    mkdir -p "${x163_repo}/src" "${x163_repo}/specs/001-n1" "${x163_repo}/graphify-out" "${x163_decoy}/src" "${x163_decoy}/specs/001-n1"
    printf 'def real_fn(): return 42\n' > "${x163_repo}/src/real_mod.py"
    printf '## Phase 1\n- [ ] T001 [P] Update `src/real_mod.py`\n- [ ] T002 [P] Document API\n' > "${x163_repo}/specs/001-n1/tasks.md"
    printf '# Real Plan\nTouch `src/real_mod.py`\n' > "${x163_repo}/specs/001-n1/plan.md"
    printf '{"nodes":[{"id":"n_real","label":"real_fn()","source_file":"src/real_mod.py","source_location":"L1","file_type":"code"}],"links":[]}\n' > "${x163_repo}/graphify-out/graph.json"
    printf 'def decoy_fn(): return 0\n' > "${x163_decoy}/src/decoy_mod.py"
    printf '## Phase 1\n- [ ] T001 [P] Update `src/decoy_mod.py`\n' > "${x163_decoy}/specs/001-n1/tasks.md"
    printf '# Decoy Plan\nTouch `src/decoy_mod.py`\n' > "${x163_decoy}/specs/001-n1/plan.md"
    local x163_imp x163_ws x163_dec
    x163_imp="$(cd "$x163_decoy" && speckit_graph_local_impact "graphify-out/graph.json" "specs/001-n1/tasks.md" "specs/001-n1/plan.md" "" "$x163_repo" "specs/001-n1/impact-report.md" | tr -d '\r')"
    x163_ws="$(autoloop_workspace_status "specs/001-n1/tasks.md" "$x163_repo" | tr -d '\r')"
    x163_dec="$(autoloop_graph_impact_decision "specs/001-n1/tasks.md" "$x163_repo" "team" 1 "running" | tr -d '\r')"
    "$PY_EXE" - "$x163_imp" "$x163_ws" "$x163_dec" "$(host_path "${x163_repo}/specs/001-n1/impact-report.md")" "$(host_path "${x163_decoy}/specs/001-n1/impact-report.md")" "${label}(NEW-163-001)" <<'PY'
import json, pathlib, sys
imp_s, ws_s, dec_s, real_imp_path, decoy_imp_path, tag = sys.argv[1:]
imp, ws, dec = json.loads(imp_s), json.loads(ws_s), json.loads(dec_s)
assert "src/real_mod.py" in imp["target_files"], tag + ": target_files must include src/real_mod.py"
assert "src/decoy_mod.py" not in imp["target_files"], tag + ": target_files must exclude decoy src/decoy_mod.py"
assert imp["code_tasks_sha256"] and imp["code_tasks_sha256"] == ws["code_tasks_sha256"], tag + ": code_tasks_sha256 mismatch"
assert pathlib.Path(real_imp_path).exists(), tag + ": impact-report.md must exist under RepoRoot"
assert not pathlib.Path(decoy_imp_path).exists(), tag + ": impact-report.md must NOT be created in decoy CWD"
txt = pathlib.Path(real_imp_path).read_text(encoding="utf-8")
assert ("- **Code + Tasks SHA-256**: " + ws["code_tasks_sha256"]) in txt, tag + ": impact-report.md missing stamped hash"
assert dec["should_run"] is False, tag + ": should_run must be false"
assert dec["action"] == "reuse", tag + ": action must be reuse"
PY

    # NEW-164-001: ForOutput decoy CWD (sibling + child subdir) vs parent-CWD for BOTH local_scout and local_impact (Python & Node)
    local x164_par="${root_dir}/new164_001_parent"
    local x164_repo="${x164_par}/proj[v1.6]"
    local x164_sib="${root_dir}/new164_001_sib_decoy"
    local x164_sub="${x164_repo}/sub"
    mkdir -p "${x164_repo}/src" "${x164_repo}/specs/001-base" "${x164_repo}/graphify-out" \
      "${x164_sub}/specs/new-feat-sub-scout" "${x164_sub}/specs/new-feat-sub-impact" \
      "${x164_sib}/specs/new-feat-sib-scout" "${x164_sib}/specs/new-feat-sib-impact"
    printf 'def real_fn(): return 1\n' > "${x164_repo}/src/real.py"
    printf '## Phase 1\n- [ ] T001 Update `src/real.py`\n' > "${x164_repo}/specs/001-base/tasks.md"
    printf '{"nodes":[{"id":"n_real","label":"real_fn()","source_file":"src/real.py","source_location":"L1","file_type":"code"}],"links":[]}\n' > "${x164_repo}/graphify-out/graph.json"

    ( cd "$x164_sib" && speckit_graph_local_scout "graphify-out/graph.json" "$x164_repo" "" "specs/new-feat-sib-scout/graph-context.md" >/dev/null )
    ( cd "$x164_sib" && speckit_graph_local_impact "graphify-out/graph.json" "specs/001-base/tasks.md" "" "" "$x164_repo" "specs/new-feat-sib-impact/impact-report.md" >/dev/null )
    [ -f "${x164_repo}/specs/new-feat-sib-scout/graph-context.md" ] || { echo "ASSERT FAILED: ${label}(NEW-164-001 sib scout): missing under RepoRoot" >&2; exit 1; }
    [ ! -e "${x164_sib}/specs/new-feat-sib-scout/graph-context.md" ] || { echo "ASSERT FAILED: ${label}(NEW-164-001 sib scout): leaked into sibling decoy" >&2; exit 1; }
    [ -f "${x164_repo}/specs/new-feat-sib-impact/impact-report.md" ] || { echo "ASSERT FAILED: ${label}(NEW-164-001 sib impact): missing under RepoRoot" >&2; exit 1; }
    [ ! -e "${x164_sib}/specs/new-feat-sib-impact/impact-report.md" ] || { echo "ASSERT FAILED: ${label}(NEW-164-001 sib impact): leaked into sibling decoy" >&2; exit 1; }

    ( cd "$x164_sub" && speckit_graph_local_scout "graphify-out/graph.json" "$x164_repo" "" "specs/new-feat-sub-scout/graph-context.md" >/dev/null )
    ( cd "$x164_sub" && speckit_graph_local_impact "graphify-out/graph.json" "specs/001-base/tasks.md" "" "" "$x164_repo" "specs/new-feat-sub-impact/impact-report.md" >/dev/null )
    [ -f "${x164_repo}/specs/new-feat-sub-scout/graph-context.md" ] || { echo "ASSERT FAILED: ${label}(NEW-164-001 sub scout): missing under RepoRoot" >&2; exit 1; }
    [ ! -e "${x164_sub}/specs/new-feat-sub-scout/graph-context.md" ] || { echo "ASSERT FAILED: ${label}(NEW-164-001 sub scout): leaked into child-subdir decoy" >&2; exit 1; }
    [ -f "${x164_repo}/specs/new-feat-sub-impact/impact-report.md" ] || { echo "ASSERT FAILED: ${label}(NEW-164-001 sub impact): missing under RepoRoot" >&2; exit 1; }
    [ ! -e "${x164_sub}/specs/new-feat-sub-impact/impact-report.md" ] || { echo "ASSERT FAILED: ${label}(NEW-164-001 sub impact): leaked into child-subdir decoy" >&2; exit 1; }

    ( cd "$x164_par" && speckit_graph_local_scout "proj[v1.6]/graphify-out/graph.json" "proj[v1.6]" "" "proj[v1.6]/specs/new-feat-par-scout/graph-context.md" >/dev/null )
    ( cd "$x164_par" && speckit_graph_local_impact "proj[v1.6]/graphify-out/graph.json" "proj[v1.6]/specs/001-base/tasks.md" "" "" "proj[v1.6]" "proj[v1.6]/specs/new-feat-par-impact/impact-report.md" >/dev/null )
    [ -f "${x164_repo}/specs/new-feat-par-scout/graph-context.md" ] || { echo "ASSERT FAILED: ${label}(NEW-164-001 parent scout): missing under proj[v1.6]" >&2; exit 1; }
    [ -f "${x164_repo}/specs/new-feat-par-impact/impact-report.md" ] || { echo "ASSERT FAILED: ${label}(NEW-164-001 parent impact): missing under proj[v1.6]" >&2; exit 1; }
    [ ! -e "${x164_repo}/proj[v1.6]" ] || { echo "ASSERT FAILED: ${label}(NEW-164-001 parent): doubled proj[v1.6]/proj[v1.6]" >&2; exit 1; }

    # NEW-164-002: RepoRoot="" inferred root for non-graphify-out GraphPath (relative + absolute) across local_scout & local_impact (Python & Node)
    local x164_2_repo="${root_dir}/new164_002_repo[v1.6]"
    local x164_2_plain="${root_dir}/new164_002_plain"
    local x164_2_other="${root_dir}/new164_002_other_cwd"
    mkdir -p "${x164_2_repo}/src" "${x164_2_repo}/custom" "${x164_2_repo}/specs/001-t" "${x164_2_repo}/.specify" \
      "${x164_2_plain}/src" "${x164_2_plain}/custom" "${x164_2_other}"
    printf 'def app_fn(): return 1\n' > "${x164_2_repo}/src/app.py"
    printf '## Phase 1\n- [ ] T001 Update `src/app.py`\n' > "${x164_2_repo}/specs/001-t/tasks.md"
    printf '{"nodes":[{"id":"n_app","label":"app_fn()","source_file":"src/app.py","source_location":"L1","file_type":"code"}],"links":[]}\n' > "${x164_2_repo}/custom/graph.json"
    printf 'def app_fn(): return 1\n' > "${x164_2_plain}/src/app.py"
    cp "${x164_2_repo}/custom/graph.json" "${x164_2_plain}/custom/graph.json"

    ( cd "$x164_2_repo" && speckit_graph_local_scout "custom/graph.json" "" "" "out.md" >/dev/null )
    ( cd "$x164_2_repo" && speckit_graph_local_scout "custom/graph.json" "" "" "specs/brand_new/graph-context.md" >/dev/null )
    ( cd "$x164_2_repo" && speckit_graph_local_impact "custom/graph.json" "specs/001-t/tasks.md" "" "" "" "out_imp.md" >/dev/null )
    ( cd "$x164_2_repo" && speckit_graph_local_impact "custom/graph.json" "specs/001-t/tasks.md" "" "" "" "specs/brand_new_imp/impact-report.md" >/dev/null )
    for rel2 in "out.md" "specs/brand_new/graph-context.md" "out_imp.md" "specs/brand_new_imp/impact-report.md"; do
      [ -f "${x164_2_repo}/${rel2}" ] || { echo "ASSERT FAILED: ${label}(NEW-164-002 rel): missing ${rel2} under repo" >&2; exit 1; }
      [ ! -e "${x164_2_repo}/custom/${rel2}" ] || { echo "ASSERT FAILED: ${label}(NEW-164-002 rel): leaked ${rel2} under custom/" >&2; exit 1; }
    done

    ( cd "$x164_2_plain" && speckit_graph_local_scout "custom/graph.json" "" "" "specs/brand_new/graph-context.md" >/dev/null )
    ( cd "$x164_2_plain" && speckit_graph_local_impact "custom/graph.json" "" "" "src/app.py" "" "out.md" >/dev/null )
    [ -f "${x164_2_plain}/specs/brand_new/graph-context.md" ] || { echo "ASSERT FAILED: ${label}(NEW-164-002 plain rel scout): missing under plain repo" >&2; exit 1; }
    [ ! -e "${x164_2_plain}/custom/specs/brand_new/graph-context.md" ] || { echo "ASSERT FAILED: ${label}(NEW-164-002 plain rel scout): leaked under custom/" >&2; exit 1; }
    [ -f "${x164_2_plain}/out.md" ] || { echo "ASSERT FAILED: ${label}(NEW-164-002 plain rel impact): missing under plain repo" >&2; exit 1; }
    [ ! -e "${x164_2_plain}/custom/out.md" ] || { echo "ASSERT FAILED: ${label}(NEW-164-002 plain rel impact): leaked under custom/" >&2; exit 1; }

    ( cd "$x164_2_other" && speckit_graph_local_scout "${x164_2_repo}/custom/graph.json" "" "" "out_abs.md" >/dev/null )
    ( cd "$x164_2_other" && speckit_graph_local_scout "${x164_2_repo}/custom/graph.json" "" "" "specs/brand_new_abs/graph-context.md" >/dev/null )
    ( cd "$x164_2_other" && speckit_graph_local_impact "${x164_2_repo}/custom/graph.json" "specs/001-t/tasks.md" "" "" "" "out_imp_abs.md" >/dev/null )
    ( cd "$x164_2_other" && speckit_graph_local_impact "${x164_2_repo}/custom/graph.json" "specs/001-t/tasks.md" "" "" "" "specs/brand_new_imp_abs/impact-report.md" >/dev/null )
    for rel2a in "out_abs.md" "specs/brand_new_abs/graph-context.md" "out_imp_abs.md" "specs/brand_new_imp_abs/impact-report.md"; do
      [ -f "${x164_2_repo}/${rel2a}" ] || { echo "ASSERT FAILED: ${label}(NEW-164-002 abs): missing ${rel2a} under repo" >&2; exit 1; }
      [ ! -e "${x164_2_repo}/custom/${rel2a}" ] || { echo "ASSERT FAILED: ${label}(NEW-164-002 abs): leaked ${rel2a} under custom/" >&2; exit 1; }
      [ ! -e "${x164_2_other}/${rel2a}" ] || { echo "ASSERT FAILED: ${label}(NEW-164-002 abs): leaked ${rel2a} under other CWD" >&2; exit 1; }
    done

    # NEW-165-001: inferRepoRoot Tier 4 gp + CWD upper-bound guard against parent decoy par_with_specs/specs/decoy/ (Python & Node)
    local x165_par="${root_dir}/par_with_specs"
    local x165_plain_custom="${x165_par}/repo_plain_custom"
    local x165_root_plain="${x165_par}/root_plain"
    local x165_root_no_specs="${x165_par}/root_plain_no_specs"
    mkdir -p "${x165_par}/specs/decoy" \
      "${x165_plain_custom}/src" "${x165_plain_custom}/custom" \
      "${x165_root_plain}/src" "${x165_root_plain}/specs/001-t" \
      "${x165_root_no_specs}/src"
    local x165_gj='{"nodes":[{"id":"n_a","label":"a_fn()","source_file":"src/a.py","source_location":"L1","file_type":"code"}],"links":[]}'
    printf 'def a_fn(): return 1\n' > "${x165_plain_custom}/src/a.py"
    printf 'def a_fn(): return 1\n' > "${x165_root_plain}/src/a.py"
    printf 'def a_fn(): return 1\n' > "${x165_root_no_specs}/src/a.py"
    printf '%s\n' "$x165_gj" > "${x165_plain_custom}/custom/graph.json"
    printf '%s\n' "$x165_gj" > "${x165_root_plain}/graph.json"
    printf '## Phase 1\n- [ ] T001 Update `src/a.py`\n' > "${x165_root_plain}/specs/001-t/tasks.md"
    printf '%s\n' "$x165_gj" > "${x165_root_no_specs}/graph.json"

    # (a) repo_plain_custom
    ( cd "$x165_plain_custom" && speckit_graph_local_scout "./custom/graph.json" "" "" "out_a.md" >/dev/null )
    ( cd "$x165_plain_custom" && speckit_graph_local_impact "./custom/graph.json" "" "" "src/a.py" "" "out_a_imp.md" >/dev/null )
    for out_a in "out_a.md" "out_a_imp.md"; do
      [ -f "${x165_plain_custom}/${out_a}" ] || { echo "ASSERT FAILED: ${label}(NEW-165-001 a): missing ${out_a} under repo_plain_custom/" >&2; exit 1; }
      [ ! -e "${x165_par}/${out_a}" ] || { echo "ASSERT FAILED: ${label}(NEW-165-001 a): leaked ${out_a} under par_with_specs/" >&2; exit 1; }
      [ ! -e "${x165_plain_custom}/custom/${out_a}" ] || { echo "ASSERT FAILED: ${label}(NEW-165-001 a): leaked ${out_a} under custom/" >&2; exit 1; }
    done

    # (b) root_plain from BOTH CWD=root_plain and CWD=par_with_specs
    ( cd "$x165_root_plain" && speckit_graph_local_scout "./graph.json" "" "" "specs/out_b1.md" >/dev/null )
    ( cd "$x165_root_plain" && speckit_graph_local_impact "./graph.json" "specs/001-t/tasks.md" "" "" "" "specs/out_b1_imp.md" >/dev/null )
    ( cd "$x165_par" && speckit_graph_local_scout "root_plain/graph.json" "" "" "specs/out_b2.md" >/dev/null )
    ( cd "$x165_par" && speckit_graph_local_impact "root_plain/graph.json" "specs/001-t/tasks.md" "" "" "" "specs/out_b2_imp.md" >/dev/null )
    for out_b in "out_b1.md" "out_b1_imp.md" "out_b2.md" "out_b2_imp.md"; do
      [ -f "${x165_root_plain}/specs/${out_b}" ] || { echo "ASSERT FAILED: ${label}(NEW-165-001 b): missing specs/${out_b} under root_plain/specs/" >&2; exit 1; }
      [ ! -e "${x165_par}/specs/${out_b}" ] || { echo "ASSERT FAILED: ${label}(NEW-165-001 b): leaked specs/${out_b} under par_with_specs/specs/" >&2; exit 1; }
    done

    # (c) root_plain_no_specs
    ( cd "$x165_root_no_specs" && speckit_graph_local_scout "./graph.json" "" "" "out_c.md" >/dev/null )
    ( cd "$x165_root_no_specs" && speckit_graph_local_impact "./graph.json" "" "" "src/a.py" "" "out_c_imp.md" >/dev/null )
    for out_c in "out_c.md" "out_c_imp.md"; do
      [ -f "${x165_root_no_specs}/${out_c}" ] || { echo "ASSERT FAILED: ${label}(NEW-165-001 c): missing ${out_c} under root_plain_no_specs/" >&2; exit 1; }
      [ ! -e "${x165_par}/${out_c}" ] || { echo "ASSERT FAILED: ${label}(NEW-165-001 c): leaked ${out_c} under par_with_specs/" >&2; exit 1; }
    done

    # NEW-164-005 + NEW-165-007 (Part 2): speckit_graph_code_tasks_sha256 decoy-CWD parity matching autoloop_workspace_status (Python & Node)
    local x164_5_par="${root_dir}/new165_007_ct_par"
    local x164_5_repo="${x164_5_par}/new164_005_repo[v1.6]"
    local x164_5_other="${root_dir}/new164_005_other_cwd"
    local x164_5_sub="${x164_5_repo}/sub"
    mkdir -p "${x164_5_repo}/src" "${x164_5_repo}/specs/001-t" "${x164_5_other}/specs/001-t" "${x164_5_sub}/specs/001-t" "${x164_5_par}/specs/001-t"
    printf 'def real(): return 1\n' > "${x164_5_repo}/src/app.py"
    printf '## Phase 1\n- [ ] T001 Real task\n' > "${x164_5_repo}/specs/001-t/tasks.md"
    printf '## Phase 1\n- [ ] T001 Decoy task\n' > "${x164_5_other}/specs/001-t/tasks.md"
    printf '## Phase 1\n- [ ] T001 Child decoy task\n' > "${x164_5_sub}/specs/001-t/tasks.md"
    printf '## Phase 1\n- [ ] T001 Parent decoy task\n' > "${x164_5_par}/specs/001-t/tasks.md"
    local x164_5_hash x165_7_rel_hash x165_7_sub_hash x165_7_par_hash x164_5_ws
    x164_5_hash="$(cd "$x164_5_other" && speckit_graph_code_tasks_sha256 "specs/001-t/tasks.md" "$x164_5_repo" | tr -d '\r')"
    x165_7_rel_hash="$(cd "$x164_5_other" && speckit_graph_code_tasks_sha256 "specs/001-t/tasks.md" "../new165_007_ct_par/new164_005_repo[v1.6]" | tr -d '\r')"
    x165_7_sub_hash="$(cd "$x164_5_sub" && speckit_graph_code_tasks_sha256 "specs/001-t/tasks.md" ".." | tr -d '\r')"
    x165_7_par_hash="$(cd "$x164_5_par" && speckit_graph_code_tasks_sha256 "specs/001-t/tasks.md" "new164_005_repo[v1.6]" | tr -d '\r')"
    x164_5_ws="$(autoloop_workspace_status "specs/001-t/tasks.md" "$x164_5_repo" | tr -d '\r')"
    "$PY_EXE" - "$x164_5_hash" "$x165_7_rel_hash" "$x165_7_sub_hash" "$x165_7_par_hash" "$x164_5_ws" "${label}(NEW-164-005+NEW-165-007 Part 2)" <<'PY'
import json, re, sys
h_abs, h_rel, h_sub, h_par, ws_str, tag = sys.argv[1:]
ws = json.loads(ws_str)
for sub_lbl, got_str in (("sib_abs", h_abs), ("sib_rel", h_rel), ("child_dotdot", h_sub), ("parent", h_par)):
    got = json.loads(got_str)
    assert re.fullmatch(r"[0-9a-f]{64}", got["code_tasks_sha256"]), f"{tag}({sub_lbl}): expected 64-hex code_tasks_sha256"
    assert got["code_tasks_sha256"] == ws["code_tasks_sha256"], f"{tag}({sub_lbl}): code_tasks_sha256 mismatch"
    assert got["code_fingerprint"] == ws["code_fingerprint"], f"{tag}({sub_lbl}): code_fingerprint mismatch"
    assert got["tasks_sha256"] == ws["tasks_sha256"], f"{tag}({sub_lbl}): tasks_sha256 mismatch"
PY

    # v1.6.3 R1: speckit_graph_hooks (before_plan, after_tasks, after_converge + legacy migration + AUD-006 YAML surgery) across Python 3 & Node.js fallback
    local hk_empty="${root_dir}/hooks proj[v1.6.3]"
    mkdir -p "${hk_empty}"
    local hk_s0 hk_off0 hk_on1 hk_on2 hk_s1 hk_off1 hk_s2
    hk_s0="$(speckit_graph_hooks "${hk_empty}" "status" | tr -d '\r')"
    [ ! -e "${hk_empty}/.specify" ] || { echo "ASSERT FAILED: ${label}: status created .specify" >&2; exit 1; }
    hk_off0="$(speckit_graph_hooks "${hk_empty}" "off" | tr -d '\r')"
    [ ! -e "${hk_empty}/.specify" ] || { echo "ASSERT FAILED: ${label}: off created .specify" >&2; exit 1; }
    if speckit_graph_hooks "${hk_empty}" "bad_action" >/dev/null 2>&1; then
      echo "ASSERT FAILED: ${label}: invalid hook action should fail" >&2
      exit 1
    fi
    hk_on1="$(speckit_graph_hooks "${hk_empty}" "on" | tr -d '\r')"
    hk_on2="$(speckit_graph_hooks "${hk_empty}" "on" | tr -d '\r')"
    hk_s1="$(speckit_graph_hooks "${hk_empty}" "status" | tr -d '\r')"
    local hk_yml_on hk_yml_off
    hk_yml_on="$(cat "${hk_empty}/.specify/extensions.yml")"
    hk_off1="$(speckit_graph_hooks "${hk_empty}" "off" | tr -d '\r')"
    hk_yml_off="$(cat "${hk_empty}/.specify/extensions.yml")"
    hk_s2="$(speckit_graph_hooks "${hk_empty}" "status" | tr -d '\r')"

    # AUD-006 + Legacy Migration: # Top comment, # inline comment, blank lines, ---, |/> block scalars, multiline [...],
    # and legacy speckit-graph under after_clarify & before_analyze alongside other-ext & other-analyzer!
    local hk_rich="${root_dir}/hooks rich[v1.6.3]"
    mkdir -p "${hk_rich}/.specify"
    cat <<'YAML' > "${hk_rich}/.specify/extensions.yml.body"
---
# Top comment

installed: [
  ext-alpha,
  ext-beta
]
settings:
  note: "team: alpha # test" # inline comment
  literal_block: |
    line one
    line two
  folded_block: >
    folded text
    continues here
custom_empty: {}
null_section:

hooks: # hooks inline
  after_clarify:
    - extension: other-ext
      command: speckit.other
      enabled: true
      optional: true
      condition: "env.CI is set"
    - extension: speckit-graph
      command: speckit.graph
      enabled: true
  before_analyze:
    - extension: other-analyzer
      command: other.cmd
      enabled: true
      prompt: "Check: [a] #b"
    - extension: speckit-graph
      command: speckit.graph
      enabled: true
  before_specify: [] # keep empty
  custom_event:
    - extension: custom-ext
      command: custom.cmd
      enabled: true
YAML
    printf '\xef\xbb\xbf' > "${hk_rich}/.specify/extensions.yml"
    cat "${hk_rich}/.specify/extensions.yml.body" >> "${hk_rich}/.specify/extensions.yml"
    rm -f "${hk_rich}/.specify/extensions.yml.body"
    local r_pre r_on r_off r_yml_on r_yml_off
    r_pre="$(speckit_graph_hooks "${hk_rich}" "status" | tr -d '\r')"
    r_on="$(speckit_graph_hooks "${hk_rich}" "on" | tr -d '\r')"
    r_yml_on="$(cat "${hk_rich}/.specify/extensions.yml")"
    # Optional PyYAML verification with explicit skip message if absent (AUD-023)
    if "$PY_EXE" -c 'import yaml' >/dev/null 2>&1; then
      "$PY_EXE" - "$(host_path "${hk_rich}/.specify/extensions.yml")" "$label" <<'PY'
import sys, yaml
d = yaml.safe_load(open(sys.argv[1], "r", encoding="utf-8"))
lbl = sys.argv[2]
assert d["installed"] == ["ext-alpha", "ext-beta"], f"{lbl}: installed"
assert d["settings"]["note"] == "team: alpha # test", f"{lbl}: note"
assert "line one" in d["settings"]["literal_block"] and "line two" in d["settings"]["literal_block"], f"{lbl}: literal_block"
h = d["hooks"]
assert h["before_specify"] == [], f"{lbl}: before_specify"
assert [x["extension"] for x in h["after_clarify"]] == ["other-ext"], f"{lbl}: after_clarify legacy migrated"
assert [x["extension"] for x in h["before_analyze"]] == ["other-analyzer"], f"{lbl}: before_analyze legacy migrated"
assert len(h["before_plan"]) == 1 and len(h["after_tasks"]) == 1 and len(h["after_converge"]) == 1, f"{lbl}: 3 backbone hooks"
PY
    else
      echo "[INFO] ${label}: Skipping PyYAML round-trip check (PyYAML not installed in ${PY_BIN})."
    fi
    r_off="$(speckit_graph_hooks "${hk_rich}" "off" | tr -d '\r')"
    r_yml_off="$(cat "${hk_rich}/.specify/extensions.yml")"

    # AUD-006: YAML 1.1 booleans (enabled: yes / no / off, optional: no) + skipped_by_condition
    local hk_part="${root_dir}/hooks_partial"
    mkdir -p "${hk_part}/.specify"
    printf 'hooks:\n  before_plan:\n    extension: speckit-graph\n    command: speckit.graph\n    enabled: yes\n    optional: no\n    condition: null\n  after_tasks:\n    - extension: speckit-graph\n      command: speckit.graph\n      enabled: no\n  after_converge:\n    - extension: speckit-graph\n      command: speckit.graph\n      enabled: off\n' > "${hk_part}/.specify/extensions.yml"
    local p_bool_st
    p_bool_st="$(speckit_graph_hooks "${hk_part}" "status" | tr -d '\r')"

    printf 'hooks:\n  before_plan:\n    extension: speckit-graph\n    command: speckit.graph\n    enabled: true\n    condition: null\n  after_tasks:\n    - extension: speckit-graph\n      command: speckit.graph\n      enabled: false\n  after_converge:\n    - extension: speckit-graph\n      command: speckit.graph\n      enabled: true\n      condition: "env.CI == 1"\n' > "${hk_part}/.specify/extensions.yml"
    local p_st
    p_st="$(speckit_graph_hooks "${hk_part}" "status" | tr -d '\r')"

    printf '\thooks:\n  before_plan: []\n' > "${hk_part}/.specify/extensions.yml"
    local bad_sha_before bad_sha_after
    bad_sha_before="$("$PY_EXE" -c 'import hashlib,pathlib,sys; sys.stdout.write(hashlib.sha256(pathlib.Path(sys.argv[1]).read_bytes()).hexdigest())' "$(host_path "${hk_part}/.specify/extensions.yml")")"
    for bad_act in status on off; do
      if speckit_graph_hooks "${hk_part}" "${bad_act}" >/dev/null 2>&1; then
        echo "ASSERT FAILED: ${label}: tab-indented YAML should fail on ${bad_act}" >&2
        exit 1
      fi
    done
    bad_sha_after="$("$PY_EXE" -c 'import hashlib,pathlib,sys; sys.stdout.write(hashlib.sha256(pathlib.Path(sys.argv[1]).read_bytes()).hexdigest())' "$(host_path "${hk_part}/.specify/extensions.yml")")"
    assert_eq "$bad_sha_after" "$bad_sha_before" "${label}: invalid YAML left untouched"

    "$PY_EXE" - "$label" "$(host_path "${hk_empty}/.specify/extensions.yml")" "$(host_path "${hk_rich}/.specify/extensions.yml")" "$(host_path "${root_dir}/hooks_summary.json")" "$hk_s0" "$hk_off0" "$hk_on1" "$hk_on2" "$hk_s1" "$hk_off1" "$hk_s2" "$hk_yml_on" "$hk_yml_off" "$r_pre" "$r_on" "$r_off" "$r_yml_on" "$r_yml_off" "$p_bool_st" "$p_st" <<'PY'
import json, pathlib, re, sys
label, empty_yml_path, rich_yml_path, out_path, s0s, off0s, on1s, on2s, s1s, off1s, s2s, y_on, y_off, r_pres, r_ons, r_offs, r_y_on, r_y_off, p_bools, p_sts = sys.argv[1:]
s0, off0, on1, on2, s1, off1, s2 = (json.loads(x) for x in (s0s, off0s, on1s, on2s, s1s, off1s, s2s))
r_pre, r_on, r_off, p_bool, p_st = (json.loads(x) for x in (r_pres, r_ons, r_offs, p_bools, p_sts))

assert ",".join(s0["managed_hooks"].keys()) == "before_plan,after_tasks,after_converge", label + ": managed_hooks keys"
assert s0["file_exists"] is False, label + ": s0 file_exists"
assert s0["overall_state"] == "off", label + ": s0 off"
assert off0["removed_count"] == 0, label + ": off0 removed_count"
assert on1["overall_state"] == "on", label + ": on1 on"
assert on1["modified"] is True, label + ": on1 modified"
assert on2["overall_state"] == "on", label + ": on2 idempotent"
assert on2["modified"] is False, label + ": on2 0-byte idempotent"
assert len(re.findall(r"command:\s*speckit\.graph", y_on)) == 3, label + ": 3 managed commands"
assert s1["overall_state"] == "on", label + ": s1 on"
assert off1["overall_state"] == "off", label + ": off1 off"
assert off1["removed_count"] == 3, label + ": off1 removed 3"
assert re.search(r"^hooks:\s*\{\}", y_off, re.M) is not None, label + ": off writes hooks: {}"
assert s2["overall_state"] == "off", label + ": s2 off"
assert s2["file_exists"] is True, label + ": s2 file_exists"

assert r_pre["overall_state"] == "partial", label + ": legacy hooks report partial"
assert r_on["overall_state"] == "on", label + ": rich on"
assert r_on["removed_count"] == 2, label + ": rich on auto-migrated 2 legacy entries"
assert r_on["unrelated_hook_count"] == 3, label + ": rich unrelated 3"
for tok in ("---", "# Top comment", "# inline comment", "literal_block: |", "folded_block: >", "ext-alpha", "ext-beta", "other-ext", "other-analyzer", "custom-ext", "before_specify: [] # keep empty"):
    assert tok in r_y_on, label + ": rich on preserves " + tok
    assert tok in r_y_off, label + ": rich off preserves " + tok
assert "\n\n" in r_y_on and "\n\n" in r_y_off, label + ": blank lines preserved"
assert len(re.findall(r"command:\s*speckit\.graph", r_y_on)) == 3, label + ": exactly 3 speckit.graph entries after legacy migration"
assert r_off["overall_state"] == "off", label + ": rich off"
assert r_off["removed_count"] == 3, label + ": rich off removed 3"
assert r_off["unrelated_hook_count"] == 3, label + ": rich off keeps 3 unrelated"
assert "speckit-graph" not in r_y_off and "speckit.graph" not in r_y_off, label + ": rich off removes all speckit-graph"

assert p_bool["overall_state"] == "partial", label + ": AUD-006 bool partial"
assert p_bool["managed_hooks"]["before_plan"]["effective_status"] == "active", label + ": AUD-006 enabled:yes active"
assert p_bool["managed_hooks"]["before_plan"]["optional"] is False, label + ": AUD-006 optional:no false"
assert p_bool["managed_hooks"]["after_tasks"]["effective_status"] == "disabled", label + ": AUD-006 enabled:no disabled"
assert p_bool["managed_hooks"]["after_converge"]["effective_status"] == "disabled", label + ": AUD-006 enabled:off disabled"

assert p_st["overall_state"] == "partial", label + ": partial"
assert p_st["managed_hooks"]["before_plan"]["effective_status"] == "active", label + ": before_plan active"
assert p_st["managed_hooks"]["after_tasks"]["effective_status"] == "disabled", label + ": after_tasks disabled"
assert p_st["managed_hooks"]["after_converge"]["effective_status"] == "skipped_by_condition", label + ": after_converge skipped_by_condition"

for fp in (empty_yml_path, rich_yml_path):
    b = pathlib.Path(fp).read_bytes()
    assert not b.startswith(b"\xef\xbb\xbf"), label + ": BOM-free " + fp
    assert b"\r" not in b, label + ": LF-only " + fp
pathlib.Path(out_path).write_text(json.dumps({"s0": s0, "off0": off0, "on1": on1, "on2": on2, "s1": s1, "off1": off1, "s2": s2, "yOn": y_on, "yOff": y_off, "rPre": r_pre, "rOn": r_on, "rOff": r_off, "rYOn": r_y_on, "rYOff": r_y_off, "pBool": p_bool, "pSt": p_st}, indent=2) + "\n", encoding="utf-8", newline="\n")
PY
  )
}

run_graph_bash_suite "Graph(Python)" "${GRAPH_SUITE_BASE}/py" "${GRAPH_SUITE_BASE}/py_summary.json"
if [ "$HAS_NODE" -eq 1 ]; then
  (
    unset _SPECKIT_GRAPH_RUNTIME _SPECKIT_GRAPH_IS_WIN32
    python3() { return 127; }
    python() { return 127; }
    _speckit_graph_detect_runtime
    assert_eq "${_SPECKIT_GRAPH_RUNTIME}" "node" "Graph(Node): runtime falls back to node when python3/python return 127"
    run_graph_bash_suite "Graph(Node)" "${GRAPH_SUITE_BASE}/node" "${GRAPH_SUITE_BASE}/node_summary.json"
  )
  "$PY_EXE" - "$(host_path "${GRAPH_SUITE_BASE}/py_summary.json")" "$(host_path "${GRAPH_SUITE_BASE}/node_summary.json")" "$(host_path "${GRAPH_SUITE_BASE}/py/hooks_summary.json")" "$(host_path "${GRAPH_SUITE_BASE}/node/hooks_summary.json")" <<'PY'
import json, pathlib, sys
py_obj = json.loads(pathlib.Path(sys.argv[1]).read_text(encoding="utf-8"))
node_obj = json.loads(pathlib.Path(sys.argv[2]).read_text(encoding="utf-8"))
assert node_obj == py_obj, "v1.6.8: Python 3 and Node.js speckit-graph helper outputs must have 100% JSON & Markdown parity"
py_hk = json.loads(pathlib.Path(sys.argv[3]).read_text(encoding="utf-8"))
node_hk = json.loads(pathlib.Path(sys.argv[4]).read_text(encoding="utf-8"))
assert node_hk == py_hk, "v1.6.8(R1): Python 3 and Node.js speckit_graph_hooks outputs must have 100% JSON & YAML parity"
PY
else
  echo "[INFO] node not on PATH; skipping Graph(Node) fallback sub-suite."
fi

echo "[Bash] Testing v1.6.3 install.sh 6-target --with-graphify matrix (relative + bracketed [v1.6] + idempotent reinstall)..."
G_INST_SH="${TMP_BASE}/graph_inst_sh[v1.6]"
mkdir -p "${G_INST_SH}/ws[v1.6]"
(
  cd "${G_INST_SH}"
  # Without --with-graphify on codex -> must NOT install skills/speckit-graph
  "${REPO_ROOT}/install.sh" --addon-only --target codex --config-root "./no_graph_codex[v1.6]" >/dev/null
  [ ! -e "./no_graph_codex[v1.6]/skills/speckit-graph" ]

  # antigravity (full + --with-graphify + idempotent reinstall)
  "${REPO_ROOT}/install.sh" --target antigravity --config-root "./cfg_ag[v1.6]" --with-graphify >/dev/null
  "${REPO_ROOT}/install.sh" --target antigravity --config-root "./cfg_ag[v1.6]" --with-graphify >/dev/null
  assert_eq "$(find "./cfg_ag[v1.6]/skills" -mindepth 1 -maxdepth 1 -type d -name 'speckit-*' | wc -l | tr -d ' ')" "14" "install.sh antigravity --with-graphify keeps 14 skills in skills/"
  assert_eq "$(find "./cfg_ag[v1.6]" -type f | wc -l | tr -d ' ')" "28" "install.sh antigravity full --with-graphify installs 28 files"
  [ -f "./cfg_ag[v1.6]/skills/speckit-qa/SKILL.md" ]
  [ -f "./cfg_ag[v1.6]/skills/speckit-qa/references/qa-protocol.md" ]
  [ ! -e "./cfg_ag[v1.6]/skills/speckit-graph" ]
  [ -f "./cfg_ag[v1.6]/plugins/speckit-graph/plugin.json" ]
  [ -f "./cfg_ag[v1.6]/plugins/speckit-graph/skills/speckit-graph/SKILL.md" ]
  [ ! -e "./cfg_ag[v1.6]/plugins/speckit-graph/speckit-graph" ]
  [ ! -e "./cfg_ag[v1.6]/plugins/speckit-graph/mcp_config.json" ]
  assert_dir_utf8_no_bom_lf "./cfg_ag[v1.6]" "AUD-001(install.sh antigravity --with-graphify)"

  # agy (full + --with-graphify)
  "${REPO_ROOT}/install.sh" --target agy --config-root "./cfg_agy_full[v1.6]" --with-graphify >/dev/null
  assert_eq "$(find "./cfg_agy_full[v1.6]/skills" -mindepth 1 -maxdepth 1 -type d -name 'speckit-*' | wc -l | tr -d ' ')" "14" "install.sh agy full --with-graphify keeps 14 skills in skills/"
  assert_eq "$(find "./cfg_agy_full[v1.6]" -type f | wc -l | tr -d ' ')" "28" "install.sh agy full --with-graphify installs 28 files"

  # agy (--addon-only --with-graphify + idempotent reinstall)
  "${REPO_ROOT}/install.sh" --addon-only --target agy --config-root "./cfg_agy[v1.6]" --with-graphify >/dev/null
  "${REPO_ROOT}/install.sh" --addon-only --target agy --config-root "./cfg_agy[v1.6]" --with-graphify >/dev/null
  assert_eq "$(find "./cfg_agy[v1.6]/skills" -mindepth 1 -maxdepth 1 -type d -name 'speckit-*' | wc -l | tr -d ' ')" "5" "install.sh agy --addon-only --with-graphify keeps 5 Plus skills in skills/"
  [ -f "./cfg_agy[v1.6]/skills/speckit-qa/SKILL.md" ]
  [ -f "./cfg_agy[v1.6]/plugins/speckit-graph/plugin.json" ]
  [ ! -e "./cfg_agy[v1.6]/plugins/speckit-graph/speckit-graph" ]

  # codex, claude, cursor (--addon-only --with-graphify + idempotent reinstall)
  for tgt in codex claude cursor; do
    "${REPO_ROOT}/install.sh" --addon-only --target "${tgt}" --config-root "./cfg_${tgt}[v1.6]" --with-graphify >/dev/null
    "${REPO_ROOT}/install.sh" --addon-only --target "${tgt}" --config-root "./cfg_${tgt}[v1.6]" --with-graphify >/dev/null
    assert_eq "$(find "./cfg_${tgt}[v1.6]/skills" -mindepth 1 -maxdepth 1 -type d -name 'speckit-*' | wc -l | tr -d ' ')" "6" "install.sh ${tgt} --addon-only --with-graphify installs 6 skills"
    [ -f "./cfg_${tgt}[v1.6]/skills/speckit-qa/SKILL.md" ]
    [ -f "./cfg_${tgt}[v1.6]/skills/speckit-qa/references/qa-protocol.md" ]
    [ -f "./cfg_${tgt}[v1.6]/skills/speckit-graph/SKILL.md" ]
    [ -f "./cfg_${tgt}[v1.6]/skills/speckit-graph/references/graph-protocol.md" ]
    [ ! -e "./cfg_${tgt}[v1.6]/skills/speckit-graph/speckit-graph" ]
    [ ! -e "./cfg_${tgt}[v1.6]/plugins/speckit-graph" ]
  done

  # workspace (--addon-only --with-graphify + idempotent reinstall)
  "${REPO_ROOT}/install.sh" --addon-only --target workspace --workspace-path "./ws[v1.6]" --with-graphify >/dev/null
  "${REPO_ROOT}/install.sh" --addon-only --target workspace --workspace-path "./ws[v1.6]" --with-graphify >/dev/null
  assert_eq "$(find "./ws[v1.6]/.agents/skills" -mindepth 1 -maxdepth 1 -type d -name 'speckit-*' | wc -l | tr -d ' ')" "6" "install.sh workspace --addon-only --with-graphify installs 6 skills"
  [ -f "./ws[v1.6]/.agents/skills/speckit-qa/SKILL.md" ]
  [ -f "./ws[v1.6]/.agents/skills/speckit-qa/references/qa-protocol.md" ]
  [ -f "./ws[v1.6]/.agents/skills/speckit-graph/SKILL.md" ]
  [ -f "./ws[v1.6]/.agents/skills/speckit-graph/references/graph-protocol.md" ]
  [ ! -e "./ws[v1.6]/.agents/skills/speckit-graph/speckit-graph" ]
)

echo "[Bash] Testing M2 install.sh space+bracket ('my proj[v1.6]') & temp HOME --addon-only --with-graphify --target antigravity..."
SP_INST_SH="${TMP_BASE}/my proj[v1.6]"
mkdir -p "${SP_INST_SH}/my ws[v1.6]"
(
  cd "${SP_INST_SH}"
  "${REPO_ROOT}/install.sh" --target antigravity --config-root "./my cfg[v1.6]" --with-graphify >/dev/null
  [ -f "./my cfg[v1.6]/plugins/speckit-graph/plugin.json" ]
  [ ! -e "./my cfg[v1.6]/plugins/speckit-graph/mcp_config.json" ]
  "${REPO_ROOT}/install.sh" --addon-only --target workspace --workspace-path "./my ws[v1.6]" --with-graphify >/dev/null
  [ -f "./my ws[v1.6]/.agents/skills/speckit-graph/SKILL.md" ]
)

TEMP_HOME_AG="${TMP_BASE}/temp home[ag]"
mkdir -p "${TEMP_HOME_AG}/.gemini/config/skills/speckit-specify"
printf 'CORE_HOME_PRESERVED\n' > "${TEMP_HOME_AG}/.gemini/config/skills/speckit-specify/SKILL.md"
HOME="${TEMP_HOME_AG}" "${REPO_ROOT}/install.sh" --addon-only --with-graphify --target antigravity >/dev/null
assert_eq "$(cat "${TEMP_HOME_AG}/.gemini/config/skills/speckit-specify/SKILL.md")" "CORE_HOME_PRESERVED" "install.sh temp HOME --addon-only preserves existing core skill"
[ ! -e "${TEMP_HOME_AG}/.gemini/config/skills/speckit-analyze" ]
assert_eq "$(find "${TEMP_HOME_AG}/.gemini/config/skills" -mindepth 1 -maxdepth 1 -type d -name 'speckit-*' | wc -l | tr -d ' ')" "6" "install.sh temp HOME --addon-only keeps 1 core + 5 Plus skills"
[ -f "${TEMP_HOME_AG}/.gemini/config/skills/speckit-qa/SKILL.md" ]
[ ! -e "${TEMP_HOME_AG}/.gemini/config/skills/speckit-graph" ]
[ -f "${TEMP_HOME_AG}/.gemini/config/plugins/speckit-bridge/plugin.json" ]
[ -f "${TEMP_HOME_AG}/.gemini/config/plugins/speckit-bridge/assets/logo.svg" ]
[ -f "${TEMP_HOME_AG}/.gemini/config/plugins/speckit-graph/plugin.json" ]
[ -f "${TEMP_HOME_AG}/.gemini/config/plugins/speckit-graph/skills/speckit-graph/SKILL.md" ]
[ ! -e "${TEMP_HOME_AG}/.gemini/config/plugins/speckit-graph/mcp_config.json" ]

echo "[Bash] Testing NEW-164-006 + NEW-165-005 read-only (0444/0555) source copy & read-only destination reinstall across antigravity, claude, cursor, codex, and workspace..."
RO_SRC="${TMP_BASE}/ro_src_new164_006"
RO_OUT="${TMP_BASE}/ro_out_new164_006"
mkdir -p "${RO_SRC}/assets" "${RO_SRC}/rules" "${RO_SRC}/skills" "${RO_SRC}/addons" "${RO_OUT}/workspace"
cp "${REPO_ROOT}/install.sh" "${RO_SRC}/install.sh"
cp "${REPO_ROOT}/assets/logo.svg" "${RO_SRC}/assets/logo.svg"
cp "${REPO_ROOT}/rules/AGENTS.md" "${RO_SRC}/rules/AGENTS.md"
for sk_src in "${REPO_ROOT}/skills/"speckit-*; do
  cp -R "${sk_src}" "${RO_SRC}/skills/"
done
cp -R "${REPO_ROOT}/addons/speckit-graph" "${RO_SRC}/addons/speckit-graph"
"$PY_BIN" - "$(host_path "${RO_SRC}")" <<'PY'
import pathlib, sys
root = pathlib.Path(sys.argv[1])
for rel in ("rules/AGENTS.md", "skills/speckit-discuss/SKILL.md", "addons/speckit-graph/plugin.json"):
    p = root / rel
    txt = p.read_text(encoding="utf-8").replace("\r\n", "\n").replace("\n", "\r\n")
    prefix = b"\xef\xbb\xbf" if rel.endswith(".md") else b""
    p.write_bytes(prefix + txt.encode("utf-8"))
PY
chmod -R a-w "${RO_SRC}"
for ro_pass in first_install reinstall_over_ro_dest; do
  if [ "$ro_pass" = "reinstall_over_ro_dest" ]; then
    for ro_tgt in antigravity claude cursor codex workspace; do
      chmod -R a-w "${RO_OUT}/${ro_tgt}"
    done
  fi
  for ro_tgt in antigravity claude cursor codex workspace; do
    if [ "$ro_tgt" = "workspace" ]; then
      bash "${RO_SRC}/install.sh" --with-graphify --target workspace --workspace-path "${RO_OUT}/workspace" >/dev/null
    else
      bash "${RO_SRC}/install.sh" --with-graphify --target "${ro_tgt}" --config-root "${RO_OUT}/${ro_tgt}" >/dev/null
    fi
    assert_dir_utf8_no_bom_lf "${RO_OUT}/${ro_tgt}" "NEW-165-005(${ro_pass} ${ro_tgt})"
    while IFS= read -r -d '' wf; do
      [ -w "$wf" ] || { echo "ASSERT FAILED: NEW-165-005(${ro_pass} ${ro_tgt}): non-writable file ${wf}" >&2; exit 1; }
    done < <(find "${RO_OUT}/${ro_tgt}" -type f -print0)
  done
  [ -f "${RO_OUT}/antigravity/plugins/speckit-bridge/rules/AGENTS.md" ]
  assert_eq "$(find "${RO_OUT}/antigravity" -type f | wc -l | tr -d ' ')" "28" "install.sh antigravity full --with-graphify (${ro_pass}) installs 28 files"
  grep -q '"version": "1.7.2"' "${RO_OUT}/antigravity/plugins/speckit-bridge/plugin.json"
  grep -q '"version": "1.7.2"' "${RO_OUT}/antigravity/plugins/speckit-graph/plugin.json"
  [ -f "${RO_OUT}/claude/rules/speckit-bridge.md" ]
  assert_eq "$(find "${RO_OUT}/claude" -type f | wc -l | tr -d ' ')" "23" "install.sh claude full --with-graphify (${ro_pass}) installs 23 files"
  grep -q 'v1.7.2' "${RO_OUT}/claude/rules/speckit-bridge.md"
  [ -f "${RO_OUT}/claude/skills/speckit-graph/SKILL.md" ]
  [ -f "${RO_OUT}/cursor/rules/speckit-bridge.mdc" ]
  assert_eq "$(find "${RO_OUT}/cursor" -type f | wc -l | tr -d ' ')" "23" "install.sh cursor full --with-graphify (${ro_pass}) installs 23 files"
  grep -q 'v1.7.2' "${RO_OUT}/cursor/rules/speckit-bridge.mdc"
  [ -f "${RO_OUT}/cursor/skills/speckit-graph/SKILL.md" ]
  [ -f "${RO_OUT}/codex/AGENTS.md" ]
  assert_eq "$(find "${RO_OUT}/codex" -type f | wc -l | tr -d ' ')" "23" "install.sh codex full --with-graphify (${ro_pass}) installs 23 files"
  grep -q 'v1.7.2' "${RO_OUT}/codex/AGENTS.md"
  [ -f "${RO_OUT}/codex/skills/speckit-graph/SKILL.md" ]
  [ -f "${RO_OUT}/workspace/AGENTS.md" ]
  assert_eq "$(find "${RO_OUT}/workspace" -type f | wc -l | tr -d ' ')" "23" "install.sh workspace full --with-graphify (${ro_pass}) installs 23 files"
  grep -q 'v1.7.2' "${RO_OUT}/workspace/AGENTS.md"
  [ -f "${RO_OUT}/workspace/.agents/skills/speckit-graph/SKILL.md" ]
done
chmod -R u+w "${RO_SRC}" "${RO_OUT}"

echo "[Bash] Testing NEW-167-009 fresh 0555 --target workspace, hidden read-only .md normalization, and isolated no-node PATH execution..."
FRESH_0555_WS="${TMP_BASE}/fresh_0555_ws"
mkdir -p "${FRESH_0555_WS}"
chmod 0555 "${FRESH_0555_WS}"
"${REPO_ROOT}/install.sh" --addon-only --with-graphify --target workspace --workspace-path "${FRESH_0555_WS}" >/dev/null
[ -w "${FRESH_0555_WS}" ] || { echo "ASSERT FAILED: NEW-167-009(fresh 0555 workspace): workspace dir still non-writable" >&2; exit 1; }
[ -d "${FRESH_0555_WS}/.agents/skills" ]
[ -f "${FRESH_0555_WS}/.agents/skills/speckit-discuss/SKILL.md" ]
[ -f "${FRESH_0555_WS}/.agents/skills/speckit-qa/SKILL.md" ]
[ -f "${FRESH_0555_WS}/.agents/skills/speckit-graph/SKILL.md" ]
[ -f "${FRESH_0555_WS}/AGENTS.md" ]
grep -q 'v1.7.2' "${FRESH_0555_WS}/AGENTS.md"
assert_dir_utf8_no_bom_lf "${FRESH_0555_WS}" "NEW-167-009(fresh 0555 workspace)"
while IFS= read -r -d '' wf; do
  [ -w "$wf" ] || { echo "ASSERT FAILED: NEW-167-009(fresh 0555 workspace): non-writable file ${wf}" >&2; exit 1; }
done < <(find "${FRESH_0555_WS}" -type f -print0)

# Hidden read-only .md file normalization via install.sh
HID_SRC="${TMP_BASE}/new167_009_hidden_src"
HID_OUT="${TMP_BASE}/new167_009_hidden_out"
mkdir -p "${HID_SRC}/rules" "${HID_SRC}/assets" "${HID_SRC}/skills" "${HID_OUT}"
cp "${REPO_ROOT}/install.sh" "${HID_SRC}/install.sh"
chmod +x "${HID_SRC}/install.sh"
cp "${REPO_ROOT}/rules/AGENTS.md" "${HID_SRC}/rules/AGENTS.md"
cp "${REPO_ROOT}/assets/logo.svg" "${HID_SRC}/assets/logo.svg"
for hsk in speckit-discuss speckit-council speckit-team-implement speckit-autoloop speckit-qa; do
  cp -R "${REPO_ROOT}/skills/${hsk}" "${HID_SRC}/skills/${hsk}"
done
printf '\xef\xbb\xbf# Hidden Doc\r\nLine 2\r\n' > "${HID_SRC}/skills/speckit-discuss/.hidden-doc.md"
chmod 0444 "${HID_SRC}/skills/speckit-discuss/.hidden-doc.md"
"${HID_SRC}/install.sh" --addon-only --target workspace --workspace-path "${HID_OUT}" >/dev/null
chmod u+w "${HID_SRC}/skills/speckit-discuss/.hidden-doc.md"
HID_DEST="${HID_OUT}/.agents/skills/speckit-discuss/.hidden-doc.md"
[ -f "${HID_DEST}" ] || { echo "ASSERT FAILED: NEW-167-009(hidden): .hidden-doc.md not installed" >&2; exit 1; }
[ -w "${HID_DEST}" ] || { echo "ASSERT FAILED: NEW-167-009(hidden): .hidden-doc.md not writable" >&2; exit 1; }
"$PY_EXE" - "$(host_path "${HID_DEST}")" <<'PY'
import pathlib, sys
raw = pathlib.Path(sys.argv[1]).read_bytes()
assert not raw.startswith(b"\xef\xbb\xbf"), "NEW-167-009(hidden): BOM remained in .hidden-doc.md"
assert b"\r" not in raw, "NEW-167-009(hidden): CR remained in .hidden-doc.md"
assert raw.decode("utf-8") == "# Hidden Doc\nLine 2\n", f"NEW-167-009(hidden): unexpected content {raw!r}"
PY

# Isolated PATH-filtered no-node subshell testing Python helpers + install.sh with zero node on PATH
NO_NODE_PATH=""
IFS=':' read -ra _nn_parts <<< "$PATH"
for _pdir in "${_nn_parts[@]}"; do
  [ -n "$_pdir" ] || continue
  if [ -x "${_pdir}/node" ] || [ -x "${_pdir}/node.exe" ]; then
    if [ -x "${_pdir}/bash" ] || [ -x "${_pdir}/sh" ] || [ -x "${_pdir}/git" ] || [ -x "${_pdir}/python3" ] || [ -x "${_pdir}/python" ]; then
      _nn_tag="$("$PY_EXE" -c 'import hashlib,sys; print(hashlib.sha256(sys.argv[1].encode("utf-8")).hexdigest()[:8])' "$_pdir" | tr -d '\r')"
      _nn_mir="${TMP_BASE}/no_node_mirror_${_nn_tag}"
      mkdir -p "$_nn_mir"
      for _ent in "${_pdir}/"*; do
        _bn="$(basename "$_ent")"
        case "$_bn" in
          node|node.exe|node.cmd) continue ;;
        esac
        ln -sf "$_ent" "${_nn_mir}/${_bn}" 2>/dev/null || true
      done
      NO_NODE_PATH="${NO_NODE_PATH:+${NO_NODE_PATH}:}${_nn_mir}"
    fi
    continue
  fi
  NO_NODE_PATH="${NO_NODE_PATH:+${NO_NODE_PATH}:}${_pdir}"
done

NN_DIR="${TMP_BASE}/new167_009_no_node"
NN_PROJ="${NN_DIR}/proj"
mkdir -p "${NN_PROJ}/src" "${NN_PROJ}/specs/001" "${NN_PROJ}/graphify-out" "${NN_DIR}/codex" "${NN_DIR}/workspace"
printf 'def auth(): return True\n' > "${NN_PROJ}/src/app.py"
printf '## Phase 1\n- [ ] T001 [P] Update `src/app.py`\n- [ ] T002 [P] Document API\n' > "${NN_PROJ}/specs/001/tasks.md"
printf '{"nodes":[{"id":"n_app","label":"auth()","source_file":"src/app.py","source_location":"L1","file_type":"code"}],"links":[]}\n' > "${NN_PROJ}/graphify-out/graph.json"
(
  export PATH="${NO_NODE_PATH}"
  hash -r
  unset _SPECKIT_GRAPH_RUNTIME _SPECKIT_GRAPH_IS_WIN32
  if command -v node >/dev/null 2>&1; then
    echo "ASSERT FAILED: NEW-167-009(no-node): node still reachable on filtered PATH ($(command -v node))" >&2
    exit 1
  fi
  cd "${NN_PROJ}"
  nn_snap="$(wave_review_snapshot "" "specs/001/tasks.md" "src/app.py")"
  printf '%s\n' "$nn_snap" | grep -q '^GIT|NONE$'
  nn_ws="$(autoloop_workspace_status "specs/001/tasks.md" "$NN_PROJ" | tr -d '\r')"
  nn_dec="$(autoloop_graph_impact_decision "specs/001/tasks.md" "$NN_PROJ" "team" 1 "running" | tr -d '\r')"
  nn_mode="$(speckit_graph_resolve_mode "${NN_PROJ}/specs/001" | tr -d '\r')"
  assert_eq "$nn_mode" "impact" "NEW-167-009(no-node): speckit_graph_resolve_mode"
  nn_imp="$(speckit_graph_local_impact "${NN_PROJ}/graphify-out/graph.json" "${NN_PROJ}/specs/001/tasks.md" "" "" "$NN_PROJ" "${NN_PROJ}/specs/001/impact-report.md" | tr -d '\r')"
  nn_f="$("$PY_EXE" -c 'import json,sys; sys.stdout.write(json.dumps(json.loads(sys.argv[1])["recommended_findings"]))' "$nn_imp")"
  nn_app="$(speckit_graph_apply_tasks "${NN_PROJ}/specs/001/tasks.md" "$nn_f" | tr -d '\r')"
  "$PY_EXE" - "$nn_ws" "$nn_dec" "$nn_imp" "$nn_app" <<'PY'
import json, sys
ws, dec, imp, app = (json.loads(x) for x in sys.argv[1:])
assert ws["open_count"] == 2 and dec["action"] == "run_impact"
assert imp["target_files"] == ["src/app.py"] and imp["code_tasks_sha256"] == ws["code_tasks_sha256"]
assert app["outcome"] == "preview_ready" and app["net_new_count"] >= 1
PY
  "${REPO_ROOT}/install.sh" --addon-only --target codex --config-root "${NN_DIR}/codex" >/dev/null
  "${REPO_ROOT}/install.sh" --addon-only --target workspace --workspace-path "${NN_DIR}/workspace" >/dev/null
  grep -q 'v1.7.2' "${NN_DIR}/codex/AGENTS.md"
  grep -q 'v1.7.2' "${NN_DIR}/workspace/AGENTS.md"
)
assert_dir_utf8_no_bom_lf "${NN_DIR}/codex" "NEW-167-009(no-node codex)"
assert_dir_utf8_no_bom_lf "${NN_DIR}/workspace" "NEW-167-009(no-node workspace)"

echo "[Bash] Testing NEW-168-001 (Windows Hidden+ReadOnly AGENTS.md & normalize_utf8_lf across Python & Node-only) + FR-006 + NEW-168-003 REDOS-5K..."
N168_HID_DIR="${TMP_BASE}/new168_001_hid"
mkdir -p "${N168_HID_DIR}"
_n168_runtimes=("python")
if [ "$HAS_NODE" -eq 1 ]; then
  _n168_runtimes+=("node_only")
fi
NO_PY_BIN_168="${TMP_BASE}/no_py_bin_168"
mkdir -p "${NO_PY_BIN_168}"
printf '#!/usr/bin/env bash\nexit 127\n' > "${NO_PY_BIN_168}/python3"
printf '#!/usr/bin/env bash\nexit 127\n' > "${NO_PY_BIN_168}/python"
chmod +x "${NO_PY_BIN_168}/python3" "${NO_PY_BIN_168}/python"

for _n168_rt in "${_n168_runtimes[@]}"; do
  for _n168_tgt in codex workspace; do
    _n168_out="${N168_HID_DIR}/${_n168_rt}_${_n168_tgt}"
    mkdir -p "${_n168_out}"
    _n168_ag="${_n168_out}/AGENTS.md"
    "$PY_EXE" - "$(host_path "$_n168_ag")" <<'PY'
import ctypes, os, pathlib, sys
p = pathlib.Path(sys.argv[1])
seed = (
    "\ufeff# User Header 168\r\n\r\n"
    "<!-- SPECKIT-PLUS-BRIDGE:START -->\r\nOLD_1\r\n<!-- SPECKIT-PLUS-BRIDGE:END -->\r\n\r\n"
    "<!-- SPECKIT-PLUS-BRIDGE:START -->\r\nOLD_2\r\n<!-- SPECKIT-PLUS-BRIDGE:END -->\r\n\r\n"
    "# User Footer 168\r\n"
)
p.write_bytes(seed.encode("utf-8"))
if sys.platform == "win32":
    ok = ctypes.windll.kernel32.SetFileAttributesW(str(p), 0x1 | 0x2)  # ReadOnly | Hidden
    assert ok != 0, f"SetFileAttributesW failed for {p}"
else:
    os.chmod(p, 0o444)
PY
    for _n168_run in 1 2; do
      if [ "$_n168_run" -eq 2 ]; then
        "$PY_EXE" - "$(host_path "$_n168_ag")" <<'PY'
import ctypes, os, sys
p = sys.argv[1]
if sys.platform == "win32":
    cur = ctypes.windll.kernel32.GetFileAttributesW(p)
    assert cur != 0xFFFFFFFF and ctypes.windll.kernel32.SetFileAttributesW(p, cur | 0x1) != 0
else:
    os.chmod(p, 0o444)
PY
      fi
      (
        if [ "$_n168_rt" = "node_only" ]; then
          export PATH="${NO_PY_BIN_168}:${PATH}"
          hash -r
        else
          export PATH="${NO_NODE_PATH}"
          hash -r
        fi
        if [ "$_n168_tgt" = "workspace" ]; then
          "${REPO_ROOT}/install.sh" --addon-only --target workspace --workspace-path "${_n168_out}" >/dev/null
        else
          "${REPO_ROOT}/install.sh" --addon-only --target codex --config-root "${_n168_out}" >/dev/null
        fi
      )
    done
    assert_dir_utf8_no_bom_lf "${_n168_out}" "NEW-168-001(${_n168_rt} ${_n168_tgt})"
    "$PY_EXE" - "$(host_path "$_n168_ag")" "${_n168_rt}/${_n168_tgt}" <<'PY'
import ctypes, pathlib, sys
p, tag = pathlib.Path(sys.argv[1]), sys.argv[2]
raw = p.read_bytes()
assert not raw.startswith(b"\xef\xbb\xbf") and b"\r" not in raw, f"NEW-168-001({tag}): encoding failed"
txt = raw.decode("utf-8", errors="strict")
assert txt.count("<!-- SPECKIT-PLUS-BRIDGE:START -->") == 1, f"NEW-168-001({tag}): START count != 1"
assert txt.count("<!-- SPECKIT-PLUS-BRIDGE:END -->") == 1, f"NEW-168-001({tag}): END count != 1"
assert "# User Header 168" in txt and "# User Footer 168" in txt and "v1.7.2" in txt, f"NEW-168-001({tag}): user text or v1.7.2 missing"
assert "OLD_1" not in txt and "OLD_2" not in txt, f"NEW-168-001({tag}): stale blocks leaked"
if sys.platform == "win32":
    attrs = ctypes.windll.kernel32.GetFileAttributesW(str(p))
    assert attrs != 0xFFFFFFFF, f"NEW-168-001({tag}): GetFileAttributesW failed"
    assert (attrs & 0x2) != 0, f"NEW-168-001({tag}): Hidden attribute lost (attrs={hex(attrs)})"
    assert (attrs & 0x1) == 0, f"NEW-168-001({tag}): ReadOnly attribute not cleared (attrs={hex(attrs)})"
    ctypes.windll.kernel32.SetFileAttributesW(str(p), 0x80)
PY
  done

  # Pre-existing Hidden+ReadOnly managed text file normalized in-place by normalize_utf8_lf (antigravity bridge dir)
  _n168_agdir="${N168_HID_DIR}/${_n168_rt}_ag_norm"
  _n168_hnote="${_n168_agdir}/plugins/speckit-bridge/rules/hidden-note.md"
  mkdir -p "${_n168_agdir}/plugins/speckit-bridge/rules"
  "$PY_EXE" - "$(host_path "$_n168_hnote")" <<'PY'
import ctypes, os, pathlib, sys
p = pathlib.Path(sys.argv[1])
p.write_bytes(b"\xef\xbb\xbf# Hidden Managed Note\r\nLine 2\r\n")
if sys.platform == "win32":
    assert ctypes.windll.kernel32.SetFileAttributesW(str(p), 0x1 | 0x2) != 0
else:
    os.chmod(p, 0o444)
PY
  (
    if [ "$_n168_rt" = "node_only" ]; then
      export PATH="${NO_PY_BIN_168}:${PATH}"
      hash -r
    else
      export PATH="${NO_NODE_PATH}"
      hash -r
    fi
    "${REPO_ROOT}/install.sh" --addon-only --target antigravity --config-root "${_n168_agdir}" >/dev/null
  )
  assert_dir_utf8_no_bom_lf "${_n168_agdir}" "NEW-168-001(${_n168_rt} normalize_utf8_lf)"
  "$PY_EXE" - "$(host_path "$_n168_hnote")" "${_n168_rt}" <<'PY'
import ctypes, pathlib, sys
p, tag = pathlib.Path(sys.argv[1]), sys.argv[2]
raw = p.read_bytes()
assert raw == b"# Hidden Managed Note\nLine 2\n", f"NEW-168-001({tag} norm): unexpected {raw!r}"
if sys.platform == "win32":
    attrs = ctypes.windll.kernel32.GetFileAttributesW(str(p))
    assert (attrs & 0x2) != 0 and (attrs & 0x1) == 0, f"NEW-168-001({tag} norm): attrs={hex(attrs)}"
    ctypes.windll.kernel32.SetFileAttributesW(str(p), 0x80)
PY
done

# FR-006: Least-privilege parent directory above --workspace-path is NOT mutated & no --skip-rules/--force CLI flags added
LP168_PARENT="${N168_HID_DIR}/lp_parent_ro"
LP168_CHILD="${LP168_PARENT}/ws_child"
mkdir -p "${LP168_CHILD}"
"$PY_EXE" - "$(host_path "$LP168_PARENT")" <<'PY'
import ctypes, os, sys
p = sys.argv[1]
if sys.platform == "win32":
    assert ctypes.windll.kernel32.SetFileAttributesW(p, 0x1) != 0
else:
    os.chmod(p, 0o555)
PY
"${REPO_ROOT}/install.sh" --addon-only --target workspace --workspace-path "${LP168_CHILD}" >/dev/null
"$PY_EXE" - "$(host_path "$LP168_PARENT")" "$(host_path "${REPO_ROOT}/install.sh")" <<'PY'
import ctypes, os, pathlib, stat, sys
p, inst_sh = sys.argv[1], pathlib.Path(sys.argv[2]).read_text(encoding="utf-8")
assert "--skip-rules" not in inst_sh and "--force)" not in inst_sh, "FR-006: install.sh must not add --skip-rules or --force flags"
if sys.platform == "win32":
    attrs = ctypes.windll.kernel32.GetFileAttributesW(p)
    assert (attrs & 0x1) != 0, f"FR-006: parent directory ReadOnly attribute mutated ({hex(attrs)})"
    ctypes.windll.kernel32.SetFileAttributesW(p, 0x80)
else:
    mode = stat.S_IMODE(os.stat(p).st_mode)
    assert (mode & 0o200) == 0, f"FR-006: parent directory mode mutated ({oct(mode)})"
    os.chmod(p, 0o755)
PY

# NEW-168-003 REDOS-5K linear-time (< 50 ms) verification on extracted Python & Node strip_negated_tests/stripNegatedTests + Section C.1 7-bit ASCII check
"$PY_EXE" - "$GRAPH_PROTO_MD_PY" <<'PY'
import pathlib, re, time, sys
gp = pathlib.Path(sys.argv[1]).read_text(encoding="utf-8")
c1_m = re.search(r"### C\.1[^\n]*\n+```powershell\n(.*?)\n```", gp, re.S)
assert c1_m is not None, "NEW-168-003: Section C.1 PowerShell block missing"
assert all(ord(ch) <= 127 for ch in c1_m.group(1)), "NEW-168-003: Section C.1 PowerShell block contains non-ASCII characters"
py_m = re.search(r"def strip_negated_tests\(norm_text\):.*?\n    return s\n", gp, re.S)
assert py_m is not None, "NEW-168-003: Python strip_negated_tests missing"
ns = {"re": re}
exec(py_m.group(0), ns)
fn = ns["strip_negated_tests"]
for name, payload in (
    ("spaces5k", "tests for " + (" " * 5000) + "x"),
    ("parens600", "tests for " + ("(legacy) " * 600) + "x"),
    ("dots1k", ("a.b.c." * 1000) + " is not needed"),
    ("slashes1k", ("a/b/c/" * 1000) + " is not needed"),
):
    t0 = time.perf_counter()
    out = fn(payload)
    ms = (time.perf_counter() - t0) * 1000.0
    assert out == payload, f"NEW-168-003(Py REDOS-5K {name}): output mutated"
    assert ms < 50.0, f"NEW-168-003(Py REDOS-5K {name}): {ms:.2f} ms >= 50 ms"
PY
if [ "$HAS_NODE" -eq 1 ]; then
  REDOS_JS_TMP="${TMP_BASE}/redos_node_168.js"
  "$PY_EXE" - "$GRAPH_PROTO_MD_PY" "$(host_path "$REDOS_JS_TMP")" <<'PY'
import pathlib, re, sys
gp = pathlib.Path(sys.argv[1]).read_text(encoding="utf-8")
js_m = re.search(r"function stripNegatedTests\(normText\)\s*\{.*?\n  return s;\n\}", gp, re.S)
assert js_m is not None, "NEW-168-003: Node stripNegatedTests missing"
harness = js_m.group(0) + """
const payloads = [
  ["spaces5k", "tests for " + " ".repeat(5000) + "x"],
  ["parens600", "tests for " + "(legacy) ".repeat(600) + "x"],
  ["dots1k", "a.b.c.".repeat(1000) + " is not needed"],
  ["slashes1k", "a/b/c/".repeat(1000) + " is not needed"],
];
for (const [name, p] of payloads) {
  const t0 = performance.now();
  const out = stripNegatedTests(p);
  const ms = performance.now() - t0;
  if (out !== p) throw new Error("NEW-168-003(Node REDOS-5K " + name + "): output mutated");
  if (ms >= 50) throw new Error("NEW-168-003(Node REDOS-5K " + name + "): " + ms.toFixed(2) + " ms >= 50 ms");
}
"""
pathlib.Path(sys.argv[2]).write_text(harness, encoding="utf-8", newline="\n")
PY
  node "$(host_path "$REDOS_JS_TMP")"
fi

echo "[Bash] Testing NEW-169-INFO-01 (3+ Stacked-BOM stripping & Hidden+ReadOnly parity across Python, Node-only, and pure-POSIX) + preserved NEW-169-INFO-02..03 boundaries..."
N169_DIR="${TMP_BASE}/v1610_new169_info01_3bom"
mkdir -p "${N169_DIR}"

# 1) 3BOM-AGENTS-PY & 3BOM-AGENTS-NODE (single-pass 3 stacked leading BOMs + CRLF/CR + duplicate blocks + Hidden|ReadOnly across codex & workspace)
for _n169_rt in "${_n168_runtimes[@]}"; do
  for _n169_tgt in codex workspace; do
    _n169_out="${N169_DIR}/agents_${_n169_rt}_${_n169_tgt}"
    mkdir -p "${_n169_out}"
    _n169_ag="${_n169_out}/AGENTS.md"
    "$PY_EXE" - "$(host_path "$_n169_ag")" <<'PY'
import ctypes, os, pathlib, sys
p = pathlib.Path(sys.argv[1])
seed = (
    b"\xef\xbb\xbf" * 3
    + b"# Header\r\n\r\n"
    + b"<!-- SPECKIT-PLUS-BRIDGE:START -->\r\nOLD1\r\n<!-- SPECKIT-PLUS-BRIDGE:END -->\r\n\r\n"
    + b"<!-- SPECKIT-PLUS-BRIDGE:START -->\r\nOLD2\r\n<!-- SPECKIT-PLUS-BRIDGE:END -->\r\n\r\n"
    + b"# Footer\r"
)
p.write_bytes(seed)
if sys.platform == "win32":
    assert ctypes.windll.kernel32.SetFileAttributesW(str(p), 0x1 | 0x2) != 0, f"SetFileAttributesW failed for {p}"
else:
    os.chmod(p, 0o444)
PY
    (
      if [ "$_n169_rt" = "node_only" ]; then
        export PATH="${NO_PY_BIN_168}:${PATH}"
        hash -r
      else
        export PATH="${NO_NODE_PATH}"
        hash -r
      fi
      if [ "$_n169_tgt" = "workspace" ]; then
        "${REPO_ROOT}/install.sh" --addon-only --target workspace --workspace-path "${_n169_out}" >/dev/null
      else
        "${REPO_ROOT}/install.sh" --addon-only --target codex --config-root "${_n169_out}" >/dev/null
      fi
    )
    assert_dir_utf8_no_bom_lf "${_n169_out}" "NEW-169-INFO-01(3BOM-AGENTS ${_n169_rt} ${_n169_tgt})"
    "$PY_EXE" - "$(host_path "$_n169_ag")" "${_n169_rt}/${_n169_tgt}" <<'PY'
import ctypes, pathlib, sys
p, tag = pathlib.Path(sys.argv[1]), sys.argv[2]
raw = p.read_bytes()
assert b"\xef\xbb\xbf" not in raw, f"NEW-169-INFO-01({tag}): residual BOM bytes remained after single pass"
assert b"\r" not in raw, f"NEW-169-INFO-01({tag}): CR bytes remained"
txt = raw.decode("utf-8", errors="strict")
assert txt.count("<!-- SPECKIT-PLUS-BRIDGE:START -->") == 1, f"NEW-169-INFO-01({tag}): START count != 1"
assert txt.count("<!-- SPECKIT-PLUS-BRIDGE:END -->") == 1, f"NEW-169-INFO-01({tag}): END count != 1"
assert "# Header" in txt and "# Footer" in txt and "v1.7.2" in txt, f"NEW-169-INFO-01({tag}): header/footer or v1.7.2 missing"
assert "OLD1" not in txt and "OLD2" not in txt, f"NEW-169-INFO-01({tag}): stale blocks leaked"
if sys.platform == "win32":
    attrs = ctypes.windll.kernel32.GetFileAttributesW(str(p))
    assert attrs != 0xFFFFFFFF, f"NEW-169-INFO-01({tag}): GetFileAttributesW failed"
    assert (attrs & 0x2) != 0, f"NEW-169-INFO-01({tag}): Hidden attribute lost (attrs={hex(attrs)})"
    assert (attrs & 0x1) == 0, f"NEW-169-INFO-01({tag}): ReadOnly attribute not cleared (attrs={hex(attrs)})"
    ctypes.windll.kernel32.SetFileAttributesW(str(p), 0x80)
PY
  done
done
if [ "$HAS_NODE" -eq 1 ]; then
  for _n169_tgt in codex workspace; do
    cmp -s "${N169_DIR}/agents_python_${_n169_tgt}/AGENTS.md" "${N169_DIR}/agents_node_only_${_n169_tgt}/AGENTS.md" || {
      echo "ASSERT FAILED: NEW-169-INFO-01(3BOM-AGENTS ${_n169_tgt}): Python and Node-only outputs differ" >&2
      exit 1
    }
  done
fi

# 2) Build genuinely pure-POSIX PATH (neither python3, python, nor node reachable via command -v)
PURE_POSIX_PATH_1610=""
for _px_dir in /usr/bin /bin; do
  [ -d "$_px_dir" ] || continue
  if [ -x "${_px_dir}/python3" ] || [ -x "${_px_dir}/python" ] || [ -x "${_px_dir}/node" ] || [ -x "${_px_dir}/python3.exe" ] || [ -x "${_px_dir}/python.exe" ] || [ -x "${_px_dir}/node.exe" ]; then
    _px_tag="$("$PY_EXE" -c 'import hashlib,sys; print(hashlib.sha256(sys.argv[1].encode("utf-8")).hexdigest()[:8])' "$_px_dir" | tr -d '\r')"
    _px_mir="${TMP_BASE}/pure_posix_mirror_${_px_tag}"
    mkdir -p "$_px_mir"
    for _ent in "${_px_dir}/"*; do
      _bn="$(basename "$_ent")"
      case "$_bn" in
        python|python3|python.exe|python3.exe|node|node.exe|node.cmd) continue ;;
      esac
      ln -sf "$_ent" "${_px_mir}/${_bn}" 2>/dev/null || true
    done
    PURE_POSIX_PATH_1610="${PURE_POSIX_PATH_1610:+${PURE_POSIX_PATH_1610}:}${_px_mir}"
  else
    PURE_POSIX_PATH_1610="${PURE_POSIX_PATH_1610:+${PURE_POSIX_PATH_1610}:}${_px_dir}"
  fi
done

# 3) Managed text 3-BOM fixtures across Python, Node-only, and pure-POSIX (_norm_one_posix):
#    3BOM-POSIX-NL (+ Hidden|ReadOnly), 3BOM-POSIX-NONL, 3BOM-POSIX-ONLY-NONL, 3BOM-POSIX-ONLY-CRLF, and isolated 3BOM-INTERIOR-FEFF
_n169_norm_modes=("python")
if [ "$HAS_NODE" -eq 1 ]; then
  _n169_norm_modes+=("node_only")
fi
_n169_norm_modes+=("pure_posix")

for _n169_mode in "${_n169_norm_modes[@]}"; do
  _n169_clean="${N169_DIR}/norm_${_n169_mode}_clean"
  _n169_int="${N169_DIR}/norm_${_n169_mode}_interior"
  mkdir -p "${_n169_clean}/plugins/speckit-bridge/rules" "${_n169_int}/plugins/speckit-bridge/rules"
  "$PY_EXE" - "$(host_path "${_n169_clean}/plugins/speckit-bridge/rules")" "$(host_path "${_n169_int}/plugins/speckit-bridge/rules")" <<'PY'
import ctypes, os, pathlib, sys
clean_dir, int_dir = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])
bom3 = b"\xef\xbb\xbf" * 3
p_nl = clean_dir / "posix_3bom_nl.md"
p_nl.write_bytes(bom3 + b"# Posix Note\r\nLine 2\rLine 3\r\n")
if sys.platform == "win32":
    assert ctypes.windll.kernel32.SetFileAttributesW(str(p_nl), 0x1 | 0x2) != 0
else:
    os.chmod(p_nl, 0o444)
(clean_dir / "posix_3bom_nonl.md").write_bytes(bom3 + b"# No Trailing NL\r\nLine 2")
(clean_dir / "posix_bom_only_nonl.md").write_bytes(bom3)
(clean_dir / "posix_bom_only_crlf.md").write_bytes(bom3 + b"\r\n")
(int_dir / "interior_feff.md").write_bytes(bom3 + b"# Header \xef\xbb\xbf Mid\r\nLine 2\r\n")
PY
  (
    if [ "$_n169_mode" = "node_only" ]; then
      export PATH="${NO_PY_BIN_168}:${PATH}"
      hash -r
    elif [ "$_n169_mode" = "python" ]; then
      export PATH="${NO_NODE_PATH}"
      hash -r
    else
      export PATH="${PURE_POSIX_PATH_1610}"
      hash -r
      if command -v python3 >/dev/null 2>&1 || command -v python >/dev/null 2>&1 || command -v node >/dev/null 2>&1; then
        echo "ASSERT FAILED: NEW-169-INFO-01(pure_posix): PATH unexpectedly exposed python or node" >&2
        exit 1
      fi
    fi
    "${REPO_ROOT}/install.sh" --addon-only --target antigravity --config-root "${_n169_clean}" >/dev/null
    "${REPO_ROOT}/install.sh" --addon-only --target antigravity --config-root "${_n169_int}" >/dev/null
  )
  assert_dir_utf8_no_bom_lf "${_n169_clean}" "NEW-169-INFO-01(${_n169_mode} clean)"
  "$PY_EXE" - "$(host_path "${_n169_clean}")" "$(host_path "${_n169_int}")" "${_n169_mode}" <<'PY'
import ctypes, pathlib, sys
clean_root, int_root, mode = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2]), sys.argv[3]
c_rules = clean_root / "plugins/speckit-bridge/rules"
i_rules = int_root / "plugins/speckit-bridge/rules"

p_nl = c_rules / "posix_3bom_nl.md"
assert p_nl.read_bytes() == b"# Posix Note\nLine 2\nLine 3\n", f"NEW-169-INFO-01({mode} 3BOM-POSIX-NL): {p_nl.read_bytes()!r}"
if sys.platform == "win32":
    attrs = ctypes.windll.kernel32.GetFileAttributesW(str(p_nl))
    assert attrs != 0xFFFFFFFF and (attrs & 0x2) != 0 and (attrs & 0x1) == 0, f"NEW-169-INFO-01({mode} 3BOM-POSIX-NL): attrs={hex(attrs)}"
    ctypes.windll.kernel32.SetFileAttributesW(str(p_nl), 0x80)

assert (c_rules / "posix_3bom_nonl.md").read_bytes() == b"# No Trailing NL\nLine 2", f"NEW-169-INFO-01({mode} 3BOM-POSIX-NONL) mismatch"
assert (c_rules / "posix_bom_only_nonl.md").read_bytes() == b"", f"NEW-169-INFO-01({mode} 3BOM-POSIX-ONLY-NONL) != 0 bytes"
assert (c_rules / "posix_bom_only_crlf.md").read_bytes() == b"\n", f"NEW-169-INFO-01({mode} 3BOM-POSIX-ONLY-CRLF) != 0x0A"

# Isolated direct raw-byte check for 3BOM-INTERIOR-FEFF
int_raw = (i_rules / "interior_feff.md").read_bytes()
assert int_raw == b"# Header \xef\xbb\xbf Mid\nLine 2\n", f"NEW-169-INFO-01({mode} 3BOM-INTERIOR-FEFF): {int_raw!r}"
assert not int_raw.startswith(b"\xef\xbb\xbf") and b"\r" not in int_raw, f"NEW-169-INFO-01({mode} 3BOM-INTERIOR-FEFF): leading BOM or CR remained"

# Zero leftover .tmp.* artifacts
tmp_leftovers = list(clean_root.rglob("*.tmp.*")) + list(int_root.rglob("*.tmp.*"))
assert not tmp_leftovers, f"NEW-169-INFO-01({mode}): leftover temp files {tmp_leftovers}"
PY
done

# FR-004: Explicit preservation checks for accepted v1.6.9 design boundaries (NEW-169-INFO-02 & NEW-169-INFO-03)
"$PY_EXE" - "$GRAPH_PROTO_MD_PY" "$(host_path "${REPO_ROOT}/install.ps1")" <<'PY'
import pathlib, sys
gp = pathlib.Path(sys.argv[1]).read_text(encoding="utf-8")
ips1 = pathlib.Path(sys.argv[2]).read_text(encoding="utf-8")
assert r"[^()\r\n]{1,80}" in gp, "NEW-169-INFO-02(Bash): graph-protocol.md lost 1-level parenthetical negation boundary"
assert "New-Object System.Text.UTF8Encoding($false)" in ips1, "NEW-169-INFO-03(Bash): install.ps1 lost resilient UTF8Encoding($false) decoding"
PY

echo "[Bash] Testing NEW-167-002..005 Rule 1 On /speckit-constitution behavioral contract (C-01..C-08) & 6-target installed bridge body parity..."
B6_DIR="${TMP_BASE}/bridge_6target_parity_167"
mkdir -p "${B6_DIR}/workspace"
for b6_tgt in antigravity agy claude cursor codex; do
  "${REPO_ROOT}/install.sh" --addon-only --target "${b6_tgt}" --config-root "${B6_DIR}/${b6_tgt}" >/dev/null
done
"${REPO_ROOT}/install.sh" --addon-only --target workspace --workspace-path "${B6_DIR}/workspace" >/dev/null
"$PY_EXE" - "$(host_path "${REPO_ROOT}/rules/AGENTS.md")" "$(host_path "${B6_DIR}")" "$(host_path "${TMP_BASE}")" <<'PY'
import hashlib, json, pathlib, re, sys

canon_path = pathlib.Path(sys.argv[1])
b6_root = pathlib.Path(sys.argv[2])
tmp_base = pathlib.Path(sys.argv[3])

# 1. Contract 1 § 2: 6-Target Installed Bridge Body Parity (antigravity, agy, claude, cursor, codex, workspace)
canon_raw = canon_path.read_bytes()
assert not canon_raw.startswith(b"\xef\xbb\xbf") and b"\r" not in canon_raw, "Contract 1 § 2: canonical rules/AGENTS.md must be UTF-8 no-BOM LF"
canonical = canon_raw.decode("utf-8").strip()
canonical_sha = hashlib.sha256(canonical.encode("utf-8")).hexdigest()

expected_cursor_fm = "---\ndescription: SpecKit Plus Workflow Bridge Rules\nalwaysApply: true\n---"
start_mk = "<!-- SPECKIT-PLUS-BRIDGE:START -->"
end_mk = "<!-- SPECKIT-PLUS-BRIDGE:END -->"

target_files = {
    "antigravity": b6_root / "antigravity/plugins/speckit-bridge/rules/AGENTS.md",
    "agy":         b6_root / "agy/plugins/speckit-bridge/rules/AGENTS.md",
    "claude":      b6_root / "claude/rules/speckit-bridge.md",
    "cursor":      b6_root / "cursor/rules/speckit-bridge.mdc",
    "codex":       b6_root / "codex/AGENTS.md",
    "workspace":   b6_root / "workspace/AGENTS.md",
}
for tgt, fp in target_files.items():
    raw = fp.read_bytes()
    assert not raw.startswith(b"\xef\xbb\xbf"), f"Contract 1 § 2({tgt}): BOM in {fp}"
    assert b"\r" not in raw, f"Contract 1 § 2({tgt}): CR in {fp}"
    txt = raw.decode("utf-8")
    if tgt == "cursor":
        m = re.match(r"^(---\n.*?\n---)\n(.*)$", txt, re.S)
        assert m is not None, f"Contract 1 § 2(cursor): missing YAML frontmatter"
        assert m.group(1) == expected_cursor_fm, f"Contract 1 § 2(cursor): frontmatter mismatch: {m.group(1)!r}"
        body = m.group(2).strip()
    elif tgt in ("codex", "workspace"):
        assert txt.count(start_mk) == 1 and txt.count(end_mk) == 1, f"Contract 1 § 2({tgt}): expected 1 START/END block"
        m = re.search(re.escape(start_mk) + r"\n(.*?)\n" + re.escape(end_mk), txt, re.S)
        assert m is not None, f"Contract 1 § 2({tgt}): failed extracting inner bridge block"
        body = m.group(1).strip()
    else:
        body = txt.strip()
    body_sha = hashlib.sha256(body.encode("utf-8")).hexdigest()
    assert body_sha == canonical_sha and body == canonical, f"Contract 1 § 2({tgt}): installed bridge body mismatch ({body_sha} != {canonical_sha})"

# 2. Structural assertions on rules/AGENTS.md Rule 1 On /speckit-constitution (NEW-167-002..005)
c_sec_m = re.search(r"- \*\*On `/speckit-constitution`\*\*:(.*?)(?=- \*\*On `/speckit-specify`\*\*:)", canonical, re.S)
assert c_sec_m is not None, "NEW-167-002: On /speckit-constitution section missing in rules/AGENTS.md"
c_sec = c_sec_m.group(1)
p1 = c_sec.find("1. **Resolve `CANDIDATE_BRIEF`**:")
p2 = c_sec.find("2. **Uniform `Constitution Action` Evaluation & Non-Injection Guard**")
p3 = c_sec.find("3. **Governance-Only Extraction, Non-Binding Invariant & Context-Aware `Post-Constitution Handoff`**:")
assert 0 <= p1 < p2 < p3, f"NEW-167-002: Steps 1/2/3 must appear in strict order ({p1}, {p2}, {p3})"
assert "applies uniformly to ANY `CANDIDATE_BRIEF` resolved via Step 1a or Step 1b" in c_sec, "NEW-167-002: missing uniform 1a/1b guard scope"
assert "regardless of whether `CANDIDATE_BRIEF` came from Step 1a or Step 1b" in c_sec, "NEW-167-002: missing uniform None non-injection guard"
assert "Legacy brief fallback" in c_sec and "- **Constitution Alignment**:" in c_sec, "NEW-167-004: missing legacy Constitution Alignment fallback"
assert "Never bind `CANDIDATE_BRIEF` to a `feature_directory`, never copy it to `<FEATURE_DIR>/discussion.md`, and never modify `.specify/feature.json` during `/speckit-constitution`" in c_sec, "NEW-167-003: missing verbatim non-binding invariant"
assert "`/speckit-specify`" in c_sec[p3:] and "`/speckit-plan`" in c_sec[p3:] and "`<FEATURE_DIR>/spec.md`" in c_sec[p3:], "NEW-167-005: missing unbound /speckit-specify and bound /speckit-plan handoffs"

# 3. Contract 1 § 1: Executable reference contract evaluator over real filesystem fixtures (C-01..C-08)
sim = tmp_base / "rule1_constitution_contract_167"
(sim / ".specify/discussions").mkdir(parents=True, exist_ok=True)
(sim / ".specify/memory").mkdir(parents=True, exist_ok=True)
(sim / "specs/002-auth").mkdir(parents=True, exist_ok=True)

const_path = sim / ".specify/memory/constitution.md"
feat_json_path = sim / ".specify/feature.json"
idx_path = sim / ".specify/discussions/index.json"
latest_path = sim / ".specify/discussions/latest.md"
bound_disc_path = sim / "specs/002-auth/discussion.md"
bound_spec_path = sim / "specs/002-auth/spec.md"

const_init = "# Project Constitution (v1.0.0)\n\n## Principle I: Baseline\nAll code MUST be tested.\n"
const_path.write_text(const_init, encoding="utf-8", newline="\n")
feat_json_path.write_text(json.dumps({"feature_directory": "specs/002-auth"}, indent=2) + "\n", encoding="utf-8", newline="\n")
bound_spec_path.write_text("# Feature Spec: Auth\n", encoding="utf-8", newline="\n")

b_none = ".specify/discussions/20261226-010000-feat-none.md"
(sim / b_none).write_text(
    "# Discussion Brief: Checkout Flow\n- **Related Feature**: None (Unbound)\n\n"
    "## 1. Problem Statement & Core Goal\nBuild checkout cart.\n\n"
    "## 2. Codebase & Constitution Context\n"
    "- **Constitution Status & Alignment**: Compliant with v1.0.0\n"
    "- **Constitution Action**: None\n"
    "- **Proposed Constitution Principles / Amendments**: None\n\n"
    "## 3. Agreed Decisions & Trade-offs\n- Use decimal currency.\n\n"
    "## 4. Scope Boundaries\n### In Scope\n- Cart API (FEATURE_ONLY_SCOPE_SECRET).\n\n"
    "## 7. Ready-to-Use Next Prompts\n- `/speckit-specify Read .specify/discussions/20261226-010000-feat-none.md`\n",
    encoding="utf-8", newline="\n",
)

b_legacy = ".specify/discussions/20261220-010000-legacy-brief.md"
(sim / b_legacy).write_text(
    "# Discussion Brief: Legacy Search\n- **Related Feature**: None\n\n"
    "## 1. Problem Statement & Core Goal\nAdd keyword search.\n\n"
    "## 2. Codebase & Constitution Context\n"
    "- **Constitution Alignment**: Compliant with v1.0\n\n"
    "## 3. Agreed Decisions & Trade-offs\n- Paginate results.\n\n"
    "## 4. Scope Boundaries\n### In Scope\n- Search endpoint.\n",
    encoding="utf-8", newline="\n",
)

b_amend_feat = ".specify/discussions/20261226-020000-amend-feat.md"
(sim / b_amend_feat).write_text(
    "# Discussion Brief: Strict UTF-8 & Billing\n- **Related Feature**: None (Unbound)\n\n"
    "## 1. Problem Statement & Core Goal\nAdd billing invoices.\n\n"
    "## 2. Codebase & Constitution Context\n"
    "- **Constitution Status & Alignment**: Needs amendment\n"
    "- **Constitution Action**: Amend\n"
    "- **Proposed Constitution Principles / Amendments**: Principle II: All source files MUST be UTF-8 No-BOM LF.\n\n"
    "## 3. Agreed Decisions & Trade-offs\n- Enforce LF globally (governance).\n\n"
    "## 4. Scope Boundaries\n### In Scope\n- Billing invoice generator.\n\n"
    "## 7. Ready-to-Use Next Prompts\n"
    "- `/speckit-constitution Read .specify/discussions/20261226-020000-amend-feat.md`\n"
    "- `/speckit-specify Read .specify/discussions/20261226-020000-amend-feat.md`\n",
    encoding="utf-8", newline="\n",
)

b_gov_only = ".specify/discussions/20261226-030000-gov-only.md"
(sim / b_gov_only).write_text(
    "# Discussion Brief: Repo Governance\n- **Related Feature**: None (Unbound)\n\n"
    "## 1. Problem Statement & Core Goal\nNone (governance-only session).\n\n"
    "## 2. Codebase & Constitution Context\n"
    "- **Constitution Status & Alignment**: Absent\n"
    "- **Constitution Action**: Create\n"
    "- **Proposed Constitution Principles / Amendments**: Principle I: Strict mode mandatory.\n\n"
    "## 3. Agreed Decisions & Trade-offs\n- Adopt project-wide strict mode.\n\n"
    "## 4. Scope Boundaries\n### In Scope\n- None.\n",
    encoding="utf-8", newline="\n",
)

b_bound_arch = ".specify/discussions/20261226-040000-auth-bound.md"
bound_body = (
    "# Discussion Brief: Auth Hardening\n- **Related Feature**: specs/002-auth\n\n"
    "## 1. Problem Statement & Core Goal\nHarden OAuth tokens.\n\n"
    "## 2. Codebase & Constitution Context\n"
    "- **Constitution Status & Alignment**: Needs security amendment\n"
    "- **Constitution Action**: Amend\n"
    "- **Proposed Constitution Principles / Amendments**: Principle III: Tokens MUST expire <= 15m.\n\n"
    "## 3. Agreed Decisions & Trade-offs\n- Short-lived JWTs.\n\n"
    "## 4. Scope Boundaries\n### In Scope\n- Token issuer.\n"
)
(sim / b_bound_arch).write_text(bound_body, encoding="utf-8", newline="\n")
bound_disc_path.write_text(bound_body, encoding="utf-8", newline="\n")

def norm_rel(p: str) -> str:
    p = p.replace("\\", "/").strip()
    while p.startswith("./"):
        p = p[2:]
    return p.rstrip("/")

def sha256_file(p: pathlib.Path) -> str:
    return hashlib.sha256(p.read_bytes()).hexdigest()

def extract_explicit_path(args: str):
    m = re.search(r"(?:\.specify/discussions/[^\s`'\"()]+?\.md|[A-Za-z0-9_./\\-]+/discussion\.md)", args)
    return norm_rel(m.group(0)) if m else None

def classify_action(brief_txt: str) -> str:
    m = re.search(r"-\s*\*\*Constitution Action\*\*:\s*(Create|Amend|None)\b", brief_txt, re.I)
    if m:
        return m.group(1).capitalize()
    # Legacy pre-v1.6.7 fallback via - **Constitution Alignment**: and Section 3
    am = re.search(r"-\s*\*\*Constitution Alignment\*\*:\s*(.+)", brief_txt, re.I)
    if am:
        val = am.group(1)
        if re.search(r"\b(propose|create|new constitution)\b", val, re.I):
            return "Create"
        if re.search(r"\b(amend|amendment|update principle)\b", val, re.I):
            return "Amend"
    sec3 = re.search(r"##\s*3\..*?(?=^##\s*4\.|\Z)", brief_txt, re.S | re.M)
    if sec3 and re.search(r"\b(propose|amend|new)\b.*\b(constitution|principle)\b", sec3.group(0), re.I):
        return "Amend"
    return "None"

def has_feature_scope(brief_txt: str) -> bool:
    s1 = re.search(r"##\s*1\..*?\n(.*?)(?=^##\s*2\.|\Z)", brief_txt, re.S | re.M)
    s4 = re.search(r"###\s*In Scope\s*\n(.*?)(?=^##|\Z)", brief_txt, re.S | re.M)
    s1_txt = s1.group(1).strip() if s1 else ""
    s4_txt = s4.group(1).strip() if s4 else ""
    if not s1_txt or re.match(r"^None\b", s1_txt, re.I):
        return False
    if not s4_txt or re.match(r"^-?\s*None\.?$", s4_txt, re.I):
        return False
    return True

def resolve_owner(repo: pathlib.Path, brief_rel: str, idx_data: dict, brief_txt: str):
    if brief_rel.endswith("/discussion.md"):
        return norm_rel(brief_rel[: -len("/discussion.md")])
    for ent in idx_data.get("entries", []):
        if norm_rel(ent.get("file", "")) == brief_rel and ent.get("feature_directory"):
            return norm_rel(ent["feature_directory"])
    rm = re.search(r"-\s*\*\*Related Feature\*\*:\s*([^\r\n]+)", brief_txt)
    if rm:
        val = rm.group(1).strip()
        if val and not re.match(r"^None\b", val, re.I) and "Unbound" not in val:
            return norm_rel(val)
    return None

def eval_constitution_rule1(repo: pathlib.Path, args: str) -> dict:
    idx_file = repo / ".specify/discussions/index.json"
    idx_data = json.loads(idx_file.read_text(encoding="utf-8")) if idx_file.is_file() else {"latest": None, "entries": []}
    explicit = extract_explicit_path(args)
    inline_text = args.strip()
    if explicit:
        # Strip explicit prompt boilerplate to detect separate inline governance principles
        rem = re.sub(r"\bRead\s+" + re.escape(explicit), "", args).strip(" .,:;")
        inline_text = "" if rem in ("", explicit) else rem
        if not (repo / explicit).is_file():
            return {
                "candidate_brief": None,
                "resolution_source": "explicit_arg",
                "constitution_action": "None",
                "owning_feature_dir": None,
                "post_constitution_handoff": "none",
                "error_missing_path": True,
                "inject_brief_governance": False,
                "inject_inline_governance": False,
                "constitution_mutated": False,
            }
        cand = explicit
        res_src = "explicit_arg"
        btxt = (repo / cand).read_text(encoding="utf-8")
        owner = resolve_owner(repo, cand, idx_data, btxt)
    else:
        cand, res_src, owner = None, "none", None
        for ent in reversed(idx_data.get("entries", [])):
            if ent.get("feature_directory") is None and (repo / norm_rel(ent["file"])).is_file():
                cand = norm_rel(ent["file"])
                res_src = "unbound_index"
                break
        if cand is None and (repo / ".specify/discussions/latest.md").is_file():
            ltxt = (repo / ".specify/discussions/latest.md").read_text(encoding="utf-8")
            if resolve_owner(repo, ".specify/discussions/latest.md", idx_data, ltxt) is None:
                cand = ".specify/discussions/latest.md"
                res_src = "unbound_latest"
        btxt = (repo / cand).read_text(encoding="utf-8") if cand else ""

    action = classify_action(btxt) if cand else "None"
    inject_brief = False
    inject_inline = bool(inline_text)
    one_line_notice = ""
    if cand and action == "None":
        inject_brief = False
        if res_src == "explicit_arg" or not inline_text:
            one_line_notice = f"Note: {cand} has Constitution Action: None; skipping brief feature requirements."
    elif cand and action in ("Create", "Amend"):
        if res_src == "explicit_arg" or not inline_text:
            inject_brief = True
        else:
            inject_brief = True  # matching governance topic

    mutated = False
    handoff = "none"
    if inject_brief or inject_inline:
        cfile = repo / ".specify/memory/constitution.md"
        added_line = f"\n<!-- updated:{res_src}:{action} -->\n"
        if inject_inline:
            added_line += f"- {inline_text}\n"
        cfile.write_text(cfile.read_text(encoding="utf-8") + added_line, encoding="utf-8", newline="\n")
        mutated = True
        if inject_brief:
            if owner is None and has_feature_scope(btxt):
                handoff = "/speckit-specify"
            elif owner is not None and (repo / owner / "spec.md").is_file():
                handoff = "/speckit-plan"
            else:
                handoff = "none"

    return {
        "candidate_brief": cand,
        "resolution_source": res_src,
        "constitution_action": action,
        "owning_feature_dir": owner,
        "post_constitution_handoff": handoff,
        "error_missing_path": False,
        "inject_brief_governance": inject_brief,
        "inject_inline_governance": inject_inline,
        "constitution_mutated": mutated,
        "one_line_notice": one_line_notice,
    }

def set_index(entries, latest_rel):
    idx_path.write_text(json.dumps({"latest": latest_rel, "entries": entries}, indent=2) + "\n", encoding="utf-8", newline="\n")
    latest_path.write_text((sim / latest_rel).read_text(encoding="utf-8"), encoding="utf-8", newline="\n")

def assert_invariants_preserved(idx_sha0, feat_sha0, bdisc_sha0, cid):
    assert sha256_file(idx_path) == idx_sha0, f"{cid}: index.json MUST NOT be mutated during /speckit-constitution"
    assert sha256_file(feat_json_path) == feat_sha0, f"{cid}: feature.json MUST NOT be mutated during /speckit-constitution"
    assert sha256_file(bound_disc_path) == bdisc_sha0, f"{cid}: discussion.md MUST NOT be mutated during /speckit-constitution"

feat_sha0 = sha256_file(feat_json_path)
bdisc_sha0 = sha256_file(bound_disc_path)

# C-01: Explicit missing path -> error without fallback to latest.md/index.json; 0 mutations
set_index([{"slug": "amend-feat", "topic": "Billing", "file": b_amend_feat, "feature_directory": None}], b_amend_feat)
idx0, c0 = sha256_file(idx_path), sha256_file(const_path)
r1 = eval_constitution_rule1(sim, "Read .specify/discussions/missing.md")
assert r1["error_missing_path"] is True and r1["candidate_brief"] is None and r1["resolution_source"] == "explicit_arg" and r1["constitution_mutated"] is False and r1["post_constitution_handoff"] == "none", f"C-01: {r1}"
assert sha256_file(const_path) == c0, "C-01: constitution.md mutated"
assert_invariants_preserved(idx0, feat_sha0, bdisc_sha0, "C-01")

# C-02 (NEW-167-002): Explicit path with Constitution Action: None -> reject feature injection, 0 mutations
set_index([{"slug": "feat-none", "topic": "Checkout", "file": b_none, "feature_directory": None}], b_none)
idx0, c0 = sha256_file(idx_path), sha256_file(const_path)
r2 = eval_constitution_rule1(sim, f"Read {b_none}")
assert r2["resolution_source"] == "explicit_arg" and r2["constitution_action"] == "None" and r2["inject_brief_governance"] is False and r2["constitution_mutated"] is False and r2["post_constitution_handoff"] == "none", f"C-02: {r2}"
assert sha256_file(const_path) == c0, "C-02: constitution.md mutated"
assert_invariants_preserved(idx0, feat_sha0, bdisc_sha0, "C-02")

# C-02b (NEW-168-005 Symmetry): Explicit path with Constitution Action: None + separate inline governance -> 1-line notice, inline applied, FEATURE_ONLY_SCOPE_SECRET excluded, 0 binding mutations
const_path.write_text(const_init, encoding="utf-8", newline="\n")
c02b_0 = sha256_file(const_path)
r2b = eval_constitution_rule1(sim, f"Read {b_none} and add principle: All scripts MUST use strict mode")
assert r2b["resolution_source"] == "explicit_arg" and r2b["constitution_action"] == "None" and r2b["inject_brief_governance"] is False and r2b["inject_inline_governance"] is True and r2b["constitution_mutated"] is True and r2b["post_constitution_handoff"] == "none", f"C-02b: {r2b}"
assert "Constitution Action: None" in r2b["one_line_notice"], f"C-02b: missing 1-line None notice: {r2b}"
c02b_txt = const_path.read_text(encoding="utf-8")
assert sha256_file(const_path) != c02b_0 and "All scripts MUST use strict mode" in c02b_txt and "FEATURE_ONLY_SCOPE_SECRET" not in c02b_txt, f"C-02b: constitution.md content mismatch: {c02b_txt!r}"
assert_invariants_preserved(idx0, feat_sha0, bdisc_sha0, "C-02b")
const_path.write_text(const_init, encoding="utf-8", newline="\n")
c0 = sha256_file(const_path)

# C-03: Empty args with unbound index.json brief having Constitution Action: None -> reject, 0 mutations
r3 = eval_constitution_rule1(sim, "")
assert r3["resolution_source"] == "unbound_index" and r3["candidate_brief"] == b_none and r3["constitution_action"] == "None" and r3["constitution_mutated"] is False and r3["post_constitution_handoff"] == "none", f"C-03: {r3}"
assert sha256_file(const_path) == c0, "C-03: constitution.md mutated"
assert_invariants_preserved(idx0, feat_sha0, bdisc_sha0, "C-03")

# C-04 (NEW-167-004): Legacy pre-v1.6.7 brief (Constitution Alignment: Compliant, no Constitution Action) -> effective None on BOTH empty & explicit
set_index([{"slug": "legacy", "topic": "Legacy Search", "file": b_legacy, "feature_directory": None}], b_legacy)
idx0, c0 = sha256_file(idx_path), sha256_file(const_path)
for c4_arg in ("", f"Read {b_legacy}"):
    r4 = eval_constitution_rule1(sim, c4_arg)
    assert r4["constitution_action"] == "None" and r4["inject_brief_governance"] is False and r4["constitution_mutated"] is False, f"C-04({c4_arg!r}): {r4}"
    assert sha256_file(const_path) == c0, "C-04: constitution.md mutated"
    assert_invariants_preserved(idx0, feat_sha0, bdisc_sha0, "C-04")

# C-05: Inline governance without explicit path while unbound brief has Constitution Action: None -> skip brief, apply inline only
set_index([{"slug": "feat-none", "topic": "Checkout", "file": b_none, "feature_directory": None}], b_none)
idx0 = sha256_file(idx_path)
r5 = eval_constitution_rule1(sim, "All scripts MUST use strict mode")
assert r5["resolution_source"] == "unbound_index" and r5["constitution_action"] == "None" and r5["inject_brief_governance"] is False and r5["inject_inline_governance"] is True and r5["constitution_mutated"] is True and r5["post_constitution_handoff"] == "none", f"C-05: {r5}"
assert_invariants_preserved(idx0, feat_sha0, bdisc_sha0, "C-05")

# C-06: Unbound brief with Constitution Action: Amend + feature scope -> update constitution only, keep unbound, handoff /speckit-specify
set_index([{"slug": "amend-feat", "topic": "Billing", "file": b_amend_feat, "feature_directory": None}], b_amend_feat)
idx0 = sha256_file(idx_path)
for c6_arg in ("", f"Read {b_amend_feat}"):
    r6 = eval_constitution_rule1(sim, c6_arg)
    assert r6["constitution_action"] == "Amend" and r6["inject_brief_governance"] is True and r6["owning_feature_dir"] is None and r6["constitution_mutated"] is True and r6["post_constitution_handoff"] == "/speckit-specify", f"C-06({c6_arg!r}): {r6}"
    assert_invariants_preserved(idx0, feat_sha0, bdisc_sha0, "C-06")

# C-07: Unbound governance-only brief (Create, no feature scope) -> update constitution only, omit /speckit-specify (handoff=none)
set_index([{"slug": "gov-only", "topic": "Governance", "file": b_gov_only, "feature_directory": None}], b_gov_only)
idx0 = sha256_file(idx_path)
for c7_arg in ("", f"Read {b_gov_only}"):
    r7 = eval_constitution_rule1(sim, c7_arg)
    assert r7["constitution_action"] == "Create" and r7["inject_brief_governance"] is True and r7["owning_feature_dir"] is None and r7["constitution_mutated"] is True and r7["post_constitution_handoff"] == "none", f"C-07({c7_arg!r}): {r7}"
    assert_invariants_preserved(idx0, feat_sha0, bdisc_sha0, "C-07")

# C-08 (NEW-167-005): Bound brief (specs/002-auth/discussion.md & bound archive path) with Amend + specs/002-auth/spec.md -> preserve binding, handoff /speckit-plan
set_index([{"slug": "auth-bound", "topic": "Auth", "file": b_bound_arch, "feature_directory": "specs/002-auth"}], b_bound_arch)
idx0 = sha256_file(idx_path)
for c8_arg in ("Read specs/002-auth/discussion.md", f"Read {b_bound_arch}"):
    r8 = eval_constitution_rule1(sim, c8_arg)
    assert r8["resolution_source"] == "explicit_arg" and r8["constitution_action"] == "Amend" and r8["owning_feature_dir"] == "specs/002-auth" and r8["inject_brief_governance"] is True and r8["constitution_mutated"] is True and r8["post_constitution_handoff"] == "/speckit-plan", f"C-08({c8_arg!r}): {r8}"
    assert_invariants_preserved(idx0, feat_sha0, bdisc_sha0, "C-08")
PY

echo "[Bash] Testing v1.7.0 /speckit-qa extracted helpers (5-runtime seal parity, ReparsePoint workload cleanup, loopback port, worktree qa_sessions/ exclude, Gate 0 firewall & URL matrix)..."
_qa_build_filtered_path() {
  local tag="$1" mode="$2"
  local out_path="" pdir ent bn has_blocked has_needed tag_hash mir
  local -a parts=()
  IFS=':' read -ra parts <<< "$PATH"
  for pdir in "${parts[@]}"; do
    [ -n "$pdir" ] && [ -d "$pdir" ] || continue
    has_blocked=0
    case "$mode" in
      no_node)
        if [ -x "${pdir}/node" ] || [ -x "${pdir}/node.exe" ] || [ -x "${pdir}/node.cmd" ]; then has_blocked=1; fi
        ;;
      no_py)
        if [ -x "${pdir}/python3" ] || [ -x "${pdir}/python" ] || [ -x "${pdir}/python3.exe" ] || [ -x "${pdir}/python.exe" ]; then has_blocked=1; fi
        ;;
      posix)
        if [ -x "${pdir}/python3" ] || [ -x "${pdir}/python" ] || [ -x "${pdir}/python3.exe" ] || [ -x "${pdir}/python.exe" ] \
          || [ -x "${pdir}/node" ] || [ -x "${pdir}/node.exe" ] || [ -x "${pdir}/node.cmd" ]; then has_blocked=1; fi
        ;;
    esac
    if [ "$has_blocked" -eq 0 ]; then
      out_path="${out_path:+${out_path}:}${pdir}"
      continue
    fi
    has_needed=0
    for bn in bash sh git awk sed grep find sort sha256sum shasum tr mktemp; do
      if [ -x "${pdir}/${bn}" ] || [ -x "${pdir}/${bn}.exe" ]; then has_needed=1; break; fi
    done
    if [ "$mode" = "no_node" ] && { [ -x "${pdir}/python3" ] || [ -x "${pdir}/python" ] || [ -x "${pdir}/python3.exe" ] || [ -x "${pdir}/python.exe" ]; }; then
      has_needed=1
    fi
    if [ "$mode" = "no_py" ] && { [ -x "${pdir}/node" ] || [ -x "${pdir}/node.exe" ]; }; then
      has_needed=1
    fi
    if [ "$has_needed" -eq 1 ]; then
      tag_hash="$("$PY_EXE" -c 'import hashlib,sys; print(hashlib.sha256(sys.argv[1].encode("utf-8")).hexdigest()[:8])' "$pdir" | tr -d '\r')"
      mir="${TMP_BASE}/qa_fp_${tag}_${tag_hash}"
      mkdir -p "$mir"
      for ent in "${pdir}/"*; do
        bn="$(basename "$ent")"
        case "$mode:$bn" in
          no_node:node|no_node:node.exe|no_node:node.cmd) continue ;;
          no_py:python|no_py:python3|no_py:python.exe|no_py:python3.exe) continue ;;
          posix:python|posix:python3|posix:python.exe|posix:python3.exe|posix:node|posix:node.exe|posix:node.cmd) continue ;;
        esac
        ln -sf "$ent" "${mir}/${bn}" 2>/dev/null || true
      done
      out_path="${out_path:+${out_path}:}${mir}"
    fi
  done
  printf '%s' "$out_path"
}

QA_NO_NODE_PATH="$(_qa_build_filtered_path "nonode" "no_node")"
QA_NO_PY_PATH="$(_qa_build_filtered_path "nopy" "no_py")"
QA_POSIX_PATH="$(_qa_build_filtered_path "posix" "posix")"

QA_SANDBOX="${TMP_BASE}/qa_v170_sandbox"
QA_UNI_SEG="$(printf 't\xc3\xa0i_li\xe1\xbb\x87u')"
QA_GIT_REPO="${QA_SANDBOX}/proj[v1.7]/${QA_UNI_SEG}_git"
QA_NONGIT_DIR="${QA_SANDBOX}/proj[v1.7]/${QA_UNI_SEG}_nongit"
QA_FAKE_GLOBAL="${QA_SANDBOX}/fake_global_host"
mkdir -p "${QA_GIT_REPO}/src" "${QA_GIT_REPO}/.specify" "${QA_GIT_REPO}/specs/001-qa" "${QA_NONGIT_DIR}/src" "${QA_FAKE_GLOBAL}/skills"
printf 'hello unicode v170\n' > "${QA_GIT_REPO}/src/${QA_UNI_SEG}.txt"
printf '{"feature_directory":"specs/001-qa"}\n' > "${QA_GIT_REPO}/.specify/feature.json"
printf '# Spec 001\n' > "${QA_GIT_REPO}/specs/001-qa/spec.md"
(
  cd "${QA_GIT_REPO}"
  git init -q
  git config user.name "SpecKit QA Test"
  git config user.email "qa@example.com"
  printf 'tracked baseline\n' > README.md
  git add README.md "src/${QA_UNI_SEG}.txt"
  git commit -qm "initial commit"
  printf 'untracked note\n' > notes.txt
)
printf 'nongit unicode v170\n' > "${QA_NONGIT_DIR}/src/${QA_UNI_SEG}.txt"
printf '# NonGit Doc\n' > "${QA_NONGIT_DIR}/README.md"
printf '# Fake Skill\n' > "${QA_FAKE_GLOBAL}/skills/demo.md"
printf '{"secret":"never-hash-1"}\n' > "${QA_FAKE_GLOBAL}/config.json"

# 1) qa_sut_seal across Python, Node, and Pure-POSIX (plus filtered-PATH auto-fallback) on [v1.7] bracketed + Unicode Git & Non-Git repos
qa_seal_git_py="$(PATH="${QA_NO_NODE_PATH}" QA_SEAL_RUNTIME=python qa_sut_seal "${QA_GIT_REPO}" "${QA_FAKE_GLOBAL}" | tr -d '\r')"
qa_seal_ng_py="$(PATH="${QA_NO_NODE_PATH}" QA_SEAL_RUNTIME=python qa_sut_seal "${QA_NONGIT_DIR}" "${QA_FAKE_GLOBAL}" | tr -d '\r')"
qa_seal_git_px="$(QA_SEAL_RUNTIME=posix qa_sut_seal "${QA_GIT_REPO}" "${QA_FAKE_GLOBAL}" | tr -d '\r')"
qa_seal_ng_px="$(QA_SEAL_RUNTIME=posix qa_sut_seal "${QA_NONGIT_DIR}" "${QA_FAKE_GLOBAL}" | tr -d '\r')"
qa_seal_git_auto_px="$(
  export PATH="${QA_POSIX_PATH}"
  hash -r
  if command -v python3 >/dev/null 2>&1 || command -v python >/dev/null 2>&1 || command -v node >/dev/null 2>&1; then
    echo "ASSERT FAILED: QA_POSIX_PATH unexpectedly exposed python or node" >&2
    exit 1
  fi
  QA_SEAL_RUNTIME=auto qa_sut_seal "${QA_GIT_REPO}" "${QA_FAKE_GLOBAL}" | tr -d '\r'
)"
qa_seal_ng_auto_px="$(
  export PATH="${QA_POSIX_PATH}"
  hash -r
  QA_SEAL_RUNTIME=auto qa_sut_seal "${QA_NONGIT_DIR}" "${QA_FAKE_GLOBAL}" | tr -d '\r'
)"
[[ "$qa_seal_git_py" =~ ^[0-9A-F]{64}$ ]] || { echo "ASSERT FAILED: qa_sut_seal(git py) invalid 64-hex: ${qa_seal_git_py}" >&2; exit 1; }
[[ "$qa_seal_ng_py" =~ ^[0-9A-F]{64}$ ]] || { echo "ASSERT FAILED: qa_sut_seal(nongit py) invalid 64-hex: ${qa_seal_ng_py}" >&2; exit 1; }
assert_eq "$qa_seal_git_px" "$qa_seal_git_py" "v1.7.0(qa_sut_seal): Git POSIX seal matches Python on [v1.7]+Unicode"
assert_eq "$qa_seal_git_auto_px" "$qa_seal_git_py" "v1.7.0(qa_sut_seal): Git auto-POSIX filtered-PATH seal matches Python"
assert_eq "$qa_seal_ng_px" "$qa_seal_ng_py" "v1.7.0(qa_sut_seal): Non-Git POSIX seal matches Python on [v1.7]+Unicode"
assert_eq "$qa_seal_ng_auto_px" "$qa_seal_ng_py" "v1.7.0(qa_sut_seal): Non-Git auto-POSIX filtered-PATH seal matches Python"
if [ "$HAS_NODE" -eq 1 ]; then
  qa_seal_git_nd="$(
    export PATH="${QA_NO_PY_PATH}"
    hash -r
    if command -v python3 >/dev/null 2>&1 || command -v python >/dev/null 2>&1; then
      echo "ASSERT FAILED: QA_NO_PY_PATH unexpectedly exposed python" >&2
      exit 1
    fi
    QA_SEAL_RUNTIME=node qa_sut_seal "${QA_GIT_REPO}" "${QA_FAKE_GLOBAL}" | tr -d '\r'
  )"
  qa_seal_ng_nd="$(
    export PATH="${QA_NO_PY_PATH}"
    hash -r
    QA_SEAL_RUNTIME=node qa_sut_seal "${QA_NONGIT_DIR}" "${QA_FAKE_GLOBAL}" | tr -d '\r'
  )"
  assert_eq "$qa_seal_git_nd" "$qa_seal_git_py" "v1.7.0(qa_sut_seal): Git Node-only seal matches Python"
  assert_eq "$qa_seal_ng_nd" "$qa_seal_ng_py" "v1.7.0(qa_sut_seal): Non-Git Node-only seal matches Python"
fi

# Verify qa_sessions/ and global config.json mutations are ignored by qa_sut_seal across all runtimes
mkdir -p "${QA_GIT_REPO}/qa_sessions" "${QA_NONGIT_DIR}/qa_sessions"
printf '# QA Report\n' > "${QA_GIT_REPO}/qa_sessions/2026-12-29_000000_auto.md"
printf '# Latest\n' > "${QA_GIT_REPO}/qa_sessions/latest.md"
printf '# QA Report\n' > "${QA_NONGIT_DIR}/qa_sessions/2026-12-29_000000_auto.md"
printf '{"secret":"changed-still-skipped"}\n' > "${QA_FAKE_GLOBAL}/config.json"
assert_eq "$(QA_SEAL_RUNTIME=python qa_sut_seal "${QA_GIT_REPO}" "${QA_FAKE_GLOBAL}" | tr -d '\r')" "$qa_seal_git_py" "v1.7.0(qa_sut_seal): Git Python ignores qa_sessions/ and config.json"
assert_eq "$(QA_SEAL_RUNTIME=posix qa_sut_seal "${QA_GIT_REPO}" "${QA_FAKE_GLOBAL}" | tr -d '\r')" "$qa_seal_git_py" "v1.7.0(qa_sut_seal): Git POSIX ignores qa_sessions/ and config.json"
assert_eq "$(QA_SEAL_RUNTIME=python qa_sut_seal "${QA_NONGIT_DIR}" "${QA_FAKE_GLOBAL}" | tr -d '\r')" "$qa_seal_ng_py" "v1.7.0(qa_sut_seal): Non-Git Python ignores qa_sessions/ and config.json"
assert_eq "$(QA_SEAL_RUNTIME=posix qa_sut_seal "${QA_NONGIT_DIR}" "${QA_FAKE_GLOBAL}" | tr -d '\r')" "$qa_seal_ng_py" "v1.7.0(qa_sut_seal): Non-Git POSIX ignores qa_sessions/ and config.json"
if [ "$HAS_NODE" -eq 1 ]; then
  assert_eq "$(QA_SEAL_RUNTIME=node qa_sut_seal "${QA_GIT_REPO}" "${QA_FAKE_GLOBAL}" | tr -d '\r')" "$qa_seal_git_py" "v1.7.0(qa_sut_seal): Git Node ignores qa_sessions/ and config.json"
  assert_eq "$(QA_SEAL_RUNTIME=node qa_sut_seal "${QA_NONGIT_DIR}" "${QA_FAKE_GLOBAL}" | tr -d '\r')" "$qa_seal_ng_py" "v1.7.0(qa_sut_seal): Non-Git Node ignores qa_sessions/ and config.json"
fi

# Verify 1-byte mutation is immediately detected across Python, Node, and Pure-POSIX
printf '!' >> "${QA_GIT_REPO}/src/${QA_UNI_SEG}.txt"
printf '!' >> "${QA_NONGIT_DIR}/src/${QA_UNI_SEG}.txt"
qa_mut_git_py="$(QA_SEAL_RUNTIME=python qa_sut_seal "${QA_GIT_REPO}" "${QA_FAKE_GLOBAL}" | tr -d '\r')"
qa_mut_git_px="$(QA_SEAL_RUNTIME=posix qa_sut_seal "${QA_GIT_REPO}" "${QA_FAKE_GLOBAL}" | tr -d '\r')"
qa_mut_ng_py="$(QA_SEAL_RUNTIME=python qa_sut_seal "${QA_NONGIT_DIR}" "${QA_FAKE_GLOBAL}" | tr -d '\r')"
qa_mut_ng_px="$(QA_SEAL_RUNTIME=posix qa_sut_seal "${QA_NONGIT_DIR}" "${QA_FAKE_GLOBAL}" | tr -d '\r')"
[ "$qa_mut_git_py" != "$qa_seal_git_py" ] || { echo "ASSERT FAILED: qa_sut_seal(git) missed 1-byte mutation" >&2; exit 1; }
[ "$qa_mut_ng_py" != "$qa_seal_ng_py" ] || { echo "ASSERT FAILED: qa_sut_seal(nongit) missed 1-byte mutation" >&2; exit 1; }
assert_eq "$qa_mut_git_px" "$qa_mut_git_py" "v1.7.0(qa_sut_seal): mutated Git POSIX matches Python"
assert_eq "$qa_mut_ng_px" "$qa_mut_ng_py" "v1.7.0(qa_sut_seal): mutated Non-Git POSIX matches Python"
if [ "$HAS_NODE" -eq 1 ]; then
  assert_eq "$(QA_SEAL_RUNTIME=node qa_sut_seal "${QA_GIT_REPO}" "${QA_FAKE_GLOBAL}" | tr -d '\r')" "$qa_mut_git_py" "v1.7.0(qa_sut_seal): mutated Git Node matches Python"
  assert_eq "$(QA_SEAL_RUNTIME=node qa_sut_seal "${QA_NONGIT_DIR}" "${QA_FAKE_GLOBAL}" | tr -d '\r')" "$qa_mut_ng_py" "v1.7.0(qa_sut_seal): mutated Non-Git Node matches Python"
fi

# 2) qa_new_workload_dir & qa_remove_workload_dir (ReparsePoint junction / symlink + read-only safety)
QA_SENTINEL_DIR="${QA_SANDBOX}/external_sentinel"
mkdir -p "${QA_SENTINEL_DIR}"
printf 'SENTINEL_MUST_SURVIVE\n' > "${QA_SENTINEL_DIR}/keep.txt"
QA_WL_DIR="$(TMPDIR="${QA_SANDBOX}" qa_new_workload_dir "speckit-qa-wl")"
[ -d "${QA_WL_DIR}" ] || { echo "ASSERT FAILED: qa_new_workload_dir did not create dir" >&2; exit 1; }
mkdir -p "${QA_WL_DIR}/sub"
printf 'ro-temp\n' > "${QA_WL_DIR}/sub/ro.txt"
chmod 0444 "${QA_WL_DIR}/sub/ro.txt"
case "$(uname -s 2>/dev/null || echo POSIX)" in
  MINGW*|MSYS*|CYGWIN*)
    cmd.exe //c mklink //J "$(cygpath -w "${QA_WL_DIR}/linked_ext")" "$(cygpath -w "${QA_SENTINEL_DIR}")" >/dev/null 2>&1
    ;;
  *)
    ln -s "${QA_SENTINEL_DIR}" "${QA_WL_DIR}/linked_ext"
    ;;
esac
[ -L "${QA_WL_DIR}/linked_ext" ] || { echo "ASSERT FAILED: test link/junction was not created as -L reparse link" >&2; exit 1; }
qa_remove_workload_dir "${QA_WL_DIR}"
[ ! -e "${QA_WL_DIR}" ] && [ ! -L "${QA_WL_DIR}" ] || { echo "ASSERT FAILED: qa_remove_workload_dir failed to remove ${QA_WL_DIR}" >&2; exit 1; }
assert_eq "$(cat "${QA_SENTINEL_DIR}/keep.txt")" "SENTINEL_MUST_SURVIVE" "v1.7.0(qa_remove_workload_dir): external sentinel target preserved across junction/symlink removal"
if qa_remove_workload_dir "/" >/dev/null 2>&1; then
  echo "ASSERT FAILED: qa_remove_workload_dir must refuse root path '/'" >&2
  exit 1
fi

# 3) qa_free_loopback_port (Python + Node valid 1024..65535; POSIX exits non-zero)
qa_port_py="$(PATH="${QA_NO_NODE_PATH}" QA_SEAL_RUNTIME=python qa_free_loopback_port | tr -d '\r')"
"$PY_EXE" -c 'import sys; p=int(sys.argv[1]); assert 1024 <= p <= 65535, f"invalid port {p}"' "$qa_port_py"
if [ "$HAS_NODE" -eq 1 ]; then
  qa_port_nd="$(PATH="${QA_NO_PY_PATH}" QA_SEAL_RUNTIME=node qa_free_loopback_port | tr -d '\r')"
  "$PY_EXE" -c 'import sys; p=int(sys.argv[1]); assert 1024 <= p <= 65535, f"invalid node port {p}"' "$qa_port_nd"
fi
if QA_SEAL_RUNTIME=posix qa_free_loopback_port >/dev/null 2>&1; then
  echo "ASSERT FAILED: qa_free_loopback_port should fail cleanly in pure POSIX mode" >&2
  exit 1
fi

# 4) qa_resolve_report_target (refuse sut_seal_verified=0, no_save=1, linked git worktree, tracked latest.md fallback, bare non-Git fallback)
if qa_resolve_report_target "${QA_GIT_REPO}" "refuse" 0 0 "2026-12-29_120000" >/dev/null 2>&1; then
  echo "ASSERT FAILED: qa_resolve_report_target must refuse when sut_seal_verified=0" >&2
  exit 1
fi
qa_ns_json="$(qa_resolve_report_target "${QA_GIT_REPO}" "nosave" 1 1 "2026-12-29_120000" | tr -d '\r')"
"$PY_EXE" - "$qa_ns_json" <<'PY'
import json, sys
o = json.loads(sys.argv[1])
assert o["write_files"] is False and o["write_latest"] is False and o["report_path"] is None and o["latest_path"] is None and o["mode"] == "no-save" and o["workspace_clean"] is True, o
PY

QA_WT_MAIN="${QA_SANDBOX}/wt_main_repo"
QA_WT_LINKED="${QA_SANDBOX}/wt_linked_dir"
mkdir -p "${QA_WT_MAIN}"
(
  cd "${QA_WT_MAIN}"
  git init -q
  git config user.name "SpecKit QA Test"
  git config user.email "qa@example.com"
  printf '*.log\n' > .gitignore
  printf 'main\n' > app.txt
  git add .gitignore app.txt
  git commit -qm "init wt main"
  git worktree add -q -b qa-wt-branch "${QA_WT_LINKED}" HEAD
)
wt_gi_before="$("$PY_EXE" -c 'import hashlib,pathlib,sys; print(hashlib.sha256(pathlib.Path(sys.argv[1]).read_bytes()).hexdigest())' "$(host_path "${QA_WT_LINKED}/.gitignore")" | tr -d '\r')"
qa_wt_json1="$(qa_resolve_report_target "${QA_WT_LINKED}" "wt-probe" 0 1 "2026-12-29_120000" | tr -d '\r')"
qa_wt_json2="$(qa_resolve_report_target "${QA_WT_LINKED}" "wt-probe" 0 1 "2026-12-29_120001" | tr -d '\r')"
wt_gi_after="$("$PY_EXE" -c 'import hashlib,pathlib,sys; print(hashlib.sha256(pathlib.Path(sys.argv[1]).read_bytes()).hexdigest())' "$(host_path "${QA_WT_LINKED}/.gitignore")" | tr -d '\r')"
assert_eq "$wt_gi_after" "$wt_gi_before" "v1.7.0(qa_resolve_report_target): linked worktree .gitignore remains 0-byte untouched"
git -C "${QA_WT_LINKED}" check-ignore -q -- "qa_sessions/2026-12-29_120000_wt-probe.md"
git -C "${QA_WT_LINKED}" check-ignore -q -- "qa_sessions/latest.md"
wt_common_excl="$(git -C "${QA_WT_LINKED}" rev-parse --git-path info/exclude)"
"$PY_EXE" - "$qa_wt_json1" "$qa_wt_json2" "$(host_path "${QA_WT_MAIN}/.git/info/exclude")" "$(host_path "$wt_common_excl")" <<'PY'
import json, pathlib, sys
o1, o2 = json.loads(sys.argv[1]), json.loads(sys.argv[2])
main_excl = pathlib.Path(sys.argv[3]).resolve()
git_excl = pathlib.Path(sys.argv[4]).resolve()
for o, ts in ((o1, "2026-12-29_120000"), (o2, "2026-12-29_120001")):
    assert o["mode"] == "workspace-qa-sessions" and o["write_files"] is True and o["write_latest"] is True and o["workspace_clean"] is True, o
    assert o["report_path"].replace("\\", "/").endswith(f"/qa_sessions/{ts}_wt-probe.md"), o
    assert o["latest_path"].replace("\\", "/").endswith("/qa_sessions/latest.md"), o
    assert pathlib.Path(o["exclude_path"]).resolve() == main_excl == git_excl, (o["exclude_path"], str(main_excl), str(git_excl))
raw = main_excl.read_bytes()
assert not raw.startswith(b"\xef\xbb\xbf") and b"\r" not in raw, "info/exclude must stay UTF-8 no-BOM LF"
lines = [ln.strip() for ln in raw.decode("utf-8").splitlines() if ln.strip() == "/qa_sessions/"]
assert len(lines) == 1, f"Expected idempotent single /qa_sessions/ entry in common info/exclude, found {len(lines)}"
PY
git -C "${QA_WT_MAIN}" worktree remove --force "${QA_WT_LINKED}" >/dev/null 2>&1 || true

# Tracked qa_sessions/latest.md fails dual-path check-ignore -> temp-fallback omitting latest.md
QA_TRACKED_LATEST="${QA_SANDBOX}/tracked_latest_repo"
mkdir -p "${QA_TRACKED_LATEST}/qa_sessions"
(
  cd "${QA_TRACKED_LATEST}"
  git init -q
  git config user.name "SpecKit QA Test"
  git config user.email "qa@example.com"
  printf 'tracked latest\n' > qa_sessions/latest.md
  git add -f qa_sessions/latest.md
  git commit -qm "track latest"
)
qa_fb_tracked="$(TMPDIR="${QA_SANDBOX}/qa_tmp_fb" qa_resolve_report_target "${QA_TRACKED_LATEST}" "tracked-fb" 0 1 "2026-12-29_120000" | tr -d '\r')"
QA_BARE_NONGIT="${QA_SANDBOX}/bare_nongit_dir"
mkdir -p "${QA_BARE_NONGIT}"
qa_fb_bare="$(TMPDIR="${QA_SANDBOX}/qa_tmp_fb" qa_resolve_report_target "${QA_BARE_NONGIT}" "bare-fb" 0 1 "2026-12-29_120000" | tr -d '\r')"
QA_EXISTING_NONGIT="${QA_SANDBOX}/existing_nongit_dir"
mkdir -p "${QA_EXISTING_NONGIT}/qa_sessions"
qa_ok_nongit="$(qa_resolve_report_target "${QA_EXISTING_NONGIT}" "existing-ng" 0 1 "2026-12-29_120000" | tr -d '\r')"
"$PY_EXE" - "$qa_fb_tracked" "$qa_fb_bare" "$qa_ok_nongit" <<'PY'
import json, sys
fb_tr, fb_bare, ok_ng = (json.loads(x) for x in sys.argv[1:])
for lbl, obj, suf in (("tracked_latest", fb_tr, "2026-12-29_120000_tracked-fb.md"), ("bare_nongit", fb_bare, "2026-12-29_120000_bare-fb.md")):
    assert obj["mode"] == "temp-fallback" and obj["write_files"] is True and obj["write_latest"] is False and obj["latest_path"] is None and obj["workspace_clean"] is True, (lbl, obj)
    assert obj["report_path"].replace("\\", "/").endswith(f"/speckit-qa/{suf}"), (lbl, obj)
assert ok_ng["mode"] == "workspace-qa-sessions" and ok_ng["write_files"] is True and ok_ng["write_latest"] is True, ok_ng
PY

# 5) qa_gate0_firewall, qa_redact_secrets, qa_check_url_safety across Python, Node, and Pure-POSIX (incl. T024 malformed IPv6, T026 pyproject.toml, & T027 expanded/IPv4-mapped IPv6)
QA_FW_BAD="${QA_SANDBOX}/fw_bad_repo"
QA_FW_SAFE="${QA_SANDBOX}/fw_safe_repo"
QA_FW_PYPROJ_BAD="${QA_SANDBOX}/fw_pyproj_bad"
QA_FW_PYPROJ_CLEAN="${QA_SANDBOX}/fw_pyproj_clean"
mkdir -p "${QA_FW_BAD}" "${QA_FW_SAFE}" "${QA_FW_PYPROJ_BAD}" "${QA_FW_PYPROJ_CLEAN}"
_QA_SK_PFX="sk_""live_"
_QA_JWT_HDR="eyJhbGci""OiJIUzI1NiIsInR5cCI6IkpXVCJ9"
printf 'DATABASE_URL=postgres://admin:SuperSecretDbPass99@db.prod.example.com:5432/prod\nSTRIPE_KEY=%sFAKE_FIXTURE_987654321\nAPI_KEY=my_raw_api_secret_value_12345\n' "${_QA_SK_PFX}" > "${QA_FW_BAD}/.env"
cat > "${QA_FW_BAD}/package.json" <<'EOF'
{"name":"bad-pkg","scripts":{"pretest":"npx prisma migrate reset --force","test":"echo ok"}}
EOF
printf 'clean:\n\tgit clean -xf\n' > "${QA_FW_BAD}/Makefile"

printf '# DATABASE_URL=postgres://u:p@remote.commented.example.com/prod\n# STRIPE_KEY=%scommented_secret_000\nDATABASE_URL=postgres://dev:dev@localhost:5432/testdb' "${_QA_SK_PFX}" > "${QA_FW_SAFE}/.env"
printf 'DATABASE_URL=postgres://user:pass@remote.example.com/example\n' > "${QA_FW_SAFE}/.env.example"
printf '{"name":"safe-pkg","scripts":{"test":"echo safe"}}\n' > "${QA_FW_SAFE}/package.json"

printf '[tool.poe.tasks]\nreset = "STRIPE=%sBashPyProjSecret123 prisma migrate reset --force"\n' "${_QA_SK_PFX}" > "${QA_FW_PYPROJ_BAD}/pyproject.toml"
cat > "${QA_FW_PYPROJ_CLEAN}/pyproject.toml" <<'EOF'
[project]
name = "safe-pyproj"
[tool.poe.tasks]
test = "pytest -q"
EOF

_qa_fw_modes=("python")
if [ "$HAS_NODE" -eq 1 ]; then
  _qa_fw_modes+=("node")
fi
_qa_fw_modes+=("posix" "posix_auto")

_qa_t27_blk_urls=(
  "http://[0:0:0:0:0:ffff:169.254.169.254]/latest/meta-data/"
  "http://[0:0:0:0:0:ffff:a9fe:a9fe]/"
  "http://[0:0:0:0:0:0:0:0]/"
  "http://[::ffff:0.0.0.0]/"
  "http://[fe80:0000:0000:0000:0000:0000:0000:0001]/"
)
_qa_t27_loc_urls=(
  "http://[0:0:0:0:0:0:0:1]/"
  "http://[::ffff:127.0.0.1]/"
)

for _qa_rt in "${_qa_fw_modes[@]}"; do
  _qa_run_rt() {
    case "$_qa_rt" in
      python)     PATH="${QA_NO_NODE_PATH}" QA_SEAL_RUNTIME=python "$@" ;;
      node)       PATH="${QA_NO_PY_PATH}" QA_SEAL_RUNTIME=node "$@" ;;
      posix)      QA_SEAL_RUNTIME=posix "$@" ;;
      posix_auto) PATH="${QA_POSIX_PATH}" QA_SEAL_RUNTIME=auto "$@" ;;
    esac
  }

  fw_bad_out="$(_qa_run_rt qa_gate0_firewall "${QA_FW_BAD}" | tr -d '\r')"
  fw_safe_out="$(_qa_run_rt qa_gate0_firewall "${QA_FW_SAFE}" | tr -d '\r')"
  fw_pyproj_bad_out="$(_qa_run_rt qa_gate0_firewall "${QA_FW_PYPROJ_BAD}" | tr -d '\r')"
  fw_pyproj_clean_out="$(_qa_run_rt qa_gate0_firewall "${QA_FW_PYPROJ_CLEAN}" | tr -d '\r')"
  redact_in="$(printf 'DATABASE_URL=postgres://user:TopSecretPass42@db.example.com/app\nSTRIPE=%s999888777666\nAuthorization: Bearer %s\nAPI_KEY=raw_api_key_secret_98765\n' "${_QA_SK_PFX}" "${_QA_JWT_HDR}")"
  redact_out="$(_qa_run_rt qa_redact_secrets "$redact_in" | tr -d '\r')"

  url_v4="$(_qa_run_rt qa_check_url_safety "http://127.0.0.1:8080/health" | tr -d '\r')"
  url_v6="$(_qa_run_rt qa_check_url_safety "http://[::1]:3000/api" | tr -d '\r')"
  url_stg="$(_qa_run_rt qa_check_url_safety "https://staging.example.com/app" | tr -d '\r')"
  url_imds="$(_qa_run_rt qa_check_url_safety "http://169.254.169.254/latest/meta-data/" | tr -d '\r')"
  url_ll="$(_qa_run_rt qa_check_url_safety "http://[fe80::1]/" | tr -d '\r')"
  url_gcp="$(_qa_run_rt qa_check_url_safety "http://metadata.google.internal/computeMetadata/v1/" | tr -d '\r')"
  url_file="$(_qa_run_rt qa_check_url_safety "file:///etc/passwd" | tr -d '\r')"
  url_badv6_rc=0
  url_badv6="$(_qa_run_rt qa_check_url_safety "http://[invalid/" 2>&1)" || url_badv6_rc=$?
  assert_eq "$url_badv6_rc" "0" "v1.7.0(T024/${_qa_rt}): qa_check_url_safety malformed IPv6 URL exits 0"
  url_badv6="$(printf '%s' "$url_badv6" | tr -d '\r')"

  fw_url_imds="$(_qa_run_rt qa_gate0_firewall "${QA_FW_SAFE}" "http://169.254.169.254/latest/meta-data/" | tr -d '\r')"
  fw_url_stg="$(_qa_run_rt qa_gate0_firewall "${QA_FW_SAFE}" "https://staging.example.com/app" | tr -d '\r')"
  fw_url_loc="$(_qa_run_rt qa_gate0_firewall "${QA_FW_SAFE}" "http://127.0.0.1:8080/health" | tr -d '\r')"
  fw_url_badv6_rc=0
  fw_url_badv6="$(_qa_run_rt qa_gate0_firewall "${QA_FW_SAFE}" "http://[invalid/" 2>&1)" || fw_url_badv6_rc=$?
  assert_eq "$fw_url_badv6_rc" "0" "v1.7.0(T024/${_qa_rt}): qa_gate0_firewall malformed IPv6 URL exits 0 without traceback"
  fw_url_badv6="$(printf '%s' "$fw_url_badv6" | tr -d '\r')"

  _qa_t27_blk_u=()
  _qa_t27_blk_fw=()
  for _qa_u in "${_qa_t27_blk_urls[@]}"; do
    _qa_t27_blk_u+=("$(_qa_run_rt qa_check_url_safety "$_qa_u" | tr -d '\r')")
    _qa_t27_blk_fw+=("$(_qa_run_rt qa_gate0_firewall "${QA_FW_SAFE}" "$_qa_u" | tr -d '\r')")
  done
  _qa_t27_loc_u=()
  _qa_t27_loc_fw=()
  for _qa_u in "${_qa_t27_loc_urls[@]}"; do
    _qa_t27_loc_u+=("$(_qa_run_rt qa_check_url_safety "$_qa_u" | tr -d '\r')")
    _qa_t27_loc_fw+=("$(_qa_run_rt qa_gate0_firewall "${QA_FW_SAFE}" "$_qa_u" | tr -d '\r')")
  done

  "$PY_EXE" - "$_qa_rt" "$fw_bad_out" "$fw_safe_out" "$redact_out" \
    "$url_v4" "$url_v6" "$url_stg" "$url_imds" "$url_ll" "$url_gcp" "$url_file" \
    "$fw_url_imds" "$fw_url_stg" "$fw_url_loc" \
    "$url_badv6" "$fw_url_badv6" "$fw_pyproj_bad_out" "$fw_pyproj_clean_out" \
    "${_qa_t27_blk_u[@]}" "${_qa_t27_blk_fw[@]}" "${_qa_t27_loc_u[@]}" "${_qa_t27_loc_fw[@]}" <<'PY'
import json, sys
rt = sys.argv[1]
assert len(sys.argv) == 33, f"v1.7.0({rt}): expected 32 args, got {len(sys.argv) - 1}"
fw_bad_raw, fw_safe_raw, redact_out = sys.argv[2:5]
u_v4, u_v6, u_stg, u_imds, u_ll, u_gcp, u_file = (json.loads(x) for x in sys.argv[5:12])
fw_imds, fw_stg, fw_loc = (json.loads(x) for x in sys.argv[12:15])
u_badv6_raw, fw_badv6_raw, fw_pyproj_bad_raw, fw_pyproj_clean_raw = sys.argv[15:19]
t27_blk_urls = [
    "http://[0:0:0:0:0:ffff:169.254.169.254]/latest/meta-data/",
    "http://[0:0:0:0:0:ffff:a9fe:a9fe]/",
    "http://[0:0:0:0:0:0:0:0]/",
    "http://[::ffff:0.0.0.0]/",
    "http://[fe80:0000:0000:0000:0000:0000:0000:0001]/",
]
t27_loc_urls = [
    "http://[0:0:0:0:0:0:0:1]/",
    "http://[::ffff:127.0.0.1]/",
]
t27_blk_u_raws = sys.argv[19:24]
t27_blk_fw_raws = sys.argv[24:29]
t27_loc_u_raws = sys.argv[29:31]
t27_loc_fw_raws = sys.argv[31:33]

fw_bad = json.loads(fw_bad_raw)
assert fw_bad["status"] == "BLOCKED", f"v1.7.0({rt}): bad repo not BLOCKED: {fw_bad}"
assert fw_bad["script_hooks_inspected"] is True and fw_bad["remote_uri_blocked"] is True and fw_bad["secrets_redacted"] is True, (rt, fw_bad)
rules_hit = {f["rule"] for f in fw_bad["findings"]}
assert {"destructive_script_hook", "live_credential_detected", "remote_service_uri"}.issubset(rules_hit), (rt, rules_hit)
assert len(fw_bad["findings"]) >= 4, f"v1.7.0({rt}): expected >= 4 findings (package.json, Makefile, sk_live_, remote DB), got {fw_bad['findings']}"
sk_pfx = "sk_" + "live_"
jwt_hdr = "eyJhbGci" + "OiJIUzI1NiIsInR5cCI6IkpXVCJ9"
for raw_secret in ("SuperSecretDbPass99", sk_pfx + "FAKE_FIXTURE_987654321", "my_raw_api_secret_value_12345"):
    assert raw_secret not in fw_bad_raw, f"v1.7.0({rt}): raw secret leaked in firewall output: {raw_secret}"
assert "[REDACTED]" in fw_bad_raw, f"v1.7.0({rt}): [REDACTED] marker missing"

fw_safe = json.loads(fw_safe_raw)
assert fw_safe["status"] == "PASS" and fw_safe["remote_uri_blocked"] is False and fw_safe["findings"] == [], f"v1.7.0({rt}): safe repo failed: {fw_safe}"

for raw_secret in ("TopSecretPass42", sk_pfx + "999888777666", jwt_hdr, "raw_api_key_secret_98765"):
    assert raw_secret not in redact_out, f"v1.7.0({rt}): qa_redact_secrets leaked {raw_secret}"
assert "API_KEY=[REDACTED]" in redact_out and "postgres://[REDACTED]@db.example.com/app" in redact_out, f"v1.7.0({rt}): redact mismatch: {redact_out!r}"

for lbl, u in (("127.0.0.1", u_v4), ("::1", u_v6)):
    assert u["status"] == "ALLOWED" and u["mode"] == "LOCAL_ACTIVE_ALLOWED" and u["is_loopback"] is True and u["url_passive_readonly_lock"] is False, (rt, lbl, u)
assert u_stg["status"] == "ALLOWED" and u_stg["mode"] == "PASSIVE_GET_HEAD_ONLY" and u_stg["is_loopback"] is False and u_stg["url_passive_readonly_lock"] is True, (rt, u_stg)
for lbl, u in (("imds", u_imds), ("fe80", u_ll), ("gcp", u_gcp), ("file", u_file)):
    assert u["status"] == "BLOCKED" and u["mode"] == "DENIED" and u["url_passive_readonly_lock"] is True, (rt, lbl, u)

assert fw_imds["status"] == "BLOCKED" and fw_imds["url_mode"] == "DENIED" and fw_imds["url_passive_readonly_lock"] is True, (rt, fw_imds)
assert fw_stg["status"] == "PASS" and fw_stg["url_mode"] == "PASSIVE_GET_HEAD_ONLY" and fw_stg["url_passive_readonly_lock"] is True, (rt, fw_stg)
assert fw_loc["status"] == "PASS" and fw_loc["url_mode"] == "LOCAL_ACTIVE_ALLOWED" and fw_loc["url_passive_readonly_lock"] is False, (rt, fw_loc)

# T024: Malformed IPv6 --url across qa_check_url_safety & qa_gate0_firewall (zero Python ValueError traceback)
assert "ValueError" not in u_badv6_raw and "Traceback" not in u_badv6_raw, (rt, u_badv6_raw)
assert "ValueError" not in fw_badv6_raw and "Traceback" not in fw_badv6_raw, (rt, fw_badv6_raw)
u_badv6 = json.loads(u_badv6_raw)
assert (
    u_badv6["status"] == "BLOCKED"
    and u_badv6["mode"] == "DENIED"
    and u_badv6["is_loopback"] is False
    and u_badv6["url_passive_readonly_lock"] is True
    and u_badv6["reason"] == "malformed_url"
), (rt, u_badv6)
fw_badv6 = json.loads(fw_badv6_raw)
assert (
    fw_badv6["status"] == "BLOCKED"
    and fw_badv6["url_mode"] == "DENIED"
    and fw_badv6["url_passive_readonly_lock"] is True
    and any(f["rule"] == "unsafe_url_target" for f in fw_badv6["findings"])
), (rt, fw_badv6)

# T026: pyproject.toml Gate 0 destructive command scanning & secret redaction
fw_pyproj_bad = json.loads(fw_pyproj_bad_raw)
assert fw_pyproj_bad["status"] == "BLOCKED", f"v1.7.0(T026/{rt}): bad pyproject.toml not BLOCKED: {fw_pyproj_bad}"
pyproj_hooks = [
    f for f in fw_pyproj_bad["findings"]
    if f["rule"] == "destructive_script_hook"
    and (f["source"] == "pyproject.toml" or f["source"].startswith("pyproject.toml:"))
]
assert len(pyproj_hooks) >= 1, f"v1.7.0(T026/{rt}): expected destructive_script_hook referencing pyproject.toml, got {fw_pyproj_bad['findings']}"
assert "[REDACTED]" in fw_pyproj_bad_raw, f"v1.7.0(T026/{rt}): [REDACTED] marker missing in pyproject.toml finding: {fw_pyproj_bad_raw}"
assert (sk_pfx + "BashPyProjSecret123") not in fw_pyproj_bad_raw, f"v1.7.0(T026/{rt}): raw secret leaked in pyproject.toml finding: {fw_pyproj_bad_raw}"
fw_pyproj_clean = json.loads(fw_pyproj_clean_raw)
assert fw_pyproj_clean["status"] == "PASS" and fw_pyproj_clean["findings"] == [], f"v1.7.0(T026/{rt}): clean pyproject.toml failed: {fw_pyproj_clean}"

# T027: Expanded & IPv4-mapped IPv6 URLs across qa_check_url_safety & qa_gate0_firewall
for target_url, u_raw, fw_raw in zip(t27_blk_urls, t27_blk_u_raws, t27_blk_fw_raws):
    u_obj = json.loads(u_raw)
    assert (
        u_obj["status"] == "BLOCKED"
        and u_obj["mode"] == "DENIED"
        and u_obj["is_loopback"] is False
        and u_obj["url_passive_readonly_lock"] is True
        and u_obj["reason"] == "blocked_imds_or_link_local"
    ), f"v1.7.0(T027/{rt}/qa_check_url_safety): expected BLOCKED for {target_url}, got {u_obj}"
    fw_obj = json.loads(fw_raw)
    assert (
        fw_obj["status"] == "BLOCKED"
        and fw_obj["url_mode"] == "DENIED"
        and fw_obj["url_passive_readonly_lock"] is True
        and any(f["rule"] == "unsafe_url_target" for f in fw_obj["findings"])
    ), f"v1.7.0(T027/{rt}/qa_gate0_firewall): expected BLOCKED for {target_url}, got {fw_obj}"

for target_url, u_raw, fw_raw in zip(t27_loc_urls, t27_loc_u_raws, t27_loc_fw_raws):
    u_obj = json.loads(u_raw)
    assert (
        u_obj["status"] == "ALLOWED"
        and u_obj["mode"] == "LOCAL_ACTIVE_ALLOWED"
        and u_obj["is_loopback"] is True
        and u_obj["url_passive_readonly_lock"] is False
        and u_obj["reason"] == "loopback_allowed"
    ), f"v1.7.0(T027/{rt}/qa_check_url_safety): expected loopback ALLOWED for {target_url}, got {u_obj}"
    fw_obj = json.loads(fw_raw)
    assert (
        fw_obj["status"] == "PASS"
        and fw_obj["url_mode"] == "LOCAL_ACTIVE_ALLOWED"
        and fw_obj["url_passive_readonly_lock"] is False
        and fw_obj["findings"] == []
    ), f"v1.7.0(T027/{rt}/qa_gate0_firewall): expected loopback PASS for {target_url}, got {fw_obj}"
PY
done

# 6) qa_wait_endpoint_ready bounded poll_ms (250..5000) & poll_sec conversion (T025)
for _qa_pm_case in "50:0.250" "300:0.300" "9999:5.000" "abc:0.250"; do
  _qa_pm_in="${_qa_pm_case%%:*}"
  _qa_pm_exp="${_qa_pm_case#*:}"
  _qa_pm_sl="$( ( sleep() { printf '%s\n' "$1"; exit 0; }; curl() { printf '000'; }; qa_wait_endpoint_ready "http://127.0.0.1:9/health" 0 2 "$_qa_pm_in" ) | tr -d '\r' )"
  assert_eq "$_qa_pm_sl" "$_qa_pm_exp" "v1.7.0(T025/qa_wait_endpoint_ready): poll_ms=${_qa_pm_in} clamps to poll_sec=${_qa_pm_exp}"
done

# 7) v1.7.1 QA-001..QA-005 Symmetrical Hardening Regression Tests (Python, Node, Pure-POSIX)
echo "[Bash] Testing v1.7.1 QA-001..QA-005 (19-URL truth table, 1/3-BOM .env, GlobalConfigPaths seal parity, unset TMPDIR temp-fallback, qa_write_context_digest <= 24KB)..."
QA_V171_BASE="${QA_SANDBOX}/v171_hardening"
mkdir -p "${QA_V171_BASE}/bom1_cmt" "${QA_V171_BASE}/bom3_cmt" "${QA_V171_BASE}/bom3_db" "${QA_V171_BASE}/bom3_key" \
         "${QA_V171_BASE}/glob_cfg/rules" "${QA_V171_BASE}/glob_cfg/.specify/.worktrees/wt1" "${QA_V171_BASE}/glob_cfg/__pycache__" \
         "${QA_V171_BASE}/dig_sm" "${QA_V171_BASE}/dig_bg/src" "${QA_V171_BASE}/dig_wl"

_QA171_SK="sk_""live_""BashQa171Secret888"
printf '\357\273\277# DATABASE_URL=postgres://u:p@prod.example.com/db\nDATABASE_URL=postgres://dev:dev@localhost:5432/testdb\n' > "${QA_V171_BASE}/bom1_cmt/.env"
printf '\357\273\277\357\273\277\357\273\277# DATABASE_URL=postgres://u:p@prod.example.com/db\nDATABASE_URL=postgres://dev:dev@localhost:5432/testdb\n' > "${QA_V171_BASE}/bom3_cmt/.env"
printf '\357\273\277\357\273\277\357\273\277export DATABASE_URL=postgres://admin:Pass99@db.prod.example.com:5432/prod\n' > "${QA_V171_BASE}/bom3_db/.env"
printf '\357\273\277\357\273\277\357\273\277export STRIPE_KEY=%s\n' "${_QA171_SK}" > "${QA_V171_BASE}/bom3_key/.env"

# QA-003 GlobalConfigPaths fixture with .specify/.worktrees, *.pyc, mixed-case excluded dirs (Node_Modules, .Venv), junctions/symlinks, and config.json (T019)
mkdir -p "${QA_V171_BASE}/glob_cfg/Node_Modules" "${QA_V171_BASE}/glob_cfg/.Venv" "${QA_V171_BASE}/glob_ext_target"
printf '# Skill\n' > "${QA_V171_BASE}/glob_cfg/skill.md"
printf '# Rules\n' > "${QA_V171_BASE}/glob_cfg/rules/AGENTS.md"
printf '{"secret":"never-read"}\n' > "${QA_V171_BASE}/glob_cfg/config.json"
printf 'wt-temp\n' > "${QA_V171_BASE}/glob_cfg/.specify/.worktrees/wt1/state.txt"
printf 'pyc1' > "${QA_V171_BASE}/glob_cfg/helper.pyc"
printf 'pyc2' > "${QA_V171_BASE}/glob_cfg/__pycache__/mod.pyc"
printf 'mixed-case-nm-junk\n' > "${QA_V171_BASE}/glob_cfg/Node_Modules/junk.txt"
printf 'mixed-case-venv-junk\n' > "${QA_V171_BASE}/glob_cfg/.Venv/env.txt"
printf 'linked-ext-secret\n' > "${QA_V171_BASE}/glob_ext_target/linked_secret.txt"
_qa003_top_junc="${QA_V171_BASE}/glob_top_junc"
_qa003_sub_junc="${QA_V171_BASE}/glob_cfg/linked_sub"
_qa003_top_fsym="${QA_V171_BASE}/glob_top_file_sym"
_qa003_has_fsym=0
case "$(uname -s 2>/dev/null || echo POSIX)" in
  MINGW*|MSYS*|CYGWIN*)
    cmd.exe //c mklink //J "$(cygpath -w "$_qa003_sub_junc")" "$(cygpath -w "${QA_V171_BASE}/glob_ext_target")" >/dev/null 2>&1
    cmd.exe //c mklink //J "$(cygpath -w "$_qa003_top_junc")" "$(cygpath -w "${QA_V171_BASE}/glob_ext_target")" >/dev/null 2>&1
    if cmd.exe //c mklink "$(cygpath -w "$_qa003_top_fsym")" "$(cygpath -w "${QA_V171_BASE}/glob_ext_target/linked_secret.txt")" >/dev/null 2>&1 && [ -L "$_qa003_top_fsym" ]; then
      _qa003_has_fsym=1
    fi
    ;;
  *)
    ln -s "${QA_V171_BASE}/glob_ext_target" "$_qa003_sub_junc"
    ln -s "${QA_V171_BASE}/glob_ext_target" "$_qa003_top_junc"
    ln -s "${QA_V171_BASE}/glob_ext_target/linked_secret.txt" "$_qa003_top_fsym"
    _qa003_has_fsym=1
    ;;
esac
[ -L "$_qa003_sub_junc" ] && [ -L "$_qa003_top_junc" ] || { echo "ASSERT FAILED: QA-003 junctions/symlinks not created as -L" >&2; exit 1; }
_qa003_g_args=("${QA_V171_BASE}/glob_cfg" "$_qa003_top_junc")
_qa003_g_missing_args=("${QA_V171_BASE}/glob_cfg" "${QA_V171_BASE}/glob_nonexistent_slot1")
if [ "$_qa003_has_fsym" -eq 1 ]; then
  _qa003_g_args+=("$_qa003_top_fsym")
  _qa003_g_missing_args+=("${QA_V171_BASE}/glob_nonexistent_slot2")
fi

_qa003_py="$(QA_SEAL_RUNTIME=python qa_sut_seal "${QA_NONGIT_DIR}" "${_qa003_g_args[@]}" | tr -d '\r')"
_qa003_py_miss="$(QA_SEAL_RUNTIME=python qa_sut_seal "${QA_NONGIT_DIR}" "${_qa003_g_missing_args[@]}" | tr -d '\r')"
assert_eq "$_qa003_py" "$_qa003_py_miss" "v1.7.1(QA-003/T019): top-level junction/symlink emits GLOBAL|MISSING identically to missing path"
_qa003_px="$(QA_SEAL_RUNTIME=posix qa_sut_seal "${QA_NONGIT_DIR}" "${_qa003_g_args[@]}" | tr -d '\r')"
assert_eq "$_qa003_px" "$_qa003_py" "v1.7.1(QA-003/T019): GlobalConfigPaths POSIX seal matches Python (.specify/.worktrees + Node_Modules + .Venv + *.pyc + junctions + config.json)"
if [ "$HAS_NODE" -eq 1 ]; then
  _qa003_nd="$(QA_SEAL_RUNTIME=node qa_sut_seal "${QA_NONGIT_DIR}" "${_qa003_g_args[@]}" | tr -d '\r')"
  assert_eq "$_qa003_nd" "$_qa003_py" "v1.7.1(QA-003/T019): GlobalConfigPaths Node seal matches Python (.specify/.worktrees + Node_Modules + .Venv + *.pyc + junctions + config.json)"
fi
printf '{"secret":"mutated"}\n' > "${QA_V171_BASE}/glob_cfg/config.json"
printf 'mutated\n' > "${QA_V171_BASE}/glob_cfg/.specify/.worktrees/wt1/state.txt"
printf 'pyc_mut' > "${QA_V171_BASE}/glob_cfg/helper.pyc"
printf 'nm_mut\n' > "${QA_V171_BASE}/glob_cfg/Node_Modules/junk.txt"
printf 'venv_mut\n' > "${QA_V171_BASE}/glob_cfg/.Venv/env.txt"
printf 'linked_mut\n' > "${QA_V171_BASE}/glob_ext_target/linked_secret.txt"
assert_eq "$(QA_SEAL_RUNTIME=python qa_sut_seal "${QA_NONGIT_DIR}" "${_qa003_g_args[@]}" | tr -d '\r')" "$_qa003_py" "v1.7.1(QA-003/T019): Python seal unchanged after mutating excluded global files/dirs/junctions"
assert_eq "$(QA_SEAL_RUNTIME=posix qa_sut_seal "${QA_NONGIT_DIR}" "${_qa003_g_args[@]}" | tr -d '\r')" "$_qa003_py" "v1.7.1(QA-003/T019): POSIX seal unchanged after mutating excluded global files/dirs/junctions"
if [ "$HAS_NODE" -eq 1 ]; then
  assert_eq "$(QA_SEAL_RUNTIME=node qa_sut_seal "${QA_NONGIT_DIR}" "${_qa003_g_args[@]}" | tr -d '\r')" "$_qa003_py" "v1.7.1(QA-003/T019): Node seal unchanged after mutating excluded global files/dirs/junctions"
fi
rmdir "$_qa003_sub_junc" 2>/dev/null || rm -f "$_qa003_sub_junc"
rmdir "$_qa003_top_junc" 2>/dev/null || rm -f "$_qa003_top_junc"
[ "$_qa003_has_fsym" -eq 1 ] && rm -f "$_qa003_top_fsym"

# QA-004: unset TMPDIR temp-fallback emits host-accessible temp path on tracked-latest & bare non-Git repos
_qa004_tr="$(unset TMPDIR; qa_resolve_report_target "${QA_TRACKED_LATEST}" "qa004-tr" 0 1 "2026-12-30_120000" | tr -d '\r')"
_qa004_br="$(unset TMPDIR; qa_resolve_report_target "${QA_BARE_NONGIT}" "qa004-br" 0 1 "2026-12-30_120000" | tr -d '\r')"
"$PY_EXE" - "$_qa004_tr" "$_qa004_br" "$(uname -s 2>/dev/null || echo POSIX)" <<'PY'
import json, re, sys
tr_obj, br_obj = json.loads(sys.argv[1]), json.loads(sys.argv[2])
uname_s = sys.argv[3]
is_win_bash = any(uname_s.startswith(p) for p in ("MINGW", "MSYS", "CYGWIN"))
for lbl, obj, suf in (("tracked", tr_obj, "2026-12-30_120000_qa004-tr.md"), ("bare", br_obj, "2026-12-30_120000_qa004-br.md")):
    assert obj["mode"] == "temp-fallback" and obj["write_files"] is True and obj["write_latest"] is False and obj["latest_path"] is None and obj["workspace_clean"] is True, (lbl, obj)
    rp = obj["report_path"]
    assert rp.endswith(f"/speckit-qa/{suf}"), (lbl, obj)
    if is_win_bash:
        assert re.match(r"^[A-Za-z]:/.+/speckit-qa/", rp) and not rp.startswith("/tmp/"), f"v1.7.1(QA-004/{lbl}): expected host Windows path, got {rp}"
PY

# QA-005: Prepare normal (with addons/*/plugin.json, tests/ assertion delta, and 3-BOM VERSION — T017) & oversized Unicode-diff git repos for qa_write_context_digest
(
  cd "${QA_V171_BASE}/dig_sm"
  git init -q && git config user.name "QA" && git config user.email "qa@example.com"
  mkdir -p addons/speckit-graph tests
  printf '{"name":"demo","version":"1.7.0"}\n' > plugin.json
  printf '{"name":"speckit-graph","version":"1.7.0"}\n' > addons/speckit-graph/plugin.json
  printf 'echo setup\nassert x == 1\n' > tests/sample.sh
  git add plugin.json addons/speckit-graph/plugin.json tests/sample.sh && git commit -qm "init" && git tag v1.7.0
  printf '{"name":"demo","version":"1.7.1"}\n' > plugin.json
  printf '{"name":"speckit-graph","version":"1.7.1"}\n' > addons/speckit-graph/plugin.json
  printf '\357\273\277\357\273\277\357\273\2771.7.1\n' > VERSION
  printf 'echo setup\nAssert-True 1\nexpect(2).toBe(2)\n' > tests/sample.sh
  git add plugin.json addons/speckit-graph/plugin.json VERSION tests/sample.sh && git commit -qm "bump v1.7.1"
)
(
  cd "${QA_V171_BASE}/dig_bg"
  git init -q && git config user.name "QA" && git config user.email "qa@example.com"
  printf '{"name":"demo","version":"1.7.1"}\n' > plugin.json
  printf 'base\n' > src/base.txt
  git add plugin.json src/base.txt && git commit -qm "init" && git tag v1.7.0
)
"$PY_EXE" - "$(host_path "${QA_V171_BASE}/dig_bg/src")" <<'PY'
import os, sys
d = sys.argv[1]
for i in range(450):
    with open(os.path.join(d, f"module_{i:03d}_t\u1ec7p_vi\u1ec7t_long_artifact_name_for_budget.txt"), "w", encoding="utf-8", newline="\n") as fh:
        fh.write("data\n")
PY
_QA005_GATE="Gate 0 PASS | key=${_QA171_SK} | db=postgres://u:DigestDbPass88@prod.db/app"

# QA-001 (all 20 URLs in Contract § 1.2) + QA-002 (1/3-BOM .env) + QA-005 (qa_write_context_digest) across python, node, posix
_QA171_URLS=(
  "http://metadata.google.internal./computeMetadata/v1/"
  "http://0.0.0.0./"
  "http://0.1.2.3/"
  "http://0x00a9fea9fe/latest/meta-data/"
  "http://2852039167/"
  "http://0251.0376.0251.0376/"
  "http://169.254.43518/"
  "http://[::ffff:0.1.2.3]/"
  "http://127.0.0.1.:8080/"
  "http://localhost.:3000/"
  "http://0x7f000001/"
  "http://2130706433/"
  "http://08.0.0.1/"
  "http://256.0.0.1/"
  "http://0x100000000/"
  "http://169.254.65536/"
  "http://./"
  "http://.../"
  "http://.localhost/"
  "http://127..0.0.1/"
)
_QA171_RESULTS="${QA_V171_BASE}/qa171_results.tsv"
: > "${_QA171_RESULTS}"
for _u171 in "${_QA171_URLS[@]}"; do
  printf 'URL_SAFE\t%s\t%s\n' "$_u171" "$(qa_check_url_safety "$_u171" | tr -d '\r')" >> "${_QA171_RESULTS}"
done
for _qa_rt in "${_qa_fw_modes[@]}"; do
  for _u171 in "${_QA171_URLS[@]}"; do
    printf 'URL_FW\t%s\t%s\t%s\n' "$_qa_rt" "$_u171" "$(_qa_run_rt qa_gate0_firewall "${QA_FW_SAFE}" "$_u171" | tr -d '\r')" >> "${_QA171_RESULTS}"
  done
  printf 'BOM\t%s\tbom1\t%s\n' "$_qa_rt" "$(_qa_run_rt qa_gate0_firewall "${QA_V171_BASE}/bom1_cmt" | tr -d '\r')" >> "${_QA171_RESULTS}"
  printf 'BOM\t%s\tbom3\t%s\n' "$_qa_rt" "$(_qa_run_rt qa_gate0_firewall "${QA_V171_BASE}/bom3_cmt" | tr -d '\r')" >> "${_QA171_RESULTS}"
  printf 'BOM\t%s\tdb\t%s\n' "$_qa_rt" "$(_qa_run_rt qa_gate0_firewall "${QA_V171_BASE}/bom3_db" | tr -d '\r')" >> "${_QA171_RESULTS}"
  printf 'BOM\t%s\tkey\t%s\n' "$_qa_rt" "$(_qa_run_rt qa_gate0_firewall "${QA_V171_BASE}/bom3_key" | tr -d '\r')" >> "${_QA171_RESULTS}"
  # T017: Invoke qa_write_context_digest from PWD != repo_root to verify addons/*/plugin.json globbing, tests/ assertion delta, and BOM-stripped VERSION
  printf 'DIG\t%s\tsm\t%s\n' "$_qa_rt" "$( ( cd "${QA_V171_BASE}/dig_wl" && _qa_run_rt qa_write_context_digest "${QA_V171_BASE}/dig_sm" "${QA_V171_BASE}/dig_wl/${_qa_rt}_sm" "release" "v1.7.1" "" "${_QA005_GATE}" 24000 ) | tr -d '\r')" >> "${_QA171_RESULTS}"
  printf 'DIG\t%s\tbg\t%s\n' "$_qa_rt" "$( ( cd "${QA_V171_BASE}/dig_wl" && _qa_run_rt qa_write_context_digest "${QA_V171_BASE}/dig_bg" "${QA_V171_BASE}/dig_wl/${_qa_rt}_bg" "release" "v1.7.1" "" "${_QA005_GATE}" 24000 ) | tr -d '\r')" >> "${_QA171_RESULTS}"
  # T018: Refuse absolute, relative (PWD == repo_root), and ..-traversal paths inside SUT_SURFACE with 0 dirs created
  if _qa_run_rt qa_write_context_digest "${QA_V171_BASE}/dig_sm" "${QA_V171_BASE}/dig_sm/inside_abs_${_qa_rt}" >/dev/null 2>&1; then
    echo "ASSERT FAILED: v1.7.1(QA-005/${_qa_rt}): qa_write_context_digest must refuse absolute WorkloadDir inside SUT_SURFACE" >&2
    exit 1
  fi
  [ ! -e "${QA_V171_BASE}/dig_sm/inside_abs_${_qa_rt}" ] || { echo "ASSERT FAILED: v1.7.1(T018/${_qa_rt}): absolute SUT refusal created dir inside repo_root" >&2; exit 1; }
  printf 'SUT_REFUSE\t%s\tabs\tOK\n' "$_qa_rt" >> "${_QA171_RESULTS}"
  if ( cd "${QA_V171_BASE}/dig_sm" && _qa_run_rt qa_write_context_digest "${QA_V171_BASE}/dig_sm" "inside_rel_${_qa_rt}" >/dev/null 2>&1 ); then
    echo "ASSERT FAILED: v1.7.1(T018/${_qa_rt}): qa_write_context_digest must refuse relative WorkloadDir inside SUT_SURFACE" >&2
    exit 1
  fi
  [ ! -e "${QA_V171_BASE}/dig_sm/inside_rel_${_qa_rt}" ] || { echo "ASSERT FAILED: v1.7.1(T018/${_qa_rt}): relative SUT refusal created dir inside repo_root" >&2; exit 1; }
  printf 'SUT_REFUSE\t%s\trel\tOK\n' "$_qa_rt" >> "${_QA171_RESULTS}"
  if _qa_run_rt qa_write_context_digest "${QA_V171_BASE}/dig_sm" "${QA_V171_BASE}/dig_wl/../dig_sm/inside_trav_${_qa_rt}" >/dev/null 2>&1; then
    echo "ASSERT FAILED: v1.7.1(T018/${_qa_rt}): qa_write_context_digest must refuse ..-traversal WorkloadDir inside SUT_SURFACE" >&2
    exit 1
  fi
  [ ! -e "${QA_V171_BASE}/dig_sm/inside_trav_${_qa_rt}" ] || { echo "ASSERT FAILED: v1.7.1(T018/${_qa_rt}): ..-traversal SUT refusal created dir inside repo_root" >&2; exit 1; }
  printf 'SUT_REFUSE\t%s\ttrav\tOK\n' "$_qa_rt" >> "${_QA171_RESULTS}"
done

"$PY_EXE" - "$(host_path "${_QA171_RESULTS}")" "${_QA171_SK}" "${#_qa_fw_modes[@]}" "${_qa_fw_modes[*]}" <<'PY'
import json, pathlib, sys

tsv_path, live_key = sys.argv[1], sys.argv[2]
num_modes = int(sys.argv[3])
expected_modes = set(sys.argv[4].split())
assert num_modes >= 3 and len(expected_modes) == num_modes, f"T016: unexpected _qa_fw_modes ({num_modes}, {expected_modes})"
expected_urls = {
    "http://metadata.google.internal./computeMetadata/v1/": ("BLOCKED", "DENIED", False, True, "blocked_imds_or_link_local"),
    "http://0.0.0.0./": ("BLOCKED", "DENIED", False, True, "blocked_imds_or_link_local"),
    "http://0.1.2.3/": ("BLOCKED", "DENIED", False, True, "blocked_imds_or_link_local"),
    "http://0x00a9fea9fe/latest/meta-data/": ("BLOCKED", "DENIED", False, True, "blocked_imds_or_link_local"),
    "http://2852039167/": ("BLOCKED", "DENIED", False, True, "blocked_imds_or_link_local"),
    "http://0251.0376.0251.0376/": ("BLOCKED", "DENIED", False, True, "blocked_imds_or_link_local"),
    "http://169.254.43518/": ("BLOCKED", "DENIED", False, True, "blocked_imds_or_link_local"),
    "http://[::ffff:0.1.2.3]/": ("BLOCKED", "DENIED", False, True, "blocked_imds_or_link_local"),
    "http://127.0.0.1.:8080/": ("ALLOWED", "LOCAL_ACTIVE_ALLOWED", True, False, "loopback_allowed"),
    "http://localhost.:3000/": ("ALLOWED", "LOCAL_ACTIVE_ALLOWED", True, False, "loopback_allowed"),
    "http://0x7f000001/": ("ALLOWED", "LOCAL_ACTIVE_ALLOWED", True, False, "loopback_allowed"),
    "http://2130706433/": ("ALLOWED", "LOCAL_ACTIVE_ALLOWED", True, False, "loopback_allowed"),
    "http://08.0.0.1/": ("BLOCKED", "DENIED", False, True, "malformed_url"),
    "http://256.0.0.1/": ("BLOCKED", "DENIED", False, True, "malformed_url"),
    "http://0x100000000/": ("BLOCKED", "DENIED", False, True, "malformed_url"),
    "http://169.254.65536/": ("BLOCKED", "DENIED", False, True, "malformed_url"),
    "http://./": ("BLOCKED", "DENIED", False, True, "malformed_url"),
    "http://.../": ("BLOCKED", "DENIED", False, True, "malformed_url"),
    "http://.localhost/": ("BLOCKED", "DENIED", False, True, "malformed_url"),
    "http://127..0.0.1/": ("BLOCKED", "DENIED", False, True, "malformed_url"),
}
seen_safe = 0
seen_url_fw = 0
seen_bom = 0
seen_dig = 0
seen_sut_refuse = 0
modes_url_fw, modes_bom, modes_dig, modes_refuse = set(), set(), set(), set()
sm_digests = {}
for raw_ln in pathlib.Path(tsv_path).read_text(encoding="utf-8").splitlines():
    cols = raw_ln.split("\t")
    kind = cols[0]
    if kind == "URL_SAFE":
        seen_safe += 1
        u, obj = cols[1], json.loads(cols[2])
        st, mode, loop, lock, reason = expected_urls[u]
        assert (obj["status"], obj["mode"], obj["is_loopback"], obj["url_passive_readonly_lock"], obj["reason"]) == (st, mode, loop, lock, reason), f"v1.7.1(QA-001/qa_check_url_safety): {u} -> {obj}"
    elif kind == "URL_FW":
        seen_url_fw += 1
        rt, u, obj = cols[1], cols[2], json.loads(cols[3])
        modes_url_fw.add(rt)
        st, mode, loop, lock, reason = expected_urls[u]
        exp_fw_st = "BLOCKED" if st == "BLOCKED" else "PASS"
        assert obj["status"] == exp_fw_st and obj["url_mode"] == mode and obj["url_passive_readonly_lock"] is lock, f"v1.7.1(QA-001/{rt}/qa_gate0_firewall): {u} -> {obj}"
        if st == "BLOCKED":
            assert obj["findings"] and f"({reason})" in obj["findings"][0]["detail"], f"v1.7.1(QA-001/{rt}/reason): {u} -> {obj['findings']}"
    elif kind == "BOM":
        seen_bom += 1
        rt, bkind, jraw = cols[1], cols[2], cols[3]
        modes_bom.add(rt)
        obj = json.loads(jraw)
        if bkind in ("bom1", "bom3"):
            assert obj["status"] == "PASS" and obj["remote_uri_blocked"] is False and obj["findings"] == [], f"v1.7.1(QA-002/{rt}/{bkind}): {obj}"
        elif bkind == "db":
            assert obj["status"] == "BLOCKED" and obj["remote_uri_blocked"] is True, (rt, obj)
            det = obj["findings"][0]["detail"]
            assert "DATABASE_URL" in det and "\ufeff" not in det and "[REDACTED]" in jraw and "Pass99" not in jraw, (rt, obj)
        else:
            assert obj["status"] == "BLOCKED" and obj["remote_uri_blocked"] is True, (rt, obj)
            det = obj["findings"][0]["detail"]
            assert "STRIPE_KEY" in det and "\ufeff" not in det and "[REDACTED]" in jraw and live_key not in jraw, (rt, obj)
    elif kind == "DIG":
        seen_dig += 1
        rt, dkind, obj = cols[1], cols[2], json.loads(cols[3])
        modes_dig.add(rt)
        dp = pathlib.Path(obj["digest_path"])
        raw_b = dp.read_bytes()
        assert b"\xef\xbb\xbf" not in raw_b and b"\r" not in raw_b, f"v1.7.1(QA-005/T017/{rt}/{dkind}): BOM/CR found anywhere in digest"
        assert 0 < len(raw_b) <= 24000 and obj["byte_length"] == len(raw_b) and obj["secrets_redacted"] is True, (rt, dkind, obj)
        dtxt = raw_b.decode("utf-8")
        assert "[REDACTED]" in dtxt and live_key not in dtxt and "DigestDbPass88" not in dtxt, f"v1.7.1(QA-005/{rt}/{dkind}): secret leak"
        for hdr in ("## Session Identity", "## Git Tags & Manifests", "## Gate 0 & Gate 1 Summary", "## Working Tree & Diff Summary"):
            assert hdr in dtxt, f"v1.7.1(QA-005/{rt}/{dkind}): missing {hdr}"
        if dkind == "bg":
            assert obj["is_truncated"] is True and obj["truncation_marker"] == "[TRUNCATED_TO_24KB_BUDGET]" and dtxt.endswith("\n[TRUNCATED_TO_24KB_BUDGET]\n"), (rt, obj)
        else:
            assert obj["is_truncated"] is False and obj["truncation_marker"] is None, (rt, obj)
            assert "- plugin.json: 1.7.1" in dtxt, f"v1.7.1(T017/{rt}): missing plugin.json version"
            assert "- addons/speckit-graph/plugin.json: 1.7.1" in dtxt, f"v1.7.1(T017/{rt}): missing addons/speckit-graph/plugin.json when PWD != repo_root"
            assert "- VERSION: 1.7.1" in dtxt, f"v1.7.1(T017/{rt}): missing clean BOM-stripped VERSION"
            assert "- Test Assertion Delta: +2 / -1 assertion lines in tests/ (v1.7.0..HEAD)" in dtxt, f"v1.7.1(T017/{rt}): missing/wrong tests/ assertion delta in {dtxt!r}"
            sm_digests[rt] = raw_b
    elif kind == "SUT_REFUSE":
        seen_sut_refuse += 1
        modes_refuse.add(cols[1])
        assert cols[3] == "OK", cols
assert seen_safe == len(expected_urls), f"T016: Expected {len(expected_urls)} URL_SAFE rows, got {seen_safe}"
assert seen_url_fw == len(expected_urls) * num_modes, f"T016: Expected {len(expected_urls) * num_modes} URL_FW rows, got {seen_url_fw}"
assert seen_bom == 4 * num_modes, f"T016: Expected {4 * num_modes} BOM rows, got {seen_bom}"
assert seen_dig == 2 * num_modes, f"T016: Expected {2 * num_modes} DIG rows, got {seen_dig}"
assert seen_sut_refuse == 3 * num_modes, f"T016/T018: Expected {3 * num_modes} SUT_REFUSE rows, got {seen_sut_refuse}"
assert modes_url_fw == expected_modes and modes_bom == expected_modes and modes_dig == expected_modes and modes_refuse == expected_modes, (
    f"T016: mode coverage mismatch expected={expected_modes} url_fw={modes_url_fw} bom={modes_bom} dig={modes_dig} refuse={modes_refuse}"
)
ref_sm = sm_digests["python"]
for rt_k, b_val in sm_digests.items():
    assert b_val == ref_sm, f"v1.7.1(T017): sm digest mismatch between python and {rt_k}:\nPY={ref_sm.decode('utf-8')!r}\n{rt_k}={b_val.decode('utf-8')!r}"
PY
# 8) v1.7.2 QA-001, QA-002, QA-004, QA-005 Symmetrical Hardening Regression Tests (Python, Node, Pure-POSIX)
echo "[Bash] Testing v1.7.2 QA-001/002/004/005 (3-state hashing & streaming, fault-tolerant walks, redact-before-truncate UTF-8 GateSummary, ASCII secret boundaries)..."
QA_V172_BASE="${TMP_BASE}/qa_v172_hardening"
mkdir -p "${QA_V172_BASE}/files" "${QA_V172_BASE}/walk_ng/sub_ok" "${QA_V172_BASE}/walk_ng/restricted_dir" "${QA_V172_BASE}/dir_git" "${QA_V172_BASE}/dig_repo" "${QA_V172_BASE}/dig_wl" "${QA_V172_BASE}/sym_target"
printf 'v172 readable baseline\n' > "${QA_V172_BASE}/files/read.txt"
printf 'v172 locked payload\n' > "${QA_V172_BASE}/files/locked.txt"
printf 'v172 ext target\n' > "${QA_V172_BASE}/sym_target/t.txt"
mkdir -p "${QA_V172_BASE}/files/subdir"
printf 'inside dir\n' > "${QA_V172_BASE}/files/subdir/x.txt"
printf 'ok walk file\n' > "${QA_V172_BASE}/walk_ng/sub_ok/a.txt"
printf 'walk lock file\n' > "${QA_V172_BASE}/walk_ng/locked_walk.txt"
printf 'hidden in restricted dir\n' > "${QA_V172_BASE}/walk_ng/restricted_dir/secret.txt"
printf 'digest repo file\n' > "${QA_V172_BASE}/dig_repo/app.txt"
(
  cd "${QA_V172_BASE}/dir_git"
  git init -q && git config user.name "QA172" && git config user.email "qa172@example.com"
  printf 'tracked entry\n' > entry.txt
  printf 'anchor\n' > anchor.txt
  git add entry.txt anchor.txt && git commit -qm "init"
)
(
  cd "${QA_V172_BASE}/dig_repo"
  git init -q && git config user.name "QA172" && git config user.email "qa172@example.com"
  printf '{"name":"demo","version":"1.7.2"}\n' > plugin.json
  git add plugin.json app.txt && git commit -qm "init"
)
_qa172_fsym="${QA_V172_BASE}/files/fsym_link"
_qa172_has_fsym=0
case "$(uname -s 2>/dev/null || echo POSIX)" in
  MINGW*|MSYS*|CYGWIN*)
    if MSYS=winsymlinks:nativestrict ln -s "${QA_V172_BASE}/sym_target/t.txt" "$_qa172_fsym" 2>/dev/null && [ -L "$_qa172_fsym" ]; then
      _qa172_has_fsym=1
    elif cmd.exe //c mklink //J "$(cygpath -w "$_qa172_fsym")" "$(cygpath -w "${QA_V172_BASE}/sym_target")" >/dev/null 2>&1 </dev/null && [ -e "$_qa172_fsym" ]; then
      _qa172_has_fsym=1
    fi
    ;;
  *)
    ln -s "${QA_V172_BASE}/sym_target/t.txt" "$_qa172_fsym" && _qa172_has_fsym=1
    ;;
esac
_qa172_me_win=""
if [ "$IS_WIN_PY" -eq 1 ]; then
  _qa172_me_win="$(cmd.exe //c 'echo %USERDOMAIN%\%USERNAME%' </dev/null 2>/dev/null | tr -d '\r')"
fi
_qa172_bash_bin="$(command -v bash)"
if [ "$IS_WIN_PY" -eq 1 ]; then
  _qa172_bash_bin="$(host_path "$_qa172_bash_bin")"
fi
MSYS2_ARG_CONV_EXCL='*' "$PY_EXE" - \
  "$(host_path "${QA_V172_BASE}")" \
  "${QA_V172_BASE}" \
  "${QA_HELPERS_SH}" \
  "${QA_NO_NODE_PATH}" \
  "${QA_NO_PY_PATH}" \
  "${QA_POSIX_PATH}" \
  "${HAS_NODE}" \
  "${IS_WIN_PY}" \
  "${_qa172_has_fsym}" \
  "${_qa172_me_win}" \
  "${_qa172_bash_bin}" <<'PY'
import ctypes, hashlib, json, os, pathlib, re, shutil, subprocess, sys

base_h, base_p, qa_help, no_node_path, no_py_path, posix_path, has_node_s, is_win_s, has_fsym_s, me_win, bash_bin = sys.argv[1:12]
has_node = has_node_s == "1"
is_win = is_win_s == "1"
has_fsym = has_fsym_s == "1"
runtimes = [("python", no_node_path)] + ([("node", no_py_path)] if has_node else []) + [("posix", posix_path)]

def run_bash(script, rt_name, rt_path, *args):
    env = os.environ.copy()
    env["QA_SEAL_RUNTIME"] = rt_name
    env["PYTHONDONTWRITEBYTECODE"] = "1"
    p = subprocess.run(
        [bash_bin, "-c", 'export PATH="$1"; shift; ' + script, "_", rt_path, qa_help, *args],
        stdin=subprocess.DEVNULL,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        env=env,
        timeout=60,
    )
    return p.returncode, p.stdout, p.stderr

def open_win_handle(win_path, share_mode):
    k32 = ctypes.WinDLL("kernel32", use_last_error=True)
    k32.CreateFileW.restype = ctypes.c_void_p
    k32.CreateFileW.argtypes = [
        ctypes.c_wchar_p, ctypes.c_uint32, ctypes.c_uint32,
        ctypes.c_void_p, ctypes.c_uint32, ctypes.c_uint32, ctypes.c_void_p,
    ]
    k32.CloseHandle.argtypes = [ctypes.c_void_p]
    k32.CloseHandle.restype = ctypes.c_int
    h = k32.CreateFileW(win_path, 0xC0000000, share_mode, None, 3, 0x80, None)
    if h in (None, 0, -1, 0xFFFFFFFF, 0xFFFFFFFFFFFFFFFF):
        raise RuntimeError(f"CreateFileW(share={share_mode:#x}) failed for {win_path}: err={ctypes.get_last_error()}")
    return k32, h

def lock_exclusive_win(win_path):
    return open_win_handle(win_path, 0)

def is_readable_posix_locked(path_h):
    try:
        with open(path_h, "rb") as fh:
            fh.read(1)
        return True
    except OSError:
        return False

# --- QA-001: 3-state hashing & >64KB streaming ---
large_h = os.path.join(base_h, "files", "large.bin")
large_p = f"{base_p}/files/large.bin"
large_data = (b"0123456789ABCDEF" * 4375) + b"TAIL_V172!"
assert len(large_data) > 65536
pathlib.Path(large_h).write_bytes(large_data)
large_exp = hashlib.sha256(large_data).hexdigest().upper()

read_p = f"{base_p}/files/read.txt"
read_exp = hashlib.sha256(pathlib.Path(os.path.join(base_h, "files", "read.txt")).read_bytes()).hexdigest().upper()
missing_p = f"{base_p}/files/does_not_exist.txt"
subdir_p = f"{base_p}/files/subdir"
fsym_p = f"{base_p}/files/fsym_link"
locked_h = os.path.join(base_h, "files", "locked.txt")
locked_p = f"{base_p}/files/locked.txt"

# Verify _qa_sha256_file_posix directly on readable, >64KB, nonexistent, directory, symlink
for lbl, fpath, exp in (
    ("readable", read_p, read_exp),
    ("large64k", large_p, large_exp),
    ("missing", missing_p, "MISSING"),
    ("dir", subdir_p, "MISSING"),
):
    rc, out, err = run_bash('source "$1"; _qa_sha256_file_posix "$2"', "posix", posix_path, fpath)
    out_s = out.decode("utf-8").replace("\r", "")
    assert rc == 0 and err == b"" and out_s == exp, f"v1.7.2(QA-001/posix/{lbl}): rc={rc} out={out_s!r} exp={exp!r} err={err!r}"
if has_fsym:
    rc, out, err = run_bash('source "$1"; _qa_sha256_file_posix "$2"', "posix", posix_path, fsym_p)
    assert rc == 0 and err == b"" and out == b"MISSING", f"v1.7.2(QA-001/posix/symlink): rc={rc} out={out!r} err={err!r}"

# Cross-runtime seal check on >64KB file, missing, and symlink via GlobalConfigPaths
g_args_base = [large_p, missing_p]
if has_fsym:
    g_args_base.append(fsym_p)
seals_base = {}
for rt, rp in runtimes:
    rc, out, err = run_bash('source "$1"; qa_sut_seal "$2" "${@:3}"', rt, rp, f"{base_p}/dig_repo", *g_args_base)
    s = out.decode("utf-8").replace("\r", "").strip()
    assert rc == 0 and err == b"" and re.fullmatch(r"[0-9A-F]{64}", s), f"v1.7.2(QA-001/seal_base/{rt}): rc={rc} out={s!r} err={err!r}"
    seals_base[rt] = s
assert len(set(seals_base.values())) == 1, f"v1.7.2(QA-001): base seal mismatch {seals_base}"

# Symlink must equal missing slot identically across all runtimes
if has_fsym:
    g_args_miss = [large_p, missing_p, f"{base_p}/files/missing_slot2"]
    for rt, rp in runtimes:
        rc, out, err = run_bash('source "$1"; qa_sut_seal "$2" "${@:3}"', rt, rp, f"{base_p}/dig_repo", *g_args_miss)
        s = out.decode("utf-8").replace("\r", "").strip()
        assert rc == 0 and err == b"" and s == seals_base[rt], f"v1.7.2(QA-001/symlink_eq_missing/{rt}): {s} != {seals_base[rt]}"

# Tracked entry replaced by directory must yield MISSING identically to deleted entry across all 3 runtimes
dir_git_h = os.path.join(base_h, "dir_git")
dir_git_p = f"{base_p}/dir_git"
entry_h = os.path.join(dir_git_h, "entry.txt")
os.remove(entry_h)
seal_del = {}
for rt, rp in runtimes:
    rc, out, err = run_bash('source "$1"; qa_sut_seal "$2"', rt, rp, dir_git_p)
    s = out.decode("utf-8").replace("\r", "").strip()
    assert rc == 0 and err == b"" and re.fullmatch(r"[0-9A-F]{64}", s), f"v1.7.2(QA-001/git_del/{rt}): rc={rc} out={s!r} err={err!r}"
    seal_del[rt] = s
assert len(set(seal_del.values())) == 1, f"v1.7.2(QA-001/git_del): mismatch {seal_del}"
os.mkdir(entry_h)
for rt, rp in runtimes:
    rc, out, err = run_bash('source "$1"; qa_sut_seal "$2"', rt, rp, dir_git_p)
    s = out.decode("utf-8").replace("\r", "").strip()
    assert rc == 0 and err == b"" and s == seal_del[rt], f"v1.7.2(QA-001/git_dir_eq_missing/{rt}): {s} != {seal_del[rt]}"
os.rmdir(entry_h)

# Lock -> unlock -> delete transition check on all runtimes (Windows CreateFileW; POSIX chmod 000 if non-root)
locked_ok = False
k32 = None
handle = None
orig_mode = None
try:
    if is_win:
        k32, handle = lock_exclusive_win(locked_h)
        locked_ok = True
    else:
        orig_mode = os.stat(locked_h).st_mode
        os.chmod(locked_h, 0)
        if not is_readable_posix_locked(locked_h):
            locked_ok = True
    if locked_ok:
        rc, out, err = run_bash('source "$1"; _qa_sha256_file_posix "$2"', "posix", posix_path, locked_p)
        assert rc == 0 and err == b"" and out == b"UNREADABLE", f"v1.7.2(QA-001/posix/locked): rc={rc} out={out!r} err={err!r}"
        seal_locked = {}
        for rt, rp in runtimes:
            rc, out, err = run_bash('source "$1"; qa_sut_seal "$2" "$3"', rt, rp, f"{base_p}/dig_repo", locked_p)
            s = out.decode("utf-8").replace("\r", "").strip()
            assert rc == 0 and err == b"" and re.fullmatch(r"[0-9A-F]{64}", s), f"v1.7.2(QA-001/seal_locked/{rt}): rc={rc} out={s!r} err={err!r}"
            seal_locked[rt] = s
        assert len(set(seal_locked.values())) == 1, f"v1.7.2(QA-001/seal_locked): mismatch {seal_locked}"
    else:
        print("  [INFO] Skipping locked-file transition (privileged root can still read chmod 000)")
finally:
    if handle is not None:
        k32.CloseHandle(ctypes.c_void_p(handle))
        handle = None
    if orig_mode is not None and os.path.exists(locked_h):
        os.chmod(locked_h, orig_mode)

# Unlocked state
seal_unlocked = {}
for rt, rp in runtimes:
    rc, out, err = run_bash('source "$1"; qa_sut_seal "$2" "$3"', rt, rp, f"{base_p}/dig_repo", locked_p)
    s = out.decode("utf-8").replace("\r", "").strip()
    assert rc == 0 and err == b"" and re.fullmatch(r"[0-9A-F]{64}", s), f"v1.7.2(QA-001/seal_unlocked/{rt}): rc={rc} out={s!r} err={err!r}"
    seal_unlocked[rt] = s
assert len(set(seal_unlocked.values())) == 1, f"v1.7.2(QA-001/seal_unlocked): mismatch {seal_unlocked}"

# Deleted state
os.remove(locked_h)
seal_removed = {}
for rt, rp in runtimes:
    rc, out, err = run_bash('source "$1"; qa_sut_seal "$2" "$3"', rt, rp, f"{base_p}/dig_repo", locked_p)
    s = out.decode("utf-8").replace("\r", "").strip()
    assert rc == 0 and err == b"" and re.fullmatch(r"[0-9A-F]{64}", s), f"v1.7.2(QA-001/seal_removed/{rt}): rc={rc} out={s!r} err={err!r}"
    seal_removed[rt] = s
assert len(set(seal_removed.values())) == 1, f"v1.7.2(QA-001/seal_removed): mismatch {seal_removed}"
assert seal_unlocked["python"] != seal_removed["python"], "v1.7.2(QA-001): unlock->delete seal did not change"
if locked_ok:
    assert seal_locked["python"] != seal_unlocked["python"], "v1.7.2(QA-001): lock->unlock seal did not change"
    assert seal_locked["python"] != seal_removed["python"], "v1.7.2(QA-001): lock->delete seal did not change"

# Contract § 1.2 Row 3: Windows ReadWrite | Delete shared handle must hash identically to unlocked readable file
if is_win:
    read_h = os.path.join(base_h, "files", "read.txt")
    seal_read_unlocked = {}
    for rt, rp in runtimes:
        rc, out, err = run_bash('source "$1"; qa_sut_seal "$2" "$3"', rt, rp, f"{base_p}/dig_repo", read_p)
        s = out.decode("utf-8").replace("\r", "").strip()
        assert rc == 0 and err == b"" and re.fullmatch(r"[0-9A-F]{64}", s), f"v1.7.2(QA-001/shared_unlocked/{rt}): rc={rc} out={s!r} err={err!r}"
        seal_read_unlocked[rt] = s
    assert len(set(seal_read_unlocked.values())) == 1, f"v1.7.2(QA-001/shared_unlocked): mismatch {seal_read_unlocked}"
    k32_s, h_shared = open_win_handle(read_h, 0x07)
    try:
        rc, out, err = run_bash('source "$1"; _qa_sha256_file_posix "$2"', "posix", posix_path, read_p)
        out_s = out.decode("utf-8").replace("\r", "")
        assert rc == 0 and err == b"" and out_s == read_exp, f"v1.7.2(QA-001/posix/shared_rw_del): rc={rc} out={out_s!r} exp={read_exp!r} err={err!r}"
        seal_read_shared = {}
        for rt, rp in runtimes:
            rc, out, err = run_bash('source "$1"; qa_sut_seal "$2" "$3"', rt, rp, f"{base_p}/dig_repo", read_p)
            s = out.decode("utf-8").replace("\r", "").strip()
            assert rc == 0 and err == b"" and re.fullmatch(r"[0-9A-F]{64}", s), f"v1.7.2(QA-001/shared_rw_del/{rt}): rc={rc} out={s!r} err={err!r}"
            assert s == seal_read_unlocked[rt], f"v1.7.2(QA-001/shared_rw_del/{rt}): {s} != unlocked {seal_read_unlocked[rt]}"
            seal_read_shared[rt] = s
        assert len(set(seal_read_shared.values())) == 1, f"v1.7.2(QA-001/shared_rw_del): mismatch {seal_read_shared}"
    finally:
        k32_s.CloseHandle(ctypes.c_void_p(h_shared))

# --- QA-002: fault-tolerant NONGIT walk with locked file + unreadable subdirectory ---
walk_ng_p = f"{base_p}/walk_ng"
walk_lock_h = os.path.join(base_h, "walk_ng", "locked_walk.txt")
rdir_h = os.path.join(base_h, "walk_ng", "restricted_dir")
k32_w = None
h_walk = None
icacls_applied = False
rdir_orig_mode = None
try:
    if is_win:
        k32_w, h_walk = lock_exclusive_win(walk_lock_h)
        if me_win:
            ic_env = os.environ.copy()
            ic_env["MSYS2_ARG_CONV_EXCL"] = "*"
            p_ic = subprocess.run(["icacls", rdir_h, "/deny", f"{me_win}:(OI)(CI)(R,RX)"], stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.PIPE, env=ic_env)
            icacls_applied = (p_ic.returncode == 0)
    else:
        rdir_orig_mode = os.stat(rdir_h).st_mode
        os.chmod(rdir_h, 0)
        os.chmod(walk_lock_h, 0)
    walk_seals = {}
    for rt, rp in runtimes:
        rc, out, err = run_bash('source "$1"; qa_sut_seal "$2"', rt, rp, walk_ng_p)
        s = out.decode("utf-8").replace("\r", "").strip()
        assert rc == 0 and err == b"" and re.fullmatch(r"[0-9A-F]{64}", s), f"v1.7.2(QA-002/{rt}): rc={rc} out={s!r} err={err!r}"
        walk_seals[rt] = s
    assert len(set(walk_seals.values())) == 1, f"v1.7.2(QA-002): fault-tolerant walk seal mismatch {walk_seals}"
    if is_win:
        assert icacls_applied, "v1.7.2(QA-002): expected icacls /deny to succeed on Windows host"
finally:
    if h_walk is not None:
        k32_w.CloseHandle(ctypes.c_void_p(h_walk))
        h_walk = None
    if icacls_applied:
        ic_env = os.environ.copy()
        ic_env["MSYS2_ARG_CONV_EXCL"] = "*"
        subprocess.run(["icacls", rdir_h, "/remove:d", me_win], stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.PIPE, env=ic_env)
    if rdir_orig_mode is not None and os.path.exists(rdir_h):
        os.chmod(rdir_h, rdir_orig_mode)
    if not is_win and os.path.exists(walk_lock_h):
        os.chmod(walk_lock_h, 0o644)

# --- Contract § 1.2 Row 7: Git .specify/specs + GlobalConfigPaths unreadable subdir walks ---
dig_repo_h = os.path.join(base_h, "dig_repo")
dig_repo_p = f"{base_p}/dig_repo"
specs_root_h = os.path.join(dig_repo_h, "specs")
specs_rsub_h = os.path.join(specs_root_h, "001", "restricted_sub")
g_walk_h = os.path.join(base_h, "g_walk")
g_walk_p = f"{base_p}/g_walk"
g_rsub_h = os.path.join(g_walk_h, "restricted_g")
os.makedirs(specs_rsub_h, exist_ok=True)
pathlib.Path(os.path.join(specs_rsub_h, "hidden.txt")).write_bytes(b"hidden spec\n")
os.makedirs(g_rsub_h, exist_ok=True)
pathlib.Path(os.path.join(g_rsub_h, "hidden.txt")).write_bytes(b"hidden global\n")
pathlib.Path(os.path.join(g_walk_h, "ok.txt")).write_bytes(b"global ok\n")
row7_icacls = []
row7_modes = []
try:
    if is_win:
        assert me_win, "v1.7.2(QA-002/row7): expected non-empty Windows user identity"
        ic_env = os.environ.copy()
        ic_env["MSYS2_ARG_CONV_EXCL"] = "*"
        for d_target in (specs_rsub_h, g_rsub_h):
            p_ic = subprocess.run(
                ["icacls", d_target, "/deny", f"{me_win}:(OI)(CI)(R,RX)"],
                stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.PIPE, env=ic_env,
            )
            assert p_ic.returncode == 0, f"v1.7.2(QA-002/row7): icacls /deny failed for {d_target}: {p_ic.stderr!r}"
            row7_icacls.append(d_target)
    else:
        for d_target in (specs_rsub_h, g_rsub_h):
            row7_modes.append((d_target, os.stat(d_target).st_mode))
            os.chmod(d_target, 0)
    row7_seals = {}
    for rt, rp in runtimes:
        rc, out, err = run_bash('source "$1"; qa_sut_seal "$2" "$3"', rt, rp, dig_repo_p, g_walk_p)
        s = out.decode("utf-8").replace("\r", "").strip()
        assert rc == 0 and err == b"" and re.fullmatch(r"[0-9A-F]{64}", s), f"v1.7.2(QA-002/row7/{rt}): rc={rc} out={s!r} err={err!r}"
        row7_seals[rt] = s
    assert len(set(row7_seals.values())) == 1, f"v1.7.2(QA-002/row7): Git specs + GlobalConfigPaths walk mismatch {row7_seals}"
finally:
    if row7_icacls:
        ic_env = os.environ.copy()
        ic_env["MSYS2_ARG_CONV_EXCL"] = "*"
        for d_target in row7_icacls:
            subprocess.run(
                ["icacls", d_target, "/remove:d", me_win],
                stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.PIPE, env=ic_env,
            )
    for d_target, m_orig in row7_modes:
        if os.path.exists(d_target):
            os.chmod(d_target, m_orig)
    if os.path.exists(specs_root_h):
        shutil.rmtree(specs_root_h)

# --- F001: attribute-lookup access-denied parity (attr_deny_parent/inside.txt, config.json, no_such.txt) ---
attr_deny_h = os.path.join(base_h, "attr_deny_parent")
attr_deny_p = f"{base_p}/attr_deny_parent"
unlocked_cfg_dir_h = os.path.join(base_h, "unlocked_cfg")
unlocked_cfg_dir_p = f"{base_p}/unlocked_cfg"
os.makedirs(attr_deny_h, exist_ok=True)
os.makedirs(unlocked_cfg_dir_h, exist_ok=True)
attr_inside_h = os.path.join(attr_deny_h, "inside.txt")
attr_cfg_h = os.path.join(attr_deny_h, "config.json")
attr_nosuch_h = os.path.join(attr_deny_h, "no_such.txt")
unlocked_cfg_h = os.path.join(unlocked_cfg_dir_h, "config.json")
attr_inside_p = f"{attr_deny_p}/inside.txt"
attr_cfg_p = f"{attr_deny_p}/config.json"
attr_nosuch_p = f"{attr_deny_p}/no_such.txt"
unlocked_cfg_p = f"{unlocked_cfg_dir_p}/config.json"
pathlib.Path(attr_inside_h).write_bytes(b"attr-deny-inside-v172\n")
pathlib.Path(attr_cfg_h).write_bytes(b'{"secret":"attr-denied"}\n')
pathlib.Path(unlocked_cfg_h).write_bytes(b'{"secret":"unlocked"}\n')
f001_icacls_applied = False
f001_orig_mode = None
f001_active = False
try:
    if is_win:
        assert me_win, "v1.7.2(F001): expected non-empty Windows user identity"
        ic_env = os.environ.copy()
        ic_env["MSYS2_ARG_CONV_EXCL"] = "*"
        p_f1 = subprocess.run(
            ["icacls", attr_deny_h, "/deny", f"{me_win}:(OI)(CI)(F)"],
            stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.PIPE, env=ic_env,
        )
        assert p_f1.returncode == 0, f"v1.7.2(F001): icacls /deny failed: {p_f1.stderr!r}"
        f001_icacls_applied = True
        f001_active = True
    else:
        f001_orig_mode = os.stat(attr_deny_h).st_mode
        os.chmod(attr_deny_h, 0)
        try:
            os.lstat(attr_inside_h)
            f001_active = False
        except PermissionError:
            f001_active = True
    if f001_active:
        rc, out, err = run_bash('source "$1"; _qa_sha256_file_posix "$2"', "posix", posix_path, attr_inside_p)
        assert rc == 0 and err == b"" and out == b"UNREADABLE", f"v1.7.2(F001/posix/inside): rc={rc} out={out!r} err={err!r}"
        if is_win:
            rc, out, err = run_bash('source "$1"; _qa_sha256_file_posix "$2"', "posix", posix_path, attr_nosuch_p)
            assert rc == 0 and err == b"" and out == b"MISSING", f"v1.7.2(F001/posix/no_such): rc={rc} out={out!r} err={err!r}"
        f1_all = {}
        f1_in = {}
        f1_no = {}
        f1_cfg_deny = {}
        f1_cfg_ok = {}
        for rt, rp in runtimes:
            rc, out, err = run_bash('source "$1"; qa_sut_seal "$2" "$3" "$4" "$5"', rt, rp, dig_repo_p, attr_inside_p, attr_cfg_p, attr_nosuch_p)
            s_all = out.decode("utf-8").replace("\r", "").strip()
            assert rc == 0 and err == b"" and re.fullmatch(r"[0-9A-F]{64}", s_all), f"v1.7.2(F001/all/{rt}): rc={rc} out={s_all!r} err={err!r}"
            f1_all[rt] = s_all

            rc, out, err = run_bash('source "$1"; qa_sut_seal "$2" "$3"', rt, rp, dig_repo_p, attr_inside_p)
            s_in = out.decode("utf-8").replace("\r", "").strip()
            assert rc == 0 and err == b"" and re.fullmatch(r"[0-9A-F]{64}", s_in), f"v1.7.2(F001/in/{rt}): rc={rc} out={s_in!r} err={err!r}"
            f1_in[rt] = s_in

            rc, out, err = run_bash('source "$1"; qa_sut_seal "$2" "$3"', rt, rp, dig_repo_p, attr_nosuch_p)
            s_no = out.decode("utf-8").replace("\r", "").strip()
            assert rc == 0 and err == b"" and re.fullmatch(r"[0-9A-F]{64}", s_no), f"v1.7.2(F001/no/{rt}): rc={rc} out={s_no!r} err={err!r}"
            f1_no[rt] = s_no

            rc, out, err = run_bash('source "$1"; qa_sut_seal "$2" "$3"', rt, rp, dig_repo_p, attr_cfg_p)
            s_cd = out.decode("utf-8").replace("\r", "").strip()
            assert rc == 0 and err == b"" and re.fullmatch(r"[0-9A-F]{64}", s_cd), f"v1.7.2(F001/cfg_deny/{rt}): rc={rc} out={s_cd!r} err={err!r}"
            f1_cfg_deny[rt] = s_cd

            rc, out, err = run_bash('source "$1"; qa_sut_seal "$2" "$3"', rt, rp, dig_repo_p, unlocked_cfg_p)
            s_co = out.decode("utf-8").replace("\r", "").strip()
            assert rc == 0 and err == b"" and re.fullmatch(r"[0-9A-F]{64}", s_co), f"v1.7.2(F001/cfg_ok/{rt}): rc={rc} out={s_co!r} err={err!r}"
            f1_cfg_ok[rt] = s_co

            assert s_cd == s_co, f"v1.7.2(F001/{rt}): attr_deny_parent/config.json ({s_cd}) != unlocked_cfg/config.json ({s_co})"
            if is_win:
                assert s_in != s_no, f"v1.7.2(F001/{rt}): seal(inside.txt) == seal(no_such.txt) ({s_in})"
        assert len(set(f1_all.values())) == 1, f"v1.7.2(F001/all): mismatch {f1_all}"
        assert len(set(f1_in.values())) == 1, f"v1.7.2(F001/in): mismatch {f1_in}"
        assert len(set(f1_no.values())) == 1, f"v1.7.2(F001/no): mismatch {f1_no}"
        assert len(set(f1_cfg_deny.values())) == 1, f"v1.7.2(F001/cfg_deny): mismatch {f1_cfg_deny}"
        assert len(set(f1_cfg_ok.values())) == 1, f"v1.7.2(F001/cfg_ok): mismatch {f1_cfg_ok}"
    else:
        print("  [INFO] Skipping F001 attribute-deny check (privileged root bypasses chmod 000)")
finally:
    if f001_icacls_applied:
        ic_env = os.environ.copy()
        ic_env["MSYS2_ARG_CONV_EXCL"] = "*"
        subprocess.run(
            ["icacls", attr_deny_h, "/remove:d", me_win],
            stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.PIPE, env=ic_env,
        )
    if f001_orig_mode is not None and os.path.exists(attr_deny_h):
        os.chmod(attr_deny_h, 0o755)

# --- Contract § 1.2 Row 9 / QA-REV-004: find fallback without -iname/-ipath ---
ci_prune_h = os.path.join(base_h, "ci_prune")
ci_prune_p = f"{base_p}/ci_prune"
for rel_f, content in (
    ("keep.txt", b"keep me\n"),
    (os.path.join("Node_Modules", "junk.txt"), b"nm junk\n"),
    (os.path.join(".Venv", "env.txt"), b"venv junk\n"),
    (os.path.join(".Specify", ".Worktrees", "wt", "state.txt"), b"wt junk\n"),
):
    full_f = os.path.join(ci_prune_h, rel_f)
    os.makedirs(os.path.dirname(full_f), exist_ok=True)
    pathlib.Path(full_f).write_bytes(content)
ci_seals = {}
for rt, rp in runtimes:
    rc, out, err = run_bash('source "$1"; qa_sut_seal "$2"', rt, rp, ci_prune_p)
    s = out.decode("utf-8").replace("\r", "").strip()
    assert rc == 0 and err == b"" and re.fullmatch(r"[0-9A-F]{64}", s), f"v1.7.2(QA-REV-004/{rt}): rc={rc} out={s!r} err={err!r}"
    ci_seals[rt] = s
assert len(set(ci_seals.values())) == 1, f"v1.7.2(QA-REV-004): ci_prune seal mismatch {ci_seals}"
rc, out, err = run_bash(
    'find() { case " $* " in *" -iname "*|*" -ipath "*) return 1 ;; esac; command find "$@"; }; source "$1"; qa_sut_seal "$2"',
    "posix", posix_path, ci_prune_p,
)
s_fb = out.decode("utf-8").replace("\r", "").strip()
assert rc == 0 and err == b"" and s_fb == ci_seals["python"], (
    f"v1.7.2(QA-REV-004/posix_find_fallback): rc={rc} out={s_fb!r} exp={ci_seals['python']!r} err={err!r}"
)

# --- QA-005 + F003: explicit ASCII identifier boundaries (all 7 Contract § 4.2 cases + empty + multiline trailing LF + BSD-sed shim) ---
bsd_sed_shim = (
    'sed() {\n'
    '  local _in\n'
    '  _in="$(mktemp "${TMPDIR:-/tmp}/bsd-sed-XXXXXX")"\n'
    '  cat > "$_in"\n'
    '  if [ -s "$_in" ] && [ -n "$(tail -c 1 "$_in")" ]; then\n'
    '    printf \'\\n\' >> "$_in"\n'
    '  fi\n'
    '  command sed "$@" < "$_in"\n'
    '  local _rc=$?\n'
    '  rm -f "$_in"\n'
    '  return $_rc\n'
    '}\n'
)
d_ch = "\u0111"
a_ch = "\u0103"
e_ch = "\u00ea"
ghp1 = "gh" + "p_" + "A1b2C3d4E5f6G7h8I9j0K1l2"
ghp2 = "gh" + "p_" + "Z9y8X7w6V5u4T3s2R1q0P9o8"
sk = "sk" + "_live_" + "TestKey99887766"
akia = "AK" + "IA" + "IOSFODNN7EXAMPLE"
qa005_cases = [
    (d_ch + ghp1, d_ch + "[REDACTED]"),
    (ghp1 + a_ch, "[REDACTED]" + a_ch),
    (e_ch + sk + d_ch, e_ch + "[REDACTED]" + d_ch),
    (ghp1 + " " + ghp2, "[REDACTED] [REDACTED]"),
    (sk + " " + akia, "[REDACTED] [REDACTED]"),
    ("my_" + ghp1 + "_id", "my_" + ghp1 + "_id"),
    ("prefix" + akia + "suffix", "prefix" + akia + "suffix"),
    ("", ""),
    ("line1 " + ghp1 + "\nline2\n", "line1 [REDACTED]\nline2\n"),
]
for idx, (inp, exp) in enumerate(qa005_cases, 1):
    outs = {}
    for rt, rp in runtimes:
        rc, out, err = run_bash('source "$1"; qa_redact_secrets "$2"', rt, rp, inp)
        s = out.decode("utf-8")
        assert rc == 0 and err == b"" and b"\r" not in out, f"v1.7.2(QA-005/F003/case{idx}/{rt}): rc={rc} out={out!r} err={err!r}"
        assert s == exp, f"v1.7.2(QA-005/F003/case{idx}/{rt}): got {s!r} exp {exp!r}"
        outs[rt] = s
    rc_b, out_b, err_b = run_bash(bsd_sed_shim + 'source "$1"; qa_redact_secrets "$2"', "posix", posix_path, inp)
    s_b = out_b.decode("utf-8")
    assert rc_b == 0 and err_b == b"" and b"\r" not in out_b, f"v1.7.2(F003/bsd-sed/case{idx}): rc={rc_b} out={out_b!r} err={err_b!r}"
    assert s_b == exp, f"v1.7.2(F003/bsd-sed/case{idx}): got {s_b!r} exp {exp!r}"
    outs["posix_bsdsed"] = s_b
    assert len(set(outs.values())) == 1, f"v1.7.2(QA-005/F003/case{idx}): mismatch {outs}"

# --- Contract § 4.1: qa_gate0_firewall .env* ASCII-boundary parity ---
env_vn_bad_h = os.path.join(base_h, "env_vn_bad")
env_vn_bad_p = f"{base_p}/env_vn_bad"
env_ascii_ok_h = os.path.join(base_h, "env_ascii_ok")
env_ascii_ok_p = f"{base_p}/env_ascii_ok"
os.makedirs(env_vn_bad_h, exist_ok=True)
os.makedirs(env_ascii_ok_h, exist_ok=True)
pathlib.Path(os.path.join(env_vn_bad_h, ".env")).write_text(f"NOTE={d_ch}{sk}{d_ch}\n", encoding="utf-8", newline="\n")
pathlib.Path(os.path.join(env_ascii_ok_h, ".env")).write_text(
    f"SAFE_KEY=my_{ghp1}_id\nSAFE_URI=my_postgres://u:p@db.example.com/app\n",
    encoding="utf-8",
    newline="\n",
)
for rt, rp in runtimes:
    rc, out, err = run_bash('source "$1"; qa_gate0_firewall "$2"', rt, rp, env_vn_bad_p)
    out_s = out.decode("utf-8").replace("\r", "").strip()
    assert rc == 0 and err == b"", f"v1.7.2(QA-005/env_vn_bad/{rt}): rc={rc} err={err!r} out={out_s!r}"
    obj = json.loads(out_s)
    assert (
        obj["status"] == "BLOCKED"
        and obj["remote_uri_blocked"] is True
        and any(f["rule"] == "live_credential_detected" for f in obj["findings"])
    ), f"v1.7.2(QA-005/env_vn_bad/{rt}): unexpected firewall result {obj}"
    assert "[REDACTED]" in out_s and sk not in out_s, f"v1.7.2(QA-005/env_vn_bad/{rt}): redaction failed {out_s!r}"

    rc, out, err = run_bash('source "$1"; qa_gate0_firewall "$2"', rt, rp, env_ascii_ok_p)
    out_s = out.decode("utf-8").replace("\r", "").strip()
    assert rc == 0 and err == b"", f"v1.7.2(QA-005/env_ascii_ok/{rt}): rc={rc} err={err!r} out={out_s!r}"
    obj = json.loads(out_s)
    assert (
        obj["status"] == "PASS"
        and obj["remote_uri_blocked"] is False
        and obj["findings"] == []
    ), f"v1.7.2(QA-005/env_ascii_ok/{rt}): unexpected firewall result {obj}"

# --- QA-004 + F002: redact-before-truncate UTF-8-byte GateSummary pipeline (incl. exact 3,000-byte boundary & BSD-sed shim) ---
gate_long = (d_ch * 1491) + " postgres://u:StraddlePass99@db.example.com/app " + ghp1 + (" tail" * 10)
gate_short = (d_ch * 1470) + " " + ghp1 + " tail"
gate_exact_3000 = (d_ch * 1494) + " " + ghp1 + "!"
for lbl, gs, expect_trunc, exact_len in (
    ("long", gate_long, True, None),
    ("short", gate_short, False, None),
    ("exact3000", gate_exact_3000, False, 3000),
):
    digs = {}
    for rt, rp in runtimes:
        wl_p = f"{base_p}/dig_wl/{rt}_{lbl}"
        rc, out, err = run_bash(
            'source "$1"; qa_write_context_digest "$2" "$3" "repo" "HEAD" "" "$4" 24000',
            rt, rp, f"{base_p}/dig_repo", wl_p, gs,
        )
        assert rc == 0 and err == b"", f"v1.7.2(QA-004/F002/{lbl}/{rt}): rc={rc} err={err!r} out={out!r}"
        obj = json.loads(out.decode("utf-8").strip())
        dp = pathlib.Path(obj["digest_path"])
        raw_b = dp.read_bytes()
        assert len(raw_b) <= 24000 and b"\xef\xbb\xbf" not in raw_b and b"\r" not in raw_b, f"v1.7.2(QA-004/F002/{lbl}/{rt}): budget/BOM/CR violation len={len(raw_b)}"
        txt = raw_b.decode("utf-8")
        assert "StraddlePass99" not in txt and "A1b2C3d4" not in txt, f"v1.7.2(QA-004/F002/{lbl}/{rt}): secret leaked"
        sec = txt.split("## Gate 0 & Gate 1 Summary\n", 1)[1].split("\n\n## Working Tree & Diff Summary", 1)[0]
        if expect_trunc:
            assert "\n... [gate_summary_truncated]" in sec, f"v1.7.2(QA-004/{lbl}/{rt}): missing truncation notice"
            body = sec.split("\n... [gate_summary_truncated]", 1)[0]
            assert len(body.encode("utf-8")) <= 3000, f"v1.7.2(QA-004/{lbl}/{rt}): summary body > 3000 bytes ({len(body.encode('utf-8'))})"
        else:
            assert "[REDACTED]" in sec and "... [gate_summary_truncated]" not in sec, f"v1.7.2(QA-004/F002/{lbl}/{rt}): expected [REDACTED] without truncation: {sec[-80:]!r}"
            if exact_len is not None:
                assert "[REDACTED]!" in sec, f"v1.7.2(F002/{lbl}/{rt}): missing [REDACTED]!"
                assert len(sec.encode("utf-8")) == exact_len, f"v1.7.2(F002/{lbl}/{rt}): expected exact {exact_len} bytes, got {len(sec.encode('utf-8'))}"
            else:
                assert len(sec.encode("utf-8")) <= 3000, f"v1.7.2(QA-004/{lbl}/{rt}): short summary > 3000 bytes"
        digs[rt] = raw_b
    # Pure-POSIX BSD-sed trailing-newline simulator parity
    wl_bsd_p = f"{base_p}/dig_wl/bsdsed_{lbl}"
    rc_b, out_b, err_b = run_bash(
        bsd_sed_shim + 'source "$1"; qa_write_context_digest "$2" "$3" "repo" "HEAD" "" "$4" 24000',
        "posix", posix_path, f"{base_p}/dig_repo", wl_bsd_p, gs,
    )
    assert rc_b == 0 and err_b == b"", f"v1.7.2(F002/bsd-sed/{lbl}): rc={rc_b} err={err_b!r} out={out_b!r}"
    obj_b = json.loads(out_b.decode("utf-8").strip())
    digs["posix_bsdsed"] = pathlib.Path(obj_b["digest_path"]).read_bytes()
    ref = digs["python"]
    for rt, val in digs.items():
        assert val == ref, f"v1.7.2(QA-004/F002/{lbl}): byte mismatch python vs {rt}:\nPY={ref!r}\n{rt}={val!r}"
PY
[ "$_qa172_has_fsym" -eq 1 ] && { rmdir "$_qa172_fsym" 2>/dev/null || rm -f "$_qa172_fsym"; }


echo "[Bash] Testing v1.7.2 repo-wide .gitattributes, UTF-8 no-BOM LF, zero static secrets, locked 9 core SHA-256 hashes, v1.5.1 parity, 15-skill caps, and /speckit-qa + Bridge Rule 5 contracts..."
"$PY_EXE" - "$(host_path "${REPO_ROOT}")" "$(host_path "${TMP_BASE}")" <<'PY'
import hashlib, json, pathlib, re, subprocess, sys

repo = pathlib.Path(sys.argv[1])
tmp_base = pathlib.Path(sys.argv[2])

# AUD-001: .gitattributes exists and enforces * text=auto eol=lf
ga = repo / ".gitattributes"
assert ga.is_file(), "AUD-001: root .gitattributes must exist"
ga_txt = ga.read_text(encoding="utf-8")
assert re.search(r"^\*\s+text=auto\s+eol=lf\r?$", ga_txt, re.M), "AUD-001: .gitattributes must enforce '* text=auto eol=lf'"

proc = subprocess.run(["git", "-C", str(repo), "ls-files", "--cached", "--others", "--exclude-standard", "-z"], stdout=subprocess.PIPE, check=True)
tracked = sorted(set(p for p in proc.stdout.decode("utf-8").split("\0") if p))
if ".gitattributes" not in tracked:
    tracked.append(".gitattributes")
assert len(tracked) >= 38, f"Expected >= 38 repo files (tracked + non-excluded untracked), found {len(tracked)}"
assert not any(pathlib.Path(rel).name == "mcp_config.json" for rel in tracked), "v1.7.2: 0 mcp_config.json files allowed in repo"
stale_pat = re.compile(r"(?<!\d)(?:1\.3\.[012]|1\.4\.0|1\.5\.0|1\.6\.(?:10|[0-9])|1\.7\.[01])(?!\d)")
# FR-009: Token-bounded SemVer unit assertions (v1.7.2 valid, v1.5.1 upstream, v1.7.1..1.3.0 stale)
for valid_sample in ('"version": "1.7.2"', "SpecKit Plus v1.7.2", "(v1.7.2)", 'metadata.version: "1.5.1"'):
    assert not stale_pat.search(valid_sample), f"FR-009(VER-VALID): token-bounded stale_pat false-matched {valid_sample!r}"
for stale_sample in ('"version": "1.7.1"', "SpecKit Plus v1.7.1", "(v1.7.1)", '"version": "1.7.0"', "SpecKit Plus v1.7.0", "(v1.7.0)", '"version": "1.6.10"', "SpecKit Plus v1.6.10", '"version": "1.6.9"', "SpecKit Plus v1.6.9", '"version": "1.6.1"', "SpecKit Plus v1.6.1", "v1.5.0", "1.4.0", "1.3.2"):
    assert stale_pat.search(stale_sample), f"FR-009(VER-STALE): token-bounded stale_pat failed to reject {stale_sample!r}"
# FR-010 (Contract § 5.4): Zero contiguous static live-key secret-scanner literals across all 38 tracked files
secret_pat = re.compile(
    "(?:"
    + ("sk" + "_live_") + "[A-Za-z0-9_]{6,}|"
    + ("sk" + "_test_") + "[A-Za-z0-9_]{6,}|"
    + ("rk" + "_live_") + "[A-Za-z0-9_]{6,}|"
    + "gh[pousr]_[A-Za-z0-9_]{8,}|"
    + ("github" + "_pat_") + "[A-Za-z0-9_]{8,}|"
    + ("AK" + "IA") + "[0-9A-Z]{8,}|"
    + ("AS" + "IA") + "[0-9A-Z]{8,}|"
    + "xox[baprs]-[0-9A-Za-z-]{8,}|"
    + ("eyJhb" + "Gci") + "[A-Za-z0-9_.-]{10,}|"
    + ("BEG" + "IN ") + "[A-Z ]*PRIVATE KEY)"
)
for rel in tracked:
    fp = repo / rel
    raw = fp.read_bytes()
    assert b"\xef\xbb\xbf" not in raw, f"UTF-8 BOM found in {rel}"
    txt = raw.decode("utf-8")
    assert b"\r" not in raw, f"CR/CRLF found in {rel}"
    assert not secret_pat.search(txt), f"v1.7.2(FR-010): Static live-key secret-scanner literal found in {rel}"
    if fp.name not in ("Verify-SpecKitPlus.ps1", "verify_bash.sh"):
        assert not stale_pat.search(txt), f"Stale 1.3.x/1.4.0/1.5.0/1.6.0-1.6.10/1.7.0/1.7.1 version found in {rel}"

# Exact locked LF SHA-256 hashes of the 9 core SKILL.md files (v1.5.1 + speckit_plus_version: 1.7.2)
expected_core_hashes = {
    "speckit-analyze":      "B2D0683B583EC93C10187161ADBE468E80E4DE4D22AB53EAE47071DAE4F04752",
    "speckit-checklist":    "19F7C1FC28B01F5BE867789A7D575ED712BA9A772C5F7DE5901B839E5BEDA728",
    "speckit-clarify":      "1E38BDEACE21ED700403BDA606888D669902E9C7DD439EEE4FAF6EAEF7189318",
    "speckit-constitution": "02010E76108D9B7ED703310989C675582AD96260C4D199A9A6B795FB30E9563E",
    "speckit-converge":     "AB7A8048A5EAB38A3F5EB973AAC6FDED43A0A8DD4DBF84739FA414BBDA31B6F7",
    "speckit-implement":    "5153ED05462317FF7DB3630C0F3107D348EFFBB21FFA6C4365DE20CD29C30D24",
    "speckit-plan":         "A702675ACB02F2AC79547DEEA809239F1C31D852795375475A8C1D4D18F991DD",
    "speckit-specify":      "E38EEAB1331BC9ACBDFBDF9794A07DBE623CF01134EED7BBF3970C67A5AFA84B",
    "speckit-tasks":        "284400E0C43B20B9A293225D53162A34929FD1F0363A5122D1C79A3FD06E657B",
}
for name, exp_sha in expected_core_hashes.items():
    sf = repo / "skills" / name / "SKILL.md"
    act_sha = hashlib.sha256(sf.read_bytes()).hexdigest().upper()
    assert act_sha == exp_sha, f"AUD-024: {name}/SKILL.md SHA-256 mismatch: {act_sha} != {exp_sha}"
    txt = sf.read_text(encoding="utf-8")
    assert re.search(r'version:\s*"1\.5\.1"', txt), f"{name}: missing version 1.5.1"
    assert re.search(r'speckit_plus_version:\s*"1\.7\.2"', txt), f"{name}: missing speckit_plus_version 1.7.2"
    assert "--script py" in txt and "Windows PowerShell 5.1" in txt, f"{name}: missing --script py or PS 5.1 notice"

# 15-skill < 24,000 B cap + speckit-qa < 19,500 B + AUD-010 checklist < 22,500 B + NEW-164-008 autoloop < 22,700 B + rules/AGENTS.md < 24,000 B
skill_files = sorted(list((repo / "skills").glob("*/SKILL.md")) + list((repo / "addons").glob("*/skills/*/SKILL.md")))
assert len(skill_files) == 15, f"Expected 15 SKILL.md files, found {len(skill_files)}"
for sf in skill_files:
    raw = sf.read_bytes()
    assert len(raw) < 24000, f"{sf} total bytes {len(raw)} >= 24000"
    if sf.parent.name == "speckit-qa":
        assert len(raw) < 19500, f"v1.7.0: speckit-qa/SKILL.md total bytes {len(raw)} >= 19500"
    if sf.parent.name == "speckit-checklist":
        assert len(raw) < 22500, f"AUD-010: speckit-checklist/SKILL.md {len(raw)} >= 22500"
    if sf.parent.name == "speckit-autoloop":
        assert len(raw) < 22700, f"NEW-164-008: speckit-autoloop/SKILL.md {len(raw)} >= 22700"
    txt = raw.decode("utf-8")
    m = re.match(r"^---\r?\n.*?\r?\n---\r?\n(.*)$", txt, re.S)
    assert m is not None, f"{sf} missing YAML frontmatter"
    body_bytes = len(m.group(1).encode("utf-8"))
    assert body_bytes < 24000, f"{sf} body bytes {body_bytes} >= 24000"
    if sf.parent.name == "speckit-qa":
        assert body_bytes < 19500, f"v1.7.0: speckit-qa/SKILL.md body bytes {body_bytes} >= 19500"

agents_raw = (repo / "rules/AGENTS.md").read_bytes()
assert len(agents_raw) < 24000, f"v1.7.0: rules/AGENTS.md {len(agents_raw)} >= 24000"
root_manifest = json.loads((repo / "plugin.json").read_text(encoding="utf-8"))
assert root_manifest["version"] == "1.7.2", f"plugin.json version != 1.7.2: {root_manifest['version']}"
assert any("/speckit-qa" in str(p) for p in root_manifest.get("suggestedPrompts", [])), "plugin.json missing /speckit-qa in suggestedPrompts"
graph_manifest = json.loads((repo / "addons/speckit-graph/plugin.json").read_text(encoding="utf-8"))
assert graph_manifest["version"] == "1.7.2", f"addons/speckit-graph/plugin.json version != 1.7.2"

# AUD-011/012/020/021/024/026/027/028/032 + v1.7.0 /speckit-qa & Bridge Rule 5 contract assertions
analyze_txt = (repo / "skills/speckit-analyze/SKILL.md").read_text(encoding="utf-8")
assert "SPECIFY_FEATURE_NO_PERSIST=1" in analyze_txt and '$env:SPECIFY_FEATURE_NO_PERSIST = "1"' in analyze_txt
assert re.search(r"/speckit-implement.*`/speckit-team-implement`.*`/speckit-autoloop`", analyze_txt)
checklist_txt = (repo / "skills/speckit-checklist/SKILL.md").read_text(encoding="utf-8")
assert re.search(r"^   - plan\.md: Technical details, dependencies\r?$", checklist_txt, re.M)
assert "```powershell" in checklist_txt and "(matching the host OS if multiple exist)" in checklist_txt
converge_txt = (repo / "skills/speckit-converge/SKILL.md").read_text(encoding="utf-8")
assert re.search(r"/speckit-implement.*`/speckit-team-implement`.*`/speckit-autoloop`", converge_txt)
assert "read-only `/speckit-qa`" in converge_txt and "never recommend further implementation commands when `converged`" in converge_txt
agents_txt = agents_raw.decode("utf-8")
assert "v1.7.2" in agents_txt and "without altering any core SKILL.md file" not in agents_txt and "--addon-only" in agents_txt
assert "index.json.corrupt" in agents_txt and "- **Related Feature**:" in agents_txt
assert re.search(r"tasks_appended.*`/speckit-autoloop`", agents_txt) and re.search(r"open_tasks_pending.*`/speckit-autoloop`", agents_txt)
assert "## Rule 5: QA Session Report Intake" in agents_txt and "qa_sessions/" in agents_txt and "read-only" in agents_txt and "/speckit-qa" in agents_txt and "preserving Rule 2's ban on recommending further *implementation* commands when `converged`" in agents_txt
council_txt = (repo / "skills/speckit-council/SKILL.md").read_text(encoding="utf-8")
assert "Bound Feature: Unbound" in council_txt and re.search(r"council-product.*if spawned", council_txt)
assert re.search(r'version:\s*"1\.7\.2"', council_txt) and "qa_sessions/" in council_txt and "read-only" in council_txt
discuss_txt = (repo / "skills/speckit-discuss/SKILL.md").read_text(encoding="utf-8")
assert "Bound Feature: Unbound" in discuss_txt
assert re.search(r'version:\s*"1\.7\.2"', discuss_txt) and "qa_sessions/" in discuss_txt and "read-only" in discuss_txt

# v1.7.0 /speckit-qa SKILL.md & qa-protocol.md contract assertions (4 modes, 6 domains, contract-conditional gates, 4-state verdicts, hooks, POSIX sed hygiene)
qa_skill_txt = (repo / "skills/speckit-qa/SKILL.md").read_text(encoding="utf-8")
assert re.search(r'version:\s*"1\.7\.2"', qa_skill_txt), "speckit-qa/SKILL.md missing version 1.7.2"
for tok in (
    "team", "dogfood", "watch", "repro",
    "web-frontend", "backend-api-data", "cli-library-script", "ai-skill-plugin-mcp", "mobile-data-generic", "docs-content-research",
    "https://antigravity.google/", "SPECIFY_FEATURE_NO_PERSIST=1", "REL-170-001",
    "PASS", "FAIL", "SKIP", "BLOCKED", "PASS_WITH_SKIPS",
    "hooks.before_qa", "hooks.after_qa",
):
    assert tok in qa_skill_txt, f"v1.7.0: speckit-qa/SKILL.md missing required token {tok!r}"
qa_proto_txt = (repo / "skills/speckit-qa/references/qa-protocol.md").read_text(encoding="utf-8")
qa_bash_blocks = re.findall(r"^```(?:bash|sh)\r?\n(.*?)^```[ \t]*\r?$", qa_proto_txt, re.S | re.M)
assert len(qa_bash_blocks) >= 2, f"v1.7.0: expected >= 2 bash blocks in qa-protocol.md, found {len(qa_bash_blocks)}"
for bi, blk in enumerate(qa_bash_blocks, 1):
    joined = re.sub(r"\\\n[ \t]*", " ", blk)
    for ln in joined.splitlines():
        if re.search(r"(?:^|[\s;|])sed\b", ln):
            assert not re.search(r"[/#][gp]*I[gp]*(?=['\";\s]|$)", ln), f"v1.7.0: GNU-only sed I/Ig/Ip flag found in qa-protocol.md bash block {bi}: {ln}"
qa_ps_blocks = re.findall(r"^```powershell\r?\n(.*?)^```[ \t]*\r?$", qa_proto_txt, re.S | re.M)
assert len(qa_ps_blocks) >= 2, f"v1.7.0: expected >= 2 powershell blocks in qa-protocol.md, found {len(qa_ps_blocks)}"
for pi, pblk in enumerate(qa_ps_blocks, 1):
    assert all(ord(ch) <= 127 for ch in pblk), f"v1.7.2: non-ASCII character found in qa-protocol.md powershell block {pi}"
assert "SpecKit QA Protocol Reference (`v1.7.2`)" in qa_proto_txt, "v1.7.2: qa-protocol.md missing v1.7.2 header"
assert "REL-170-001" in qa_proto_txt and "Phantom / Mismatched Release Gate" in qa_proto_txt, "v1.7.1: REL-170-001 phantom-release BLOCKED contract missing"
for q5_tok in ("qa-context-digest.md", "CONTEXT_DIGEST_PATH", "24,000", "250", "40,000", "EnableWriteTools=false", 'Model="inherit"', "flash_lite", "Write-QaContextDigest", "qa_write_context_digest"):
    assert q5_tok in qa_skill_txt, f"v1.7.1(QA-005): speckit-qa/SKILL.md missing {q5_tok!r}"
    assert q5_tok in qa_proto_txt, f"v1.7.1(QA-005): qa-protocol.md missing {q5_tok!r}"
pt_blocks = re.findall(r"^#### Prompt Template [1-4].*?(?=^#### Prompt Template |^---|\Z)", qa_proto_txt, re.S | re.M)
assert len(pt_blocks) == 4, f"v1.7.1(QA-005): expected 4 Prompt Templates in qa-protocol.md, found {len(pt_blocks)}"
for pt_i, pt_txt in enumerate(pt_blocks, 1):
    assert "250" in pt_txt and "40,000" in pt_txt and 'Model="inherit"' in pt_txt, f"v1.7.1(QA-005): Prompt Template {pt_i} missing read-budget/model rules"
assert "CONTEXT_DIGEST_PATH" in pt_blocks[0] and "CONTEXT_DIGEST_PATH" in pt_blocks[1], "v1.7.1(QA-005): Prompt Templates 1 & 2 missing CONTEXT_DIGEST_PATH"
assert "EnableWriteTools=false" in pt_blocks[1] and "EnableWriteTools=false" in pt_blocks[3], "v1.7.1(QA-005): Prompt Templates 2 & 4 missing EnableWriteTools=false"

# v1.7.2 QA-003, FR-006, QA-REV-004, QA-REV-005 doc & contract assertions
expected_global_targets = (
    "~/.gemini/config/skills", "~/.gemini/config/plugins", "~/.agents/skills",
    "~/.codex/AGENTS.md", "~/.codex/skills", "~/.claude/skills",
    "~/.claude/rules", "~/.cursor/skills", "~/.cursor/rules",
)
bare_global_root_re = re.compile(r"~/\.(?:gemini|codex|claude|cursor)(?!/)")
qa_skill_l59 = qa_skill_txt.split("\n")[58]
qa_proto_l22 = qa_proto_txt.split("\n")[21]
for lbl, gline in (('SKILL.md:59', qa_skill_l59), ('qa-protocol.md:22', qa_proto_l22)):
    for gdst in expected_global_targets:
        assert gdst in gline, f'v1.7.2(QA-003): {lbl} missing scoped target {gdst!r}'
    assert not bare_global_root_re.search(gline), f'v1.7.2(QA-003): {lbl} lists bare top-level host root: {gline!r}'

# FR-006: incremental write-and-execute batching + ban on staged-but-unexecuted probe scripts
assert "small incremental batches" in qa_skill_txt and "staged-but-unexecuted probe scripts" in qa_skill_txt, "v1.7.2(FR-006): speckit-qa/SKILL.md missing qa-challenger incremental batching guard"
sec51_m = re.search(r"^### 5\.1 .*?(?=^### 5\.2 |\Z)", qa_proto_txt, re.S | re.M)
assert sec51_m is not None, "v1.7.2(FR-006): qa-protocol.md section 5.1 missing"
assert "small incremental batches" in sec51_m.group(0) and "staged-but-unexecuted probe scripts" in sec51_m.group(0), "v1.7.2(FR-006): qa-protocol.md 5.1 missing qa-challenger batching guard"
assert "small incremental batches" in pt_blocks[0] and "staged-but-unexecuted probe scripts" in pt_blocks[0], "v1.7.2(FR-006): Prompt Template 1 missing qa-challenger batching guard"
assert "EnableWriteTools=false" in qa_skill_txt and "EnableWriteTools=false" in qa_proto_txt, "v1.7.2(FR-006): EnableWriteTools=false missing"
assert "250" in qa_skill_txt and "40,000" in qa_skill_txt and 'Model="inherit"' in qa_skill_txt, "v1.7.2(FR-006): SKILL.md read-budget/model tokens missing"

# QA-REV-004: POSIX find case-insensitive probe + fallback
assert "find . -prune -iname '*' -ipath '*'" in qa_proto_txt, "v1.7.2(QA-REV-004): qa-protocol.md missing case-insensitive find probe"
assert "-name" in qa_proto_txt and "-path" in qa_proto_txt, "v1.7.2(QA-REV-004): qa-protocol.md missing -name/-path fallback"

# QA-REV-005: hygiene checks (zero urllib.parse, generic specs/001-example-feature in section 6.1)
assert "urllib.parse" not in qa_proto_txt, "v1.7.2(QA-REV-005): unused urllib.parse still present in qa-protocol.md"
assert "004-v170-speckit-qa" not in qa_proto_txt, "v1.7.2(QA-REV-005): stale 004-v170-speckit-qa reference still present in qa-protocol.md"
sec61_m = re.search(r"^### 6\.1 .*?(?=^### 6\.2 |^## |\Z)", qa_proto_txt, re.S | re.M)
assert sec61_m is not None and "specs/001-example-feature" in sec61_m.group(0), "v1.7.2(QA-REV-005): qa-protocol.md 6.1 missing specs/001-example-feature"

# v1.6.7/v1.6.8: Constitution impact assessment, Section 2/7 templates, council roles, Rule 1 /speckit-constitution non-binding bridge & README parity
discuss_tpl = (repo / "skills/speckit-discuss/references/brief-template.md").read_text(encoding="utf-8")
council_tpl = (repo / "skills/speckit-council/references/council-brief-template.md").read_text(encoding="utf-8")
council_roles = (repo / "skills/speckit-council/references/agent-roles-and-briefs.md").read_text(encoding="utf-8")
for lbl, tpl, expected_cmd in (
    ("brief-template.md", discuss_tpl, "/speckit-constitution Read .specify/discussions/<YYYYMMDD-HHMMSS>-<slug>.md"),
    ("council-brief-template.md", council_tpl, "/speckit-constitution Read .specify/discussions/council-<YYYYMMDD-HHMMSS>-<slug>.md"),
):
    assert "Constitution Status & Alignment" in tpl and "Constitution Action" in tpl and "Proposed Constitution Principles / Amendments" in tpl, f"v1.6.8: {lbl} missing Section 2 Constitution fields"
    assert expected_cmd in tpl and "/speckit-constitution Read .specify/discussions/latest.md" not in tpl, f"v1.6.8: {lbl} missing concrete Section 7 /speckit-constitution prompt"
    c_pos = tpl.find("/speckit-constitution Read .specify/discussions/")
    s_pos = tpl.find("/speckit-specify Read .specify/discussions/")
    assert c_pos >= 0 and s_pos > c_pos, f"v1.6.8: {lbl} must place /speckit-constitution before /speckit-specify"
assert "absent_or_template" in discuss_txt and "Constitution Action" in discuss_txt and "Step 1 (Run First) -> `/speckit-constitution`" in discuss_txt and "Constitution Action: None" in discuss_txt
assert "absent_or_template" in council_txt and "Constitution & Governance Impact" in council_txt and "Step 1 (Run First) -> `/speckit-constitution`" in council_txt and "Constitution Action: None" in council_txt
assert "unfilled template" in council_roles and "[GOVERNANCE / CONSTITUTION UPDATE]" in council_roles and "candidates for .specify/memory/constitution.md" in council_roles
assert "- **On `/speckit-constitution`**:" in agents_txt and "Constitution Action" in agents_txt and "Never bind `CANDIDATE_BRIEF` to a `feature_directory`" in agents_txt and "never modify `.specify/feature.json` during `/speckit-constitution`" in agents_txt
readme_en_txt = (repo / "README.md").read_text(encoding="utf-8")
readme_vi_txt = (repo / "README.vi.md").read_text(encoding="utf-8")
assert 'Constitution["/speckit-constitution (constitution.md)"]' in readme_en_txt and "Constitution Action: None | Create | Amend" in readme_en_txt
assert 'Constitution["/speckit-constitution (constitution.md)"]' in readme_vi_txt and "Constitution Action: None | Create | Amend" in readme_vi_txt

# AUD-024: Functional Priority 1 & Priority 2 index.json brief reuse simulation
sim_dir = tmp_base / "v132_r5_bash_sim"
(sim_dir / ".specify/discussions").mkdir(parents=True, exist_ok=True)
(sim_dir / "specs/001-feature-a").mkdir(parents=True, exist_ok=True)
(sim_dir / "specs/002-feature-b").mkdir(parents=True, exist_ok=True)
arch = ".specify/discussions/20261129-060000-auth.md"
for rel in (arch, "specs/001-feature-a/discussion.md", "specs/002-feature-b/discussion.md"):
    (sim_dir / rel).write_text("# Brief: Auth\n", encoding="utf-8")
idx_path = sim_dir / ".specify/discussions/index.json"
idx_path.write_text(json.dumps({
    "latest": arch,
    "entries": [
        {"slug": "auth", "topic": "Auth", "file": arch, "feature_directory": "specs/001-feature-a"},
        {"slug": "002-feature-b", "topic": "Auth", "file": "specs/002-feature-b/discussion.md", "feature_directory": "specs/002-feature-b"},
    ]
}, indent=2) + "\n", encoding="utf-8")
loaded = json.loads(idx_path.read_text(encoding="utf-8"))
ea = next(e for e in loaded["entries"] if e["feature_directory"] == "specs/001-feature-a")
eb = next(e for e in loaded["entries"] if e["feature_directory"] == "specs/002-feature-b")
assert (sim_dir / ea["file"]).is_file() and eb["file"] == "specs/002-feature-b/discussion.md" and (sim_dir / eb["file"]).is_file()

graph_skill_txt = (repo / "addons/speckit-graph/skills/speckit-graph/SKILL.md").read_text(encoding="utf-8")
graph_proto_txt = (repo / "addons/speckit-graph/skills/speckit-graph/references/graph-protocol.md").read_text(encoding="utf-8")
assert "1.5.0" not in graph_skill_txt, "NEW-002: speckit-graph SKILL.md contains stale 1.5.0"
assert "1.5.0" not in graph_proto_txt, "NEW-002: graph-protocol.md contains stale 1.5.0"
ct_fn_m = re.search(r"speckit_graph_code_tasks_sha256\(\)\s*\{.*?\n\}", graph_proto_txt, re.S)
assert ct_fn_m is not None, "NEW-164-005: speckit_graph_code_tasks_sha256 definition missing in graph-protocol.md"
assert '_speckit_graph_maybe_fs_path "$1"' in ct_fn_m.group(0), "NEW-164-005: speckit_graph_code_tasks_sha256 must use _speckit_graph_maybe_fs_path on $1"
assert '_speckit_graph_fs_path "$1"' not in ct_fn_m.group(0), "NEW-164-005: speckit_graph_code_tasks_sha256 must NOT use _speckit_graph_fs_path on $1"
assert "uv tool install graphifyy" in graph_skill_txt
assert "two 'y's" in graph_skill_txt and "two `y`s" in graph_skill_txt
assert "Automatic Hook Invocation" in graph_skill_txt and "Direct Interactive" in graph_skill_txt
assert "NEVER silently install `graphifyy`" in graph_skill_txt
assert "check_prerequisites.py" in graph_skill_txt and "check-prerequisites.*" not in graph_skill_txt
assert re.search(r"hooks\s+<on\s*\\?\|\s*off\s*\\?\|\s*status>", graph_skill_txt) and "INVALID_GRAPH_HOOK_ACTION" in graph_skill_txt
assert "before_plan" in graph_skill_txt and "after_tasks" in graph_skill_txt and "after_converge" in graph_skill_txt and "INVALID_GRAPH_PATH" in graph_skill_txt
auto_skill_txt = (repo / "skills/speckit-autoloop/SKILL.md").read_text(encoding="utf-8")
assert "--graph" in auto_skill_txt and "code_tasks_sha256" in auto_skill_txt and "audit_mutation_violation" in auto_skill_txt and "hooks.after_autoloop" in auto_skill_txt
assert re.search(r'version:\s*"1\.7\.2"', auto_skill_txt) and "read-only `/speckit-qa`" in auto_skill_txt and "never suggesting further implementation" in auto_skill_txt
for doc_rel in ("addons/speckit-graph/README.md", "README.md", "README.vi.md"):
    doc_txt = (repo / doc_rel).read_text(encoding="utf-8")
    assert "uv tool install graphifyy" in doc_txt, f"{doc_rel} missing uv tool install graphifyy"
    assert "v1.7.2" in doc_txt and "v1.5.1" in doc_txt and "hooks" in doc_txt and "before_plan" in doc_txt and "after_tasks" in doc_txt, f"{doc_rel} missing v1.7.2/v1.5.1/backbone hooks docs"
assert "self-gated" in (repo / "addons/speckit-graph/README.md").read_text(encoding="utf-8")
PY

echo "[Bash] Testing AUD-031+NEW-006 static bash -n syntax validation across all 15 SKILL.md, references/*.md, and scripts..."
bash -n "${REPO_ROOT}/install.sh"
bash -n "${REPO_ROOT}/tests/verify_bash.sh"
"$PY_BIN" - "$(host_path "${REPO_ROOT}")" "$(host_path "${TMP_BASE}")" <<'PY'
import pathlib, re, sys, textwrap

repo = pathlib.Path(sys.argv[1])
tmp_dir = pathlib.Path(sys.argv[2]) / "ast_sh_blocks"
tmp_dir.mkdir(parents=True, exist_ok=True)
refs = sorted(set(
    list(repo.glob("skills/*/SKILL.md"))
    + list(repo.glob("addons/*/skills/*/SKILL.md"))
    + list(repo.glob("skills/*/references/*.md"))
    + list(repo.glob("addons/*/skills/*/references/*.md"))
))
assert len(refs) >= 22, f"NEW-006/v1.7.0: expected >= 22 SKILL.md + references/*.md files, found {len(refs)}"
count = 0
for rf in refs:
    txt = rf.read_text(encoding="utf-8")
    for idx, m in enumerate(re.finditer(r"^([ \t]*)```(?:bash|sh)\r?\n(.*?)^\1```[ \t]*\r?$", txt, re.S | re.M), 1):
        count += 1
        code = textwrap.dedent(m.group(2)).replace("\r\n", "\n")
        out_f = tmp_dir / f"{count:03d}_{rf.parent.name}_{rf.stem}_{idx}.sh"
        out_f.write_text(code, encoding="utf-8", newline="\n")
assert count >= 32, f"NEW-006/v1.7.0: expected >= 32 fenced bash/sh blocks across SKILL.md + references/*.md, found {count}"
PY
for sh_blk in "${TMP_BASE}/ast_sh_blocks/"*.sh; do
  bash -n "$sh_blk"
done

# AUD-024: Optional live specify-cli --script py smoke test
if command -v specify >/dev/null 2>&1; then
  echo "[Bash] Testing AUD-024 optional live specify init --script py smoke test..."
  PY_SPEC_DIR="${TMP_BASE}/py_e2e_bash"
  mkdir -p "${PY_SPEC_DIR}"
  (
    cd "${PY_SPEC_DIR}"
    specify init --here --force --non-interactive --ignore-agent-tools --integration agy --script py >/dev/null
    mkdir -p specs/001-demo
    printf '{"feature_directory":"specs/001-demo"}' > .specify/feature.json
    printf '# Plan\n' > specs/001-demo/plan.md
    if "$PY_BIN" .specify/scripts/python/check_prerequisites.py --json --require-spec --template checklist-template >/dev/null 2>&1; then
      echo "ASSERT FAILED: check_prerequisites.py --require-spec should fail when spec.md is missing" >&2
      exit 1
    fi
    printf '# Spec\n' > specs/001-demo/spec.md
    printf '# Data Model\n## User\n- email: string max 254\n' > specs/001-demo/data-model.md
    printf '# Tasks\n- [ ] T001 Implement User.email per data-model.md\n' > specs/001-demo/tasks.md
    "$PY_BIN" .specify/scripts/python/check_prerequisites.py --json --require-spec --template checklist-template >/dev/null
    "$PY_BIN" .specify/scripts/python/setup_tasks.py --json >/dev/null
    "$PY_BIN" .specify/scripts/python/setup_plan.py --json >/dev/null
    "$PY_BIN" .specify/scripts/python/resolve_template.py spec-template --json >/dev/null
  )
else
  echo "[INFO] Skipping live specify init --script py smoke test (specify not on PATH)."
fi

# AUD-031: Optional live graphify CLI smoke test
if command -v graphify >/dev/null 2>&1; then
  echo "[Bash] Testing AUD-031 optional live graphify CLI smoke test..."
  G_LIVE_SH="${TMP_BASE}/graphify_live_sh"
  mkdir -p "${G_LIVE_SH}/src" "${G_LIVE_SH}/specs/001-live"
  printf 'def add(a, b):\n    return a + b\n' > "${G_LIVE_SH}/src/math_util.py"
  printf 'from math_util import add\ndef run():\n    return add(1, 2)\n' > "${G_LIVE_SH}/src/app.py"
  printf '## Phase 1\n- [ ] T001 Update `src/math_util.py`\n' > "${G_LIVE_SH}/specs/001-live/tasks.md"
  (
    cd "${G_LIVE_SH}"
    graphify extract . --code-only >/dev/null
    [ -f "graphify-out/graph.json" ]
    live_s="$(speckit_graph_local_scout "graphify-out/graph.json" "." "add math" "" | tr -d '\r')"
    live_i="$(speckit_graph_local_impact "graphify-out/graph.json" "specs/001-live/tasks.md" "" "" "." "" | tr -d '\r')"
    "$PY_EXE" -c 'import json,sys; s=json.loads(sys.argv[1]); i=json.loads(sys.argv[2]); assert s["backend"]=="local_graph_json"; assert s["code_node_count"]>=2; assert "src/math_util.py" in i["target_files"]' "$live_s" "$live_i"
  )
else
  echo "[INFO] Skipping live graphify CLI smoke test (graphify not on PATH)."
fi

# AUD-009/AUD-024: Optional agy plugin validate --strict
AGY_BIN=""
if command -v agy >/dev/null 2>&1; then
  AGY_BIN="$(command -v agy)"
elif [ -n "${LOCALAPPDATA:-}" ] && command -v cygpath >/dev/null 2>&1; then
  AGY_CAND="$(cygpath -u "${LOCALAPPDATA}")/agy/bin/agy.EXE"
  if [ -x "$AGY_CAND" ]; then AGY_BIN="$AGY_CAND"; fi
fi
if [ -n "$AGY_BIN" ]; then
  echo "[Bash] Running agy plugin validate --strict (${AGY_BIN})..."
  "$AGY_BIN" plugin validate --strict "$(host_path "${REPO_ROOT}")"
  "$AGY_BIN" plugin validate --strict "$(host_path "${REPO_ROOT}/addons/speckit-graph")"
  "$AGY_BIN" plugin validate --strict "$(host_path "${INST_ADDON}/plugins/speckit-bridge")"
  "$AGY_BIN" plugin validate --strict "$(host_path "${G_INST_SH}/cfg_ag[v1.6]/plugins/speckit-graph")"
else
  echo "[WARN] Skipping agy validate (agy CLI not found)"
fi

echo "[Bash] ALL SPECKIT PLUS v1.7.2 BASH VERIFICATION CHECKS PASSED!"
