#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ORCH_MD="${REPO_ROOT}/skills/speckit-team-implement/references/teamwork-orchestration.md"
AUTO_PROTO_MD="${REPO_ROOT}/skills/speckit-autoloop/references/autoloop-protocol.md"
GRAPH_PROTO_MD="${REPO_ROOT}/addons/speckit-graph/skills/speckit-graph/references/graph-protocol.md"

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

HELPERS_SH="$(mktemp)"
AUTO_HELPERS_SH="$(mktemp)"
GRAPH_HELPERS_SH="$(mktemp)"
TMP_BASE="$(mktemp -d)"
cleanup() {
  rm -f "${HELPERS_SH}" "${AUTO_HELPERS_SH}" "${GRAPH_HELPERS_SH}"
  rm -rf "${TMP_BASE}"
}
trap cleanup EXIT

"$PY_BIN" - "$ORCH_MD_PY" <<'PY' > "${HELPERS_SH}"
import pathlib, re, sys
text = pathlib.Path(sys.argv[1]).read_text(encoding="utf-8")
blocks = re.findall(r"```bash\n(.*?)```", text, re.S)
wanted_tokens = ("wave_review_snapshot()", "capture_verified_trace()", "integrate_wave_workers()")
selected = [b for b in blocks if any(tok in b for tok in wanted_tokens)]
if len(selected) < 3:
    raise SystemExit(f"Expected 3 bash helper blocks in teamwork-orchestration.md, found {len(selected)}")
sys.stdout.write("\n".join(selected) + "\n")
PY

"$PY_BIN" - "$AUTO_PROTO_MD_PY" <<'PY' > "${AUTO_HELPERS_SH}"
import pathlib, re, sys
text = pathlib.Path(sys.argv[1]).read_text(encoding="utf-8")
blocks = re.findall(r"```bash\n(.*?)```", text, re.S)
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

# shellcheck source=/dev/null
source "${HELPERS_SH}"
# shellcheck source=/dev/null
source "${AUTO_HELPERS_SH}"
# shellcheck source=/dev/null
source "${GRAPH_HELPERS_SH}"

for req_fn in autoloop_graph_impact_decision autoloop_stamp_impact_hash speckit_graph_hooks; do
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

  # Creating cache/runtime artifacts MUST NOT change snapshot
  mkdir -p __pycache__ src/__pycache__ .pytest_cache/v/cache .mypy_cache/3.14 .ruff_cache/0.1 node_modules/pkg .venv venv .specify/.worktrees/w1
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

  snap2="$(wave_review_snapshot "" "specs/001/tasks.md" "src/app.py")"
  assert_eq "$snap2" "$snap1" "GIT|NONE ignores __pycache__, *.pyc, pytest/mypy/ruff caches, node_modules, .venv, venv, state json, worktrees"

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
if ! command -v node >/dev/null 2>&1; then
  echo "ASSERT FAILED: node is required to verify the Node.js JSON runtime fallback" >&2
  exit 1
fi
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
  node - "$state_nng_js" "$trace_nng" <<'JS'
const fs = require("fs");
const [sp, traceStr] = process.argv.slice(2);
const tr = JSON.parse(traceStr);
const st = {
  version: "1.3.2",
  feature_dir: "specs/001",
  tasks_file: "specs/001/tasks.md",
  isolation_mode: "inherit",
  updated_at: "2026-11-29T04:00:00Z",
  waves: [{
    wave_id: "wave-1",
    task_ids: ["T001"],
    base_sha: null,
    integrated_sha: null,
    status: "verified",
    worker_branches: [],
    worker_commits: {},
    integrated_workers: [],
    wave_files: tr.wave_files,
    verified_head_sha: tr.verified_head_sha,
    verified_fingerprint: tr.verified_fingerprint,
    verified_uncommitted: tr.verified_uncommitted,
    fix_round: 0,
    updated_at: "2026-11-29T04:00:00Z"
  }]
};
fs.writeFileSync(sp, JSON.stringify(st, null, 2) + "\n", "utf8");
JS
  res_nng="$(resolve_verified_resume "$state_nng" "wave-1" "specs/001/tasks.md")"
  printf '%s\n' "$res_nng" | grep -q '"valid":true'
  printf 'print("ng_mutated")\n' > src/app.py
  if resolve_verified_resume "$state_nng" "wave-1" "specs/001/tasks.md" >/dev/null; then
    echo "ASSERT FAILED: expected node fallback GIT|NONE to downgrade on file edit" >&2
    exit 1
  fi
  st_nng_after="$(node -e 'const fs=require("fs"); const w=JSON.parse(fs.readFileSync(process.argv[1],"utf8")).waves[0]; console.log(w.status, String(w.verified_fingerprint));' "$state_nng_js" | tr -d '\r')"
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
  node - "$state_ngit_js" "$base_n" <<'JS'
const fs = require("fs");
const [sp, baseSha] = process.argv.slice(2);
const st = {
  version: "1.3.2",
  feature_dir: "specs/001",
  tasks_file: "specs/001/tasks.md",
  isolation_mode: "branch",
  updated_at: "2026-11-29T04:00:00Z",
  waves: [{
    wave_id: "wave-1",
    task_ids: ["T001"],
    base_sha: baseSha,
    integrated_sha: null,
    status: "dispatched",
    worker_branches: ["speckit/wave-1-w1"],
    worker_commits: {},
    integrated_workers: [],
    fix_round: 0,
    updated_at: "2026-11-29T04:00:00Z"
  }]
};
fs.writeFileSync(sp, JSON.stringify(st, null, 2) + "\n", "utf8");
JS
  integrate_wave_workers "$state_ngit" "wave-1"
  int_n="$(git rev-parse HEAD)"
  trace_ngit="$(capture_verified_trace "$base_n" "specs/001/tasks.md" "src/a.txt")"
  node - "$state_ngit_js" "$int_n" "$trace_ngit" <<'JS'
