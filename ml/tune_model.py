"""
Tuning record for WellScreen's Random Forest risk classifier.

Reproduces the two tuning steps reported in the manuscript, using only the
70% TRAINING split (42,000 records). The 30% test split is never used here,
so the final test results in output/evaluation_report.txt stay a fair,
unseen test.

1. Hyperparameter tuning: 5-fold stratified cross-validation over
   n_estimators x max_depth x class_weight. The selection rule follows the
   manuscript: High Risk recall first (a missed High Risk day is worse than
   a false alert), then the smaller model (it ships inside the app).
2. Dataset size: the same generator (generate_dataset.py, seed 42) at
   6,000 / 30,000 / 60,000 / 100,000 records, 5-fold CV with the chosen
   settings, to show why 60,000 records were used.

Run from ml/:  python3 tune_model.py   (writes output/tuning_report.txt)
Verified with scikit-learn 1.8.0, pandas 3.0.2, numpy 2.4.4.
"""

import random

import numpy as np
import pandas as pd
from sklearn.ensemble import RandomForestClassifier
from sklearn.metrics import accuracy_score, f1_score, recall_score
from sklearn.model_selection import StratifiedKFold, train_test_split

import generate_dataset as gen
from train_model import CLASS_ORDER, FEATURE_COLUMNS, LABEL_COLUMN, RANDOM_STATE


def cv_scores(x, y, **params):
    folds = StratifiedKFold(n_splits=5, shuffle=True, random_state=RANDOM_STATE)
    high, macro, acc = [], [], []
    for train_idx, val_idx in folds.split(x, y):
        model = RandomForestClassifier(random_state=RANDOM_STATE, **params)
        model.fit(x[train_idx], y[train_idx])
        pred = model.predict(x[val_idx])
        high.append(recall_score(y[val_idx], pred, labels=["High Risk"], average="macro"))
        macro.append(f1_score(y[val_idx], pred, labels=CLASS_ORDER, average="macro"))
        acc.append(accuracy_score(y[val_idx], pred))
    return float(np.mean(high)), float(np.mean(macro)), float(np.mean(acc))


def dataset(n):
    """Same generator, same seed, n records (as generate_dataset.main)."""
    random.seed(42)
    rows = []
    for _ in range(n):
        r = gen.sample_record()
        _, label = gen.score_record(r)
        if random.random() < gen.LABEL_NOISE_RATE:
            idx = CLASS_ORDER.index(label)
            idx = max(0, min(2, idx + random.choice([-1, 1])))
            label = CLASS_ORDER[idx]
        r[LABEL_COLUMN] = label
        rows.append(r)
    return pd.DataFrame(rows)


def main():
    lines = ["WellScreen Random Forest - tuning record", "=" * 60, ""]

    df = pd.read_csv("output/simulated_usage_dataset.csv")
    x, y = df[FEATURE_COLUMNS].values, df[LABEL_COLUMN].values
    x_train, _, y_train, _ = train_test_split(
        x, y, test_size=0.30, stratify=y, random_state=RANDOM_STATE
    )

    lines.append("1. Hyperparameter tuning (5-fold CV on the 42,000 training records)")
    lines.append(f"{'trees':>6} {'depth':>6} {'class_weight':>13} "
                 f"{'High Risk recall':>17} {'macro F1':>9} {'accuracy':>9}")
    results = []
    for trees in (60, 100):
        for depth in (6, 7, 8):
            for weight in ("balanced", None):
                hr, mf, ac = cv_scores(
                    x_train, y_train,
                    n_estimators=trees, max_depth=depth, class_weight=weight,
                )
                results.append((trees, depth, str(weight), hr, mf, ac))
                lines.append(f"{trees:>6} {depth:>6} {str(weight):>13} "
                             f"{hr:>17.3f} {mf:>9.3f} {ac:>9.3f}")
                print(lines[-1], flush=True)

    lines.append("")
    lines.append("2. Dataset size (5-fold CV, 60 trees, depth 7, balanced, all records)")
    lines.append(f"{'records':>8} {'High Risk':>10} {'High Risk recall':>17} "
                 f"{'macro F1':>9} {'accuracy':>9}")
    for n in (6000, 30000, 60000, 100000):
        d = dataset(n)
        hr, mf, ac = cv_scores(
            d[FEATURE_COLUMNS].values, d[LABEL_COLUMN].values,
            n_estimators=60, max_depth=7, class_weight="balanced",
        )
        high = int((d[LABEL_COLUMN] == "High Risk").sum())
        lines.append(f"{n:>8} {high:>10} {hr:>17.3f} {mf:>9.3f} {ac:>9.3f}")
        print(lines[-1], flush=True)

    with open("output/tuning_report.txt", "w") as f:
        f.write("\n".join(lines) + "\n")


if __name__ == "__main__":
    main()
