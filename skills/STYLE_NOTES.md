# Style notes

Evidence for the four skills in this folder. **MC** = `multiclass-classification` (main, `b716abe`). **FR** = `flight-ranking` (main, `7a327eb`).

## Which repo is current

- MC code was written in May 2022. Its last code commit was 2022-05-11; the November 2025 commits changed only the README.
- FR was started on 2026-11-22 and last changed on main on 2026-12-15. Its README says the project started from a template. The initial template includes unused Hydra config, `src/process.py` (authored as demo code by Khuyen Tran), a dummy FastAPI app, Docker files, an empty `src/utils.py`, and empty tests. Those files were not treated as preferred pipeline style.
- Danis confirmed that the skills should follow FR for everything because it is newer. MC is retained in these notes only as historical context.
- FR also has an unmerged Cursor Agent branch, `cursor/paired-hitrate-significance-cbd3` (2026-12-25). It follows the same module pattern and was not used as a source of rules.

## Shared code style

- Functional pipelines: both repos define plain functions. MC uses classes only for serving wrappers and the request schema in `app/main.py`. FR's pipeline code has no classes.
- Pandas chains: MC `src/process.py` uses `.filter(...)`, `.pipe(...)`, and `.assign(component_name=lambda df_: ...)`. FR `src/features.py` composes `build_features` with `.pipe(_option_features, raw).pipe(_time_features, raw)...`. FR uses `d` more often as the lambda name.
- Libraries: pandas and NumPy throughout. FR `README.md` and `scripts/make_sample.py` restrict Polars to sampling large files; FR `tune.yaml` says "Write the code in pandas, not polars."
- Output: both repos print progress with `print()`. Neither active pipeline uses `logging` or loguru.
- Typing and docstrings: MC types most pipeline functions, uses older `Tuple` and `Callable`, and has essentially no docstrings. FR types pipeline functions with built-in generics, writes module docstrings with a `Usage:` line, and uses short function docstrings (for example FR `src/data.py`, `src/features.py`).
- Formatting: MC uses Black at 79 characters, flake8 at 90, isort, and four spaces (`pyproject.toml`, `.pre-commit-config.yaml`). FR uses Ruff at 88, double quotes, and **tabs**, both in `pyproject.toml` and in every active pipeline file. FR notebooks use four spaces.

## Project setup

| Rule | Evidence |
|---|---|
| `src/`, `tests/`, Makefile, `pyproject.toml` | Both repos |
| uv, Python 3.11, Ruff, mypy, pre-commit, GitHub Actions | FR `pyproject.toml`, `.python-version`, `.pre-commit-config.yaml`, `.github/workflows/tests.yml`. MC instead uses Poetry, Python 3.8/3.9, and has no CI workflow. |
| Makefile file dependencies and `make help` | FR `Makefile` runs `uv run python -m src.<module>`. MC `Makefile` only installs, tests, documents, and cleans. |
| Module constants and root-anchored `Path` | FR `src/data.py`, `src/train_model.py` |
| Historical: Hydra, removed from skills | Active in MC `config/main.yaml`, `config/model/model.yaml`, `src/train_model.py`. FR contains only unused placeholder Hydra config. |
| Makefile only | MC uses Prefect 1 `@task` and `Flow` in `src/process.py` and `src/feature_engineer.py`; FR uses Make. |
| Data and output folders | MC: `data/raw`, `data/processed`, `data/features_data` as CSV; artifacts in `models/`. FR: `data/`, `data/sample/`, Parquet under `outputs/{features,models,predictions}`, committed `results/`. The skills use FR's layout. |
| Notebooks for exploration | MC `notebooks/Exploration.ipynb`; FR `experiments/01_data_exploration.ipynb`, `experiments/03_feature_engineering.ipynb`, which import from `src`. |
| Simple, surgical changes | FR `CLAUDE.md` |

## Data processing

| Rule | Evidence |
|---|---|
| Explore schema, missingness, constants, and redundancy | FR `experiments/01_data_exploration.ipynb`; MC `notebooks/Exploration.ipynb` |
| Select columns first | MC `src/process.py` `data_selection`, `final_selection`; FR `src/features.py` `build_features`, which also handles a missing label column |
| Historical: normalise text and group rare categories; only if explicitly requested | MC `src/process.py` `component_name_fix` (`.str.lower().str.strip()`, threshold 3 to `"other"`), `product_name_fix` (95% cumulative), `assignee_fix` (fuzzy matching) |
| Learn category mappings on training data | FR `src/train_model.py` `carrier_mapping`, `add_features` |
| Preserve structural nulls | FR `src/features.py` `_option_features`, `_policy_and_carrier_features`; FR `experiments/01_data_exploration.ipynb` summary |
| Group transforms and left joins | MC `src/feature_engineer.py` `create_features`, `app/main.py`; FR `src/features.py`, `src/train_model.py` |
| Sampling whole groups | FR `scripts/make_sample.py` |
| Splits | FR `src/data.py` `SPLITS`; MC `src/train_model.py` `stratified_split` (historical) |
| Validation | MC `tests/test_process.py` uses Pandera only in a test; FR `src/score.py` raises `ValueError`; FR `src/train_model.py` uses `assert` |
| Tests | MC chains pytest-steps tests, one of which has mismatched step names and never runs. FR `tests/test_score.py` and `tests/test_data.py` use independent pytest functions, parametrization, and skip conditions. |