const fs = require("fs");
const [sp, intSha, traceStr] = process.argv.slice(2);
const st = JSON.parse(fs.readFileSync(sp, "utf8"));
const tr = JSON.parse(traceStr);
const w = st.waves[0];
w.status = "verified";
w.integrated_sha = intSha;
w.wave_files = tr.wave_files;
w.verified_head_sha = tr.verified_head_sha;
w.verified_fingerprint = tr.verified_fingerprint;
w.verified_uncommitted = tr.verified_uncommitted;
fs.writeFileSync(sp, JSON.stringify(st, null, 2) + "\n", "utf8");
JS
  res_ngit="$(resolve_verified_resume "$state_ngit" "wave-1" "specs/001/tasks.md")"
  printf '%s\n' "$res_ngit" | grep -q '"valid":true'
  git reset --hard "$base_n" >/dev/null
  if resolve_verified_resume "$state_ngit" "wave-1" "specs/001/tasks.md" >/dev/null; then
    echo "ASSERT FAILED: expected node fallback git reset to fail" >&2
    exit 1
  fi
  st_ngit_after="$(node -e 'const fs=require("fs"); const w=JSON.parse(fs.readFileSync(process.argv[1],"utf8")).waves[0]; console.log(w.status, w.integrated_workers.length, String(w.integrated_sha));' "$state_ngit_js" | tr -d '\r')"
  assert_eq "$st_ngit_after" "dispatched 0 null" "node fallback integrates idempotently and cleans integrated_workers on git reset downgrade"
)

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
    fp1="$(node -e 'const o=JSON.parse(process.argv[1]); console.log([o.open_task_ids.join(","),o.checked_task_ids.join(","),o.max_task_num,o.max_phase_num,o.code_fingerprint].join("|"));' "$ws1" | tr -d '\r')"
    printf '%s\n' "$fp1" | grep -q '^T002,T003|T001|3|2|'
    local hash1="${fp1##*|}"

    printf '## Phase 1\n- [X] T001 Init\n## Phase 2\n- [X] T002 Build\n- [ ] T003 Test\n## Phase 3: Convergence\n- [ ] T004 Fix\n' > specs/001/tasks.md
    printf '%s\n' '- [ ] Reopen' > specs/001/checklists/ux.md
    printf '{"k":1}\n' > .specify/.autoloop-state.json
    ws2="$(autoloop_workspace_status "specs/001/tasks.md" "$git_d")"
    fp2="$(node -e 'console.log(JSON.parse(process.argv[1]).code_fingerprint);' "$ws2" | tr -d '\r')"
    assert_eq "$fp2" "$hash1" "${label}(Git): tasks.md and .autoloop-state.json do not change code_fingerprint"
    tsha_diff="$(node -e 'const a=JSON.parse(process.argv[1]), b=JSON.parse(process.argv[2]); console.log((a.tasks_sha256!==b.tasks_sha256)+"|"+(a.checklists_sha256!==b.checklists_sha256));' "$ws1" "$ws2" | tr -d '\r')"
    assert_eq "$tsha_diff" "true|true" "${label}(Git): tasks_sha256 and checklists_sha256 detect edits to tasks.md and checklists"

    printf 'def f(): return 99\n' > src/app.py
    ws3="$(autoloop_workspace_status "specs/001/tasks.md" "$git_d")"
    fp3="$(node -e 'console.log(JSON.parse(process.argv[1]).code_fingerprint);' "$ws3" | tr -d '\r')"
    if [ "$fp3" = "$hash1" ]; then
      echo "ASSERT FAILED: ${label}(Git): editing src/app.py did not change code_fingerprint" >&2
      exit 1
    fi

    # Non-Git check
    local nws1 nws2 nws3 nh1 nh2 nh3
    nws1="$(autoloop_workspace_status "specs/001/tasks.md" "$ng_d")"
    nh1="$(node -e 'console.log(JSON.parse(process.argv[1]).code_fingerprint);' "$nws1" | tr -d '\r')"
    printf '{"a":1}\n' > "${ng_d}/.specify/.autoloop-state.json"
    printf '## Phase 1\n- [X] T001 Done\n' > "${ng_d}/specs/001/tasks.md"
    nws2="$(autoloop_workspace_status "specs/001/tasks.md" "$ng_d")"
    nh2="$(node -e 'console.log(JSON.parse(process.argv[1]).code_fingerprint);' "$nws2" | tr -d '\r')"
    assert_eq "$nh2" "$nh1" "${label}(Non-Git): tasks.md and .autoloop-state.json ignored in code_fingerprint"
    printf 'x = 42\n' > "${ng_d}/src/app.py"
    nws3="$(autoloop_workspace_status "specs/001/tasks.md" "$ng_d")"
    nh3="$(node -e 'console.log(JSON.parse(process.argv[1]).code_fingerprint);' "$nws3" | tr -d '\r')"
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

    local st_cb4="${base}/st_cb4.json"
    autoloop_init_state "$st_cb4" "specs/006" "specs/006/tasks.md" "single" 2 >/dev/null
    assert_eq "$(autoloop_step_state "$st_cb4" "tasks_appended" '["T001"]' '[]' '["T002"]' "fp1" "fp2" '["missing|HIGH|FR-001"]')" "continue" "${label}: CB4 iter 1 continues"
    assert_eq "$(autoloop_step_state "$st_cb4" "tasks_appended" '["T002"]' '[]' '["T003"]' "fp2" "fp3" '["partial|MEDIUM|FR-002"]')" "halt:max_iterations_reached" "${label}: CB4 max_iterations_reached"
    local resumed_json
    resumed_json="$(autoloop_init_state "$st_cb4" "specs/006" "specs/006/tasks.md" "single" 4)"
    assert_eq "$(node -e 'console.log(JSON.parse(process.argv[1]).current_iteration);' "$resumed_json" | tr -d '\r')" "3" "${label}: resume from max_iterations_reached advances to 3"

    # v1.6.1 R2: --graph state, graph exclusions, $GRAPHIFY_OUT safety, Non-Git pruning, cache decision & hash stamping
    local st_gr="${base}/st_graph.json"
    local st_gr_json
    st_gr_json="$(autoloop_init_state "$st_gr" "specs/001" "specs/001/tasks.md" "team" 5 --graph)"
    assert_eq "$(node -e 'const o=JSON.parse(process.argv[1]); console.log(o.version+"|"+o.graph_enabled);' "$st_gr_json" | tr -d '\r')" "1.6.1|true" "${label}(R2): --graph sets version=1.6.1 and graph_enabled=true"
    assert_eq "$(autoloop_step_state "$st_gr" "tasks_appended" '["T001"]' '[]' '["T002"]' "fp1" "fp2" '["missing|HIGH|FR-1|k1"]')" "continue" "${label}(R2): step continues with graph_enabled"
    local st_gr_res
    st_gr_res="$(autoloop_init_state "$st_gr" "specs/001" "specs/001/tasks.md" "team" 5)"
    assert_eq "$(node -e 'console.log(JSON.parse(process.argv[1]).graph_enabled);' "$st_gr_res" | tr -d '\r')" "true" "${label}(R2): resume without --graph preserves graph_enabled=true"
    local st_nogr="${base}/st_nograph.json"
    local st_nogr_json
    st_nogr_json="$(autoloop_init_state "$st_nogr" "specs/001" "specs/001/tasks.md" "single" 5)"
    assert_eq "$(node -e 'const o=JSON.parse(process.argv[1]); console.log(o.version+"|"+o.graph_enabled);' "$st_nogr_json" | tr -d '\r')" "1.6.1|false" "${label}(R2): default sets version=1.6.1 and graph_enabled=false"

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
    node -e 'const a=require("assert"),b=JSON.parse(process.argv[1]),c=JSON.parse(process.argv[2]); a.strictEqual(b.impact_report_sha256,"MISSING"); a.strictEqual(c.code_fingerprint,b.code_fingerprint); a.strictEqual(c.code_tasks_sha256,b.code_tasks_sha256); a.ok(/^[0-9a-f]{64}$/.test(c.impact_report_sha256));' "$g_base_ws" "$g_after_ws"
    rm -rf "${git_d}/custom_graph"
    printf '# Impact v2\n' > "${git_d}/specs/001/impact-report.md"
    g_edit_ws="$(GRAPHIFY_OUT=".." autoloop_workspace_status "specs/001/tasks.md" "$git_d")"
    node -e 'const a=require("assert"),b=JSON.parse(process.argv[1]),c=JSON.parse(process.argv[2]),d=JSON.parse(process.argv[3]); a.strictEqual(d.code_fingerprint,b.code_fingerprint); a.strictEqual(d.code_tasks_sha256,b.code_tasks_sha256); a.notStrictEqual(d.impact_report_sha256,c.impact_report_sha256); a.notStrictEqual(d.code_fingerprint,"EMPTY");' "$g_base_ws" "$g_after_ws" "$g_edit_ws"

    # Non-Git directory pruning & cache decision + stamp
    mkdir -p "${ng_d}/graphify-out/deep"
    printf '{"huge":true}\n' > "${ng_d}/graphify-out/deep/graph.json"
    printf '## Phase 1\n- [ ] T001 [P] A\n- [ ] T002 [P] B\n- [ ] T003 [P] C\n' > "${ng_d}/specs/001/tasks.md"
    rm -f "${ng_d}/specs/001/impact-report.md"
    local ng_d1 ng_h1 ng_d2 ng_d3 ng_d4 ng_l2s ng_l2t
    ng_d1="$(autoloop_graph_impact_decision "specs/001/tasks.md" "$ng_d" "single" 1 "running")"
    ng_h1="$(node -e 'const a=require("assert"),o=JSON.parse(process.argv[1]); a.strictEqual(o.should_run,true); a.strictEqual(o.action,"run_impact"); console.log(o.current_hash);' "$ng_d1" | tr -d '\r')"
    printf '# Change Impact Report (001)\n\n## Snapshot & Scope Metadata\n\n- **Target Files**: src/app.py\n' > "${ng_d}/specs/001/impact-report.md"
    autoloop_stamp_impact_hash "${ng_d}/specs/001/impact-report.md" "$ng_h1" >/dev/null
    ng_d2="$(autoloop_graph_impact_decision "specs/001/tasks.md" "$ng_d" "single" 1 "running")"
    node -e 'const a=require("assert"),o=JSON.parse(process.argv[1]); a.strictEqual(o.should_run,false); a.strictEqual(o.action,"reuse"); a.strictEqual(o.recorded_hash,o.current_hash);' "$ng_d2"

    # 1-byte code edit invalidates cache; re-stamp & fallback stamp
    printf 'x = 43\n' > "${ng_d}/src/app.py"
    ng_d3="$(autoloop_graph_impact_decision "specs/001/tasks.md" "$ng_d" "single" 1 "running")"
    ng_h2="$(node -e 'const a=require("assert"),o=JSON.parse(process.argv[1]); a.strictEqual(o.should_run,true); a.strictEqual(o.action,"run_impact"); console.log(o.current_hash);' "$ng_d3" | tr -d '\r')"
    printf '# Minimal Report\n\nBody.\n' > "${ng_d}/specs/001/impact-report.md"
    autoloop_stamp_impact_hash "${ng_d}/specs/001/impact-report.md" "$ng_h2" >/dev/null
    ng_d4="$(autoloop_graph_impact_decision "specs/001/tasks.md" "$ng_d" "single" 1 "running")"
    node -e 'const a=require("assert"),o=JSON.parse(process.argv[1]); a.strictEqual(o.should_run,false); a.strictEqual(o.action,"reuse");' "$ng_d4"

    # 1-byte tasks.md edit invalidates cache
    printf '## Phase 1\n- [ ] T001 [P] A\n- [ ] T002 [P] B\n- [ ] T003 [P] C!\n' > "${ng_d}/specs/001/tasks.md"
    local ng_d5
    ng_d5="$(autoloop_graph_impact_decision "specs/001/tasks.md" "$ng_d" "single" 1 "running")"
    node -e 'const a=require("assert"),o=JSON.parse(process.argv[1]); a.strictEqual(o.should_run,true); a.strictEqual(o.action,"run_impact");' "$ng_d5"

    # Loop 2+ gating & awaiting_confirmation
    ng_l2s="$(autoloop_graph_impact_decision "specs/001/tasks.md" "$ng_d" "single" 2 "running")"
    node -e 'const a=require("assert"),o=JSON.parse(process.argv[1]); a.strictEqual(o.should_run,false); a.strictEqual(o.action,"skip_loop2_gate");' "$ng_l2s"
    ng_l2t="$(autoloop_graph_impact_decision "specs/001/tasks.md" "$ng_d" "team" 2 "running")"
    node -e 'const a=require("assert"),o=JSON.parse(process.argv[1]); a.strictEqual(o.should_run,true); a.strictEqual(o.action,"run_impact");' "$ng_l2t"
    local ng_conf
    ng_conf="$(autoloop_graph_impact_decision "specs/001/tasks.md" "$ng_d" "team" 2 "awaiting_confirmation")"
    node -e 'const a=require("assert"),o=JSON.parse(process.argv[1]); a.strictEqual(o.should_run,false); a.strictEqual(o.action,"skip_confirmation");' "$ng_conf"
    printf '## Phase 1\n- [ ] T001 [P] One\n- [ ] T002 Two\n' > "${ng_d}/specs/001/tasks.md"
    local ng_1p
    ng_1p="$(autoloop_graph_impact_decision "specs/001/tasks.md" "$ng_d" "team" 2 "running")"
    node -e 'const a=require("assert"),o=JSON.parse(process.argv[1]); a.strictEqual(o.should_run,false); a.strictEqual(o.action,"skip_loop2_gate");' "$ng_1p"
    printf '## Phase 1\n- [X] T001 Done\n' > "${ng_d}/specs/001/tasks.md"
    local ng_done
    ng_done="$(autoloop_graph_impact_decision "specs/001/tasks.md" "$ng_d" "team" 1 "running")"
    node -e 'const a=require("assert"),o=JSON.parse(process.argv[1]); a.strictEqual(o.should_run,false); a.strictEqual(o.action,"skip_no_open_tasks");' "$ng_done"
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
  assert_eq "$(node -e 'const o=JSON.parse(process.argv[1]); console.log(o.max_phase_num + "|" + o.open_task_ids.join(","));' "$ws_out" | tr -d '\r')" "1|T001" "${label}: autoloop_workspace_status strips UTF-8 BOM on line 1"

  # Write UTF-8 BOM autoloop state (with required_confirmations=1), then step it -> must parse and emit version 1.6.1 without BOM
  printf '\xef\xbb\xbf{"version":"1.6.1","feature_dir":"specs/001","tasks_file":"specs/001/tasks.md","impl_mode":"single","max_iterations":3,"required_confirmations":1,"consecutive_clean_audits":0,"confirmed_code_fingerprint":null,"current_iteration":1,"status":"running","halt_reason":null,"updated_at":"2026-12-18T00:00:00Z","history":[]}\n' > "${auto_st}"
  assert_eq "$(autoloop_step_state "$auto_st" "converged" '["T001"]' '[]' '[]' "fp1" "fp2" '[]')" "converged" "${label}: autoloop_step_state reads BOM state JSON"
  assert_eq "$(node -e 'const b=require("fs").readFileSync(process.argv[1]); const bom=(b[0]===0xEF&&b[1]===0xBB&&b[2]===0xBF); console.log(bom+"|"+JSON.parse(b.toString("utf8")).version);' "$(host_path "$auto_st")" | tr -d '\r')" "false|1.6.1" "${label}: autoloop_step_state rewrites BOM-free version 1.6.1"

  # Write UTF-8 BOM teamwork state, then run resolve_verified_resume in Non-Git repo
  (
    cd "${base}"
    local tr_bom
    tr_bom="$(capture_verified_trace "" "specs/001/tasks.md" "src/app.py")"
    node - "$(host_path "$team_st")" "$tr_bom" <<'JS'
const fs = require("fs");
const [sp, trStr] = process.argv.slice(2);
const tr = JSON.parse(trStr);
const st = {
  version: "1.5.0",
  feature_dir: "specs/001",
  tasks_file: "specs/001/tasks.md",
  isolation_mode: "inherit",
  updated_at: "2026-12-15T00:00:00Z",
  waves: [{
    wave_id: "wave-1",
    task_ids: ["T001"],
    base_sha: null,
    integrated_sha: null,
    status: "verified",
    worker_branches: [],
    worker_commits: {},
    integrated_workers: [],
    wave_files: tr.wave_files,
    verified_head_sha: tr.verified_head_sha,
    verified_fingerprint: tr.verified_fingerprint,
    verified_uncommitted: tr.verified_uncommitted,
    fix_round: 0,
    updated_at: "2026-12-15T00:00:00Z"
  }]
};
fs.writeFileSync(sp, "\uFEFF" + JSON.stringify(st, null, 2) + "\n", "utf8");
JS
    local res_bom
    res_bom="$(resolve_verified_resume "$team_st" "wave-1" "specs/001/tasks.md")"
    printf '%s\n' "$res_bom" | grep -q '"valid":true'
  )
}

