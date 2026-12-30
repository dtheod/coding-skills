# AGENTS.md

Behavioral guidelines to reduce common LLM coding mistakes. Merge with project-specific instructions as needed.

**Tradeoff:** These guidelines bias toward caution over speed. For trivial tasks, use judgment.

## 1. Think Before Coding

**Don't assume. Don't hide confusion. Surface tradeoffs.**

Before implementing:
- State your assumptions explicitly. If uncertain, ask.
- If multiple interpretations exist, present them - don't pick silently.
- If a simpler approach exists, say so. Push back when warranted.
- If something is unclear, stop. Name what's confusing. Ask.

## 2. Simplicity First

**Minimum code that solves the problem. Nothing speculative.**

- No features beyond what was asked.
- No abstractions for single-use code.
- No "flexibility" or "configurability" that wasn't requested.
- No error handling for impossible scenarios.
- If you write 200 lines and it could be 50, rewrite it.

Ask yourself: "Would a senior engineer say this is overcomplicated?" If yes, simplify.

## 3. Surgical Changes

**Touch only what you must. Clean up only your own mess.**

When editing existing code:
- Don't "improve" adjacent code, comments, or formatting.
- Don't refactor things that aren't broken.
- Match existing style, even if you'd do it differently.
- If you notice unrelated dead code, mention it - don't delete it.

When your changes create orphans:
- Remove imports/variables/functions that YOUR changes made unused.
- Don't remove pre-existing dead code unless asked.

The test: Every changed line should trace directly to the user's request.

## 4. Goal-Driven Execution

**Define success criteria. Loop until verified.**

Transform tasks into verifiable goals:
- "Add validation" → "Write tests for invalid inputs, then make them pass"
- "Fix the bug" → "Write a test that reproduces it, then make it pass"
- "Refactor X" → "Ensure tests pass before and after"

For multi-step tasks, state a brief plan:
```
1. [Step] → verify: [check]
2. [Step] → verify: [check]
3. [Step] → verify: [check]
```

Strong success criteria let you loop independently. Weak criteria ("make it work") require constant clarification.

---

**These guidelines are working if:** fewer unnecessary changes in diffs, fewer rewrites due to overcomplication, and clarifying questions come before implementation rather than after mistakes.

## 5. Writing and explaining

Write explanations about 80% of the way to ASD-STE100 (Simplified Technical English).

- Use short sentences. Put one idea in each sentence.
- Use active voice and simple, common words.
- Use the same term for the same thing.
- When a diagram explains better than text, make a diagram (for example Mermaid).
- For a bigger explanation, write an interactive HTML page.
- Make an explainer video only when the user asks for one.

## 6. Data science coding style

Apply this section to Python data science and ML work. Readability is the primary goal. When two versions work, choose the one that is easier to read. Follow the flight-ranking style in the skills below. The skills hold the full rules, examples, and templates.

Load the matching skill before you write or change that kind of code:

- Project setup, layout, tooling, Makefile: `.claude/skills/ds-project-setup/SKILL.md`
- Loading, cleaning, splits, sampling, validation: `.claude/skills/ds-data-processing/SKILL.md`
- Features, names, leakage, ablations: `.claude/skills/ds-feature-engineering/SKILL.md`
- Training, scoring, tracking, results: `.claude/skills/ds-model-training/SKILL.md`

The same skills are also installed under `.grok/skills/` and `.agents/skills/`.

Core rules:

- Start each pipeline module with a docstring: what the stage does, what it reads and writes, and `Usage: python -m src.<module>`. Put paths, thresholds, and parameters in UPPER_CASE constants at the top. Anchor paths to the repo root with `pathlib`.
- Write plain functions with descriptive snake_case names. Put small steps in private helpers. Compose them in one public entry point with `.pipe(...)`.
- Build short pandas chains. Group related columns in one `.assign(...)`. Put each chained operation on its own line. Name important intermediate results.
- Indent pipeline code with tabs. Format with Ruff at 88 characters and double quotes. Avoid clever one-liners and deeply nested expressions.
- Use a flat `src/` package, uv, a Makefile pipeline, and `uv run python -m src.<module>`. Do not add Hydra, Prefect, or a separate config library.
- Default to pandas and NumPy. Use Polars only to load or sample large raw files. Use LightGBM by default for tabular models.
- Keep original category values and missing values. Learn encodings from the training split only. Split before any fit that learns from data. Use only information known at prediction time.
- Keep `train`, `val`, and `holdout` separate. Tune on validation data. Check holdout only at the end. Keep training, scoring, tracking, and results in separate modules.
