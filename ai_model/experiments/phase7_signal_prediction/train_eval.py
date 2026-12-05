import pandas as pd
import numpy as np
from sklearn.linear_model import LogisticRegression
from sklearn.ensemble import RandomForestClassifier
from sklearn.metrics import accuracy_score, precision_score, recall_score, f1_score, balanced_accuracy_score, confusion_matrix, roc_auc_score, average_precision_score
from sklearn.preprocessing import StandardScaler
import warnings
warnings.filterwarnings('ignore')

FILE = r"C:\Projects\NetEyeAI\ai_model\experiments\phase7_signal_prediction\df_targets.csv"

def evaluate(name, y_true, y_pred, y_prob=None):
    acc = accuracy_score(y_true, y_pred)
    prec = precision_score(y_true, y_pred, zero_division=0)
    rec = recall_score(y_true, y_pred, zero_division=0)
    f1 = f1_score(y_true, y_pred, zero_division=0)
    mac_f1 = f1_score(y_true, y_pred, average='macro', zero_division=0)
    bal_acc = balanced_accuracy_score(y_true, y_pred)

    print(f"\n=== {name} ===")
    print(f"Accuracy: {acc:.4f} | Balanced Acc: {bal_acc:.4f}")
    print(f"Precision: {prec:.4f} | Recall: {rec:.4f} | F1: {f1:.4f} | Macro F1: {mac_f1:.4f}")
    print("Confusion Matrix:")
    print(confusion_matrix(y_true, y_pred))

    if y_prob is not None and len(np.unique(y_true)) > 1:
        roc = roc_auc_score(y_true, y_prob)
        pr = average_precision_score(y_true, y_prob)
        print(f"ROC-AUC: {roc:.4f} | PR-AUC: {pr:.4f}")

    return acc, prec, rec, f1, mac_f1

def main():
    df = pd.read_csv(FILE)

    # 1. Filter out excluded/ambiguous targets
    df = df[df['target'] != -1].copy()

    # Define features
    features = ['rsrp', 'rsrq', 'sinr', 'rsrp_trend_10s', 'rsrq_trend_10s', 'sinr_trend_10s', 'speed', 'bearing']

    # Drop rows where base features are missing
    df = df.dropna(subset=['rsrp']).copy()

    # Fill trend features with 0 if NaN (start of recording)
    df[['rsrp_trend_10s', 'rsrq_trend_10s', 'sinr_trend_10s']] = df[['rsrp_trend_10s', 'rsrq_trend_10s', 'sinr_trend_10s']].fillna(0)

    # Fill optional missing base features with median
    for c in ['rsrq', 'sinr', 'speed', 'bearing']:
        df[c] = df[c].fillna(df[c].median())

    train = df[df['split'] == 'train']
    val = df[df['split'] == 'val']
    test = df[df['split'] == 'test']

    X_train = train[features].values
    y_train = train['target'].values
    X_val = val[features].values
    y_val = val['target'].values
    X_test = test[features].values
    y_test = test['target'].values

    print(f"\n--- Leakage Audit & Data Split ---")
    print(f"Train samples: {len(X_train)} (Positive: {sum(y_train)})")
    print(f"Val samples:   {len(X_val)} (Positive: {sum(y_val)})")
    print(f"Test samples:  {len(X_test)} (Positive: {sum(y_test)})")

    # Scale based on train ONLY
    scaler = StandardScaler()
    X_train_s = scaler.fit_transform(X_train)
    X_val_s = scaler.transform(X_val)
    X_test_s = scaler.transform(X_test)

    print("\n--- BASELINES ---")

    # 1. Persistence / Current-State Baseline
    # "If current RSRP is already quite low, predict degradation"
    # This is a naive heuristic since true persistence (predicting future = current) doesn't perfectly map to binary warning.
    # Let's say if current RSRP <= -110, warn.
    p_pred = (test['rsrp'] <= -110).astype(int)
    evaluate("1. Naive Current-RSRP Threshold (<= -110)", y_test, p_pred)

    # 2. Simple Trend Baseline
    # If RSRP dropped by more than 5dB in last 10s, warn.
    t_pred = (test['rsrp_trend_10s'] <= -5).astype(int)
    evaluate("2. Simple Trend Threshold (Drop >= 5dB)", y_test, t_pred)

    # 3. Logistic Regression
    lr = LogisticRegression(class_weight='balanced', random_state=42)
    lr.fit(X_train_s, y_train)
    lr_pred = lr.predict(X_test_s)
    lr_prob = lr.predict_proba(X_test_s)[:, 1]
    evaluate("3. Logistic Regression", y_test, lr_pred, lr_prob)

    # 4. Random Forest
    rf = RandomForestClassifier(n_estimators=50, max_depth=5, class_weight='balanced', random_state=42)
    rf.fit(X_train_s, y_train)
    rf_pred = rf.predict(X_test_s)
    rf_prob = rf.predict_proba(X_test_s)[:, 1]
    evaluate("4. Random Forest", y_test, rf_pred, rf_prob)

    print("\n--- EVENT-LEVEL DETECTION (RANDOM FOREST) ---")
    # Identify distinct positive target windows in the TEST set
    test_df = test.copy()
    test_df['rf_pred'] = rf_pred

    # A true positive event is a contiguous block of y_test == 1
    test_df['event_change'] = (test_df['target'] - test_df['target'].shift(fill_value=0))
    event_starts = test_df[test_df['event_change'] == 1].index

    print(f"Total distinct degradation warning windows in TEST set: {len(event_starts)}")
    detected = 0

    for i, start_idx in enumerate(event_starts):
        # find end of this event
        end_idx = start_idx
        while end_idx < test_df.index.max() and test_df.loc[end_idx, 'target'] == 1:
            end_idx += 1

        # Did the model raise at least one warning during this window?
        event_preds = test_df.loc[start_idx:end_idx, 'rf_pred']
        if event_preds.sum() > 0:
            detected += 1

    print(f"Events successfully warned: {detected} / {len(event_starts)}")

    # False alarms
    # How many times did the model warn when target == 0?
    fa = test_df[(test_df['target'] == 0) & (test_df['rf_pred'] == 1)]
    print(f"False Alarm Samples: {len(fa)}")
    if len(fa) > 0:
        print("Note: In early-warning systems, some false alarms are actually accurate premature warnings (e.g., warning 20 seconds before instead of 15).")

if __name__ == "__main__":
    main()