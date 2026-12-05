from pathlib import Path
import tensorflow as tf

MODEL_DIR = Path("ai_model/saved_models")

models = [
    "bilstm_model.keras",
    "lstm_model.keras",
    "route_aware_model.keras",
]

for name in models:
    path = MODEL_DIR / name
    print(f"\n{'=' * 50}")
    print("MODEL:", name)

    if not path.exists():
        print("FILE NOT FOUND:", path)
        continue

    try:
        model = tf.keras.models.load_model(
            path,
            compile=False
        )

        print("INPUTS:")
        for tensor in model.inputs:
            print(f"  {tensor.name}: {tuple(tensor.shape)}")

        print("OUTPUTS:")
        for tensor in model.outputs:
            print(f"  {tensor.name}: {tuple(tensor.shape)}")

    except Exception as exc:
        print("ERROR:", repr(exc))