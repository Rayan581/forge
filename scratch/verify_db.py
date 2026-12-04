import sqlite3

db_path = "ml_spike/telemetry_data/collected_data/forge_telemetry_3.db"
target_id = "5f9cfa010d8795d7dc3ac1790ab349a7"

conn = sqlite3.connect(db_path)
cur = conn.cursor()

tables = [t[0] for t in cur.execute("SELECT name FROM sqlite_master WHERE type='table'").fetchall()]
print(f"Checking database: {db_path}")
print(f"Target install_id: {target_id}")

found = False
for t in tables:
    cols = [col[1] for col in cur.execute(f"PRAGMA table_info({t})").fetchall()]
    if "install_id" in cols:
        counts = cur.execute(f"SELECT install_id, COUNT(*) FROM {t} GROUP BY install_id").fetchall()
        print(f"Table '{t}' contents: {counts}")
        matching = cur.execute(f"SELECT COUNT(*) FROM {t} WHERE install_id = ?", (target_id,)).fetchone()[0]
        if matching > 0:
            print(f"  -> MATCH: {matching} row(s) have '{target_id}'")
            found = True
        else:
            print(f"  -> NOT FOUND in '{t}'")

conn.close()
if not found:
    print("RESULT: Target install_id was NOT found.")
else:
    print("RESULT: Target install_id WAS verified.")