run_bom_suite "Bash(Python BOM)" "${BOM_DIR}/py"
(
  python3() { return 127; }
  python() { return 127; }
  run_bom_suite "Bash(Node BOM)" "${BOM_DIR}/node"
)

# BOM AGENTS.md test for install.sh (genuinely isolated Python AND Node paths)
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
assert_eq "$(node -e 'const b=require("fs").readFileSync(process.argv[1]); const bom=(b[0]===0xEF&&b[1]===0xBB&&b[2]===0xBF); const t=b.toString("utf8"); console.log(bom+"|"+t.includes("# Existing Rules Python")+"|"+t.includes("v1.6.1"));' "$(host_path "${BOM_DIR}/ws_py/AGENTS.md")" | tr -d '\r')" "false|true|true" "install.sh (Python forced, no node) strips UTF-8 BOM from existing AGENTS.md and writes v1.6.1 bridge"

printf '\xef\xbb\xbf# Existing Rules Node\n' > "${BOM_DIR}/ws_node/AGENTS.md"
(
  # Mask BOTH python3 AND python via PATH shims so install.sh MUST use Node fallback
  NO_PY_BIN="${TMP_BASE}/no_py_bin"
  mkdir -p "${NO_PY_BIN}"
  printf '#!/usr/bin/env bash\nexit 127\n' > "${NO_PY_BIN}/python3"
  printf '#!/usr/bin/env bash\nexit 127\n' > "${NO_PY_BIN}/python"
  chmod +x "${NO_PY_BIN}/python3" "${NO_PY_BIN}/python"
  PATH="${NO_PY_BIN}:${PATH}" "${REPO_ROOT}/install.sh" --addon-only --target workspace --workspace-path "${BOM_DIR}/ws_node" >/dev/null
)
assert_eq "$(node -e 'const b=require("fs").readFileSync(process.argv[1]); const bom=(b[0]===0xEF&&b[1]===0xBB&&b[2]===0xBF); const t=b.toString("utf8"); console.log(bom+"|"+t.includes("# Existing Rules Node")+"|"+t.includes("v1.6.1"));' "$(host_path "${BOM_DIR}/ws_node/AGENTS.md")" | tr -d '\r')" "false|true|true" "install.sh (Node forced, no python3/python) strips UTF-8 BOM from existing AGENTS.md and writes v1.6.1 bridge"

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

# Test install.sh across ALL 6 targets (antigravity, agy, codex, claude, cursor, workspace) with bracketed paths [v1.5]
BRACKET_SH="${TMP_BASE}/bracket_targets[v1.5]"
mkdir -p "${BRACKET_SH}/ws[v1.5]"
"${REPO_ROOT}/install.sh" --addon-only --target agy --config-root "${BRACKET_SH}/cfg_agy[v1.5]" >/dev/null
grep -q '"version": "1.6.1"' "${BRACKET_SH}/cfg_agy[v1.5]/plugins/speckit-bridge/plugin.json"
"${REPO_ROOT}/install.sh" --addon-only --target codex --config-root "${BRACKET_SH}/cfg_codex[v1.5]" >/dev/null
grep -q 'v1.6.1' "${BRACKET_SH}/cfg_codex[v1.5]/AGENTS.md"
"${REPO_ROOT}/install.sh" --addon-only --target claude --config-root "${BRACKET_SH}/cfg_claude[v1.5]" >/dev/null
grep -q 'v1.6.1' "${BRACKET_SH}/cfg_claude[v1.5]/rules/speckit-bridge.md"
"${REPO_ROOT}/install.sh" --addon-only --target cursor --config-root "${BRACKET_SH}/cfg_cursor[v1.5]" >/dev/null
grep -q 'alwaysApply: true' "${BRACKET_SH}/cfg_cursor[v1.5]/rules/speckit-bridge.mdc"
grep -q 'v1.6.1' "${BRACKET_SH}/cfg_cursor[v1.5]/rules/speckit-bridge.mdc"
"${REPO_ROOT}/install.sh" --addon-only --target workspace --workspace-path "${BRACKET_SH}/ws[v1.5]" >/dev/null
grep -q 'v1.6.1' "${BRACKET_SH}/ws[v1.5]/AGENTS.md"

