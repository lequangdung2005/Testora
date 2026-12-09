#!/usr/bin/env python3
"""List all PRs where Testora raised a warning.

Reads the per-PR logs written by run.sh (.cache/<project>/<pr>/logs.json).
A warning is every "Classification" event the classifier ruled "regression"
(i.e. not an intended change), in a run that completed. The later "Selected
expected behavior" step is ignored: whichever output it picks, the difference
was ruled unintended, so it is a warning -- adjudicated only as a true or a
false positive.

Usage:
    python3 -m testora.experiments.list_warnings
    python3 -m testora.experiments.list_warnings --projects marshmallow,pandas
    python3 -m testora.experiments.list_warnings --detail
    python3 -m testora.experiments.list_warnings --summary
    python3 -m testora.experiments.list_warnings --dump marshmallow:2731
"""

import argparse
import json
import os
from collections import Counter

REPO_ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))))
DEFAULT_CACHE_DIR = os.path.join(REPO_ROOT, ".cache")

# Max chars of each test output to keep in --dump; build noise can make them huge.
_OUTPUT_TAIL_CHARS = 2000

DEFAULT_PROJECTS = ["marshmallow", "pandas", "scipy", "keras"]

_MAPPING = {
    "pandas": "Pandas",
    "scipy": "SciPy",
    "keras": "Keras",
    "marshmallow": "Marshmallow",
}


def _load_log(path):
    """Load a logs.json file, returning None if missing or invalid."""
    if not os.path.exists(path):
        return None
    with open(path, "r") as f:
        try:
            return json.load(f)
        except json.JSONDecodeError:
            return None


def _classifications(entries):
    """Return every classified difference."""
    results = []
    for entry in entries:
        if entry["message"] != "Classification":
            continue
        finding = dict(entry)
        finding["not_in_main"] = False
        results.append(finding)

    # "Difference not present in main anymore" is logged before the difference
    # it refers to gets classified; attach it as information only (Testora
    # itself does not discard such differences).
    pending_not_in_main = False
    cls_idx = 0
    for entry in entries:
        if entry["message"] == "Difference not present in main anymore":
            pending_not_in_main = True
        elif entry["message"] == "Classification":
            results[cls_idx]["not_in_main"] = pending_not_in_main
            pending_not_in_main = False
            cls_idx += 1
    return results


def _status(entries):
    """PR-level status, following the WebUI/LogParser precedence."""
    if entries is None:
        return "missing"
    messages = [e["message"] for e in entries]
    if any(m.startswith("Ignoring") for m in messages):
        return "ignored"
    if "Done with PR" not in messages:
        return "failed"
    classes = {f["classification"] for f in _classifications(entries)}
    if "regression" in classes:
        return "warning"
    for status in ("intended_change", "unknown"):
        if status in classes:
            return status
    if "Different outputs" in messages:
        return "difference_unclassified"
    return "no_difference"


def _warnings(entries):
    """Warnings of a completed run; like PatchGuru's stage == "completed" check,
    a crashed run is reported as failed, never as a warning."""
    if entries is None or not any(e["message"] == "Done with PR" for e in entries):
        return []
    return [f for f in _classifications(entries) if f["classification"] == "regression"]


def _pr_info(entries):
    for e in entries:
        if e["message"] == "Starting to check PR":
            return e.get("title", ""), e.get("url", "")
    return "", ""


def _sort_key(name):
    """Sort PR directory names numerically when possible."""
    return (0, int(name)) if name.isdigit() else (1, name)


def _pr_dirs(cache_dir, project):
    project_dir = os.path.join(cache_dir, project)
    if not os.path.isdir(project_dir):
        return []
    return [
        (pr_nb, os.path.join(project_dir, pr_nb))
        for pr_nb in sorted(os.listdir(project_dir), key=_sort_key)
        if os.path.isdir(os.path.join(project_dir, pr_nb))
    ]


