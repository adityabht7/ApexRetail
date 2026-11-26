"""ApexRetail Insights - SAP S/4HANA Retail ETL Pipeline (Python 3).

Reads raw ERP-aligned CSV extracts from ``data/raw/``, loads the SQLite
BW/4HANA-style star schema using ``sql/01_star_schema_ddl.sql``, builds all
analytical views (``sql/02..06``), validates inventory & sales accounting
invariants, and exports ``data/processed/python_analytics_summary.json``.

Uses only the Python 3 standard library so it runs in any clean environment.
"""

from __future__ import annotations

import csv
import json
import sqlite3
from pathlib import Path
from typing import Any

ROOT_DIR = Path(__file__).resolve().parent.parent
RAW_DIR = ROOT_DIR / "data" / "raw"
SQL_DIR = ROOT_DIR / "sql"
PROCESSED_DIR = ROOT_DIR / "data" / "processed"
DB_PATH = ROOT_DIR / "data" / "retail_dw_python.db"

TABLE_LOAD_SPECS: list[tuple[str, str, list[str]]] = [
    (
        "dim_date",
        "dim_date.csv",
        [
            "date_key", "full_date", "year_num", "month_num", "month_label",
            "fiscal_quarter", "week_num", "week_start_date", "season_name",
            "is_promo_peak",
        ],
    ),
    (
        "dim_product",
        "mara_products.csv",
        [
            "sku_id", "sap_material_no", "sku_name", "category", "sub_category",
            "seasonality_profile", "price_elasticity_band", "unit_cost",
            "mrp_price", "target_margin_pct", "primary_vendor_id",
        ],
    ),
    (
        "dim_store",
        "t001w_stores.csv",
        [
            "store_id", "sap_plant_code", "store_name", "city", "region",
            "channel_type", "city_tier", "store_sqft",
        ],
    ),
    (
        "dim_vendor",
        "lfa1_vendors.csv",
        [
            "vendor_id", "sap_lifnr", "vendor_name", "vendor_city",
            "specialty_category", "contracted_lead_days", "reliability_tier",
        ],
    ),
    (
        "fact_sales",
        "vbrk_pos_sales.csv",
        [
            "date_key", "sku_id", "store_id", "units_sold", "returned_units",
            "net_units", "gross_mrp_value", "discount_amount", "discount_pct",
            "markdown_tier", "net_revenue", "cogs", "return_cost", "gross_margin",
        ],
    ),
    (
        "fact_inventory_weekly",
        "mard_inventory_weekly.csv",
        [
            "week_num", "week_end_date", "fiscal_quarter", "sku_id", "store_id",
            "opening_stock", "receipts_units", "sold_units", "closing_stock",
            "safety_stock_target", "stockout_days", "lost_sales_units",
            "lost_sales_revenue", "lost_sales_margin", "inventory_value_cost",
            "holding_cost",
        ],
    ),
    (
        "fact_purchase_orders",
        "ekpo_purchase_orders.csv",
        [
            "po_id", "order_date", "expected_date", "actual_date",
            "fiscal_quarter", "vendor_id", "sku_id", "store_id", "ordered_qty",
            "received_qty", "unit_po_cost", "po_value", "actual_lead_days",
            "delay_days", "is_on_time", "is_in_full", "is_otif",
        ],
    ),
]


def load_csv_into_table(
    conn: sqlite3.Connection,
    table_name: str,
    csv_path: Path,
    columns: list[str],
) -> int:
    """Bulk-load a CSV file into a SQLite table using parameterized inserts."""
    placeholders = ", ".join(["?"] * len(columns))
    col_list = ", ".join(columns)
    sql = f"INSERT INTO {table_name} ({col_list}) VALUES ({placeholders})"

    with csv_path.open("r", encoding="utf-8", newline="") as handle:
        reader = csv.DictReader(handle)
        rows = [tuple(row[col] for col in columns) for row in reader]

    conn.executemany(sql, rows)
    return len(rows)


def execute_sql_script(conn: sqlite3.Connection, sql_path: Path) -> None:
    """Execute a multi-statement SQL script against SQLite."""
    conn.executescript(sql_path.read_text(encoding="utf-8"))


def fetch_all_dicts(conn: sqlite3.Connection, query: str) -> list[dict[str, Any]]:
    """Run a SELECT query and return rows as dictionaries."""
    conn.row_factory = sqlite3.Row
    cur = conn.execute(query)
    return [dict(row) for row in cur.fetchall()]


def validate_warehouse_invariants(conn: sqlite3.Connection) -> None:
    """Verify foreign keys and inventory-sales accounting identities."""
    fk_violations = conn.execute("PRAGMA foreign_key_check;").fetchall()
    if fk_violations:
        raise ValueError(f"Foreign key violations detected: {fk_violations[:5]}")

    inv_check = conn.execute(
        """
        SELECT
            SUM(CASE WHEN opening_stock + receipts_units - sold_units <> closing_stock THEN 1 ELSE 0 END),
            SUM(sold_units),
            (SELECT SUM(units_sold) FROM fact_sales)
        FROM fact_inventory_weekly
        """
    ).fetchone()
    bad_rows, inv_sold, sales_sold = inv_check
    if bad_rows != 0 or inv_sold != sales_sold:
        raise ValueError(
            f"Inventory invariant failure: bad_rows={bad_rows}, inv_sold={inv_sold}, sales_sold={sales_sold}"
        )


def run_pipeline() -> dict[str, Any]:
    """Run full ETL load, SQL analytical views, validation, and JSON export."""
    PROCESSED_DIR.mkdir(parents=True, exist_ok=True)
    if DB_PATH.exists():
        DB_PATH.unlink()

    with sqlite3.connect(DB_PATH) as conn:
        execute_sql_script(conn, SQL_DIR / "01_star_schema_ddl.sql")

        for table_name, filename, cols in TABLE_LOAD_SPECS:
            count = load_csv_into_table(conn, table_name, RAW_DIR / filename, cols)
            print(f"Loaded {count:,} rows into {table_name}")

        for sql_name in (
            "02_executive_kpis.sql",
            "03_abc_xyz_segmentation.sql",
            "04_markdown_margin_erosion.sql",
            "05_vendor_otif_safety_stock.sql",
            "06_store_transfer_rebalancing.sql",
        ):
            execute_sql_script(conn, SQL_DIR / sql_name)

        validate_warehouse_invariants(conn)
        conn.commit()

        summary = {
            "executive_summary": fetch_all_dicts(conn, "SELECT * FROM vw_executive_summary")[0],
            "abc_xyz_matrix": fetch_all_dicts(conn, "SELECT * FROM vw_abc_xyz_matrix"),
            "vendor_scorecard": fetch_all_dicts(conn, "SELECT * FROM vw_vendor_otif_scorecard"),
            "sto_candidates": fetch_all_dicts(conn, "SELECT * FROM vw_sto_rebalancing_candidates LIMIT 20"),
        }

    out_path = PROCESSED_DIR / "python_analytics_summary.json"
    out_path.write_text(json.dumps(summary, indent=2), encoding="utf-8")
    print(f"Exported verified summary to {out_path}")
    return summary


if __name__ == "__main__":
    run_pipeline()
