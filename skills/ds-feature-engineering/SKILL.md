---
name: ds-feature-engineering
description: "When creating, modifying, naming, validating, or evaluating features for a Python machine learning project."
---

# Feature engineering

Apply these conventions to new projects and new code. The column names in the examples are illustrations.

## Readability first

Readability is the primary goal. When two versions work, choose the one that is easier to read.

- Start each module with a docstring explaining what the stage does, what it reads and writes, and how to run it. Define paths, thresholds, and parameters as descriptive UPPER_CASE constants at the top.
- Use plain functions with descriptive snake_case names, such as `add_history_features` and `read_features`. Write small private helpers for individual steps and compose them in one public entry point with `.pipe(...)`.
- Build short pandas chains: group related columns in one `.assign(...)`, put each chained operation on its own line, and name important intermediate results. Write short docstrings and comment on the reasons behind non-obvious choices.
- Indent pipeline code with tabs. Format with Ruff at 88 characters and double quotes.
- Give intermediate Series descriptive names, such as `cheapest` and `shortest`, and document tie-breaking and edge cases in the helper's docstring.
- General readability guidance, consistent with this style: avoid clever one-liners and deeply nested expressions. Split them into named steps when that makes the logic clearer.

## Where features live

- Define features in `src/features.py` as plain, typed functions. Do not wrap each feature in a class.
- Expose one public entry point, `build_features(raw)`, used unchanged for training, validation, holdout, test, and inference data. Notebooks should import this function rather than redefine features.
- Put features that depend on past labelled events in a separate function, `add_history_features(features, history)`.
- Keep file I/O out of `src/features.py`. `src/data.py` applies the functions and saves the results.

## Register model features by group

List every model input in an ordered `FEATURE_GROUPS` dictionary. This dictionary is the allowlist for training and the unit for ablation studies. Keys, grouping columns, intermediate identifiers, and the label stay in the output frame but must not appear in the dictionary.

```python
"""Feature engineering: one row per event, grouped by entity_id.

- build_features(raw): base and within-entity features.
- add_history_features(features, history): past outcomes strictly before each row.

FEATURE_GROUPS lists the model features by group. Unlisted columns are keys or labels and must not be fed to a model.
"""

import numpy as np
import pandas as pd

FEATURE_GROUPS: dict[str, list[str]] = {
	"base": ["price", "quantity", "price_per_unit", "created_hour", "lead_days", "is_weekend"],
	"relative": ["n_entity_rows", "price_pct", "price_ratio_min", "is_cheapest", "log_price_vs_median"],
	"history": ["hist_n", "hist_target_share"],
}
```

When adding a feature, add its name to exactly one group. Check that no existing feature already expresses the same thing. If training adds its own derived columns, prefix them with `x_` to avoid collisions.

## Compose feature functions

Write one private function per logical family. Each takes the current frame, returns it with `df.assign(...)`, and preserves the number and order of rows. Pass the original raw frame as a second argument when a family needs columns that are not kept. Compute base attributes first, then features that build on them.

```python
def _pct_rank(df: pd.DataFrame, col: str, by: list[str]) -> pd.Series:
	"""0 = smallest in the group, 1 = largest (ties share the lowest rank)."""
	group = df.groupby(by, dropna=False)[col]
	rank = group.rank(method="min") - 1
	size = group.transform("size")
	# a group of one row gets 0 instead of 0 / 0
	return (rank / (size - 1)).mask((size == 1) & rank.notna(), 0.0)


def _base_features(df: pd.DataFrame, raw: pd.DataFrame) -> pd.DataFrame:
	"""Attributes of the event itself."""
	created = pd.to_datetime(raw["created_at"], format="ISO8601")
	starts = pd.to_datetime(raw["starts_at"], format="ISO8601")
	return df.assign(
		price_per_unit=raw["price"] / raw["quantity"].where(raw["quantity"] > 0),
		created_hour=created.dt.hour + created.dt.minute / 60,
		lead_days=(starts - created).dt.total_seconds() / 86400,
		is_weekend=created.dt.day_of_week >= 5,
	)


def _relative_features(df: pd.DataFrame) -> pd.DataFrame:
	"""Position of the event's price among the events of the same entity."""
	entity = df.groupby("entity_id")
	price = df["price"]
	cheapest = entity["price"].transform("min")
	return df.assign(
		n_entity_rows=entity["id"].transform("size"),
		price_pct=_pct_rank(df, "price", ["entity_id"]),
		price_ratio_min=price / cheapest,
		is_cheapest=price == cheapest,
		log_price_vs_median=np.log(price)
		- np.log(entity["price"].transform("median")),
	)


def build_features(raw: pd.DataFrame) -> pd.DataFrame:
	"""Raw train/test rows -> one feature row per event, in the original row order."""
	label = ["target"] if "target" in raw.columns else []
	keys = ["id", "entity_id", "created_at", *label]
	return (
		raw[[*keys, "price", "quantity"]]
		.pipe(_base_features, raw)
		.pipe(_relative_features)
	)
```

Use within-group features only across rows that are available together at prediction time.

