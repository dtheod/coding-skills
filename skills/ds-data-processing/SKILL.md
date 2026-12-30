---
name: ds-data-processing
description: "When writing or modifying data loading, cleaning, preprocessing, sampling, splitting, or data validation code in a Python data science project."
---

# Data processing and cleaning

Apply these conventions to new projects and new code. The column names in the examples are illustrations.

## Readability first

Readability is the primary goal. When two versions work, choose the one that is easier to read.

- Start each module with a docstring explaining what the stage does, what it reads and writes, and how to run it. Define paths, thresholds, and parameters as descriptive UPPER_CASE constants at the top.
- Use plain functions with descriptive snake_case names, such as `add_history_features` and `read_features`. Write small private helpers for individual steps and compose them in one public entry point with `.pipe(...)`.
- Build short pandas chains: group related columns in one `.assign(...)`, put each chained operation on its own line, and name important intermediate results. Write short docstrings and comment on the reasons behind non-obvious choices.
- Indent pipeline code with tabs. Format with Ruff at 88 characters and double quotes.
- Use comments to explain why a value is filled or left as NaN, especially when missing values have a meaning.
- General readability guidance, consistent with this style: avoid clever one-liners and deeply nested expressions. Split them into named steps when that makes the logic clearer.

## Understand the data first

Before cleaning, establish what one row represents and which columns are keys, labels, and attributes. Explore in a numbered notebook under `experiments/`:

1. Compare shapes and columns of train and test data.
2. Check uniqueness and consistency of keys and groups.
3. Check missing-value shares, constant columns, redundant columns, and value counts of coded columns, using `dropna=False`.
4. Compare distributions over time and between train and test.
5. Record which columns to drop (index leftovers, constants, empty columns, duplicates) and which missing values are structural.

Put loading, splits, and file I/O in `src/data.py`, and put reusable parsing and derived columns with the feature functions in `src/features.py`. Keep the original raw files unchanged.

## Function shape

- Write one plain function per cleaning step. The DataFrame comes first, followed by any parameters. Return the transformed DataFrame.
- Keep file I/O at the pipeline entry point. Transformation functions receive and return data.
- Annotate functions and use a short docstring.

```python
from pathlib import Path

import pandas as pd

MIN_CATEGORY_ROWS = 200


def load_data(path: Path) -> pd.DataFrame:
	"""Read the raw input table."""
	return pd.read_parquet(path)


def select_columns(df: pd.DataFrame) -> pd.DataFrame:
	"""Keep keys, the label, and columns needed for modelling."""
	label = ["target"] if "target" in df.columns else []
	return df[["id", "entity_id", "created_at", "category", "amount", *label]]
```

Select required columns explicitly with `df[[...]]` so a missing column raises an error. Use `df.filter(regex=...)` when selecting a family of columns by pattern. Include the label conditionally when the same function must process unlabelled inference data.

## Canonical transformation chain

Use pandas chained operations. Wrap long chains in parentheses, add several columns in one `.assign(...)`, and compose steps with `.pipe(...)`.

```python
def _parse_dates(df: pd.DataFrame) -> pd.DataFrame:
	"""Parse timestamps, keeping missing values."""
	return df.assign(
		created_at=lambda d: pd.to_datetime(d["created_at"], format="ISO8601"),
	)


def _add_amount_fields(df: pd.DataFrame) -> pd.DataFrame:
	"""Add basic amount fields; keep unknown amounts unknown."""
	amount = df["amount"]
	return df.assign(
		amount=pd.to_numeric(amount),
		has_amount=amount.notna(),
	)


def prepare_data(raw: pd.DataFrame) -> pd.DataFrame:
	"""Raw rows -> prepared rows, one per input row."""
	return (
		raw.pipe(select_columns)
		.pipe(_parse_dates)
		.pipe(_add_amount_fields)
	)
```

Rules for chains:

- Prefer vectorised pandas and NumPy operations: `str` and `dt` accessors, `np.where`, `.where()`, `.mask()`, `isin`, `map`, `groupby`, and `merge`.
- When a new column depends on a column created earlier in the same chain, use `lambda d: ...` inside `.assign()`. For filtering inside a chain, use `.loc[lambda d: ...]`.
- Do not mutate the caller's DataFrame. Avoid `inplace=True` and column assignment back into the input when a chain can express the change; return a new frame.
- Put reusable calculations into private helpers named with a leading underscore. Use a small nested helper only when it belongs to a single transformation.
- Prefix temporary columns with an underscore and drop them before returning: `.drop(columns=["_count"])`.
- Keep raw column names unless a change is needed. Name new columns in lowercase snake_case, and put units in the name, such as `duration_min` or `lead_days`.
- Parse dates and durations with explicit formats. Leave unparseable or missing values as NaN unless there is a stated reason to fill them.