echo "[Bash] Testing R6 install.sh into isolated temp --config-root (default 13 skills & --addon-only)..."
INST_FULL="${TMP_BASE}/inst_full"
"${REPO_ROOT}/install.sh" --target antigravity --config-root "${INST_FULL}" >/dev/null
skill_count_full="$(find "${INST_FULL}/skills" -mindepth 1 -maxdepth 1 -type d -name 'speckit-*' | wc -l | tr -d ' ')"
assert_eq "$skill_count_full" "13" "install.sh default installs all 13 skills"
[ ! -e "${INST_FULL}/plugins/speckit-graph" ]
[ ! -e "${INST_FULL}/skills/speckit-graph" ]
grep -q '"version": "1.6.1"' "${INST_FULL}/plugins/speckit-bridge/plugin.json"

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
[ ! -e "${INST_ADDON}/plugins/speckit-graph" ]
[ ! -e "${INST_ADDON}/skills/speckit-graph" ]
grep -q '"version": "1.6.1"' "${INST_ADDON}/plugins/speckit-bridge/plugin.json"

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

  # 1. speckit_graph_resolve_mode
  assert_eq "$(speckit_graph_resolve_mode "" | tr -d '\r')" "scout" "${label}: empty dir arg -> scout"
  assert_eq "$(speckit_graph_resolve_mode "${mode_dir}/specs/missing" | tr -d '\r')" "scout" "${label}: missing dir -> scout"
  assert_eq "$(speckit_graph_resolve_mode "${mode_dir}/specs/002-mode" | tr -d '\r')" "scout" "${label}: empty feature dir -> scout"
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

  node - "$(host_path "${proj}/graphify-out/graph.json")" "$(host_path "${proj}/graphify-out/graph_unreach.json")" "$(host_path "${proj}/graphify-out/graph_edges.json")" "$base_sha" <<'JS'
const fs = require("fs");
const [pLinks, pUnreach, pEdges, baseSha] = process.argv.slice(2);
const nodes = [
  { id: "f_auth", label: "auth.py", source_file: "src/auth.py", source_location: "L1", file_type: "code" },
  { id: "n_verify", label: "verify_token()", source_file: "src/auth.py", source_location: "L10", file_type: "code" },
  { id: "f_api", label: "src/api.py", source_file: "src/api.py", source_location: "L5", file_type: "code" },
  { id: "n_login", label: "handle_login()", source_file: "src/api.py", source_location: "L12", file_type: "code" },
  { id: "n_cli", label: "run_cli()", source_file: "src/cli.py", source_location: "L8", file_type: "code" },
  { id: "n_worker", label: "run_worker()", source_file: "src/worker.py", source_location: "L4", file_type: "code" },
  { id: "n_charge", label: "charge_card()", source_file: "src/billing.py", source_location: "L9", file_type: "code" },
  { id: "n_tauth", label: "test_verify_token()", source_file: "tests/test_auth.py", source_location: "L3", file_type: "code" },
  { id: "n_ext1", label: "jwt.decode()", source_file: "jwt.py", external: true, file_type: "code" },
  { id: "n_ext2", label: "os.getenv()", source_file: "os.py", type: "external", file_type: "code" },
  { id: "n_doc", label: "Spec Doc", source_file: "specs/001-demo/spec.md", file_type: "document" },
  { id: "n_concept", label: "Auth Concept", source_file: "src/auth.py", file_type: "concept" },
  { id: "n_mdcode", label: "Readme Sym", source_file: "README.md", file_type: "code" }
];
const links = [
  { source: "f_auth", target: "n_verify", relation: "defines" },
  { source: "f_api", target: "n_login", relation: "defines" },
  { source: "n_login", target: "n_verify", relation: "calls", source_location: "L14" },
  { source: "n_verify", target: "n_cli", relation: "calls", reverse_call: { source_location: "L9" } },
  { source: "n_worker", target: "n_verify", relation: "calls", source_location: "L6" },
  { source: "n_tauth", target: "n_verify", relation: "calls", source_location: "L4" },
  { source: "n_verify", target: "n_ext1", relation: "calls" },
  { source: "n_verify", target: "n_ext2", relation: "calls" }
];
fs.writeFileSync(pLinks, "\uFEFF" + JSON.stringify({ built_at_commit: baseSha, nodes, links }, null, 2) + "\n", "utf8");
fs.writeFileSync(pUnreach, JSON.stringify({ built_at_commit: "deadbeefdeadbeefdeadbeefdeadbeefdeadbeef", nodes, links }, null, 2) + "\n", "utf8");
fs.writeFileSync(pEdges, JSON.stringify({
  nodes,
  edges: [
    { source: "n_login", target: "n_verify", relation: "calls", source_location: "L14" },
    { source: "n_cli", target: "n_verify", relation: "imports", source_location: "L2" },
    { source: "n_worker", target: "n_verify", relation: "calls", source_location: "L6" },
    { source: "n_tauth", target: "n_verify", relation: "calls", source_location: "L4" }
  ]
}, null, 2) + "\n", "utf8");
JS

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
    findings_json="$(node -e 'process.stdout.write(JSON.stringify(JSON.parse(process.argv[1]).recommended_findings));' "$imp_links_json")"

    cat <<'EOF' > "proj[v1.6]/specs/001-demo/tasks_apply.md"
## Phase 1: Setup
- [X] T001 Verify and update impacted caller 'src/cli.py' for changes in 'src/auth.py' per impact:caller:src/cli.py->src/auth.py

## Phase 2: Core
- [ ] T010 Implement login handler in `src/api.py`
EOF
    local sha_init sha_after_empty sha_after_ro sha_after_apply sha_after_idemp
    sha_init="$(node -e 'const c=require("crypto"),fs=require("fs");process.stdout.write(c.createHash("sha256").update(fs.readFileSync(process.argv[1])).digest("hex"));' "$(host_path "${proj}/specs/001-demo/tasks_apply.md")")"

    app_empty_json="$(speckit_graph_apply_tasks "proj[v1.6]/specs/001-demo/tasks_apply.md" '[]' | tr -d '\r')"
    sha_after_empty="$(node -e 'const c=require("crypto"),fs=require("fs");process.stdout.write(c.createHash("sha256").update(fs.readFileSync(process.argv[1])).digest("hex"));' "$(host_path "${proj}/specs/001-demo/tasks_apply.md")")"
    assert_eq "$sha_after_empty" "$sha_init" "${label}: empty findings leaves tasks_apply.md 0-byte unchanged"

    app_ro_json="$(speckit_graph_apply_tasks "proj[v1.6]/specs/001-demo/tasks_apply.md" "$findings_json" | tr -d '\r')"
    sha_after_ro="$(node -e 'const c=require("crypto"),fs=require("fs");process.stdout.write(c.createHash("sha256").update(fs.readFileSync(process.argv[1])).digest("hex"));' "$(host_path "${proj}/specs/001-demo/tasks_apply.md")")"
    assert_eq "$sha_after_ro" "$sha_init" "${label}: Read-Only preview leaves tasks_apply.md 0-byte unchanged"

    app_do_json="$(speckit_graph_apply_tasks "proj[v1.6]/specs/001-demo/tasks_apply.md" "$findings_json" --apply | tr -d '\r')"
    sha_after_apply="$(node -e 'const c=require("crypto"),fs=require("fs");process.stdout.write(c.createHash("sha256").update(fs.readFileSync(process.argv[1])).digest("hex"));' "$(host_path "${proj}/specs/001-demo/tasks_apply.md")")"
    if [ "$sha_after_apply" = "$sha_init" ]; then
      echo "ASSERT FAILED: ${label}: --apply did not append tasks" >&2
      exit 1
    fi

    app_idemp_json="$(speckit_graph_apply_tasks "proj[v1.6]/specs/001-demo/tasks_apply.md" "$findings_json" --apply | tr -d '\r')"
    sha_after_idemp="$(node -e 'const c=require("crypto"),fs=require("fs");process.stdout.write(c.createHash("sha256").update(fs.readFileSync(process.argv[1])).digest("hex"));' "$(host_path "${proj}/specs/001-demo/tasks_apply.md")")"
    assert_eq "$sha_after_idemp" "$sha_after_apply" "${label}: idempotent --apply with open covering tasks leaves tasks_apply.md 0-byte unchanged"

    node - "$label" "$base_sha" "$head_sha" "$(host_path "${proj}/specs/001-demo/graph-context.md")" "$(host_path "${proj}/specs/001-demo/impact-report.md")" "$(host_path "${proj}/specs/001-demo/tasks_apply.md")" "$(host_path "$out_summary_file")" "$scout_json" "$scout_unreach_json" "$scout_unborn_json" "$scout_nongit_json" "$imp_links_json" "$imp_edges_json" "$app_empty_json" "$app_ro_json" "$app_do_json" "$app_idemp_json" <<'JS'
