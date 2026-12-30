---
name: ds-model-training
description: "When writing or modifying model training, tuning, scoring, experiment tracking, or results reporting code in a Python machine learning project."
---

# Model training and evaluation

Apply these conventions to new projects and new code. The column names in the examples are illustrations.

## Readability first

Readability is the primary goal. When two versions work, choose the one that is easier to read.

- Start each module with a docstring explaining what the stage does, what it reads and writes, and how to run it. Define paths, thresholds, and parameters as descriptive UPPER_CASE constants at the top.
- Use plain functions with descriptive snake_case names, such as `add_history_features` and `read_features`. Write small private helpers for individual steps and compose them in one public entry point with `.pipe(...)`.
- Build short pandas chains: group related columns in one `.assign(...)`, put each chained operation on its own line, and name important intermediate results. Write short docstrings and comment on the reasons behind non-obvious choices.
- Indent pipeline code with tabs. Format with Ruff at 88 characters and double quotes.
- Name settings and metrics descriptively, such as `EARLY_STOPPING` and `val_<metric>`, and keep training, scoring, and tracking in separate modules.
- General readability guidance, consistent with this style: avoid clever one-liners and deeply nested expressions. Split them into named steps when that makes the logic clearer.

## Separate the stages

| Module | Responsibility |
|---|---|
| `src/data.py` | Fixed splits; writes and reads feature files |
| `src/features.py` | Feature definitions and the `FEATURE_GROUPS` allowlist |
| `src/train_model.py` | Fits models; writes models and predictions |
| `src/score.py` | Fixed metrics computed from saved predictions and labels |
| `src/track.py` | Reads saved models and predictions and logs them to MLflow |
| `src/results.py` | Writes the committed summary in `results/` |

Connect the stages through files on disk and orchestrate them with the Makefile. During model experiments, change training only. Keep features, splits, and scoring fixed so that every candidate is compared on the same basis.

## Splits

- Use `train` for fitting, `val` for comparing models and tuning, and `holdout` only for the final check.
- Choose the split to match deployment: time-based for temporal data, and a fixed seed if data without time must be split randomly. Keep related rows together when the prediction unit is a group.
- Give training only the training labels. Drop labels from the validation and holdout feature files that training reads, and let only the scorer load those labels.
- Fit learned preprocessing on training data only.

## Training

Start with simple baselines, such as a constant or random prediction and a sensible rule, and compare every model against them on the same metric.

For tabular data, start with a LightGBM gradient-boosted tree. Put hyperparameters in an uppercase `PARAMS` dictionary and other settings in uppercase constants.

```python
"""Train the classifier and write predictions for the val and holdout splits.

Usage: python -m src.train_model   (after python -m src.data)
Outputs: outputs/models/seed<seed>.txt and outputs/predictions/{val,holdout}.parquet
Score them with: python -m src.score val
"""

import lightgbm as lgb
import numpy as np
import pandas as pd

from src.data import OUTPUTS, read_features
from src.features import FEATURE_GROUPS

FEATURES = [c for cols in FEATURE_GROUPS.values() for c in cols]
PARAMS = {
	"objective": "binary",
	"metric": "binary_logloss",
	"learning_rate": 0.05,
	"num_leaves": 31,
	"seed": 0,
	"deterministic": True,
	"num_threads": 8,
	"verbose": -1,
}
NUM_ROUNDS = 300
ENSEMBLE_SEEDS = [0]


def to_X(frame: pd.DataFrame) -> np.ndarray:
	"""Model matrix with columns in the fixed feature order."""
	X = frame[FEATURES].astype("float32").to_numpy()
	assert X.shape[1] == len(FEATURES), (X.shape, len(FEATURES))
	return X


def main() -> None:
	frames = read_features()
	train = frames["train"]
	train_data = lgb.Dataset(
		to_X(train), train["target"].to_numpy(), feature_name=FEATURES
	)
	models = [
		lgb.train({**PARAMS, "seed": seed}, train_data, num_boost_round=NUM_ROUNDS)
		for seed in ENSEMBLE_SEEDS
	]

	(OUTPUTS / "predictions").mkdir(parents=True, exist_ok=True)
	(OUTPUTS / "models").mkdir(parents=True, exist_ok=True)
	for stale in (OUTPUTS / "models").glob("*.txt"):
		stale.unlink()
	for seed, model in zip(ENSEMBLE_SEEDS, models, strict=True):
		model.save_model(OUTPUTS / "models" / f"seed{seed}.txt")
	for split in ("val", "holdout"):
		frame = frames[split]
		score = np.mean([m.predict(to_X(frame)) for m in models], axis=0)
		frame[["id"]].assign(score=score.astype("float64")).to_parquet(
			OUTPUTS / "predictions" / f"{split}.parquet", index=False
		)
	print(f"trained {len(models)} model(s) on {len(train):,} rows")


if __name__ == "__main__":
	main()
```

