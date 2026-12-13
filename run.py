"""
run.py - runs the SQL files in sql/ in order and writes results to outputs/.

All analysis is SQL (DuckDB). Python only: (1) runs the SQL, (2) saves CSVs, (3) draws charts.

How the SQL files talk to Python (kept deliberately simple):
  * A query whose preceding comment contains   -- @export: some_name
    is saved to outputs/tables/some_name.csv and a preview is printed.
  * {{RAW_DIR}} in a SQL file is replaced by the folder that holds the raw CSVs.

Usage:
  python run.py            # run all steps 01..07, then charts + dashboard
  python run.py 3 4        # run only steps 3 and 4 (needs step 1 done once)
"""
import os, re, sys, time, glob
import duckdb

ROOT = os.path.dirname(os.path.abspath(__file__))
os.chdir(ROOT)

# ---- where the raw CSVs live (override with env var RAW_DIR) -------------------------
RAW_DIR = os.environ.get("RAW_DIR", os.path.abspath(os.path.join(ROOT, "..", "archive")))

# ---- machine-specific DuckDB settings -------------------------------------------------
# Checked on this machine: 8 GB RAM, ~83 GB free disk.
# -> use 5 GB for DuckDB (leaves ~3 GB for macOS + Python) and let big sorts/dedups spill to disk.
MEMORY_LIMIT = os.environ.get("DUCK_MEM", "5GB")
THREADS = int(os.environ.get("DUCK_THREADS", "4"))
TEMP_DIR = os.path.join(ROOT, "data", ".duckdb_tmp")

os.makedirs("data", exist_ok=True)
os.makedirs(TEMP_DIR, exist_ok=True)
os.makedirs("outputs/tables", exist_ok=True)
os.makedirs("outputs/charts", exist_ok=True)
os.makedirs("dashboard", exist_ok=True)

# A DuckDB *file* keeps the helper tables (e.g. user_first_seen) between steps,
# so you can re-run one step without redoing the previous ones.
con = duckdb.connect(os.path.join("data", "work.duckdb"))
con.execute(f"SET memory_limit='{MEMORY_LIMIT}'")
con.execute(f"SET threads={THREADS}")
con.execute(f"SET temp_directory='{TEMP_DIR}'")
con.execute("SET preserve_insertion_order=false")   # lets big queries use less memory
con.execute("SET max_temp_directory_size='60GB'")


def split_statements(sql_text):
    """Split a .sql file into (comment_block, statement) pairs on ';' (no ';' inside strings in our files)."""
    out, comments, code = [], [], []
    for line in sql_text.split("\n"):
        if line.strip().startswith("--"):          # comment lines never end a statement
            comments.append(line)
            continue
        code.append(line)
        if line.rstrip().endswith(";"):            # a statement ends at a line ending with ';'
            out.append(("\n".join(comments), "\n".join(code).strip().rstrip(";")))
            comments, code = [], []
    return out


def run_sql_file(path):
    print(f"\n=== {os.path.basename(path)} " + "=" * 50)
    text = open(path).read().replace("{{RAW_DIR}}", RAW_DIR)
    for comments, stmt in split_statements(text):
        t0 = time.time()
        m = re.search(r"@export:\s*(\S+)", comments)
        if m:
            name = m.group(1)
            df = con.execute(stmt).fetchdf()           # results are small (aggregated)
            df.to_csv(f"outputs/tables/{name}.csv", index=False)
            print(f"\n-> outputs/tables/{name}.csv  ({len(df)} rows, {time.time()-t0:.1f}s)")
            print(df.head(15).to_string(index=False))
        else:
            r = con.execute(stmt)
            first = stmt.split("\n")[0][:70]
            print(f"ok  ({time.time()-t0:.1f}s)  {first}")
            # statements that return rows (e.g. SELECT count(*)) are printed too
            try:
                rows = r.fetchall()
                if rows and len(rows) <= 20 and r.description:
                    print("   ", [d[0] for d in r.description], rows)
            except Exception:
                pass


if __name__ == "__main__":
    wanted = set(sys.argv[1:])
    files = sorted(glob.glob("sql/0*.sql"))
    for f in files:
        step = os.path.basename(f)[:2].lstrip("0")
        if wanted and step not in wanted:
            continue
        run_sql_file(f)
        # charts for a step are drawn by charts.py (matplotlib), after the SQL has produced the tables
        if os.path.exists("charts.py"):
            import importlib
            charts = importlib.import_module("charts")
            if hasattr(charts, f"step{step}"):
                getattr(charts, f"step{step}")()
    # step 8: dashboard (reshapes the tables above; no new analysis). Run with `python run.py 8` or as part of a full run.
    if not wanted or "8" in wanted:
        import build_dashboard
        build_dashboard.main()
    print("\nDone.")
