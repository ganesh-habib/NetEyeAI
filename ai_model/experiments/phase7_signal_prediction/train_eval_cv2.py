import pandas as pd
import numpy as np
from sklearn.metrics import accuracy_score, precision_score, recall_score, f1_score, confusion_matrix
import warnings
warnings.filterwarnings('ignore')

FILE = r"C:\Projects\NetEyeAI\ai_model\experiments\phase7_signal_prediction\df_targets.csv"

def main():
    df = pd.read_csv(FILE)
    df = df[df['target'] != -1].copy()
    # Reset index so loc[] works correctly
    df = df.reset_index(drop=True)

    features = ['rsrp', 'rsrq', 'sinr', 'rsrp_trend_10s', 'rsrq_trend_10s', 'sinr_trend_10s', 'speed', 'bearing']
    df = df.dropna(subset=['rsrp']).copy()
    df[['rsrp_trend_10s', 'rsrq_trend_10s', 'sinr_trend_10s']] = df[['rsrp_trend_10s', 'rsrq_trend_10s', 'sinr_trend_10s']].fillna(0)
    for c in ['rsrq', 'sinr', 'speed', 'bearing']:
        df[c] = df[c].fillna(df[c].median())

    X = df[features].values
    y = df['target'].values

    from sklearn.model_selection import cross_val_predict
    from sklearn.linear_model import LogisticRegression
    from sklearn.preprocessing import StandardScaler
    from sklearn.pipeline import Pipeline
    from sklearn.model_selection import StratifiedKFold

    pipe = Pipeline([
        ('scaler', StandardScaler()),
        ('lr', LogisticRegression(class_weight='balanced', random_state=42))
    ])

    skf = StratifiedKFold(n_splits=5, shuffle=False)
    preds = cross_val_predict(pipe, X, y, cv=skf)
    df['cv_pred'] = preds

    print("\n--- EVENT-LEVEL DETECTION (LOGISTIC REGRESSION CV) ---")
    df['event_change'] = (df['target'] - df['target'].shift(fill_value=0))
    event_starts = df[df['event_change'] == 1].index

    print(f"Total distinct degradation warning windows in dataset: {len(event_starts)}")
    detected = 0
    total_lead_time = []

    for start_idx in event_starts:
        end_idx = start_idx
        while end_idx < df.index.max() and df.loc[end_idx, 'target'] == 1:
            end_idx += 1

        event_preds = df.loc[start_idx:end_idx, 'cv_pred']
        if event_preds.sum() > 0:
            detected += 1
            # Index of first warning
            first_warning_idx = event_preds[event_preds == 1].index[0]
            # lead = seconds between warning and target execution
            lead = (end_idx - first_warning_idx)
            total_lead_time.append(lead)

    print(f"Events successfully warned: {detected} / {len(event_starts)} ({(detected/len(event_starts))*100:.1f}%)")

    if len(total_lead_time) > 0:
        print(f"Average warning lead time for detected events: ~{np.mean(total_lead_time):.1f} seconds")

    fa = df[(df['target'] == 0) & (df['cv_pred'] == 1)]
    print(f"False Alarm Samples: {len(fa)} / {len(df[df['target']==0])} ({(len(fa)/len(df[df['target']==0]))*100:.1f}%)")

if __name__ == "__main__":
    main()