## Categories

Preserve original categorical values and missing values. Do not lowercase, trim, rename, or replace rare categories with an "other" bucket unless the user explicitly asks for that change.

When a model needs a numeric category code, learn the mapping from the training split only. Add the encoded values as a new column, leaving the original category column unchanged, and apply the same mapping to validation, holdout, and inference data:

```python
def category_mapping(train: pd.DataFrame) -> dict[str, float]:
	"""Encode frequent training categories; rare and unseen ones stay unmapped."""
	frequent = (
		train["category"]
		.value_counts()
		.loc[lambda n: n >= MIN_CATEGORY_ROWS]
		.index
	)
	return {c: float(i) for i, c in enumerate(sorted(frequent))}


def add_category_codes(
	frame: pd.DataFrame, mapping: dict[str, float]
) -> pd.DataFrame:
	"""Add category codes; rare, unseen, and missing values become NaN."""
	# categories outside the mapping (rare or unseen in train) become NaN
	return frame.assign(
		x_category=frame["category"].map(mapping).astype("float32")
	)
```

For LightGBM, declare the encoded column in `CATEGORICAL` and pass that list as `categorical_feature`.

## Missing values

- Distinguish structural missingness (the value does not apply) from a true zero. Record the reason in a comment.
- Preserve unknown values as NaN by default, especially for tree models. Do not add blanket imputation.
- Fill a count with zero when zero is the actual meaning, for example no previous events.
- Keep unknown flags unknown:

```python
# NaN when the quantity is unknown; do not turn unknown into False.
df = df.assign(
	has_extra=(df["extra_quantity"] > 0)
	.astype(float)
	.where(df["extra_quantity"].notna()),
)
```

## Aggregations and joins

- Use `groupby(...).transform(...)` to compute a group value for every row without changing the number of rows. Reuse a groupby object when computing several statistics.
- When aggregating to a new grain, use named aggregation and `reset_index()`:

```python
summary = (
	df.groupby(["entity_id"])
	.agg(
		n_rows=("id", "size"),
		first_seen=("created_at", "min"),
	)
	.reset_index()
)
```

- Attach lookup tables with `df.merge(lookup, on="id", how="left")` so the original rows remain. Deduplicate the lookup to one row per key first, and check that the row count is unchanged afterwards.
- Sort explicitly when order matters. Use `sort_values(..., kind="stable")`, followed by `reset_index(drop=True)` when starting a saved table.

## Sampling and splits

Define splits in a central `SPLITS` dictionary in `src/data.py`.

- Define `train`, `val` (model comparison and tuning), and `holdout` (final check only). For time-dependent data, use ordered half-open time intervals that mimic deployment.
- If the data has no time dimension, define a fixed split in the same `SPLITS` structure, keep whole groups together, and use a fixed seed for any random assignment.
- Split before fitting anything that learns from data, including category mappings, encoders, imputers, feature selectors, and resampling.
- If the full data is too large, create a deterministic sample in `scripts/make_sample.py` and save it under `data/sample/`. Sample whole groups, not individual rows, when rows belong together. Sort unique keys before sampling with a fixed seed, and compare the sample with the full data.

```python
lf = pl.scan_parquet(src)
# sort before sampling so the result is deterministic for a given seed
ids = lf.select(pl.col("entity_id").unique().sort()).collect()["entity_id"]
kept = ids.sample(fraction=FRACTION, seed=SEED)
lf.filter(pl.col("entity_id").is_in(kept.implode())).sink_parquet(dst)
```

Polars is for this kind of large-file preparation only; the rest of the pipeline uses pandas.

## Saving

Save processed and feature tables as Parquet without the index, after `mkdir(parents=True, exist_ok=True)`. Print row and entity counts at the entry point:

```python
frame.to_parquet(FEATURES_DIR / f"{name}.parquet", index=False)
print(f"{name}: {frame['entity_id'].nunique():,} entities, {len(frame):,} rows")
```

## Validation and tests

Check data directly with assertions and explicit errors:

```python
def check_unique(df: pd.DataFrame) -> None:
	"""Fail if an id appears more than once."""
	duplicates = int(df["id"].duplicated().sum())
	if duplicates:
		raise ValueError(f"expected one row per id ({duplicates} duplicate ids)")
```

Write independent pytest tests with small literal DataFrames. Cover selected columns, preserved categorical values, rare and unseen categories, missing values, and split coverage and disjointness.
