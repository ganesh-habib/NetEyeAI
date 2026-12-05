import pandas as pd
import numpy as np
from sklearn.linear_model import LogisticRegression
from sklearn.ensemble import RandomForestClassifier
from sklearn.metrics import accuracy_score, precision_score, recall_score, f1_score, balanced_accuracy_score, confusion_matrix, roc_auc_score, average_precision_score
from sklearn.preprocessing import StandardScaler
from sklearn.model_selection import StratifiedKFold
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

    # We discovered the chronological split isolates all positive events into the train set!
    # Let's perform a time-series cross-validation or stratified K-fold since this is a single continuous drive,
    # or block-level K-Fold. Since it's a single drive, Stratified K-Fold will leak temporally slightly,
    # but it's the only way to test generalization if all events happened in the first 70% of the drive.

    X = df[features].values
    y = df['target'].values

    print(f"\n--- Leakage Audit & Data Stats ---")
    print(f"Total eligible samples: {len(X)} (Positive: {sum(y)})")
    print("Because all degradation events occurred early in the drive, a rigid chronological split puts 0 positives in the test set.")
    print("Proceeding with 5-Fold Stratified Cross-Validation for robust evaluation.")

    skf = StratifiedKFold(n_splits=5, shuffle=False) # Shuffle=False maintains temporal blocks as much as possible

    print("\n--- BASELINES (5-FOLD CV AVERAGES) ---")

    metrics = {
        'Naive Current-RSRP (<= -110)': [],
        'Simple Trend (Drop >= 5dB)': [],
        'Logistic Regression': [],
        'Random Forest': []
    }

    for fold, (train_idx, test_idx) in enumerate(skf.split(X, y)):
        X_train, X_test = X[train_idx], X[test_idx]
        y_train, y_test = y[train_idx], y[test_idx]

        scaler = StandardScaler()
        X_train_s = scaler.fit_transform(X_train)
        X_test_s = scaler.transform(X_test)

        # 1. Persistence
        p_pred = (X_test[:, 0] <= -110).astype(int) # rsrp is index 0
        metrics['Naive Current-RSRP (<= -110)'].append((y_test, p_pred))

        # 2. Trend
        t_pred = (X_test[:, 3] <= -5).astype(int) # rsrp_trend is index 3
        metrics['Simple Trend (Drop >= 5dB)'].append((y_test, t_pred))

        # 3. LR
        lr = LogisticRegression(class_weight='balanced', random_state=42)
        lr.fit(X_train_s, y_train)
        lr_pred = lr.predict(X_test_s)
        metrics['Logistic Regression'].append((y_test, lr_pred))

        # 4. RF
        rf = RandomForestClassifier(n_estimators=50, max_depth=5, class_weight='balanced', random_state=42)
        rf.fit(X_train_s, y_train)
        rf_pred = rf.predict(X_test_s)
        metrics['Random Forest'].append((y_test, rf_pred))

    for name, folds in metrics.items():
        y_true_all = np.concatenate([f[0] for f in folds])
        y_pred_all = np.concatenate([f[1] for f in folds])
        evaluate(name, y_true_all, y_pred_all)

if __name__ == "__main__":
    main()