def _enumerate_warnings(cache_dir, project):
    """Return a list of (pr_nb, warnings) for every PR with >= 1 warning."""
    flagged = []
    for pr_nb, pr_dir in _pr_dirs(cache_dir, project):
        warnings = _warnings(_load_log(os.path.join(pr_dir, "logs.json")))
        if warnings:
            flagged.append((pr_nb, warnings))
    return flagged


def dump_warning_context(cache_dir, project, pr_nb):
    """Print the full verification context for a PR's warnings as JSON.

    Exits non-zero (with a message on stderr) if the PR has no warning.
    """
    log_path = os.path.join(cache_dir, project, str(pr_nb), "logs.json")
    entries = _load_log(log_path)
    if entries is None:
        raise SystemExit(f"No readable log at {log_path}.")
    warnings = _warnings(entries)
    if not warnings:
        raise SystemExit(f"No warning found in {log_path} (or the run did not complete).")

    title, url = _pr_info(entries)
    context = {
        "project": project,
        "pr_nb": str(pr_nb),
        "title": title,
        "url": url,
        "log_path": log_path,
        "warnings": [
            {
                "test_code": f["test_code"],
                "old_output": f["old_output"][-_OUTPUT_TAIL_CHARS:],
                "new_output": f["new_output"][-_OUTPUT_TAIL_CHARS:],
                "old_is_crash": f["old_is_crash"],
                "new_is_crash": f["new_is_crash"],
                "classification_explanation": f["classification_explanation"],
                "not_in_main": f["not_in_main"],
            }
            for f in warnings
        ],
    }
    print(json.dumps(context, indent=2))


def _first_line(text, width=120):
    line = next((ln.strip() for ln in text.splitlines() if ln.strip()), "")
    return line[:width]


def main():
    parser = argparse.ArgumentParser(description="List PRs where Testora raised a warning")
    parser.add_argument("--projects", default=",".join(DEFAULT_PROJECTS),
                        help="Comma-separated project names (default: all)")
    parser.add_argument("--cache-dir", default=DEFAULT_CACHE_DIR,
                        help=f"Directory run.sh wrote results to (default: {DEFAULT_CACHE_DIR})")
    parser.add_argument("--detail", action="store_true",
                        help="Show the classifier's explanation for each warning")
    parser.add_argument("--summary", action="store_true",
                        help="Also print per-project PR status counts")
    parser.add_argument("--dump", metavar="PROJECT:PR",
                        help="Print full verification context JSON for a single PR's warnings")
    args = parser.parse_args()

    # --dump: emit full context for one PR and exit.
    if args.dump:
        if ":" not in args.dump:
            raise SystemExit("Invalid --dump value; expected PROJECT:PR (e.g. marshmallow:2731).")
        project, pr_nb = args.dump.split(":", 1)
        dump_warning_context(args.cache_dir, project.strip(), pr_nb.strip())
        return

    projects = [p.strip() for p in args.projects.split(",") if p.strip()]

    for project in projects:
        project_dir = os.path.join(args.cache_dir, project)
        if not os.path.isdir(project_dir):
            print(f"[{project}] No cache directory found at {project_dir}")
            continue

        flagged = _enumerate_warnings(args.cache_dir, project)
        label = _MAPPING.get(project, project)
        print(f"\n=== {label} ({len(flagged)} PR{'s' if len(flagged) != 1 else ''} with warnings) ===")
        for pr_nb, warnings in flagged:
            note = f" [{len(warnings)} warnings]" if len(warnings) > 1 else ""
            if any(f["not_in_main"] for f in warnings):
                note += " [not in main anymore]"
            print(f"  PR #{pr_nb}{note}")
            if args.detail:
                for f in warnings:
                    print(f"      {_first_line(f['classification_explanation'])}")

        if args.summary:
            counts = Counter(
                _status(_load_log(os.path.join(pr_dir, "logs.json")))
                for _, pr_dir in _pr_dirs(args.cache_dir, project)
            )
            print("  status: " + ", ".join(f"{k}={v}" for k, v in sorted(counts.items())))


if __name__ == "__main__":
    main()
