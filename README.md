# coding-skills
Theis repo has all my coding skills that I use with different coding agents.

## Data science skills

- [`ds-project-setup`](skills/ds-project-setup/SKILL.md) — When creating a new Python data science or ML project, or adding pipeline stages, dependencies, Make targets, or tooling to an existing one.
- [`ds-data-processing`](skills/ds-data-processing/SKILL.md) — When writing or modifying data loading, cleaning, preprocessing, sampling, splitting, or data validation code in a Python data science project.
- [`ds-feature-engineering`](skills/ds-feature-engineering/SKILL.md) — When creating, modifying, naming, validating, or evaluating features for a Python machine learning project.
- [`ds-model-training`](skills/ds-model-training/SKILL.md) — When writing or modifying model training, tuning, scoring, experiment tracking, or results reporting code in a Python machine learning project.

Evidence and decisions behind the rules are in [`skills/STYLE_NOTES.md`](skills/STYLE_NOTES.md).

## How to use

Run `./install.sh /path/to/project` to copy `AGENTS.md`, `CLAUDE.md`, the skills, and the guardrail files into that project.
`CLAUDE.md` only imports `AGENTS.md`, so edit `AGENTS.md` when the shared instructions change.
The installer refuses to overwrite existing files; re-run with `--force` to back them up and replace them.
It never overwrites an existing `.gitignore`; it appends missing guardrail lines only.
Claude Code reads `CLAUDE.md` and `.claude/skills/`. Grok reads `AGENTS.md` and `CLAUDE.md`, and finds the skills under `.grok/skills/`, `.agents/skills/`, and `.claude/skills/`.

## Guardrails

Advisory layer: `AGENTS.md` tells the agent what never to do. The agent can still ignore it.

Enforced layers:
- Agent permissions in `.claude/settings.json` and `.grok/config.toml` deny or ask before a matching tool call.
- The shared hook `.claude/hooks/guard.py` blocks destructive git and shell commands. Grok also loads it from `.grok/hooks/guard.json`.
- Sandboxes make raw data read-only and hide credential files from shell commands.
- Pre-commit and the `guardrails` CI workflow block secrets, data files, and failed lint or type checks. Local hooks can be skipped; CI and GitHub branch rules cannot.

Raw data defaults to `data/raw/`. If a project keeps original files elsewhere, change every `data/raw` entry. See `.claude/raw-data-paths.txt` after install. Example: flight-ranking uses `data/train.parquet` and `data/test.parquet`.

After install, do these steps by hand:
1. Run `pre-commit install --hook-type pre-commit --hook-type pre-push`.
2. On GitHub, protect `main` with a ruleset or branch protection: require a pull request, require the `guardrails` check, and block force pushes and deletion.
3. In Grok, trust the folder and start with `grok --sandbox ds-guarded`.

The research notes are in [`docs/guardrails-research.md`](docs/guardrails-research.md). Optional user-level Grok settings are in [`docs/grok-user-config.toml`](docs/grok-user-config.toml); merge them into `~/.grok/config.toml`, and do not copy them into a project.
