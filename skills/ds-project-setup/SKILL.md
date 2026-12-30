---
name: ds-project-setup
description: "When creating a new Python data science or ML project, or adding pipeline stages, dependencies, Make targets, or tooling to an existing one."
---

# Data science project setup

Apply these conventions to new projects and new code.

## Readability first

Readability is the primary goal. When two versions work, choose the one that is easier to read.

- Start each module with a docstring explaining what the stage does, what it reads and writes, and how to run it. Define paths, thresholds, and parameters as descriptive UPPER_CASE constants at the top.
- Use plain functions with descriptive snake_case names, such as `add_history_features` and `read_features`. Write small private helpers for individual steps and compose them in one public entry point with `.pipe(...)`.
- Build short pandas chains: group related columns in one `.assign(...)`, put each chained operation on its own line, and name important intermediate results. Write short docstrings and comment on the reasons behind non-obvious choices.
- Indent pipeline code with tabs. Format with Ruff at 88 characters and double quotes.
- Give each pipeline stage its own module and Makefile target, so a reader can follow the flow from input files to results.
- General readability guidance, consistent with this style: avoid clever one-liners and deeply nested expressions. Split them into named steps when that makes the logic clearer.

## Layout

Use a flat `src/` package imported from the project root as `src.<module>`. Add `src/__init__.py` and `tests/__init__.py`.

```text
.
├── Makefile
├── README.md
├── RESULTS.md                 # written account of findings, once there are results
├── pyproject.toml
├── uv.lock
├── .python-version
├── .pre-commit-config.yaml
├── .gitignore
├── .github/workflows/tests.yml
├── data/                      # original input files; not committed when large or restricted
│   └── sample/                # optional sample, when the full data is too large
├── experiments/               # 01_data_exploration.ipynb, 02_feature_engineering.ipynb
├── scripts/                   # preparatory scripts, e.g. make_sample.py
├── src/
│   ├── data.py                # loading, cleaning, splits, writing and reading feature files
│   ├── features.py            # feature definitions and FEATURE_GROUPS
│   ├── train_model.py         # training; writes models and predictions
│   ├── score.py               # fixed metrics over saved predictions
│   ├── track.py               # MLflow logging
│   └── results.py             # writes results/
├── tests/                     # test_data.py, test_features.py, test_score.py
├── outputs/                   # gitignored: features/, models/, predictions/
└── results/                   # committed summary: metrics.json, metrics.png, README.md
```

- Create only the modules the project needs now. Keep code simple and change only what the task requires.
- Write plain functions that take data and parameters and return results. Reserve classes for cases that need them, such as FastAPI/Pydantic request schemas.
- Put reusable logic in `src/`. Use numbered notebooks in `experiments/` for exploration and analysis, and import from `src` there. State the goal at the top of a notebook, write findings after the evidence, and end with a summary.
- Add an API or Docker files only when the project needs serving. When serving is needed, use FastAPI with Pydantic request models.

## Dependencies and formatting

- Use uv with a standard `[project]` section in `pyproject.toml`, Python 3.11 or newer, and a committed `uv.lock`. Put development tools under `[project.optional-dependencies] dev`.
- Default to pandas and NumPy for data processing, feature engineering, and scoring. Use lazy Polars only for loading or sampling large raw files that do not fit comfortably in memory. Use PyArrow for Parquet.
- For tabular models, use LightGBM gradient-boosted trees by default.

```toml
[project]
name = "my_project"
version = "0.1.0"
description = ""
requires-python = ">=3.11"
dependencies = [
    "pandas>=3",
    "numpy",
    "pyarrow",
    "lightgbm",
    "mlflow",
    "matplotlib",
]

[project.optional-dependencies]
dev = ["pytest>=8.3.5", "pre-commit>=4.2.0"]

[tool.ruff]
line-length = 88

[tool.ruff.lint]
ignore = ["E501"]  # line too long, handled by formatter

[tool.ruff.format]
quote-style = "double"
indent-style = "tab"

[tool.ruff.lint.mccabe]
max-complexity = 10

[tool.mypy]
ignore_missing_imports = true
```

Python files in the pipeline use **tab indentation**, double quotes, and 88-character lines. Run `uvx ruff check --fix src scripts tests` and `uvx ruff format src scripts tests`. Notebooks may use spaces. The `[tool.ruff.format]` setting `indent-style = "tab"` enforces tabs, and all Python templates in these skills use them. Use tabs in `src/`, `scripts/`, and `tests/`.

Add a `.pre-commit-config.yaml` with Ruff (with `--fix`) and mypy, and a GitHub Actions workflow that runs `make lint`, `uv sync --locked --extra dev`, and `uv run pytest -v -rs` on pull requests and pushes to `main`.

## Paths and configuration

Define paths and parameters as uppercase module-level constants next to the code that uses them. Anchor paths to the repository root with `pathlib`.