- Build the model matrix from the explicit feature list. Never pass raw identifiers, raw timestamps, or the label.
- Fix seeds for sampling, splitting, training, and tie-breaking, and enable deterministic training. The usual default seed is 0.
- For early stopping, prefer an inner split taken from the training data, matching the outer split (for example, the latest 15% by time). Then refit on all training data with the chosen number of rounds.
- Start with one seed. Average several fixed seeds when a comparison shows that reducing seed variance helps. Save every model whose predictions are used.
- Save LightGBM models in its text format. Remove stale model files before saving a new run so tracking cannot pick up old models.
- Write predictions tied to a row identifier, as Parquet without the index, after the models are saved.

## Tuning

- Tune against one declared primary metric on validation data, or on an inner split of training data. Never tune on the holdout.
- Keep candidate changes small and prefer changes with a clear rationale over minor parameter nudges.
- Record discarded as well as kept experiments in `RESULTS.md` when they inform later decisions.
- Compare the difference between candidates with the variation caused by reseeding. For a closer comparison, use paired bootstrap confidence intervals over the evaluation unit (rows or groups). Treat differences within noise as inconclusive.

## Scoring

Write scoring as plain functions that take labels and predictions and return a dictionary of floats.

```python
import numpy as np
import pandas as pd


def classification_metrics(
	labels: pd.DataFrame, predictions: pd.DataFrame
) -> dict[str, float]:
	"""Accuracy and recall of binary predictions, using a 0.5 threshold."""
	scored = labels.merge(predictions[["id", "score"]], on="id", how="left")
	bad = int((~np.isfinite(scored["score"])).sum())
	if bad or predictions["id"].duplicated().any():
		raise ValueError(
			f"predictions must hold one finite score per id ({bad} missing or not finite)"
		)
	predicted = scored["score"] >= 0.5
	actual = scored["target"] == 1
	return {
		"accuracy": float((predicted == actual).mean()),
		"recall": float(predicted[actual].mean()),
	}
```

- Validate that predictions are complete, unique, and finite before computing metrics.
- Use metrics suited to the problem, and define unusual metrics directly with pandas and NumPy in `src/score.py`. The recall calculation above assumes the evaluated split contains positive labels. Document the direction of scores: higher scores mean higher predicted likelihood or rank.
- Break ranking ties deterministically with a fixed seed, not by the stored row order.
- Name metrics `<metric>` or `<metric>_at_<k>`, and prefix them with the split when storing: `val_recall`, `holdout_recall`.
- Print the primary metric as one line when running the scorer, for example `print(f"recall {value:.4f}")`.

## Tracking with MLflow

- Use local MLflow with a SQLite backend (`mlflow.db`) and artifacts in `mlruns/`. Gitignore both and provide `make mlflow` to open the UI.
- Make tracking a separate stage that reads saved artifacts, so it does not depend on the internal structure of the training script.
- Log parameters, the number of features, a short hash of the sorted feature names, and all metrics.
- Tag runs with `source` (`manual` or `tuner`), the short git commit, and short SHA-256 hashes of the training and feature code.
- Save the feature names, copies of the relevant code, the models, and a metrics chart as artifacts. Also save any preprocessing artifacts needed to reproduce predictions.

```python
import hashlib

import mlflow


def short_hash(data: bytes) -> str:
	return hashlib.sha256(data).hexdigest()[:12]


def log_run(features: list[str], metrics: dict[str, float]) -> None:
	"""Log a validation run to the active MLflow experiment."""
	with mlflow.start_run():
		mlflow.set_tags({"source": "manual"})
		mlflow.log_params(
			{
				"n_features": len(features),
				"feature_set": short_hash(",".join(sorted(features)).encode()),
			}
		)
		mlflow.log_metrics({f"val_{name}": value for name, value in metrics.items()})
		mlflow.log_text("\n".join(features), "feature_names.txt")
```

## Results

- `src/results.py` writes `results/metrics.json` (metrics, model settings, run id), `results/metrics.png`, and a generated `results/README.md` with a short summary table. Mark the generated README as generated.
- Omit run timestamps from these files so rerunning an unchanged model leaves them unchanged.
- Use `matplotlib` with the `Agg` backend for saved charts in pipeline code. Altair is suitable for exploratory charts in notebooks.
- Maintain a hand-written `RESULTS.md` explaining baselines, current results, feature findings, discarded experiments, and next steps. State which split and sample the numbers come from.

## Tests

- Test scoring functions with small synthetic DataFrames whose expected metric can be calculated by hand.
- Add parametrized tests showing that missing, duplicate, or non-finite predictions raise `ValueError`.
- Test that splits are disjoint, ordered when temporal, and cover the expected rows, and that validation and holdout feature files contain no labels.
- Skip data-dependent tests when the data is absent so CI can run without it.

## Serving

Only if the project needs an API, expose predictions through FastAPI with Pydantic request and response models. Load the saved model and preprocessing artifacts, and apply the same feature construction used in training.
