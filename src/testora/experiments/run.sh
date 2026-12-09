#!/usr/bin/env bash
# Run testora.RegressionFinder over every PR listed in $PR_LIST (default:
# ablation_list.txt, the RQ3 subset -- the main run over pr_list.txt is done).
#
# PRs within one project run sequentially: ClonedRepoManager keeps one
# checkout state per project pool (clone_state_<project>.json) and hands out
# its three clones/containers, so two concurrent runs for the same project
# would race on the same clone/container.
#
# Different projects run in parallel: each project has its own clone
# subdirectory, its own state file and its own Docker containers
# (e.g. marshmallow-dev1..3 vs pandas-dev1..3). RegressionFinder also writes
# scratch files into its working directory (temp.tar, coverage_report,
# logs_<timestamp>.json, data/llm_cache/), so every project runs from its own
# working directory under .runs/<project>/.
#
# Per-PR output: .cache/<project>/<pr>/{logs.json,run.log}. A PR whose
# logs.json already reached "Done with PR" is not rerun; set FORCE=1 to rerun.
#
# Repetitions: set REPS below (or via env). Each rep N >= 1 is fully
# isolated -- its own cache root .cache/rep<N>/<project>/<pr>/, its own
# working dirs .runs/rep<N>/<project>/ (so data/llm_cache/ and every scratch
# file are fresh, nothing reused from rep 0 or another rep) and its own log dir
# logs/rep<N>/. Rep 0 is the finished main run (plain .cache/ and .runs/).
# Within a project the reps run one after another (they share its
# clones/containers); projects still run in parallel.
#
# Env overrides:
#   REPS                space-separated reps to run, e.g. REPS="1 2" (default:
#                       the REPS line below; 0 = main run)
#   PR_LIST             PR list to run (default: ablation_list.txt next to this
#                       script; pr_list.txt is the main-run list)
#   PYTHON              interpreter with testora installed (default: python3)
#   TESTORA_CLONES_DIR  clone pool (default: <parent of repo>/clones, where
#                       .devcontainer/setup_<project>.sh creates it)
#   FORCE=1             rerun PRs that already have a completed log
#
# Comment out a project below to skip it.
set -uo pipefail

PROJECTS=(
    marshmallow
    # pandas
    # keras
    scipy
)

# Repetitions to run, in order: 1, 2, ... (0 = the finished main run). Edit
# here, or override per invocation with `REPS="1 2" bash run.sh`.
_REPS_ENV="${REPS:-}"
REPS=(1 2)
[[ -n "$_REPS_ENV" ]] && read -ra REPS <<< "$_REPS_ENV"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../../.." && pwd)"
PR_LIST="${PR_LIST:-$SCRIPT_DIR/ablation_list.txt}"
STAMP="$(date +%Y%m%d-%H%M%S)"

for rep in "${REPS[@]}"; do
    if ! [[ "$rep" =~ ^(0|[1-9][0-9]*)$ ]]; then
        echo "REPS entries must be integers >= 1 (or 0 for the main run), got '$rep'" >&2
        exit 1
    fi
done

# Cache root, working-dir root and log dir of rep $1.
rep_cache_dir() { [[ "$1" == 0 ]] && echo "$REPO_ROOT/.cache" || echo "$REPO_ROOT/.cache/rep$1"; }
rep_work_root() { [[ "$1" == 0 ]] && echo "$REPO_ROOT/.runs" || echo "$REPO_ROOT/.runs/rep$1"; }
rep_log_dir() { [[ "$1" == 0 ]] && echo "$REPO_ROOT/logs/run_$STAMP" || echo "$REPO_ROOT/logs/rep$1/run_$STAMP"; }

PYTHON="${PYTHON:-python3}"
FORCE="${FORCE:-0}"
export TESTORA_CLONES_DIR="${TESTORA_CLONES_DIR:-$(dirname "$REPO_ROOT")/clones}"

for token in .github_token .openrouter_token; do
    if [[ ! -f "$REPO_ROOT/$token" ]]; then
        echo "Missing $REPO_ROOT/$token" >&2
        exit 1
    fi
done

