import math
from pathlib import Path

import numpy as np
import pandas as pd


MIN_TARGET_KM = 2.5
MAX_TARGET_KM = 5.0
MAX_TIME_GAP_SECONDS = 120
MAX_PLAUSIBLE_SPEED_KMH = 180.0

REQUIRED_COLUMNS = [
    "Model",
    "Current Date Time",
    "Latitude",
    "Longitude",
    "Level",
]


def haversine_km(lat1, lon1, lat2, lon2):
    """Calculate great-circle distance in kilometres."""
    earth_radius_km = 6371.0088

    lat1, lon1, lat2, lon2 = np.radians(
        [lat1, lon1, lat2, lon2]
    )

    dlat = lat2 - lat1
    dlon = lon2 - lon1

    a = (
        np.sin(dlat / 2) ** 2
        + np.cos(lat1)
        * np.cos(lat2)
        * np.sin(dlon / 2) ** 2
    )
    a = np.clip(a, 0.0, 1.0)

    return 2 * earth_radius_km * np.arcsin(np.sqrt(a))


def calculate_bearing(lat1, lon1, lat2, lon2):
    """Calculate initial compass bearing in degrees."""
    lat1, lon1, lat2, lon2 = np.radians(
        [lat1, lon1, lat2, lon2]
    )

    dlon = lon2 - lon1

    x = np.sin(dlon) * np.cos(lat2)
    y = (
        np.cos(lat1) * np.sin(lat2)
        - np.sin(lat1)
        * np.cos(lat2)
        * np.cos(dlon)
    )

    return float((np.degrees(np.arctan2(x, y)) + 360) % 360)


