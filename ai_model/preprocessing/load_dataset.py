from pathlib import Path
import pandas as pd


def load_dataset():
    """
    Load the NetEyeAI dataset.

    Returns:
        pandas.DataFrame: Loaded dataset
    """

    dataset_path = Path("dataset/raw/df_anonymized.csv")

    if not dataset_path.exists():
        raise FileNotFoundError(
            f"Dataset not found:\n{dataset_path.resolve()}"
        )

    print("=" * 60)
    print("           NetEyeAI Dataset Loader")
    print("=" * 60)

    print(f"\nLoading dataset...")
    print(f"File: {dataset_path.name}")

    dataset = pd.read_csv(dataset_path)

    print("\n✅ Dataset loaded successfully!")

    return dataset


if __name__ == "__main__":

    dataset = load_dataset()

    print("\n" + "=" * 60)
    print("Dataset Summary")
    print("=" * 60)

    print(f"\nRows    : {dataset.shape[0]:,}")
    print(f"Columns : {dataset.shape[1]}")

    print("\nColumn Names:")
    print(dataset.columns.tolist())

    print("\nData Types:")
    print(dataset.dtypes)

    print("\nMissing Values:")
    print(dataset.isnull().sum())

    print(f"\nDuplicate Rows: {dataset.duplicated().sum():,}")

    print("\nFirst 5 Rows:")
    print(dataset.head())