# Print the first "Ignoring because ..." message of a Testora log, if any.
ignore_reason() {
    "$PYTHON" - "$1" <<'EOF'
import json, sys
try:
    entries = json.load(open(sys.argv[1]))
except (OSError, ValueError):
    sys.exit(0)
for e in entries:
    if e.get("message", "").startswith("Ignoring"):
        print(e["message"])
        break
EOF
}

is_done() {
    [[ -f "$1" ]] && grep -q '"message": "Done with PR"' "$1"
}

run_project() {
    local project="$1"
    shift
    local prs=("$@")

    for rep in "${REPS[@]}"; do
        local cache_dir log_dir
        cache_dir="$(rep_cache_dir "$rep")"
        log_dir="$(rep_log_dir "$rep")"
        mkdir -p "$log_dir"
        local log_file="$log_dir/${project}.log"
        local work_dir
        work_dir="$(rep_work_root "$rep")/$project"

        mkdir -p "$work_dir"
        for token in .github_token .openrouter_token; do
            ln -sf "$REPO_ROOT/$token" "$work_dir/$token"
        done
        cd "$work_dir" || return 1

        echo "[$project][rep $rep] starting ${#prs[@]} PR(s), cache $cache_dir -> $log_file"
        for pr in "${prs[@]}"; do
            local pr_dir="$cache_dir/$project/$pr"
            if [[ "$FORCE" != 1 ]] && is_done "$pr_dir/logs.json"; then
                echo "[$project][rep $rep] PR #$pr: cached, skipping" | tee -a "$log_file"
                continue
            fi
            mkdir -p "$pr_dir"
            rm -f logs_*.json

            echo "[$project][rep $rep] PR #$pr: starting $(date '+%Y-%m-%d %H:%M:%S')" | tee -a "$log_file"
            "$PYTHON" -m testora.RegressionFinder --project "$project" --pr "$pr" > "$pr_dir/run.log" 2>&1
            local rc=$?
            cat "$pr_dir/run.log" >> "$log_file"

            # the atexit hook stores the log even on a crash; keep it for debugging
            local produced
            produced="$(ls -t logs_*.json 2>/dev/null | head -n 1)"
            if [[ -n "$produced" ]]; then
                mv "$produced" "$pr_dir/logs.json"
            fi
            rm -f logs_*.json

            local now
            now="$(date '+%Y-%m-%d %H:%M:%S')"
            if [[ $rc -ne 0 ]] || ! is_done "$pr_dir/logs.json"; then
                echo "[$project][rep $rep] PR #$pr: FAILED (exit $rc) $now" | tee -a "$log_file"
                continue
            fi
            local reason
            reason="$(ignore_reason "$pr_dir/logs.json")"
            if [[ -n "$reason" ]]; then
                echo "[$project][rep $rep] PR #$pr: SKIPPED ($reason) $now" | tee -a "$log_file"
            else
                echo "[$project][rep $rep] PR #$pr: done $now" | tee -a "$log_file"
            fi
        done
        echo "[$project][rep $rep] all PR(s) finished"
    done
}

# Parse $PR_LIST: "[project]" section headers, one PR number per line,
# blank lines separate sections.
declare -A project_prs
current_project=""
while IFS= read -r raw_line || [[ -n "$raw_line" ]]; do
    line="$(echo "$raw_line" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')"
    [[ -z "$line" ]] && continue
    if [[ "$line" =~ ^\[(.+)\]$ ]]; then
        current_project="${BASH_REMATCH[1]}"
        project_prs["$current_project"]=""
        continue
    fi
    [[ -n "$current_project" ]] && project_prs["$current_project"]+="$line "
done < "$PR_LIST"

pids=()
launched=()
for project in "${PROJECTS[@]}"; do
    read -ra prs <<< "${project_prs[$project]:-}"
    if [[ ${#prs[@]} -eq 0 ]]; then
        echo "[$project] no PRs found in $PR_LIST, skipping"
        continue
    fi
    run_project "$project" "${prs[@]}" &
    pids+=($!)
    launched+=("$project")
done

exit_code=0
for i in "${!pids[@]}"; do
    wait "${pids[$i]}" || { echo "[${launched[$i]}] runner exited non-zero"; exit_code=1; }
done

echo "All projects finished (reps: ${REPS[*]}). Logs under $REPO_ROOT/logs/{rep<N>/,}run_$STAMP"
exit $exit_code
