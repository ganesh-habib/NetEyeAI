import json
import warnings
from pathlib import Path

import joblib
import numpy as np
import pandas as pd
from sklearn.preprocessing import StandardScaler


def generate_sequences():
    # Paths
    base_dir = Path(__file__).resolve().parent.parent
    data_dir = base_dir / "data" / "processed"
    models_dir = base_dir / "data" / "models"
    data_dir.mkdir(parents=True, exist_ok=True)
    models_dir.mkdir(parents=True, exist_ok=True)

    input_file = data_dir / "neteyeai_master_2to5km_training_pairs_REBUILT.csv"

    if not input_file.exists():
        raise FileNotFoundError(
            f"\nMaster CSV not found:\n{input_file}\n"
            "Copy neteyeai_master_2to5km_training_pairs_REBUILT.csv "
            "into ai_model/data/processed/."
        )

    print(f"Loading master CSV: {input_file}")
    df = pd.read_csv(input_file, low_memory=False)

    required = [
        "timestamp_ms", "latitude", "longitude", "rsrp_dbm",
        "network_type", "current_level", "source_dataset",
        "source_trip_id", "target_latitude", "target_longitude",
        "target_distance_km", "target_bearing_deg", "target_level",
    ]
    missing = [col for col in required if col not in df.columns]
    if missing:
        raise ValueError(f"Master CSV is missing columns: {missing}")

    initial_rows = len(df)

    # Numeric conversion.
    numeric_cols = [
        "timestamp_ms", "latitude", "longitude", "rsrp_dbm",
        "current_level", "current_level_from_rsrp_proxy",
        "target_latitude", "target_longitude",
        "target_distance_km", "target_bearing_deg", "target_level",
        "hour_sin", "hour_cos",
    ]
    for col in numeric_cols:
        if col in df.columns:
            df[col] = pd.to_numeric(df[col], errors="coerce")

    # Keep source and trip identity distinct.
    df["source_dataset"] = df["source_dataset"].fillna("").astype(str)
    df["source_trip_id"] = df["source_trip_id"].fillna("").astype(str)
    df["group_id"] = (
        df["source_dataset"] + "::" + df["source_trip_id"]
    )

    # Use timestamps from the master file.
    df["timestamp"] = pd.to_datetime(
        df["timestamp_ms"], unit="ms", errors="coerce", utc=True
    )

    # Current level: prefer observed labels. For missing values, use the
    # explicitly identified RSRP-derived proxy, not a fabricated label.
    if "current_level_from_rsrp_proxy" in df.columns:
        df["current_level_feature"] = df["current_level"].fillna(
            df["current_level_from_rsrp_proxy"]
        )
    else:
        df["current_level_feature"] = df["current_level"]

    # Fixed mapping makes network-type encoding consistent at inference.
    network_map = {
        "unknown": 0,
        "2g": 1,
        "3g": 2,
        "4g": 3,
        "5g": 4,
        "gsm": 1,
        "wcdma": 2,
        "umts": 2,
        "lte": 3,
        "nr": 4,
    }
    df["network_type_enc"] = (
        df["network_type"]
        .fillna("unknown")
        .astype(str)
        .str.strip()
        .str.lower()
        .map(network_map)
        .fillna(0)
        .astype(float)
    )

    # Use existing cyclical time features, or calculate them from timestamp.
    if (
        "hour_sin" not in df.columns
        or "hour_cos" not in df.columns
        or df["hour_sin"].isna().all()
        or df["hour_cos"].isna().all()
    ):
        hour = (
            df["timestamp"].dt.hour
            + df["timestamp"].dt.minute / 60.0
        )
        df["hour_sin"] = np.sin(2 * np.pi * hour / 24)
        df["hour_cos"] = np.cos(2 * np.pi * hour / 24)

    # Define model inputs.
    seq_features = [
        "latitude",
        "longitude",
        "rsrp_dbm",
        "current_level_feature",
        "network_type_enc",
        "hour_sin",
        "hour_cos",
    ]
    context_features = [
        "target_latitude",
        "target_longitude",
        "target_distance_km",
        "target_bearing_deg",
    ]
    target_col = "target_level"

    # Retain only valid target labels and valid 2-5 km targets.
    df = df.dropna(
        subset=[
            "timestamp", "group_id", "source_dataset", "source_trip_id",
            "latitude", "longitude", "rsrp_dbm",
            "current_level_feature", "target_latitude", "target_longitude",
            "target_distance_km", "target_bearing_deg", target_col,
        ]
    ).copy()

    df = df[
        (df["source_trip_id"] != "")
        & df["latitude"].between(-90, 90)
        & df["longitude"].between(-180, 180)
        & df["target_latitude"].between(-90, 90)
        & df["target_longitude"].between(-180, 180)
        & df["target_distance_km"].between(2.0, 5.0)
        & df["current_level_feature"].isin([0, 1, 2, 3, 4])
        & df[target_col].isin([0, 1, 2, 3, 4])
    ].copy()

    # Honour master quality flags when available. Basic eligibility does not
    # mean the sample is appropriate for India-specific evaluation.
    if "basic_training_eligible" in df.columns:
        eligible = df["basic_training_eligible"].astype(str).str.lower()
        df = df[eligible.isin(["true", "1"])].copy()

    if df.empty:
        raise ValueError(
            "No usable master rows remain. Inspect quality flags, missing "
            "RSRP values, target labels, and distance fields."
        )

    df[target_col] = df[target_col].astype(np.int32)
    df["current_level_feature"] = df["current_level_feature"].astype(float)

    df = df.sort_values(
        ["source_dataset", "group_id", "timestamp"]
    ).reset_index(drop=True)

    # Do not treat adjacent rows as independent trips.
    trip_sizes = df.groupby("group_id").size()
    usable_groups = trip_sizes[trip_sizes > 10].index
    df = df[df["group_id"].isin(usable_groups)].copy()

    if df.empty:
        raise ValueError("No trips have enough rows to form 10-step windows.")

    # Split whole trips independently within each source dataset.
    # This prevents the same trip from appearing in multiple splits.
    rng = np.random.default_rng(42)
    train_groups, val_groups, test_groups = [], [], []
    split_summary = {}

    for source, source_df in df.groupby("source_dataset"):
        groups = source_df["group_id"].drop_duplicates().to_numpy()
        rng.shuffle(groups)
        n = len(groups)

        if n < 3:
            warnings.warn(
                f"Source {source!r} has only {n} usable trips. "
                "Keeping it in training only; it cannot provide an "
                "independent validation and test split."
            )
            train_groups.extend(groups.tolist())
            split_summary[source] = {
                "trips": n, "train": n, "validation": 0, "test": 0
            }
            continue

        n_test = max(1, int(round(n * 0.15)))
        n_val = max(1, int(round(n * 0.15)))

        # Keep at least one training trip.
        while n_test + n_val >= n:
            if n_test >= n_val and n_test > 1:
                n_test -= 1
            elif n_val > 1:
                n_val -= 1
            else:
                break

        test_part = groups[:n_test]
        val_part = groups[n_test:n_test + n_val]
        train_part = groups[n_test + n_val:]

        train_groups.extend(train_part.tolist())
        val_groups.extend(val_part.tolist())
        test_groups.extend(test_part.tolist())

        split_summary[source] = {
            "trips": n,
            "train": len(train_part),
            "validation": len(val_part),
            "test": len(test_part),
        }

    train_set = set(train_groups)
    val_set = set(val_groups)
    test_set = set(test_groups)

    assert not (train_set & val_set)
    assert not (train_set & test_set)
    assert not (val_set & test_set)

    print("\nTrip split by source:")
    print(json.dumps(split_summary, indent=2))

    train_mask = df["group_id"].isin(train_set)
    if not train_mask.any():
        raise ValueError("No training rows. More independent trips are needed.")

    # Fit scalers on training rows only.
    scaler_seq = StandardScaler()
    scaler_ctx = StandardScaler()

    scaler_seq.fit(df.loc[train_mask, seq_features])
    scaler_ctx.fit(df.loc[train_mask, context_features])

    # Preserve unscaled levels for the persistence baseline.
    df["persistence_level"] = df["current_level_feature"].round().astype(int)

    df_scaled = df.copy()
    df_scaled[seq_features] = scaler_seq.transform(df[seq_features])
    df_scaled[context_features] = scaler_ctx.transform(df[context_features])

    if not np.isfinite(
        df_scaled[seq_features + context_features].to_numpy(dtype=float)
    ).all():
        raise ValueError("Non-finite model inputs remain after scaling.")

    joblib.dump(scaler_seq, models_dir / "scaler_seq.pkl")
    joblib.dump(scaler_ctx, models_dir / "scaler_tgt.pkl")

    # Generate sequence windows without crossing trip boundaries.
    seq_length = 10

    def make_windows(selected_groups):
        X_seq, X_ctx, y, persistence = [], [], [], []

        for group_id in selected_groups:
            part = df_scaled[df_scaled["group_id"] == group_id].copy()
            part = part.sort_values("timestamp")

            if len(part) <= seq_length:
                continue

            seq_values = part[seq_features].to_numpy(dtype=np.float32)
            ctx_values = part[context_features].to_numpy(dtype=np.float32)
            labels = part[target_col].to_numpy(dtype=np.int32)
            current_levels = part["persistence_level"].to_numpy(dtype=np.int32)

            for i in range(seq_length, len(part)):
                X_seq.append(seq_values[i - seq_length:i])
                X_ctx.append(ctx_values[i - 1])
                y.append(labels[i - 1])
                persistence.append(current_levels[i - 1])

        if not X_seq:
            return (
                np.empty((0, seq_length, len(seq_features)), dtype=np.float32),
                np.empty((0, len(context_features)), dtype=np.float32),
                np.empty((0,), dtype=np.int32),
                np.empty((0,), dtype=np.int32),
            )

        return (
            np.asarray(X_seq, dtype=np.float32),
            np.asarray(X_ctx, dtype=np.float32),
            np.asarray(y, dtype=np.int32),
            np.asarray(persistence, dtype=np.int32),
        )

    train_data = make_windows(train_groups)
    val_data = make_windows(val_groups)
    test_data = make_windows(test_groups)

    for name, data in [
        ("train", train_data),
        ("validation", val_data),
        ("test", test_data),
    ]:
        X_seq, X_ctx, y, persistence = data
        print(
            f"{name}: sequences={X_seq.shape}, context={X_ctx.shape}, "
            f"labels={y.shape}, persistence={persistence.shape}"
        )

    if len(train_data[2]) == 0:
        raise ValueError("No training windows were generated.")

    if len(val_data[2]) == 0 or len(test_data[2]) == 0:
        raise ValueError(
            "Validation or test has no windows. Do not claim model "
            "generalization until there are enough independent trips "
            "for those splits."
        )

    # Save the exact array names expected by the existing training script.
    arrays = {
        "X_train_seq.npy": train_data[0],
        "X_train_ctx.npy": train_data[1],
        "y_train.npy": train_data[2],
        "p_train.npy": train_data[3],
        "X_val_seq.npy": val_data[0],
        "X_val_ctx.npy": val_data[1],
        "y_val.npy": val_data[2],
        "p_val.npy": val_data[3],
        "X_test_seq.npy": test_data[0],
        "X_test_ctx.npy": test_data[1],
        "y_test.npy": test_data[2],
        "p_test.npy": test_data[3],
    }

    for filename, array in arrays.items():
        np.save(data_dir / filename, array)

    metadata = {
        "input_file": input_file.name,
        "sequence_length": seq_length,
        "sequence_features": seq_features,
        "context_features": context_features,
        "target_column": target_col,
        "classes": [0, 1, 2, 3, 4],
        "split_seed": 42,
        "split_by": ["source_dataset", "source_trip_id"],
        "source_split_summary": split_summary,
        "train_samples": len(train_data[2]),
        "validation_samples": len(val_data[2]),
        "test_samples": len(test_data[2]),
        "note": (
            "Targets derive from recorded historical trajectories; "
            "this does not establish alignment with the live OSRM route."
        ),
    }

    with open(data_dir / "sequence_metadata.json", "w", encoding="utf-8") as f:
        json.dump(metadata, f, indent=2)

    print("\nTraining target counts:")
    print(pd.Series(train_data[2]).value_counts().sort_index().to_dict())
    print("\nValidation target counts:")
    print(pd.Series(val_data[2]).value_counts().sort_index().to_dict())
    print("\nTest target counts:")
    print(pd.Series(test_data[2]).value_counts().sort_index().to_dict())
    print(f"\nSaved arrays and metadata to: {data_dir}")
    print("Model architecture has not been changed.")


if __name__ == "__main__":
    generate_sequences()