import pandas as pd
from sklearn.preprocessing import LabelEncoder
import joblib
from pathlib import Path

def save_le():
    base_dir = Path(__file__).parent.parent
    input_file = base_dir / "data" / "processed" / "df_cleaned.csv"
    df = pd.read_csv(input_file)

    le_net = LabelEncoder()
    le_net.fit(df['Network Type'])

    output_path = base_dir / "data" / "models" / "label_encoder_net.pkl"
    output_path.parent.mkdir(parents=True, exist_ok=True)
    joblib.dump(le_net, output_path)
    print(f"✅ Saved LabelEncoder to {output_path}")

if __name__ == "__main__":
    save_le()
