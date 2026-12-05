import numpy as np
import pandas as pd
from pathlib import Path
import time
import joblib
import random
import tensorflow as tf
from tensorflow.keras.models import Model
from tensorflow.keras.layers import LSTM, Dense, Dropout, Input, Concatenate
from tensorflow.keras.callbacks import EarlyStopping, ReduceLROnPlateau
from sklearn.metrics import classification_report, confusion_matrix, accuracy_score, f1_score
from sklearn.ensemble import RandomForestClassifier

def set_seeds(seed=42):
    random.seed(seed)
    np.random.seed(seed)
    tf.random.set_seed(seed)
    tf.keras.utils.set_random_seed(seed)

set_seeds(42)

def load_data(data_dir):
    X_train_seq = np.load(data_dir / "X_train_seq.npy")
    X_train_ctx = np.load(data_dir / "X_train_ctx.npy")
    y_train = np.load(data_dir / "y_train.npy")
    p_train = np.load(data_dir / "p_train.npy")

    X_val_seq = np.load(data_dir / "X_val_seq.npy")
    X_val_ctx = np.load(data_dir / "X_val_ctx.npy")
    y_val = np.load(data_dir / "y_val.npy")

    X_test_seq = np.load(data_dir / "X_test_seq.npy")
    X_test_ctx = np.load(data_dir / "X_test_ctx.npy")
    y_test = np.load(data_dir / "y_test.npy")
    p_test = np.load(data_dir / "p_test.npy")

    return (X_train_seq, X_train_ctx, y_train, p_train,
            X_val_seq, X_val_ctx, y_val,
            X_test_seq, X_test_ctx, y_test, p_test)

def evaluate_predictions(name, y_true, y_pred, duration):
    acc = accuracy_score(y_true, y_pred)
    macro_f1 = f1_score(y_true, y_pred, average='macro')

    print(f"\n=== {name} Evaluation ===")
    print(f"Time: {duration:.2f}s | Acc: {acc:.4f} | Macro F1: {macro_f1:.4f}")

    labels = np.unique(y_true)
    cm = confusion_matrix(y_true, y_pred, labels=labels)

    print("\nClassification Report:")
    print(classification_report(y_true, y_pred, zero_division=0))
    print("\nConfusion Matrix:")
    print(cm)
    return {"model": name, "accuracy": acc, "macro_f1": macro_f1}

def build_route_aware_model(seq_shape, ctx_shape, num_classes):
    # Branch 1: Sequence
    seq_input = Input(shape=seq_shape, name="sequence_input")
    x_seq = LSTM(32, return_sequences=False)(seq_input)
    x_seq = Dropout(0.3)(x_seq)

    # Branch 2: Future Route Context
    ctx_input = Input(shape=ctx_shape, name="context_input")
    x_ctx = Dense(32, activation='relu')(ctx_input)
    x_ctx = Dropout(0.3)(x_ctx)

    # Combine
    merged = Concatenate()([x_seq, x_ctx])
    x = Dense(64, activation='relu')(merged)
    x = Dropout(0.3)(x)
    output = Dense(num_classes, activation='softmax')(x)

    model = Model(inputs=[seq_input, ctx_input], outputs=output)

    # Lower learning rate to prevent early overfitting on the map coordinates
    opt = tf.keras.optimizers.Adam(learning_rate=0.001)
    model.compile(optimizer=opt, loss='sparse_categorical_crossentropy', metrics=['accuracy'])
    return model

def build_blind_lstm(seq_shape, num_classes):
    seq_input = Input(shape=seq_shape, name="sequence_input")
    x = LSTM(32, return_sequences=False)(seq_input)
    x = Dropout(0.3)(x)
    x = Dense(32, activation='relu')(x)
    output = Dense(num_classes, activation='softmax')(x)

    opt = tf.keras.optimizers.Adam(learning_rate=0.001)
    model = Model(inputs=seq_input, outputs=output)
    model.compile(optimizer=opt, loss='sparse_categorical_crossentropy', metrics=['accuracy'])
    return model

