from pathlib import Path
import joblib

MODEL_DIR = Path("ai_model/saved_models")

models = [
    "random_forest.pkl",
    "route_aware_rf.pkl",
    "gradient_boosting.pkl",
]

for name in models:
    path = MODEL_DIR / name
    print(f"\n{'=' * 50}")
    print("MODEL:", name)

    if not path.exists():
        print("FILE NOT FOUND")
        continue

    try:
        model = joblib.load(path)

        print("Model type:", type(model).__name__)
        print("Expected features:", getattr(model, "n_features_in_", "unknown"))
        print("Classes:", getattr(model, "classes_", "unknown"))

        names = getattr(model, "feature_names_in_", None)
        if names is not None:
            print("Feature names:", list(names))

        if hasattr(model, "estimators_"):
            print("Estimators:", len(model.estimators_))

    except Exception as exc:
        print("ERROR:", repr(exc))