const assert = require("assert");
const fs = require("fs");
const [label, baseSha, headSha, ctxPath, impPath, tasksAppPath, outPath, sStr, sUnStr, sUbStr, sNgStr, iLinksStr, iEdgesStr, aEmpStr, aRoStr, aDoStr, aIdStr] = process.argv.slice(2);
const s = JSON.parse(sStr), sUn = JSON.parse(sUnStr), sUb = JSON.parse(sUbStr), sNg = JSON.parse(sNgStr);
const iL = JSON.parse(iLinksStr), iE = JSON.parse(iEdgesStr);
const aEmp = JSON.parse(aEmpStr), aRo = JSON.parse(aRoStr), aDo = JSON.parse(aDoStr), aId = JSON.parse(aIdStr);

assert.strictEqual(s.backend, "local_graph_json", label + ": scout backend");
assert.strictEqual(s.graph_commit, baseSha, label + ": scout graph_commit");
assert.strictEqual(s.head_sha, headSha, label + ": scout head_sha");
assert.strictEqual(s.graph_commit_reachable, true, label + ": scout reachable");
assert.strictEqual(s.stale_files.join(","), "src/auth.py,src/untracked.py", label + ": scout stale_files exclusions");
assert.strictEqual(s.ranked_files[0].file, "src/auth.py", label + ": scout ranked_files[0]");
const symLabels = s.reusable_symbols.map(x => x.label);
assert.ok(symLabels.includes("verify_token()"), label + ": scout includes verify_token()");
for (const bad of ["auth.py", "src/api.py", "jwt.decode()", "os.getenv()", "Spec Doc", "Auth Concept", "Readme Sym"]) {
  assert.ok(!symLabels.includes(bad), label + ": scout filters " + bad);
}
assert.strictEqual(sUn.graph_commit_reachable, false, label + ": unreachable SHA");
assert.strictEqual(sUb.graph_commit, null, label + ": unborn missing SHA");
assert.strictEqual(sUb.head_sha, null, label + ": unborn HEAD null");
assert.strictEqual(sUb.stale_files.join(","), "src/seed.py", label + ": unborn untracked stale");
assert.strictEqual(sNg.head_sha, null, label + ": nongit HEAD null");
assert.strictEqual(sNg.stale_files.length, 0, label + ": nongit stale empty");

assert.strictEqual(iL.target_files.join(","), "src/api.py,src/auth.py,src/billing.py", label + ": impact links targets (Entity.field & spec.md guard)");
assert.strictEqual(iL.unaddressed_callers.map(c => `${c.caller_file}:${c.relation}`).join(","), "src/cli.py:calls", label + ": impact links reverse_call caller");
assert.strictEqual(iL.linked_tests.map(t => t.test_file).join(","), "tests/test_auth.py", label + ": impact links linked_tests");
assert.strictEqual(iL.missing_tests.map(t => t.target_file).join(","), "src/api.py,src/billing.py", label + ": impact links missing_tests");
assert.strictEqual(iL.parallel_collisions.map(c => `${c.task_a}<->${c.task_b}:${c.relation}`).join(","), "T002<->T010:calls,T002<->T100:same_file,T010<->T100:calls", label + ": impact links numeric [P] collisions");

assert.strictEqual(iE.graph_commit, null, label + ": impact edges missing built_at_commit");
assert.strictEqual(iE.unaddressed_callers.map(c => `${c.caller_file}:${c.relation}`).join(","), "src/cli.py:imports", label + ": impact edges caller");
assert.strictEqual(iE.parallel_collisions.map(c => `${c.task_a}<->${c.task_b}:${c.relation}`).join(","), "T002<->T010:calls,T002<->T100:same_file,T010<->T100:calls", label + ": impact edges collisions");

assert.strictEqual(aEmp.outcome, "no_gaps", label + ": apply empty");
assert.strictEqual(aEmp.tasks_modified, false, label + ": apply empty unmodified");
assert.strictEqual(aRo.outcome, "preview_ready", label + ": apply preview");
assert.strictEqual(aRo.net_new_count, 3, label + ": completed - [X] does not suppress");
assert.strictEqual(aDo.outcome, "tasks_appended", label + ": apply appended");
assert.strictEqual(aDo.appended_count, 3, label + ": apply count 3");
assert.strictEqual(aId.outcome, "open_tasks_pending", label + ": apply idempotent");
assert.strictEqual(aId.covering_open_tasks.join(","), "T011,T012,T013", label + ": covering open tasks");

for (const fp of [ctxPath, impPath, tasksAppPath]) {
  const buf = fs.readFileSync(fp);
  assert.ok(!(buf.length >= 3 && buf[0] === 0xEF && buf[1] === 0xBB && buf[2] === 0xBF), label + ": BOM-free " + fp);
  assert.ok(!buf.toString("utf8").includes("\r"), label + ": LF-only " + fp);
}
const ctxTxt = fs.readFileSync(ctxPath, "utf8");
for (const h of ["# Graph Context (Auth Hardening)", "## Snapshot & Integrity Metadata", "- **Feature / Topic**: Auth Hardening", "- **Bound Feature**: specs/001-demo", "## Relevant Touchpoints & Ranked Files", "## Reuse Map (Existing Utilities, Patterns & Contracts)", "## Prior Workspace Memory & Gotchas"]) {
  assert.ok(ctxTxt.includes(h), label + ": ctx section " + h);
}
const impTxt = fs.readFileSync(impPath, "utf8");
for (const h of ["# Change Impact Report (001-demo)", "## Snapshot & Scope Metadata", "## Unaddressed Callers & Cross-Repository Consumers", "## Linked Tests & Missing Test Coverage Gaps", "## Parallel [P] Task Dependency Collisions & Safe Wave Splitting", "## Recommended Remediation Tasks"]) {
  assert.ok(impTxt.includes(h), label + ": imp section " + h);
}
fs.writeFileSync(outPath, JSON.stringify({ s, sUn, sUb, sNg, iL, iE, aEmp, aRo, aDo, aId, ctxTxt, impTxt, tasksTxt: fs.readFileSync(tasksAppPath, "utf8") }, null, 2) + "\n", "utf8");
JS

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
    node -e 'const a=require("assert"),p=JSON.parse(process.argv[1]),q=JSON.parse(process.argv[2]); a.strictEqual(p.outcome,"preview_ready"); a.strictEqual(p.net_new_count,1); a.strictEqual(q.outcome,"tasks_appended"); a.strictEqual(q.appended_count,1);' "$d1_prev" "$d1_app"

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
      node -e 'const a=require("assert"),o=JSON.parse(process.argv[1]); a.strictEqual(o.outcome,"open_tasks_pending",process.argv[2]); a.strictEqual(o.covering_open_tasks.join(","),"T010");' "$g_out" "${label}: genuine test case ${gen_idx}"
    done

    for bad1 in 'tests/test_ab.py' 'tests/ba_test.py'; do
      printf '## Phase 1: Tests\n- [ ] T010 Add tests in %s\n' "$bad1" > "${m2_dir}/specs/001-reg/tasks_1c_bad.md"
      local o_bad1
      o_bad1="$(speckit_graph_apply_tasks "m2_reg[v1.6]/specs/001-reg/tasks_1c_bad.md" "$f_a" | tr -d '\r')"
      node -e 'const a=require("assert"),o=JSON.parse(process.argv[1]); a.strictEqual(o.outcome,"preview_ready",process.argv[2]);' "$o_bad1" "${label}: 1-char bad ${bad1}"
    done
    for good1 in 'tests/test_a.py' 'a_test.py'; do
      printf '## Phase 1: Tests\n- [ ] T010 Add tests in %s\n' "$good1" > "${m2_dir}/specs/001-reg/tasks_1c_good.md"
      local o_good1
      o_good1="$(speckit_graph_apply_tasks "m2_reg[v1.6]/specs/001-reg/tasks_1c_good.md" "$f_a" --apply | tr -d '\r')"
      node -e 'const a=require("assert"),o=JSON.parse(process.argv[1]); a.strictEqual(o.outcome,"open_tasks_pending",process.argv[2]);' "$o_good1" "${label}: 1-char good ${good1}"
    done

    # Defect #2: punctuated file:line citations preserved in target_files
    cat <<'EOF' > "${m2_dir}/specs/001-reg/tasks_def2.md"