```python
"""Data splits and feature files.

Time-based splits:
- train:   before 2025-09-01
- val:     2025-09-01 <= ... < 2025-10-01   (used to compare models)
- holdout: from 2025-10-01                 (checked only at the end)

Usage: python -m src.data   (writes outputs/features/{train,val,holdout}.parquet)
"""

from datetime import datetime
from pathlib import Path

import pandas as pd

from src.features import build_features

ROOT = Path(__file__).resolve().parents[1]
RAW = ROOT / "data" / "train.parquet"
OUTPUTS = ROOT / "outputs"
FEATURES_DIR = OUTPUTS / "features"
SPLITS: dict[str, tuple[datetime | None, datetime | None]] = {
	"train": (None, datetime(2025, 9, 1)),
	"val": (datetime(2025, 9, 1), datetime(2025, 10, 1)),
	"holdout": (datetime(2025, 10, 1), None),
}


def read_features() -> dict[str, pd.DataFrame]:
	"""The saved feature frames for each split."""
	return {name: pd.read_parquet(FEATURES_DIR / f"{name}.parquet") for name in SPLITS}


if __name__ == "__main__":
	FEATURES_DIR.mkdir(parents=True, exist_ok=True)
	feats = pd.read_parquet(RAW).pipe(build_features)
	start, end = SPLITS["train"]
	created = pd.to_datetime(feats["created_at"], format="ISO8601")
	train = feats[created < end]
	train.to_parquet(FEATURES_DIR / "train.parquet", index=False)
	print(f"train: {len(train):,} rows")
```

- Do not introduce a separate configuration library. Configuration stays in module-level constants.

## Pipeline and Makefile

- Make the Makefile the pipeline runner. Do not add a workflow orchestrator.
- Each stage is a module run from the root with `uv run python -m src.<module>`. It reads the previous stage's files and writes its own.
- Declare output files as Make targets whose prerequisites are their input data and the source files that produce them, so a stage reruns only when something changed.
- Give user-facing targets a `## ` help comment. `make help` is the default target.

```make
PY := uv run python
FEATURES := outputs/features/train.parquet
PREDICTIONS := outputs/predictions/val.parquet

.DEFAULT_GOAL := help
.PHONY: help install features train score all test lint clean

help: ## Show the targets
	@grep -E '^[a-z]+:.*## ' $(MAKEFILE_LIST) | awk 'BEGIN {FS = ":.*## "} {printf "  %-9s %s\n", $$1, $$2}'

install: ## Install dependencies, including dev tools
	uv sync --extra dev

features: $(FEATURES) ## Build feature files
train: $(PREDICTIONS) ## Train the model and write predictions

score: $(PREDICTIONS) ## Score validation predictions
	$(PY) -m src.score val

all: features train score ## Run everything

test: ## Run the tests
	uv run --extra dev pytest -q

lint: ## Ruff lint and format check
	uvx ruff check src scripts tests
	uvx ruff format --check src scripts tests

clean: ## Delete generated pipeline outputs
	rm -rf outputs

$(FEATURES): data/train.parquet src/data.py src/features.py
	$(PY) -m src.data

$(PREDICTIONS): $(FEATURES) src/train_model.py
	$(PY) -m src.train_model
```

If raw data must be downloaded by hand, make its Make target fail with a message explaining where to put it.

## Storage

- Save intermediate tables as Parquet with `index=False`.
- Gitignore `data/*` when data is large or restricted, and always gitignore `outputs/`, `mlflow.db`, `mlruns/`, and `.venv/`. Commit `results/`.
- Keep result files independent of run timestamps so rerunning an unchanged model leaves them unchanged.

## Python code conventions

- Start each pipeline module with a docstring describing its purpose, inputs, outputs, and a `Usage: python -m src.<module>` line. Run file-writing entry points under `if __name__ == "__main__":`, directly or through `main()`.
- Import project modules as `from src.data import RAW`. Group imports: standard library, third party, local.
- Use `import numpy as np` and `import pandas as pd`.
- Annotate function arguments and return values with `pd.DataFrame`, `pd.Series`, `np.ndarray`, `Path`, and built-in generics such as `dict[str, list[str]]` and `datetime | None`.
- Write short, plain docstrings: one line saying what the function returns or transforms, plus extra lines only for constraints. Do not add boilerplate Args/Returns sections.
- Use snake_case for functions, variables, and new columns; UPPER_CASE for constants and parameter dictionaries.
- Prefix module-internal helpers and intermediate columns with an underscore.
- Report progress with f-string `print()` calls at the entry points, for example `print(f"{name}: {len(frame):,} rows")`. Do not add a logging framework unless one exists.
- Use comments to explain why a choice was made, especially about missing values, ordering, or leakage.
- Fail explicitly on invalid input with `raise ValueError(...)`; use a short `assert` for internal invariants.

## Tests

- Write pytest functions in `tests/test_<module>.py`, named `test_<expected_behaviour>`.
- Build small synthetic DataFrames directly in the test file. Use `@pytest.mark.parametrize` and `pytest.raises(ValueError)` for invalid inputs.
- Skip tests that need uncommitted data with `pytest.mark.skipif(..., reason="...")` so CI still passes.
- Run `make lint` and `make test` before finishing.

## README

Keep the README current: what the project does, quick start (`make install`, data placement, `make all`), data and splits, a table of each Make step with what it reads and writes, and the tools used.
