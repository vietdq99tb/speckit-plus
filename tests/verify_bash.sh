#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ORCH_MD="${REPO_ROOT}/skills/speckit-team-implement/references/teamwork-orchestration.md"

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

HELPERS_SH="$(mktemp)"
TMP_BASE="$(mktemp -d)"
cleanup() {
  rm -f "${HELPERS_SH}"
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

# shellcheck source=/dev/null
source "${HELPERS_SH}"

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
    "version": "1.3.1",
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

  # Reset HEAD back to base_sha -> must downgrade to dispatched & clear verified_*
  git reset --hard "$base_sha" >/dev/null
  if resolve_verified_resume "$state_file" "wave-1" "specs/001/tasks.md" >/dev/null; then
    echo "ASSERT FAILED: expected resolve_verified_resume to fail after git reset" >&2
    exit 1
  fi
  st_after="$("$PY_BIN" -c 'import json,sys; st=json.load(open(sys.argv[1])); w=st["waves"][0]; print(w["status"], w["verified_fingerprint"], w["integrated_sha"])' "$state_file_py" | tr -d '\r')"
  assert_eq "$st_after" "dispatched None None" "branch mode git reset downgrades to dispatched and clears verified_*/integrated_sha"

  # inherit mode untracked file deletion detection
  printf 'untracked v1\n' > src/new_file.py
  trace_inh="$(capture_verified_trace "$base_sha" "specs/001/tasks.md" "src/new_file.py")"
  "$PY_BIN" - "$state_file_py" "$base_sha" "$trace_inh" <<'PY'
import json, sys
sp, base_sha, trace_str = sys.argv[1:]
tr = json.loads(trace_str)
st = {
    "version": "1.3.1",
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
    "version": "1.3.1",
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
    "version": "1.3.1",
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
    "version": "1.3.1",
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
    "version": "1.3.1",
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
    "version": "1.3.1",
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
  version: "1.3.1",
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
  version: "1.3.1",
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
  assert_eq "$st_ngit_after" "dispatched 1 null" "node fallback integrates idempotently and downgrades git reset to dispatched"
)

echo "[Bash] Testing R6 install.sh into isolated temp --config-root (default 12 skills & --addon-only)..."
INST_FULL="${TMP_BASE}/inst_full"
"${REPO_ROOT}/install.sh" --target antigravity --config-root "${INST_FULL}" >/dev/null
skill_count_full="$(find "${INST_FULL}/skills" -mindepth 1 -maxdepth 1 -type d -name 'speckit-*' | wc -l | tr -d ' ')"
assert_eq "$skill_count_full" "12" "install.sh default installs all 12 skills"
grep -q '"version": "1.3.1"' "${INST_FULL}/plugins/speckit-bridge/plugin.json"

INST_ADDON="${TMP_BASE}/inst_addon"
mkdir -p "${INST_ADDON}/skills/speckit-specify"
printf 'CORE_PRESERVED\n' > "${INST_ADDON}/skills/speckit-specify/SKILL.md"
"${REPO_ROOT}/install.sh" --addon-only --target antigravity --config-root "${INST_ADDON}" >/dev/null
assert_eq "$(cat "${INST_ADDON}/skills/speckit-specify/SKILL.md")" "CORE_PRESERVED" "install.sh --addon-only preserves core skills"
[ -d "${INST_ADDON}/skills/speckit-team-implement" ]
[ -d "${INST_ADDON}/skills/speckit-discuss" ]
[ -d "${INST_ADDON}/skills/speckit-council" ]
grep -q '"version": "1.3.1"' "${INST_ADDON}/plugins/speckit-bridge/plugin.json"

echo "[Bash] ALL BASH CHECKS PASSED!"
