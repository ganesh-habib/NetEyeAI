import numpy as np
import pandas as pd
from pathlib import Path
import time
import json
import tensorflow as tf
from tensorflow.keras.models import Model
from tensorflow.keras.layers import LSTM, Bidirectional, Dense, Dropout, Input, Concatenate
from tensorflow.keras.callbacks import EarlyStopping, ReduceLROnPlateau
from sklearn.metrics import classification_report, confusion_matrix, accuracy_score, f1_score, balanced_accuracy_score
from sklearn.ensemble import RandomForestClassifier
from sklearn.utils.class_weight import compute_class_weight

def set_seeds(seed=42):
    import random
    random.seed(seed)
    np.random.seed(seed)
    tf.random.set_seed(seed)
    tf.keras.utils.set_random_seed(seed)

set_seeds(42)

def evaluate_predictions(name, y_true, y_pred, duration):
    acc = accuracy_score(y_true, y_pred)
    bal_acc = balanced_accuracy_score(y_true, y_pred)
    macro_f1 = f1_score(y_true, y_pred, average='macro')

    print(f"\n=== {name} Evaluation ===")
    print(f"Time: {duration:.2f}s | Acc: {acc:.4f} | Bal Acc: {bal_acc:.4f} | Macro F1: {macro_f1:.4f}")

    cm = confusion_matrix(y_true, y_pred, labels=np.unique(y_true))
    print("\nConfusion Matrix:")
    print(cm)
    print("\nClassification Report:")
    print(classification_report(y_true, y_pred, zero_division=0))
    return {"model": name, "accuracy": acc, "balanced_acc": bal_acc, "macro_f1": macro_f1}

def build_route_aware_bilstm(seq_shape, ctx_shape, num_classes=5):
    seq_input = Input(shape=seq_shape, name="sequence_input")
    x_seq = Bidirectional(LSTM(64, return_sequences=False))(seq_input)
    x_seq = Dropout(0.3)(x_seq)

    ctx_input = Input(shape=ctx_shape, name="context_input")
    x_ctx = Dense(32, activation='relu')(ctx_input)
    x_ctx = Dropout(0.3)(x_ctx)

    merged = Concatenate()([x_seq, x_ctx])
    x = Dense(64, activation='relu')(merged)
    x = Dropout(0.3)(x)
    output = Dense(num_classes, activation='softmax')(x)

    model = Model(inputs=[seq_input, ctx_input], outputs=output)
    model.compile(optimizer=tf.keras.optimizers.Adam(learning_rate=0.001),
                  loss='sparse_categorical_crossentropy', metrics=['accuracy'])
    return model

def main():
    base_dir = Path(r"C:\Projects\NetEyeAI\ai_model")
    data_dir = base_dir / "data" / "processed"
    models_dir = base_dir / "data" / "models"

    print("Loading Master Arrays...")
    X_train_seq = np.load(data_dir / "X_train_seq_master.npy")
    X_train_ctx = np.load(data_dir / "X_train_ctx_master.npy")
    y_train = np.load(data_dir / "y_train_master.npy")
    p_train = np.load(data_dir / "p_train_master.npy")

    X_val_seq = np.load(data_dir / "X_val_seq_master.npy")
    X_val_ctx = np.load(data_dir / "X_val_ctx_master.npy")
    y_val = np.load(data_dir / "y_val_master.npy")

    X_test_seq = np.load(data_dir / "X_test_seq_master.npy")
    X_test_ctx = np.load(data_dir / "X_test_ctx_master.npy")
    y_test = np.load(data_dir / "y_test_master.npy")
    p_test = np.load(data_dir / "p_test_master.npy")

    num_classes = len(np.unique(y_train))

    # Calculate exact mathematical class weights from TRAIN only
    weights = compute_class_weight('balanced', classes=np.unique(y_train), y=y_train)
    class_weights = dict(zip(np.unique(y_train), weights))
    print(f"\nTraining Class Weights: {class_weights}")

    results = []

    # 1. Persistence Baseline
    print("\n--- Model A: Persistence Baseline ---")
    start = time.time()
    res_persist = evaluate_predictions("Persistence", y_test, p_test, time.time() - start)
    results.append(res_persist)

    # 2. Random Forest (Route-Aware Tabular)
    print("\n--- Model B: Random Forest (Tabular Baseline) ---")
    start = time.time()
    # Flatten sequence and append context
    X_train_flat = X_train_seq.reshape((X_train_seq.shape[0], -1))
    X_train_rf = np.hstack([X_train_flat, X_train_ctx])

    X_test_flat = X_test_seq.reshape((X_test_seq.shape[0], -1))
    X_test_rf = np.hstack([X_test_flat, X_test_ctx])

    rf = RandomForestClassifier(n_estimators=100, max_depth=12, class_weight='balanced', random_state=42, n_jobs=-1)
    rf.fit(X_train_rf, y_train)
    rf_preds = rf.predict(X_test_rf)

    res_rf = evaluate_predictions("Random Forest", y_test, rf_preds, time.time() - start)
    results.append(res_rf)

    # 3. Route-Aware BiLSTM
    print("\n--- Model C: Route-Aware BiLSTM ---")
    start = time.time()
    bilstm = build_route_aware_bilstm(X_train_seq.shape[1:], X_train_ctx.shape[1:], num_classes=num_classes)

    early_stop = EarlyStopping(monitor='val_loss', patience=4, restore_best_weights=True)
    reduce_lr = ReduceLROnPlateau(monitor='val_loss', factor=0.5, patience=2, min_lr=0.0001)

    bilstm.fit([X_train_seq, X_train_ctx], y_train,
               validation_data=([X_val_seq, X_val_ctx], y_val),
               epochs=25, batch_size=128,
               class_weight=class_weights, callbacks=[early_stop, reduce_lr], verbose=1)

    bilstm_probs = bilstm.predict([X_test_seq, X_test_ctx], verbose=0)
    bilstm_preds = np.argmax(bilstm_probs, axis=1)

    res_bilstm = evaluate_predictions("Route-Aware BiLSTM", y_test, bilstm_preds, time.time() - start)
    results.append(res_bilstm)

    # Save test results summary
    print("\n=== FINAL TEST SET SUMMARY ===")
    summary_df = pd.DataFrame(results)
    print(summary_df.to_string(index=False))
    summary_df.to_csv(data_dir / "master_test_results.csv", index=False)

    print("\nNote: ML Acceptance decision should compare Macro F1 and Balanced Acc strictly against Persistence.")

if __name__ == "__main__":
    main()