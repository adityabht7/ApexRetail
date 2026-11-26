#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"

echo "=== ApexRetail Insights: Running SAP-Aligned Data Warehouse & Analytics Pipeline ==="
ruby "$ROOT_DIR/scripts/build_warehouse.rb"

echo ""
echo "=== Running SQL Integrity & Row Count Verification ==="
sqlite3 "$ROOT_DIR/data/retail_dw.db" "
SELECT 'dim_date' AS tbl, COUNT(*) AS rows FROM dim_date
UNION ALL SELECT 'dim_product', COUNT(*) FROM dim_product
UNION ALL SELECT 'dim_store', COUNT(*) FROM dim_store
UNION ALL SELECT 'dim_vendor', COUNT(*) FROM dim_vendor
UNION ALL SELECT 'fact_sales', COUNT(*) FROM fact_sales
UNION ALL SELECT 'fact_inventory_weekly', COUNT(*) FROM fact_inventory_weekly
UNION ALL SELECT 'fact_purchase_orders', COUNT(*) FROM fact_purchase_orders;
"
echo "=== Pipeline completed successfully ==="
