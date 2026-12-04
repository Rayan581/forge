import sqlite3
from pathlib import Path

db_path = Path("ml_spike/telemetry_data/collected_data/forge_telemetry_3.db")
target_id = "5f9cfa010d8795d7dc3ac1790ab349a7"

conn = sqlite3.connect(db_path)
cur = conn.cursor()

tables = [t[0] for t in cur.execute("SELECT name FROM sqlite_master WHERE type='table'").fetchall()]
print(f"Updating: {db_path}")

for t in tables:
    cols = [col[1] for col in cur.execute(f"PRAGMA table_info({t})").fetchall()]
    if "install_id" in cols:
        before = cur.execute(f"SELECT install_id, COUNT(*) FROM {t} GROUP BY install_id").fetchall()
        print(f"Table '{t}' before: {before}")
        
        cur.execute(f"UPDATE {t} SET install_id = ?", (target_id,))
        count = cur.rowcount
        print(f"Table '{t}': updated {count} rows to '{target_id}'")

conn.commit()

# Verify
for t in tables:
    cols = [col[1] for col in cur.execute(f"PRAGMA table_info({t})").fetchall()]
    if "install_id" in cols:
        after = cur.execute(f"SELECT install_id, COUNT(*) FROM {t} GROUP BY install_id").fetchall()
        print(f"Table '{t}' after verification: {after}")

conn.close()
print("Done!")