## Phase 1: Core
- [ ] T001 Touch `src/auth.py:10`, src/api.py:L20., (src/id.py:10-20), "src/b.py:3";
EOF
    local d2_imp
    d2_imp="$(speckit_graph_local_impact "m2_reg[v1.6]/graphify-out/graph.json" "m2_reg[v1.6]/specs/001-reg/tasks_def2.md" "" "" "m2_reg[v1.6]" "" | tr -d '\r')"
    node -e 'const a=require("assert"),o=JSON.parse(process.argv[1]); a.strictEqual(o.target_files.join(","),"src/api.py,src/auth.py,src/b.py,src/id.py",process.argv[2]);' "$d2_imp" "${label}: Defect #2 punctuated file:line"

    # Gap #3: short-stem paired test isolation in local_impact
    cat <<'EOF' > "${m2_dir}/specs/001-reg/tasks_gap3_false.md"
## Phase 1: Core
- [ ] T001 Update `src/id.py` and `src/a.py`
- [ ] T002 Run `tests/test_validation.py`, `tests/test_identity.py`, `tests/test_ab.py`, and `tests/ba_test.py`
EOF
    local g3_false
    g3_false="$(speckit_graph_local_impact "m2_reg[v1.6]/graphify-out/graph.json" "m2_reg[v1.6]/specs/001-reg/tasks_gap3_false.md" "" "" "m2_reg[v1.6]" "" | tr -d '\r')"
    node -e 'const a=require("assert"),o=JSON.parse(process.argv[1]); a.strictEqual(o.missing_tests.map(x=>x.target_file).join(","),"src/a.py,src/id.py",process.argv[2]);' "$g3_false" "${label}: Gap #3 false pair rejected"

    cat <<'EOF' > "${m2_dir}/specs/001-reg/tasks_gap3_true.md"
## Phase 1: Core
- [ ] T001 Update `src/id.py` and `src/a.py`
- [ ] T002 Add `tests/test_id.py` and `tests/test_a.py`
EOF
    local g3_true
    g3_true="$(speckit_graph_local_impact "m2_reg[v1.6]/graphify-out/graph.json" "m2_reg[v1.6]/specs/001-reg/tasks_gap3_true.md" "" "" "m2_reg[v1.6]" "" | tr -d '\r')"
    node -e 'const a=require("assert"),o=JSON.parse(process.argv[1]); a.strictEqual(o.missing_tests.length,0,process.argv[2]);' "$g3_true" "${label}: Gap #3 true pair accepted"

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
    node -e 'const a=require("assert"),s=JSON.parse(process.argv[1]); a.strictEqual(s.edge_count,1,process.argv[2]); const sym=s.reusable_symbols.find(x=>x.file==="src/api.py"); a.strictEqual(sym.in_degree,1);' "$g2_s" "${label}: Gate 2(5) links:[] + edges[]"

    # Gate 2(2): Markdown links & #L fragments + src/[id].tsx preservation
    cat <<'EOF' > "${g2_dir}/specs/001-g2/tasks_mdlinks.md"
## Phase 1: Core
- [ ] T001 Edit [src/api.py](src/api.py), [src/api.py:42](src/api.py#L42), [login](src/api.py#L10-L20), and src/[id].tsx
EOF
    local g2_md
    g2_md="$(speckit_graph_local_impact "gate2_reg[v1.6]/graphify-out/graph.json" "gate2_reg[v1.6]/specs/001-g2/tasks_mdlinks.md" "" "" "gate2_reg[v1.6]" "" | tr -d '\r')"
    node -e 'const a=require("assert"),o=JSON.parse(process.argv[1]); a.strictEqual(o.target_files.join(","),"src/[id].tsx,src/api.py",process.argv[2]); a.strictEqual(o.unaddressed_callers[0].caller_file,"src/caller.py");' "$g2_md" "${label}: Gate 2(2+5) markdown links & src/[id].tsx"

    # Gate 2(3): Uppercase path canonicalization (SRC/API.PY -> src/api.py)
    printf '## Phase 1: Core\n- [ ] T001 Update SRC/API.PY\n' > "${g2_dir}/specs/001-g2/tasks_upper.md"
    local g2_up1 g2_up2
    g2_up1="$(speckit_graph_local_impact "gate2_reg[v1.6]/graphify-out/graph.json" "gate2_reg[v1.6]/specs/001-g2/tasks_upper.md" "" "" "gate2_reg[v1.6]" "" | tr -d '\r')"
    g2_up2="$(speckit_graph_local_impact "gate2_reg[v1.6]/graphify-out/graph.json" "" "" "SRC/API.PY" "gate2_reg[v1.6]" "" | tr -d '\r')"
    node -e 'const a=require("assert"),o1=JSON.parse(process.argv[1]),o2=JSON.parse(process.argv[2]); a.strictEqual(o1.target_files.join(","),"src/api.py",process.argv[3]); a.strictEqual(o1.unaddressed_callers[0].caller_file,"src/caller.py"); a.strictEqual(o2.target_files.join(","),"src/api.py"); a.strictEqual(o2.unaddressed_callers[0].caller_file,"src/caller.py");' "$g2_up1" "$g2_up2" "${label}: Gate 2(3) uppercase canonicalization"

    # Gate 2(4): spec/ directory parity (spec/foo.rb vs specs/001/spec.md & spec.md)
    local f_foo='[{"source_ref":"impact:test:src/foo.rb","category":"missing_test","target_file":"src/foo.rb","caller_file":"","summary":"Add or update automated tests covering '\''src/foo.rb'\''"}]'
    printf '## Phase 1: Tests\n- [ ] T010 Add spec/foo.rb\n' > "${g2_dir}/specs/001-g2/tasks_spec_ok.md"
    local g2_sp_ok
    g2_sp_ok="$(speckit_graph_apply_tasks "gate2_reg[v1.6]/specs/001-g2/tasks_spec_ok.md" "$f_foo" | tr -d '\r')"
    node -e 'const a=require("assert"),o=JSON.parse(process.argv[1]); a.strictEqual(o.outcome,"open_tasks_pending",process.argv[2]); a.strictEqual(o.covering_open_tasks.join(","),"T010");' "$g2_sp_ok" "${label}: Gate 2(4) spec/foo.rb suppresses"

    for bad_spec in 'specs/001/spec.md' 'spec.md'; do
      printf '## Phase 1: Core\n- [ ] T010 Implement src/foo.rb per %s\n' "$bad_spec" > "${g2_dir}/specs/001-g2/tasks_spec_bad.md"
      local g2_sp_bad
      g2_sp_bad="$(speckit_graph_apply_tasks "gate2_reg[v1.6]/specs/001-g2/tasks_spec_bad.md" "$f_foo" | tr -d '\r')"
      node -e 'const a=require("assert"),o=JSON.parse(process.argv[1]); a.strictEqual(o.outcome,"preview_ready",process.argv[2]);' "$g2_sp_bad" "${label}: Gate 2(4) ${bad_spec} does not suppress"
    done
    printf '## Phase 1: Core\n- [ ] T001 Implement src/foo.rb\n- [ ] T002 Add spec/foo.rb\n' > "${g2_dir}/specs/001-g2/tasks_spec_imp.md"
    local g2_sp_imp
    g2_sp_imp="$(speckit_graph_local_impact "gate2_reg[v1.6]/graphify-out/graph.json" "gate2_reg[v1.6]/specs/001-g2/tasks_spec_imp.md" "" "" "gate2_reg[v1.6]" "" | tr -d '\r')"
    node -e 'const a=require("assert"),o=JSON.parse(process.argv[1]); a.strictEqual(o.missing_tests.length,0,process.argv[2]);' "$g2_sp_imp" "${label}: Gate 2(4) spec/foo.rb paired in local_impact"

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
      sp_f="$(node -e 'process.stdout.write(JSON.stringify(JSON.parse(process.argv[1]).recommended_findings));' "$sp_i")"
      sp_a="$(speckit_graph_apply_tasks "specs/001-sp/tasks.md" "$sp_f" --apply | tr -d '\r')"
      node -e 'const a=require("assert"),s=JSON.parse(process.argv[1]),i=JSON.parse(process.argv[2]),ap=JSON.parse(process.argv[3]); a.strictEqual(s.backend,"local_graph_json"); a.strictEqual(i.unaddressed_callers[0].caller_file,"src/caller.py"); a.strictEqual(ap.outcome,"tasks_appended");' "$sp_s" "$sp_i" "$sp_a"
      [ -f "specs/001-sp/graph-context.md" ]
      [ -f "specs/001-sp/impact-report.md" ]
    )

    # v1.6.1 R1: speckit_graph_hooks (on | off | status) across Python 3 & Node.js fallback
    local hk_empty="${root_dir}/hooks proj[v1.6.1]"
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

    # Rich YAML preservation & partial/invalid checks
    local hk_rich="${root_dir}/hooks rich[v1.6.1]"
    mkdir -p "${hk_rich}/.specify"
    printf '\xef\xbb\xbf# Ext config\ninstalled: [ext-alpha, ext-beta]\nsettings:\n  note: "team: alpha # test"\ncustom_empty: {}\nnull_section:\nhooks:\n  after_clarify:\n    extension: other-ext\n    command: speckit.other\n    enabled: true\n    optional: true\n    condition: "env.CI is set"\n  before_analyze:\n    - extension: other-analyzer\n      command: other.cmd\n      enabled: true\n      prompt: "Check: [a] #b"\n    - extension: speckit-graph\n      command: speckit.graph\n      enabled: true\n  after_tasks: []\n  custom_event:\n    - extension: custom-ext\n      command: custom.cmd\n      enabled: true\n' > "${hk_rich}/.specify/extensions.yml"
    local r_on r_off r_yml_on r_yml_off
    r_on="$(speckit_graph_hooks "${hk_rich}" "on" | tr -d '\r')"
    r_yml_on="$(cat "${hk_rich}/.specify/extensions.yml")"
    r_off="$(speckit_graph_hooks "${hk_rich}" "off" | tr -d '\r')"
    r_yml_off="$(cat "${hk_rich}/.specify/extensions.yml")"

    local hk_part="${root_dir}/hooks_partial"
    mkdir -p "${hk_part}/.specify"
    printf 'hooks:\n  after_clarify:\n    extension: speckit-graph\n    command: speckit.graph\n    enabled: true\n    condition: null\n  before_analyze:\n    - extension: speckit-graph\n      command: speckit.graph\n      enabled: false\n  after_converge:\n    - extension: speckit-graph\n      command: speckit.graph\n      enabled: true\n      condition: "env.CI == 1"\n' > "${hk_part}/.specify/extensions.yml"
    local p_st
    p_st="$(speckit_graph_hooks "${hk_part}" "status" | tr -d '\r')"

    printf '\thooks:\n  after_clarify: []\n' > "${hk_part}/.specify/extensions.yml"
    local bad_sha_before bad_sha_after
    bad_sha_before="$(node -e 'const c=require("crypto"),fs=require("fs");process.stdout.write(c.createHash("sha256").update(fs.readFileSync(process.argv[1])).digest("hex"));' "$(host_path "${hk_part}/.specify/extensions.yml")")"
    for bad_act in status on off; do
      if speckit_graph_hooks "${hk_part}" "${bad_act}" >/dev/null 2>&1; then
        echo "ASSERT FAILED: ${label}: tab-indented YAML should fail on ${bad_act}" >&2
        exit 1
      fi
    done
    bad_sha_after="$(node -e 'const c=require("crypto"),fs=require("fs");process.stdout.write(c.createHash("sha256").update(fs.readFileSync(process.argv[1])).digest("hex"));' "$(host_path "${hk_part}/.specify/extensions.yml")")"
    assert_eq "$bad_sha_after" "$bad_sha_before" "${label}: invalid YAML left untouched"

    node - "$label" "$(host_path "${hk_empty}/.specify/extensions.yml")" "$(host_path "${hk_rich}/.specify/extensions.yml")" "$(host_path "${root_dir}/hooks_summary.json")" "$hk_s0" "$hk_off0" "$hk_on1" "$hk_on2" "$hk_s1" "$hk_off1" "$hk_s2" "$hk_yml_on" "$hk_yml_off" "$r_on" "$r_off" "$r_yml_on" "$r_yml_off" "$p_st" <<'JS'
