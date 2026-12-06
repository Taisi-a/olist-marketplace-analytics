from pathlib import Path
import pandas as pd

data_dir = Path("data/raw")

for file in sorted(data_dir.glob("*.csv")):
    df = pd.read_csv(file)

    print("\n" + "=" * 70)
    print(f"Таблица: {file.name}")
    print(f"Строк: {len(df):,}")
    print(f"Столбцов: {len(df.columns)}")

    summary = pd.DataFrame({
        "type": df.dtypes,
        "missing": df.isna().sum(),
        "unique": df.nunique()
    })

    print(summary)