import pandas as pd
import numpy as np
from pathlib import Path

# Config
DATA_FILE = r"C:\Projects\NetEyeAI\telemetry_1791274463522.csv"
OUT_FILE = r"C:\Projects\NetEyeAI\ai_model\experiments\phase7_signal_prediction\df_targets.csv"
HORIZON_MS = 15000  # 15 seconds
DEGRADATION_THRESHOLD = -115

def build_dataset():
    print(f"Loading data from {DATA_FILE}")
    df = pd.read_csv(DATA_FILE)
    df = df.sort_values('timestamp').reset_index(drop=True)

    total_rows = len(df)

    # 1. Target Construction
    print("Constructing 15-second prediction target...")
    targets = np.full(total_rows, -1) # -1 = EXCLUDED/AMBIGUOUS

    # Pre-extract values for fast loop
    timestamps = df['timestamp'].values
    rsrp_vals = df['rsrp'].values

    for i in range(total_rows):
        current_rsrp = rsrp_vals[i]
        current_ts = timestamps[i]

        # Rule 1: Current RSRP must be valid and > -115 dBm
        if np.isnan(current_rsrp) or current_rsrp <= DEGRADATION_THRESHOLD:
            continue

        # Look forward up to 15 seconds
        target_val = -1 # Default excluded
        future_valid_rsrps = []
        has_degradation = False

        j = i + 1
        while j < total_rows and (timestamps[j] - current_ts) <= HORIZON_MS:
            future_rsrp = rsrp_vals[j]
            if not np.isnan(future_rsrp):
                future_valid_rsrps.append(future_rsrp)
                if future_rsrp <= DEGRADATION_THRESHOLD:
                    has_degradation = True
                    break # We found degradation, no need to look further
            j += 1

        # Rule 3 & 4
        if has_degradation:
            target_val = 1
        elif len(future_valid_rsrps) > 0:
            # We have valid observations and none were <= threshold
            target_val = 0

        targets[i] = target_val

    df['target'] = targets

    # 2. Extract Event IDs to measure Event-Level Detection
    # A positive event is a contiguous block of target==1, or where RSRP drops below threshold
    # For reporting purposes, let's identify the actual underlying degradation events.
    # An event starts when RSRP drops below -115.
    df['is_degraded'] = (df['rsrp'] <= DEGRADATION_THRESHOLD).astype(int)

    # 3. Target Statistics
    eligible_mask = df['target'] != -1
    positive_mask = df['target'] == 1
    negative_mask = df['target'] == 0

    eligible_count = eligible_mask.sum()
    pos_count = positive_mask.sum()
    neg_count = negative_mask.sum()
    excluded_count = total_rows - eligible_count

    print("\n=== TARGET CONSTRUCTION STATISTICS ===")
    print(f"Total Rows: {total_rows}")
    print(f"Excluded/Ambiguous (Target=-1): {excluded_count}")
    print(f"Eligible Samples: {eligible_count}")
    print(f"  Negative (Target=0): {neg_count}")
    print(f"  Positive (Target=1): {pos_count}")
    print(f"Positive Percentage: {(pos_count/max(1, eligible_count))*100:.2f}%")

    # Identify distinct degradation events in the eligible set
    df['pos_change'] = (positive_mask.astype(int) - positive_mask.shift(fill_value=0).astype(int))
    distinct_events = (df['pos_change'] == 1).sum()
    print(f"Number of distinct positive target windows: {distinct_events}")

    # 4. Feature Engineering (Only PAST context)
    print("\nEngineering past-context features...")
    # Use rolling windows based on index (since ~1Hz).
    # For strict time-based rolling, we can use 10s windows.
    # We will compute basic trends over the last 10 samples.

    # Create valid forward-fill for features ONLY for trend calculation, but do NOT overwrite NaN in raw
    df_ffill = df.ffill()

    df['rsrp_trend_10s'] = df['rsrp'] - df['rsrp'].shift(10)
    df['rsrq_trend_10s'] = df['rsrq'] - df['rsrq'].shift(10)
    df['sinr_trend_10s'] = df['sinr'] - df['sinr'].shift(10)

    # 5. Chronological Split Strategy
    print("\nDefining chronological split boundaries...")
    # Because of the massive NaN block at the end, we should locate it.
    last_valid_idx = df['rsrp'].last_valid_index()
    print(f"Last valid RSRP observation is at index: {last_valid_idx} (out of {total_rows-1})")

    # We will use the eligible data up to last_valid_idx for splitting.
    valid_df = df.iloc[:last_valid_idx+1].copy()

    # Split 70% Train, 15% Val, 15% Test chronologically
    total_valid = len(valid_df)
    train_end = int(total_valid * 0.70)
    val_end = int(total_valid * 0.85)

    print(f"Split Boundaries (Index):")
    print(f"  TRAIN: 0 to {train_end}")
    print(f"  VAL:   {train_end+1} to {val_end}")
    print(f"  TEST:  {val_end+1} to {last_valid_idx}")

    df['split'] = 'excluded'
    df.loc[:train_end, 'split'] = 'train'
    df.loc[train_end+1:val_end, 'split'] = 'val'
    df.loc[val_end+1:last_valid_idx, 'split'] = 'test'

    df.to_csv(OUT_FILE, index=False)
    print(f"\nSaved dataset to {OUT_FILE}")

if __name__ == "__main__":
    build_dataset()