const assert = require("assert");
const fs = require("fs");
const [label, emptyYmlPath, richYmlPath, outPath, s0s, off0s, on1s, on2s, s1s, off1s, s2s, yOn, yOff, rOns, rOffs, rYOn, rYOff, pSts] = process.argv.slice(2);
const s0 = JSON.parse(s0s), off0 = JSON.parse(off0s), on1 = JSON.parse(on1s), on2 = JSON.parse(on2s), s1 = JSON.parse(s1s), off1 = JSON.parse(off1s), s2 = JSON.parse(s2s);
const rOn = JSON.parse(rOns), rOff = JSON.parse(rOffs), pSt = JSON.parse(pSts);

assert.strictEqual(s0.file_exists, false, label + ": s0 file_exists");
assert.strictEqual(s0.overall_state, "off", label + ": s0 off");
assert.strictEqual(off0.removed_count, 0, label + ": off0 removed_count");
assert.strictEqual(on1.overall_state, "on", label + ": on1 on");
assert.strictEqual(on1.modified, true, label + ": on1 modified");
assert.strictEqual(on2.overall_state, "on", label + ": on2 idempotent");
assert.strictEqual((yOn.match(/command:\s*speckit\.graph/g) || []).length, 3, label + ": 3 managed commands");
assert.strictEqual(s1.overall_state, "on", label + ": s1 on");
assert.strictEqual(off1.overall_state, "off", label + ": off1 off");
assert.strictEqual(off1.removed_count, 3, label + ": off1 removed 3");
assert.ok(/^hooks:\s*\{\}/m.test(yOff), label + ": off writes hooks: {}");
assert.strictEqual(s2.overall_state, "off", label + ": s2 off");
assert.strictEqual(s2.file_exists, true, label + ": s2 file_exists");

assert.strictEqual(rOn.overall_state, "on", label + ": rich on");
assert.strictEqual(rOn.unrelated_hook_count, 3, label + ": rich unrelated 3");
assert.ok(rYOn.includes("ext-alpha") && rYOn.includes("other-ext") && rYOn.includes("other-analyzer") && rYOn.includes("custom-ext") && /after_tasks:\s*\[\]/.test(rYOn), label + ": rich on preserves unrelated entries");
assert.strictEqual(rOff.overall_state, "off", label + ": rich off");
assert.strictEqual(rOff.removed_count, 3, label + ": rich off removed 3");
assert.strictEqual(rOff.unrelated_hook_count, 3, label + ": rich off keeps 3 unrelated");
assert.ok(!rYOff.includes("speckit-graph") && !rYOff.includes("speckit.graph"), label + ": rich off removes all speckit-graph");
assert.ok(rYOff.includes("other-ext") && rYOff.includes("other-analyzer") && rYOff.includes("custom-ext") && /after_tasks:\s*\[\]/.test(rYOff), label + ": rich off keeps unrelated");

assert.strictEqual(pSt.overall_state, "partial", label + ": partial");
assert.strictEqual(pSt.managed_hooks.after_clarify.effective_status, "active", label + ": after_clarify active");
assert.strictEqual(pSt.managed_hooks.before_analyze.effective_status, "disabled", label + ": before_analyze disabled");
assert.strictEqual(pSt.managed_hooks.after_converge.effective_status, "skipped_by_condition", label + ": after_converge skipped_by_condition");

for (const fp of [emptyYmlPath, richYmlPath]) {
  const b = fs.readFileSync(fp);
  assert.ok(!(b.length >= 3 && b[0] === 0xEF && b[1] === 0xBB && b[2] === 0xBF), label + ": BOM-free " + fp);
  assert.ok(!b.toString("utf8").includes("\r"), label + ": LF-only " + fp);
}
fs.writeFileSync(outPath, JSON.stringify({ s0, off0, on1, on2, s1, off1, s2, yOn, yOff, rOn, rOff, rYOn, rYOff, pSt }, null, 2) + "\n", "utf8");
JS
  )
}

run_graph_bash_suite "Graph(Python)" "${GRAPH_SUITE_BASE}/py" "${GRAPH_SUITE_BASE}/py_summary.json"
(
  unset _SPECKIT_GRAPH_RUNTIME _SPECKIT_GRAPH_IS_WIN32
  python3() { return 127; }
  python() { return 127; }
  _speckit_graph_detect_runtime
  assert_eq "${_SPECKIT_GRAPH_RUNTIME}" "node" "Graph(Node): runtime falls back to node when python3/python return 127"
  run_graph_bash_suite "Graph(Node)" "${GRAPH_SUITE_BASE}/node" "${GRAPH_SUITE_BASE}/node_summary.json"
)
node - "$(host_path "${GRAPH_SUITE_BASE}/py_summary.json")" "$(host_path "${GRAPH_SUITE_BASE}/node_summary.json")" "$(host_path "${GRAPH_SUITE_BASE}/py/hooks_summary.json")" "$(host_path "${GRAPH_SUITE_BASE}/node/hooks_summary.json")" <<'JS'
const assert = require("assert");
const fs = require("fs");
const pyObj = JSON.parse(fs.readFileSync(process.argv[2], "utf8"));
const nodeObj = JSON.parse(fs.readFileSync(process.argv[3], "utf8"));
assert.deepStrictEqual(nodeObj, pyObj, "v1.6.1: Python 3 and Node.js speckit-graph helper outputs must have 100% JSON & Markdown parity");
const pyHk = JSON.parse(fs.readFileSync(process.argv[4], "utf8"));
const nodeHk = JSON.parse(fs.readFileSync(process.argv[5], "utf8"));
assert.deepStrictEqual(nodeHk, pyHk, "v1.6.1(R1): Python 3 and Node.js speckit_graph_hooks outputs must have 100% JSON & YAML parity");
JS

