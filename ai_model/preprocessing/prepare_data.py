import pandas as pd
import numpy as np
from pathlib import Path
from math import radians, cos, sin, asin, sqrt
from sklearn.preprocessing import LabelEncoder

def haversine_vectorized(lon1, lat1, lon2, lat2):
    """
    Calculate the great circle distance between two points
    on the earth (specified in decimal degrees)
    """
    lon1, lat1, lon2, lat2 = map(np.radians, [lon1, lat1, lon2, lat2])
    dlon = lon2 - lon1
    dlat = lat2 - lat1
    a = np.sin(dlat/2)**2 + np.cos(lat1) * np.cos(lat2) * np.sin(dlon/2)**2
    c = 2 * np.arcsin(np.sqrt(a))
    r = 6371
    return c * r

def prepare_dataset(input_path, output_path):
    print(f"Loading cleaned dataset from {input_path}...")
    df = pd.read_csv(input_path)
    df['Current Date Time'] = pd.to_datetime(df['Current Date Time'])
    df = df.sort_values(['Model', 'Current Date Time'])

    print("Engineering 2-5km future targets...")
    # Initialize target columns
    df['Target_Level'] = np.nan
    df['Target_Distance_km'] = np.nan
    df['Target_Time_Diff_s'] = np.nan

    models = df['Model'].unique()

    for m in models:
        mask = df['Model'] == m
        model_df = df[mask]
        lats = model_df['Latitude'].values
        lons = model_df['Longitude'].values
        times = model_df['Current Date Time'].values
        levels = model_df['Level'].values

        target_levels = np.full(len(model_df), np.nan)
        target_dists = np.full(len(model_df), np.nan)
        target_time_diffs = np.full(len(model_df), np.nan)

        for i in range(len(model_df)):
            # Look ahead window: next 500 points
            end_idx = min(i + 500, len(model_df))
            if end_idx <= i + 1: continue

            future_lats = lats[i+1:end_idx]
            future_lons = lons[i+1:end_idx]

            dists = haversine_vectorized(lons[i], lats[i], future_lons, future_lats)

            # Find points in 2-5km range
            in_range = (dists >= 2.0) & (dists <= 5.0)
            if np.any(in_range):
                idx_in_range = np.where(in_range)[0][0]
                actual_idx = i + 1 + idx_in_range

                time_diff = (times[actual_idx] - times[i]).astype('timedelta64[s]').astype(int)

                if time_diff <= 3600:
                    target_levels[i] = levels[actual_idx]
                    target_dists[i] = dists[idx_in_range]
                    target_time_diffs[i] = time_diff

        df.loc[mask, 'Target_Level'] = target_levels
        df.loc[mask, 'Target_Distance_km'] = target_dists
        df.loc[mask, 'Target_Time_Diff_s'] = target_time_diffs

    # Remove records where no future target was found
    original_len = len(df)
    df = df.dropna(subset=['Target_Level'])
    print(f"Kept {len(df)} records with valid 2-5km targets (from {original_len} total).")

    print("Encoding categorical features...")
    le_net = LabelEncoder()
    df['Network_Type_Enc'] = le_net.fit_transform(df['Network Type'])

    df['hour'] = df['Current Date Time'].dt.hour
    df['hour_sin'] = np.sin(2 * np.pi * df['hour'] / 24)
    df['hour_cos'] = np.cos(2 * np.pi * df['hour'] / 24)

    df.to_csv(output_path, index=False)
    print(f"✅ Prepared dataset saved to {output_path}")

    return df

if __name__ == "__main__":
    base_dir = Path(__file__).parent.parent
    input_file = base_dir / "data" / "processed" / "df_cleaned.csv"
    output_file = base_dir / "data" / "processed" / "df_prepared.csv"

    prepare_dataset(input_file, output_file)
