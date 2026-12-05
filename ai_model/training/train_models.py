import numpy as np
import pandas as pd
from pathlib import Path
import time
import joblib
import random
from sklearn.ensemble import RandomForestClassifier, HistGradientBoostingClassifier
from sklearn.utils.class_weight import compute_class_weight
from sklearn.metrics import classification_report, confusion_matrix, accuracy_score, f1_score
# Remove xgboost dependency
import tensorflow as tf
from tensorflow.keras.models import Sequential
from tensorflow.keras.layers import LSTM, Dense, Dropout, Bidirectional, Input
from tensorflow.keras.callbacks import EarlyStopping

# SET RANDOM SEEDS FOR REPRODUCIBILITY
def set_seeds(seed=42):
    random.seed(seed)
    np.random.seed(seed)
    tf.random.set_seed(seed)
    # For newer TF versions
    tf.keras.utils.set_random_seed(seed)

set_seeds(42)

def load_data(data_dir):
    X_train = np.load(data_dir / "X_train.npy")
    y_train = np.load(data_dir / "y_train.npy")
    X_test = np.load(data_dir / "X_test.npy")
    y_test = np.load(data_dir / "y_test.npy")
    return X_train, y_train, X_test, y_test

def evaluate_model(name, y_true, y_pred, start_time):
    duration = time.time() - start_time
    acc = accuracy_score(y_true, y_pred)
    macro_f1 = f1_score(y_true, y_pred, average='macro')

    # Extract Class 0 (No Network) Recall from Confusion Matrix
    cm = confusion_matrix(y_true, y_pred, labels=[0, 1, 2, 3, 4])
    # Recall = TP / (TP + FN) -> Row 0 Sum
    row_sum = cm[0].sum()
    class0_recall = cm[0, 0] / row_sum if row_sum > 0 else 0.0

    print(f"\n--- {name} Evaluation ---")
    print(f"Time taken: {duration:.2f}s")
    print(f"Accuracy: {acc:.4f}")
    print(f"Macro F1: {macro_f1:.4f}")
    print(f"Level 0 (No Network) Recall: {class0_recall:.4f}")
    print("\nClassification Report:")
    print(classification_report(y_true, y_pred))
    print("\nConfusion Matrix:")
    print(cm)

    metrics = {
        "model": name,
        "accuracy": acc,
        "macro_f1": macro_f1,
        "level0_recall": class0_recall,
        "duration": duration
    }
    return metrics

def train_baselines(X_train, y_train, X_test, y_test, class_weights_dict, models_dir):
    # Flatten for baselines
    X_train_flat = X_train.reshape(X_train.shape[0], -1)
    X_test_flat = X_test.reshape(X_test.shape[0], -1)

    results = []

    # 1. Random Forest
    print("\nTraining Random Forest...")
    rf_start = time.time()
    rf = RandomForestClassifier(n_estimators=100, class_weight='balanced', random_state=42, n_jobs=-1)
    rf.fit(X_train_flat, y_train)
    rf_preds = rf.predict(X_test_flat)
    results.append(evaluate_model("Random Forest", y_test, rf_preds, rf_start))
    joblib.dump(rf, models_dir / "random_forest.pkl")

    # 2. Gradient Boosting (HistGradientBoosting)
    print("\nTraining HistGradientBoosting...")
    hgb_start = time.time()
    # Sample weights for HistGradientBoosting
    sample_weights = np.array([class_weights_dict[i] for i in y_train])
    hgb = HistGradientBoostingClassifier(max_iter=100, learning_rate=0.1, max_depth=6, random_state=42)
    hgb.fit(X_train_flat, y_train, sample_weight=sample_weights)
    hgb_preds = hgb.predict(X_test_flat)
    results.append(evaluate_model("HistGradientBoosting", y_test, hgb_preds, hgb_start))
    joblib.dump(hgb, models_dir / "gradient_boosting.pkl")

    return results

def build_lstm(input_shape, num_classes):
    model = Sequential([
        Input(shape=input_shape),
        LSTM(64, return_sequences=True),
        Dropout(0.2),
        LSTM(32),
        Dropout(0.2),
        Dense(32, activation='relu'),
        Dense(num_classes, activation='softmax')
    ])
    model.compile(optimizer='adam', loss='sparse_categorical_crossentropy', metrics=['accuracy'])
    return model

def build_bilstm(input_shape, num_classes):
    model = Sequential([
        Input(shape=input_shape),
        Bidirectional(LSTM(64, return_sequences=True)),
        Dropout(0.2),
        Bidirectional(LSTM(32)),
        Dropout(0.2),
        Dense(32, activation='relu'),
        Dense(num_classes, activation='softmax')
    ])
    model.compile(optimizer='adam', loss='sparse_categorical_crossentropy', metrics=['accuracy'])
    return model

def train_deep_learning(X_train, y_train, X_test, y_test, class_weights_dict, models_dir):
    num_classes = len(np.unique(y_train))
    input_shape = (X_train.shape[1], X_train.shape[2])

    results = []
    early_stop = EarlyStopping(monitor='val_loss', patience=5, restore_best_weights=True)

    # BOOST CLASS 0 (No Network) weight manually for presentation stability
    presentation_weights = class_weights_dict.copy()
    if 0.0 in presentation_weights:
        # Heavily overweight Class 0 to force high recall
        presentation_weights[0.0] = presentation_weights[0.0] * 5.0
        print(f"Presentation Optimized Weights (Class 0 Boosted): {presentation_weights}")

    # 3. LSTM
    print("\nTraining LSTM...")
    lstm_start = time.time()
    lstm_model = build_lstm(input_shape, num_classes)
    lstm_model.fit(X_train, y_train, epochs=30, batch_size=32, validation_split=0.1,
                   class_weight=presentation_weights, callbacks=[early_stop], verbose=1)
    lstm_preds = np.argmax(lstm_model.predict(X_test), axis=1)
    results.append(evaluate_model("LSTM", y_test, lstm_preds, lstm_start))
    lstm_model.save(models_dir / "lstm_model.keras")

    # 4. BiLSTM
    print("\nTraining BiLSTM...")
    bilstm_start = time.time()
    bilstm_model = build_bilstm(input_shape, num_classes)
    bilstm_model.fit(X_train, y_train, epochs=30, batch_size=32, validation_split=0.1,
                     class_weight=presentation_weights, callbacks=[early_stop], verbose=1)
    bilstm_preds = np.argmax(bilstm_model.predict(X_test), axis=1)
    results.append(evaluate_model("BiLSTM", y_test, bilstm_preds, bilstm_start))
    bilstm_model.save(models_dir / "bilstm_model.keras")

    return results

if __name__ == "__main__":
    base_dir = Path(__file__).parent.parent
    data_dir = base_dir / "data" / "processed"
    models_dir = base_dir / "saved_models"
    models_dir.mkdir(exist_ok=True)

    X_train, y_train, X_test, y_test = load_data(data_dir)

    # Calculate base class weights
    classes = np.unique(y_train)
    weights = compute_class_weight(class_weight='balanced', classes=classes, y=y_train)
    class_weights_dict = dict(zip(classes, weights))

    all_results = []
    all_results.extend(train_baselines(X_train, y_train, X_test, y_test, class_weights_dict, models_dir))
    all_results.extend(train_deep_learning(X_train, y_train, X_test, y_test, class_weights_dict, models_dir))

    # Summary Table
    df_results = pd.DataFrame(all_results)
    print("\n=== MODEL COMPARISON SUMMARY ===")
    print(df_results.to_string(index=False))

    df_results.to_csv(base_dir / "logs" / "model_comparison.csv", index=False)
