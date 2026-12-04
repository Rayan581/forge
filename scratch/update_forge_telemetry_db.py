import secrets
import sqlite3
from pathlib import Path

db_path = Path("ml_spike/telemetry_data/collected_data/forge_telemetry.db")
new_install_id = secrets.token_hex(16)
print(f"Generated new install_id: {new_install_id}")

conn = sqlite3.connect(db_path)
cur = conn.cursor()

tables = cur.execute("SELECT name FROM sqlite_master WHERE type='table'").fetchall()
print("Tables found:", [t[0] for t in tables])

total_updated = 0
for (table_name,) in tables:
    cols = [col[1] for col in cur.execute(f"PRAGMA table_info({table_name})").fetchall()]
    if "install_id" in cols:
        before = cur.execute(f"SELECT DISTINCT install_id, COUNT(*) FROM {table_name} GROUP BY install_id").fetchall()
        print(f"Table '{table_name}' old install_id counts: {before}")
        
        cur.execute(f"UPDATE {table_name} SET install_id = ?", (new_install_id,))
        count = cur.rowcount
        total_updated += count
        print(f"Table '{table_name}': updated {count} rows to '{new_install_id}'")

conn.commit()

# Verify
for (table_name,) in tables:
    cols = [col[1] for col in cur.execute(f"PRAGMA table_info({table_name})").fetchall()]
    if "install_id" in cols:
        after = cur.execute(f"SELECT DISTINCT install_id, COUNT(*) FROM {table_name} GROUP BY install_id").fetchall()
        print(f"Verified '{table_name}': {after}")

conn.close()
print(f"Successfully updated forge_telemetry.db with install_id: {new_install_id}")
