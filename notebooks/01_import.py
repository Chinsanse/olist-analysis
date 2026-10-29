import os
from dotenv import load_dotenv
from pathlib import Path
import pandas as pd
from sqlalchemy import create_engine, text

DATA_DIR = Path("data")  # dossier contenant les 9 CSV (non versionné sur GitHub)
load_dotenv()
pwd = os.environ["DB_PASSWORD"]  # ne jamais écrire le mot de passe dans le code
engine = create_engine(f"postgresql+psycopg2://postgres:{pwd}@localhost:5432/olist")

with engine.begin() as conn:
    conn.execute(text("CREATE SCHEMA IF NOT EXISTS raw"))

for csv in sorted(DATA_DIR.glob("*.csv")):
    table = csv.stem.replace("olist_", "").replace("_dataset", "")
    df = pd.read_csv(csv)
    df.to_sql(table, engine, schema="raw", if_exists="replace",
              index=False, chunksize=50_000)
    print(f"{table}: {len(df):,} lignes")