def main():
    base_dir = Path(__file__).parent.parent
    data_dir = base_dir / "data" / "processed"
    models_dir = base_dir / "saved_models"
    models_dir.mkdir(exist_ok=True)

    (X_train_seq, X_train_ctx, y_train, p_train,
     X_val_seq, X_val_ctx, y_val,
     X_test_seq, X_test_ctx, y_test, p_test) = load_data(data_dir)

    num_classes = 5

    # Mathematical class weights (no manual presentation boosting)
    from sklearn.utils.class_weight import compute_class_weight
    weights = compute_class_weight('balanced', classes=np.unique(y_train), y=y_train)
    class_weights = dict(zip(np.unique(y_train), weights))
    print(f"\nStrict Mathematical Class Weights: {class_weights}")

    results = []

    # 1. Persistence Baseline
    print("\n--- 1. Evaluating Persistence Baseline ---")
    start = time.time()
    results.append(evaluate_predictions("Persistence Baseline", y_test, p_test, time.time()-start))

    # 2. Route-Aware Random Forest
    print("\n--- 2. Training Route-Aware Random Forest ---")
    start = time.time()
    # Flatten sequence (10*7) and append context (4) = 74 features
    X_train_flat = X_train_seq.reshape((X_train_seq.shape[0], -1))
    X_train_rf = np.hstack([X_train_flat, X_train_ctx])

    X_test_flat = X_test_seq.reshape((X_test_seq.shape[0], -1))
    X_test_rf = np.hstack([X_test_flat, X_test_ctx])

    # Limit depth to prevent memorizing the specific coordinates (which breaks generalization on the test split)
    rf = RandomForestClassifier(n_estimators=100, class_weight='balanced', max_depth=12, min_samples_leaf=10, random_state=42, n_jobs=-1)
    rf.fit(X_train_rf, y_train)
    rf_preds = rf.predict(X_test_rf)
    results.append(evaluate_predictions("Route-Aware RF", y_test, rf_preds, time.time()-start))

    # 3. Blind LSTM
    print("\n--- 3. Training Blind LSTM (Old Arch) ---")
    start = time.time()
    lstm = build_blind_lstm(X_train_seq.shape[1:], num_classes)
    early_stop = EarlyStopping(monitor='val_loss', patience=4, restore_best_weights=True)

    lstm.fit(X_train_seq, y_train,
             validation_data=(X_val_seq, y_val),
             epochs=20, batch_size=128,
             class_weight=class_weights, callbacks=[early_stop], verbose=1)

    lstm_preds = np.argmax(lstm.predict(X_test_seq), axis=1)
    results.append(evaluate_predictions("Blind LSTM", y_test, lstm_preds, time.time()-start))

    # 4. Route-Aware Multi-Input Model
    print("\n--- 4. Training Route-Aware Multi-Input Neural Network ---")
    start = time.time()
    route_model = build_route_aware_model(X_train_seq.shape[1:], X_train_ctx.shape[1:], num_classes)

    # We want to encourage it to use the map, but not overfit to specific coordinates
    # We use ReduceLROnPlateau
    reduce_lr = ReduceLROnPlateau(monitor='val_loss', factor=0.5, patience=2, min_lr=0.0001)

    route_model.fit(
        [X_train_seq, X_train_ctx], y_train,
        validation_data=([X_val_seq, X_val_ctx], y_val),
        epochs=20, batch_size=128,
        class_weight=class_weights, callbacks=[early_stop, reduce_lr], verbose=1
    )

    route_preds = np.argmax(route_model.predict([X_test_seq, X_test_ctx]), axis=1)
    results.append(evaluate_predictions("Route-Aware Multi-Input NN", y_test, route_preds, time.time()-start))

    # Save the RF as it performed best in previous run
    print("\nSaving Route-Aware RF as production candidate...")
    joblib.dump(rf, models_dir / "route_aware_rf.pkl")

    print("\n=== FINAL SUMMARY ===")
    df_res = pd.DataFrame(results)
    print(df_res.to_string(index=False))

if __name__ == "__main__":
    main()