echo "[Bash] Testing v1.6.1 install.sh 6-target --with-graphify matrix (relative + bracketed [v1.6] + idempotent reinstall)..."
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
  assert_eq "$(find "./cfg_ag[v1.6]/skills" -mindepth 1 -maxdepth 1 -type d -name 'speckit-*' | wc -l | tr -d ' ')" "13" "install.sh antigravity --with-graphify keeps 13 skills in skills/"
  [ ! -e "./cfg_ag[v1.6]/skills/speckit-graph" ]
  [ -f "./cfg_ag[v1.6]/plugins/speckit-graph/plugin.json" ]
  [ -f "./cfg_ag[v1.6]/plugins/speckit-graph/skills/speckit-graph/SKILL.md" ]
  [ ! -e "./cfg_ag[v1.6]/plugins/speckit-graph/speckit-graph" ]
  [ ! -e "./cfg_ag[v1.6]/plugins/speckit-graph/mcp_config.json" ]

  # agy (--addon-only --with-graphify + idempotent reinstall)
  "${REPO_ROOT}/install.sh" --addon-only --target agy --config-root "./cfg_agy[v1.6]" --with-graphify >/dev/null
  "${REPO_ROOT}/install.sh" --addon-only --target agy --config-root "./cfg_agy[v1.6]" --with-graphify >/dev/null
  assert_eq "$(find "./cfg_agy[v1.6]/skills" -mindepth 1 -maxdepth 1 -type d -name 'speckit-*' | wc -l | tr -d ' ')" "4" "install.sh agy --addon-only --with-graphify keeps 4 Plus skills in skills/"
  [ -f "./cfg_agy[v1.6]/plugins/speckit-graph/plugin.json" ]
  [ ! -e "./cfg_agy[v1.6]/plugins/speckit-graph/speckit-graph" ]

  # codex, claude, cursor (--addon-only --with-graphify + idempotent reinstall)
  for tgt in codex claude cursor; do
    "${REPO_ROOT}/install.sh" --addon-only --target "${tgt}" --config-root "./cfg_${tgt}[v1.6]" --with-graphify >/dev/null
    "${REPO_ROOT}/install.sh" --addon-only --target "${tgt}" --config-root "./cfg_${tgt}[v1.6]" --with-graphify >/dev/null
    assert_eq "$(find "./cfg_${tgt}[v1.6]/skills" -mindepth 1 -maxdepth 1 -type d -name 'speckit-*' | wc -l | tr -d ' ')" "5" "install.sh ${tgt} --addon-only --with-graphify installs 5 skills"
    [ -f "./cfg_${tgt}[v1.6]/skills/speckit-graph/SKILL.md" ]
    [ -f "./cfg_${tgt}[v1.6]/skills/speckit-graph/references/graph-protocol.md" ]
    [ ! -e "./cfg_${tgt}[v1.6]/skills/speckit-graph/speckit-graph" ]
    [ ! -e "./cfg_${tgt}[v1.6]/plugins/speckit-graph" ]
  done

  # workspace (--addon-only --with-graphify + idempotent reinstall)
  "${REPO_ROOT}/install.sh" --addon-only --target workspace --workspace-path "./ws[v1.6]" --with-graphify >/dev/null
  "${REPO_ROOT}/install.sh" --addon-only --target workspace --workspace-path "./ws[v1.6]" --with-graphify >/dev/null
  assert_eq "$(find "./ws[v1.6]/.agents/skills" -mindepth 1 -maxdepth 1 -type d -name 'speckit-*' | wc -l | tr -d ' ')" "5" "install.sh workspace --addon-only --with-graphify installs 5 skills"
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
assert_eq "$(find "${TEMP_HOME_AG}/.gemini/config/skills" -mindepth 1 -maxdepth 1 -type d -name 'speckit-*' | wc -l | tr -d ' ')" "5" "install.sh temp HOME --addon-only keeps 1 core + 4 Plus skills"
[ ! -e "${TEMP_HOME_AG}/.gemini/config/skills/speckit-graph" ]
[ -f "${TEMP_HOME_AG}/.gemini/config/plugins/speckit-bridge/plugin.json" ]
[ -f "${TEMP_HOME_AG}/.gemini/config/plugins/speckit-graph/plugin.json" ]
[ -f "${TEMP_HOME_AG}/.gemini/config/plugins/speckit-graph/skills/speckit-graph/SKILL.md" ]
[ ! -e "${TEMP_HOME_AG}/.gemini/config/plugins/speckit-graph/mcp_config.json" ]

echo "[Bash] Testing M2/v1.6.1 repo-wide UTF-8 no-BOM + LF across tracked files and < 24000 B across all 14 SKILL.md files..."
"$PY_BIN" - "$(host_path "${REPO_ROOT}")" <<'PY'
import pathlib, re, subprocess, sys

repo = pathlib.Path(sys.argv[1])
proc = subprocess.run(["git", "-C", str(repo), "ls-files", "-z"], stdout=subprocess.PIPE, check=True)
tracked = [p for p in proc.stdout.decode("utf-8").split("\0") if p]
assert len(tracked) > 0, "Expected tracked files"
for rel in tracked:
    fp = repo / rel
    raw = fp.read_bytes()
    assert not raw.startswith(b"\xef\xbb\xbf"), f"UTF-8 BOM found in {rel}"
    raw.decode("utf-8")
    assert b"\r" not in raw, f"CR/CRLF found in {rel}"

skill_files = sorted(list((repo / "skills").glob("*/SKILL.md")) + list((repo / "addons").glob("*/skills/*/SKILL.md")))
assert len(skill_files) == 14, f"Expected 14 SKILL.md files, found {len(skill_files)}"
for sf in skill_files:
    raw = sf.read_bytes()
    assert len(raw) < 24000, f"{sf} total bytes {len(raw)} >= 24000"
    txt = raw.decode("utf-8")
    m = re.match(r"^---\n.*?\n---\n(.*)$", txt, re.S)
    assert m is not None, f"{sf} missing YAML frontmatter"
    body_bytes = len(m.group(1).encode("utf-8"))
    assert body_bytes < 24000, f"{sf} body bytes {body_bytes} >= 24000"

graph_skill_txt = (repo / "addons/speckit-graph/skills/speckit-graph/SKILL.md").read_text(encoding="utf-8")
assert "uv tool install graphifyy" in graph_skill_txt, "speckit-graph SKILL.md missing uv tool install graphifyy"
assert "two 'y's" in graph_skill_txt and "two `y`s" in graph_skill_txt, "speckit-graph SKILL.md missing two-y graphifyy warning"
assert "Automatic Hook Invocation" in graph_skill_txt and "Direct Interactive" in graph_skill_txt, "speckit-graph SKILL.md missing hook vs interactive Priority 3 split"
assert "NEVER silently install `graphifyy`" in graph_skill_txt, "speckit-graph SKILL.md missing no-silent-install guardrail"
assert re.search(r"hooks\s+<on\s*\\?\|\s*off\s*\\?\|\s*status>", graph_skill_txt) and "INVALID_GRAPH_HOOK_ACTION" in graph_skill_txt, "speckit-graph SKILL.md missing hooks CLI contract"
auto_skill_txt = (repo / "skills/speckit-autoloop/SKILL.md").read_text(encoding="utf-8")
assert "--graph" in auto_skill_txt and "code_tasks_sha256" in auto_skill_txt and "audit_mutation_violation" in auto_skill_txt, "speckit-autoloop SKILL.md missing --graph / SHA-256 cache contract"
for doc_rel in ("addons/speckit-graph/README.md", "README.md", "README.vi.md"):
    doc_txt = (repo / doc_rel).read_text(encoding="utf-8")
    assert "uv tool install graphifyy" in doc_txt, f"{doc_rel} missing uv tool install graphifyy"
    assert "v1.6.1" in doc_txt and "hooks" in doc_txt, f"{doc_rel} missing v1.6.1 or hooks docs"
PY

echo "[Bash] ALL BASH CHECKS PASSED!"