def process_dataset():
    base_dir = Path(__file__).resolve().parent.parent
    processed_dir = base_dir / "data" / "processed"

    input_file = processed_dir / "df_cleaned.csv"
    output_file = processed_dir / "df_route_aware.csv"

    if not input_file.exists():
        raise FileNotFoundError(
            f"Input CSV not found: {input_file}"
        )

    print(f"Loading: {input_file}")
    df = pd.read_csv(input_file)

    missing = sorted(set(REQUIRED_COLUMNS) - set(df.columns))
    if missing:
        raise ValueError(
            f"Missing required columns: {missing}\n"
            "This script expects the legacy df_cleaned.csv schema. "
            "Do not point it directly at the rebuilt master CSV."
        )

    initial_rows = len(df)

    # Parse and validate essential fields.
    df["Current Date Time"] = pd.to_datetime(
        df["Current Date Time"], errors="coerce", utc=True
    )

    for col in ["Latitude", "Longitude", "Level"]:
        df[col] = pd.to_numeric(df[col], errors="coerce")

    df = df.dropna(
        subset=[
            "Model",
            "Current Date Time",
            "Latitude",
            "Longitude",
            "Level",
        ]
    ).copy()

    df = df[
        df["Latitude"].between(-90, 90)
        & df["Longitude"].between(-180, 180)
        & df["Level"].isin([0, 1, 2, 3, 4])
    ].copy()

    df["Level"] = df["Level"].astype(np.int32)

    if df.empty:
        raise ValueError("No valid observations remain after cleaning.")

    # Sort observations within each device.
    df = df.sort_values(
        ["Model", "Current Date Time"]
    ).reset_index(drop=True)

    # Identify gaps and implausible GPS jumps.
    grouped = df.groupby("Model", sort=False)

    previous_lat = grouped["Latitude"].shift(1)
    previous_lon = grouped["Longitude"].shift(1)
    previous_time = grouped["Current Date Time"].shift(1)

    time_gap = (
        df["Current Date Time"] - previous_time
    ).dt.total_seconds()

    step_distance = haversine_km(
        previous_lat.to_numpy(),
        previous_lon.to_numpy(),
        df["Latitude"].to_numpy(),
        df["Longitude"].to_numpy(),
    )
    step_distance = pd.Series(step_distance, index=df.index)

    speed_kmh = (
        step_distance / (time_gap / 3600.0)
    ).where(time_gap > 0)

    first_observation = previous_time.isna()
    invalid_time_order = time_gap.le(0)
    long_gap = time_gap.gt(MAX_TIME_GAP_SECONDS)
    implausible_jump = speed_kmh.gt(MAX_PLAUSIBLE_SPEED_KMH)

    # Start a new trip at each temporal break or implausible jump.
    new_trip = (
        first_observation
        | invalid_time_order
        | long_gap
        | implausible_jump
    )

    # Unique IDs across devices.
    df["trip_id"] = new_trip.astype(np.int64).cumsum()

    # Calculate distance travelled within each trip.
    df["step_dist_km"] = step_distance.where(~new_trip, 0.0)
    df["step_dist_km"] = df["step_dist_km"].fillna(0.0)

    df["cum_dist_km"] = (
        df.groupby("trip_id")["step_dist_km"].cumsum()
    )

    # Allocate target fields.
    target_columns = {
        "Target_Lat": np.nan,
        "Target_Lon": np.nan,
        "Target_Level": np.nan,
        "Target_Dist_km": np.nan,
        "Target_Time_Diff_s": np.nan,
        "Target_Bearing": np.nan,
    }

    for col, default in target_columns.items():
        df[col] = default

    print("Generating future targets between 2.5 and 5.0 km...")

    # Find the first future observation at least 2.5 km away.
    for _, group in df.groupby("trip_id", sort=False):
        idx = group.index.to_numpy()
        distances = group["cum_dist_km"].to_numpy()
        latitudes = group["Latitude"].to_numpy()
        longitudes = group["Longitude"].to_numpy()
        levels = group["Level"].to_numpy()
        timestamps = group["Current Date Time"].to_numpy()

        n = len(group)
        j = 0

        for i in range(n):
            if j < i + 1:
                j = i + 1

            while (
                j < n
                and distances[j] - distances[i] < MIN_TARGET_KM
            ):
                j += 1

            if j >= n:
                break

            distance_ahead = distances[j] - distances[i]

            # The first point reaching the minimum is too far away:
            # no later point in this trip can satisfy the maximum.
            if distance_ahead > MAX_TARGET_KM:
                continue

            current_idx = idx[i]

            df.at[current_idx, "Target_Lat"] = latitudes[j]
            df.at[current_idx, "Target_Lon"] = longitudes[j]
            df.at[current_idx, "Target_Level"] = levels[j]
            df.at[current_idx, "Target_Dist_km"] = distance_ahead

            time_diff = (
                pd.Timestamp(timestamps[j])
                - pd.Timestamp(timestamps[i])
            ).total_seconds()

            df.at[current_idx, "Target_Time_Diff_s"] = time_diff

            df.at[current_idx, "Target_Bearing"] = calculate_bearing(
                latitudes[i],
                longitudes[i],
                latitudes[j],
                longitudes[j],
            )

    # Retain rows with a valid future label.
    df_valid = df.dropna(
        subset=[
            "Target_Lat",
            "Target_Lon",
            "Target_Level",
            "Target_Dist_km",
            "Target_Time_Diff_s",
            "Target_Bearing",
        ]
    ).copy()

    df_valid["Target_Level"] = df_valid["Target_Level"].astype(np.int32)

    # Final integrity checks.
    if not df_valid["Target_Dist_km"].between(
        MIN_TARGET_KM, MAX_TARGET_KM
    ).all():
        raise AssertionError("A target is outside the required distance range.")

    if not df_valid["Target_Level"].isin([0, 1, 2, 3, 4]).all():
        raise AssertionError("Unexpected target network level found.")

    if df_valid.empty:
        raise ValueError(
            "No valid targets generated. Check timestamps, GPS data, "
            "trip lengths, and the Level column."
        )

    # Save useful metadata; remove only temporary calculation columns.
    df_valid = df_valid.drop(
        columns=[
            "time_diff",
            "prev_lat",
            "prev_lon",
        ],
        errors="ignore",
    )

    # Ensure the destination exists and write a new output file.
    output_file.parent.mkdir(parents=True, exist_ok=True)
    df_valid.to_csv(output_file, index=False)

    print("\n========== DATASET REPORT ==========")
    print(f"Input rows: {initial_rows:,}")
    print(f"Rows after basic cleaning: {len(df):,}")
    print(f"Rows with valid future targets: {len(df_valid):,}")
    print(
        f"Target retention: "
        f"{100 * len(df_valid) / len(df):.2f}%"
    )
    print(f"Unique trips: {df_valid['trip_id'].nunique():,}")
    print(
        f"Target distance range: "
        f"{df_valid['Target_Dist_km'].min():.2f}–"
        f"{df_valid['Target_Dist_km'].max():.2f} km"
    )
    print(
        f"Mean target distance: "
        f"{df_valid['Target_Dist_km'].mean():.2f} km"
    )
    print(
        f"Mean target time: "
        f"{df_valid['Target_Time_Diff_s'].mean():.1f} seconds"
    )
    print("\nTarget-level counts:")
    print(
        df_valid["Target_Level"]
        .value_counts()
        .sort_index()
        .to_string()
    )
    print("\nTarget-level proportions:")
    print(
        df_valid["Target_Level"]
        .value_counts(normalize=True)
        .sort_index()
        .round(3)
        .to_string()
    )
    print(f"\nSaved: {output_file}")
    print("Note: targets follow recorded GPS trajectories, not OSRM routes.")


if __name__ == "__main__":
    process_dataset()