# coding-skills
Theis repo has all my coding skills that I use with different coding agents.

## Data science skills

- [`ds-project-setup`](skills/ds-project-setup/SKILL.md) — When creating a new Python data science or ML project, or adding pipeline stages, dependencies, Make targets, or tooling to an existing one.
- [`ds-data-processing`](skills/ds-data-processing/SKILL.md) — When writing or modifying data loading, cleaning, preprocessing, sampling, splitting, or data validation code in a Python data science project.
- [`ds-feature-engineering`](skills/ds-feature-engineering/SKILL.md) — When creating, modifying, naming, validating, or evaluating features for a Python machine learning project.
- [`ds-model-training`](skills/ds-model-training/SKILL.md) — When writing or modifying model training, tuning, scoring, experiment tracking, or results reporting code in a Python machine learning project.

Evidence and decisions behind the rules are in [`skills/STYLE_NOTES.md`](skills/STYLE_NOTES.md).

## How to use

Run `./install.sh /path/to/project` to copy `AGENTS.md`, `CLAUDE.md`, and the skills into that project.
`CLAUDE.md` only imports `AGENTS.md`, so edit `AGENTS.md` when the shared instructions change.
The installer refuses to overwrite existing files; re-run with `--force` to back them up and replace them.
Claude Code reads `CLAUDE.md` and `.claude/skills/`. Grok reads `AGENTS.md` and `CLAUDE.md`, and finds the skills under `.grok/skills/`, `.agents/skills/`, and `.claude/skills/`.