## Feature engineering

| Rule | Evidence |
|---|---|
| One builder used for train and test | FR `src/features.py` `build_features`; FR `experiments/03_feature_engineering.ipynb` |
| `FEATURE_GROUPS` as the model allowlist | FR `src/features.py`, `src/train_model.py` `to_X`. The training script also defines `x_`-prefixed extra features. |
| Feature naming | Both: `n_components`, `n_assignees` in MC `src/feature_engineer.py`; `n_options`, `price_pct`, `is_cheapest`, `hist_n`, `lead_days` in FR `src/features.py`. FR retains original names such as `totalPrice`. |
| Singleton and missing-value handling | FR `src/features.py` `_pct_rank`, `_itinerary_features`, `add_history_features` |
| Point-in-time history | FR `src/features.py` `add_history_features` uses `pd.merge_asof(..., allow_exact_matches=False)`; FR `src/data.py` restricts history to before each split |
| Historical: encoding and dimensionality reduction | MC `src/feature_engineer.py`: `OneHotEncoder(handle_unknown="ignore")`, `VarianceThreshold`, `PCA`, SMOTE, joblib artifacts |
| Serving consistency | MC `app/main.py` loads saved artifacts into a scikit-learn `Pipeline`, duplicating some cleaning logic. Sharing one function between training and serving is a recommendation aligned with FR's single builder. |
| Feature checks and ablations | FR `experiments/03_feature_engineering.ipynb` |

## Training and evaluation

| Rule | Evidence |
|---|---|
| Baselines | FR `RESULTS.md`; FR `experiments/01_data_exploration.ipynb` |
| Gradient-boosted trees | MC XGBoost with Hyperopt; FR LightGBM. The skills default to LightGBM because it is newer. |
| Separate training, scoring, tracking, results | FR `src/train_model.py`, `src/score.py`, `src/track.py`, `src/results.py`. MC `src/train_model.py` trains, evaluates, and saves in one function. |
| Hide evaluation labels from training | FR `src/data.py` `load_features`, `load_labels`; FR `tune.yaml` |
| Inner early stopping and seed ensembles | FR `src/train_model.py` `best_num_rounds`, `main` |
| Tuning and noise | FR `tune.yaml`, `RESULTS.md` |
| MLflow | Active in FR `src/track.py`; present but commented out in MC `src/train_model.py` |
| Committed results | FR `src/results.py`, `results/metrics.json`, `RESULTS.md` |

## Corrective choices

A few rules deliberately do not copy older behaviour. MC fits encoders, applies SMOTE, and fits PCA before the train/test split, and uses the test split for hyperparameter tuning. Its Hyperopt objective also returns the positive F1 score as a loss to minimise. MC's `product_name_fix` and `assignee_fix` modify the input frame in place. The skills follow FR's leakage-aware, chained approach instead. Requiring `df[[...]]` instead of pandas `df.filter([...])` for required columns is also a small strengthening, because `filter` silently ignores missing columns.

## Confirmed decisions

Danis confirmed that the skills should follow flight-ranking for everything because it is the newer version, and that **readability of the code is the overarching goal**.

- **Tooling and pipeline:** uv, Ruff, module-level constants, and Makefile stages run with `python -m src.<module>` are the only standard. Hydra, Prefect, Poetry, Black, flake8, and isort were removed as options. The skills also dropped other MC-only patterns, including XGBoost as an alternative, Pandera, one-hot encoding, PCA, and the older data folders.
- **Indentation:** tabs in pipeline code. FR `pyproject.toml` sets `[tool.ruff.format] indent-style = "tab"`; `Makefile` runs `ruff format --check`. All Python templates in the skills use tabs.
- **Categories:** preserve original values and missing values as NaN. Learn encodings from training data only and add them as separate columns (FR `src/train_model.py`: `carrier_mapping`, `add_features`). Lowercasing categories or grouping rare values into "other" is allowed only when explicitly requested.
- **Readability:** every skill starts with a "Readability first" section. Evidence: module docstrings and constants in FR `src/data.py`; descriptive names, private helpers, and the public `build_features` chain in FR `src/features.py`; named intermediate Series and comments in FR `src/features.py` `_search_features`; separate scoring in FR `src/score.py`. The instruction to avoid clever one-liners is labelled as general readability guidance.

All previously open questions are resolved by following FR.
