# Changes for the PatchSage evaluation

Branch `patchsage-eval`, based on upstream `a29497f`. These are the edits used to run Testora
as a baseline in the PatchSage evaluation.

## Configuration
- `src/testora/Config.py`: `model_version` `gpt-5-mini-2025-08-07` → `openai/gpt-5.6-luna`
  (the same backbone as PatchSage, through OpenRouter); new `reasoning_effort = "medium"`.
- `src/testora/llms/OpenAIGPT.py`: OpenRouter `<provider>/<model>` names use the
  OpenRouter client; reasoning effort is passed through `extra_body`.
- `src/testora/prompts/PromptCommon.py`: `openai/` models get the same system message as `gpt`
  models. The prompt text is unchanged.

## Infrastructure (no effect on the technique)
- `src/testora/RegressionFinder.py`: clone directory can be overridden with `TESTORA_CLONES_DIR`.
- `src/testora/util/PullRequest.py`: the diff is fetched through the authenticated GitHub API
  when `.github_token` exists, with retries and a fallback to the public `.diff` URL.
- `src/testora/util/ClonedRepoManager.py`: one clone-state file per project, so projects can
  share a pool directory; chown clones back to the host user after container builds.
- `src/testora/execution/DockerExecutor.py`: pandas runs inside its `pandas-dev` mamba environment.
- `.devcontainer/`: Python 3.12 images, pandas setup script.

## Experiment scripts
- `src/testora/experiments/`: `run.sh` (per-project parallel runs, isolated repetitions),
  PR lists (`pr_list.txt`, `ablation_list.txt`, ...), and warning listing.