## Naming

- Name new features in lowercase snake_case. Keep retained source columns under their original names.
- Counts: `n_<things>`, or `<entity>_n` for history, such as `n_entity_rows`, `hist_n`.
- Units: `_min`, `_hour`, `_days`, such as `lead_days`.
- Flags: `is_<condition>` or `has_<thing>`, such as `is_cheapest`, `has_extra`.
- Proportions: `<thing>_share`. Percentile ranks: `<thing>_pct`.
- Relative values: `<thing>_ratio_min`, `<thing>_vs_<reference>`, such as `price_ratio_min` and `log_price_vs_median`.
- History: prefix with the entity the history describes, such as `hist_` or `comp_`.
- Repeated components: append the component index, such as `stops0` and `stops1`.
- Temporary columns: leading underscore; drop them before returning.

## History features and leakage

Use only information that would have been known at prediction time.

- Build history from a separate frame of labelled events. Restrict that frame to labels known before the current split starts.
- Match only events **strictly before** the current row. Exclude the current row and simultaneous events.
- Aggregate at the natural grain, then left-merge or as-of merge back to the original rows.
- Set missing history counts to 0, but leave rates and averages as NaN when there is no history.

```python
def add_history_features(
	features: pd.DataFrame, history: pd.DataFrame
) -> pd.DataFrame:
	"""Add entity history from labelled rows.

	For each row only history rows with an earlier created_at are used. Pass only
	rows whose labels would be known at prediction time.
	"""
	h = (
		history.assign(
			created_at=pd.to_datetime(history["created_at"], format="ISO8601")
		)
		.groupby(["entity_id", "created_at"], as_index=False)
		.agg(_n=("target", "size"), _target=("target", "sum"))
		.sort_values("created_at", kind="stable")
	)
	group = h.groupby("entity_id")
	totals = h[["entity_id", "created_at"]].assign(
		hist_n=group["_n"].cumsum(),
		_hist_target=group["_target"].cumsum(),
	)
	left = (
		features.assign(
			created_at=pd.to_datetime(features["created_at"], format="ISO8601")
		)
		.assign(_order=np.arange(len(features)))
		.sort_values("created_at", kind="stable")
	)
	return (
		pd.merge_asof(
			left,
			totals,
			on="created_at",
			by="entity_id",
			allow_exact_matches=False,
		)
		.assign(
			hist_target_share=lambda d: (
				d["_hist_target"] / d["hist_n"]
			).where(d["hist_n"] > 0),
			hist_n=lambda d: d["hist_n"].fillna(0),
		)
		.sort_values("_order", kind="stable")
		.drop(columns=["_hist_target", "_order"])
		.reset_index(drop=True)
	)
```

`pd.merge_asof` requires both joined columns to be sorted and to have the same dtype. Handle null entity keys explicitly if they can occur.

## Encoded and learned features

- Preserve original categorical values and missing values. Only normalise category text or group rare categories if the user explicitly asks.
- Learn category mappings from training data only and apply the same mapping to other splits. Add encoded values as new columns prefixed with `x_`. Map rare, unseen, and missing categories to NaN.
- If features must be reused at serving time, reuse the same `build_features` function. Save any learned mappings alongside the model so inference uses the same values.
- Do not use raw identifiers, raw timestamps, or the label as model inputs.

## Missing values and edge cases

Preserve structural missing values as NaN and explain them in a comment. Handle singleton groups, zero denominators, and no-history cases explicitly. Prefer vectorised operations over row-wise loops.

## Validate a new feature

1. Run `build_features` on both labelled and unlabelled data. Check that rows are preserved and that every feature in `FEATURE_GROUPS` exists in both.
2. Inspect a catalogue of each feature's group, dtype, null share, unique count, and mean.
3. Check expected ranges and invariants with assertions or a dictionary of named checks. For history features, compare a sample against a direct recount.
4. Add pytest tests with small synthetic DataFrames for the normal case, missing values, singleton groups, unseen categories, and leakage boundaries.

```python
def test_features_preserve_rows_and_work_without_label():
	raw = pd.DataFrame(
		{
			"id": [1, 2],
			"entity_id": ["a", "b"],
			"created_at": ["2025-01-04", "2025-01-06"],
			"starts_at": ["2025-01-05", "2025-01-08"],
			"price": [10.0, 20.0],
			"quantity": [1, 2],
		}
	)
	out = build_features(raw)
	assert out["id"].tolist() == [1, 2]
	assert out["price_pct"].tolist() == [0.0, 0.0]
	assert set(FEATURE_GROUPS["base"] + FEATURE_GROUPS["relative"]) <= set(out.columns)
```

## Evaluate feature usefulness

In `experiments/<nn>_feature_engineering.ipynb`, compare against simple baselines on the validation split. Screen individual features, then run cumulative and drop-one ablations by feature group with fixed model parameters, and inspect feature importance. Compare differences with seed-to-seed variation or paired bootstrap intervals, and treat gains within noise as inconclusive. Keep the holdout out of feature selection. Once training experiments start, keep features and splits fixed so models remain comparable.
