# ApexRetail

Retail margin, inventory, and supplier OTIF analytics built on an SAP S/4HANA-style star schema in SQLite, paired with an offline HTML/JS dashboard and Python analytical modules.

**Repository:** [https://github.com/adityabht7/ApexRetail](https://github.com/adityabht7/ApexRetail)

---

## Why I Built This

Apparel and multi-channel retailers frequently lose profit on two opposite fronts at the same time: blanket end-of-season markdowns erode margin on staple items that would have sold at full price, while vendor delivery delays leave flagship and e-commerce hubs out of stock even as Tier-2 stores sit on excess inventory.

This project models one full fiscal year (FY 2025-26) across **90 SKUs**, **14 omnichannel stores**, and **8 suppliers** using data structures mapped directly to standard SAP S/4HANA tables:

- `dim_date` (`0CALDAY` / fiscal quarters `Q1-SS`, `Q2-MON`, `Q3-FEST`, `Q4-EOSS`)
- `dim_product` (`MARA` / `MAKT` article master with seasonality and price elasticity)
- `dim_store` (`T001W` site master across Flagship, Mall Retail, Outlet, and E-Commerce)
- `dim_vendor` (`LFA1` vendor master with contracted lead times)
- `fact_sales` (`VBRK` / `VBRP` billing, discounts, returns, reverse logistics, and net margin)
- `fact_inventory_weekly` (`MARD` / `MCHB` weekly stock ledger and lost sales)
- `fact_purchase_orders` (`EKKO` / `EKPO` POs, lead-time variance, and OTIF flags)

---

## Main Findings from the Dataset

Running the SQL views over **53,755 sales records**, **56,680 inventory snapshots**, and **5,795 purchase orders** surfaced:

| Metric | Value | Notes |
|---|---:|---|
| Net Revenue | **₹65.93 Cr** | ₹79.39 Cr MRP potential across 2,92,041 gross units |
| Realized Gross Margin | **53.30% (₹35.14 Cr)** | Drops to **41.21%** during January Q4-EOSS clearance |
| Markdown Erosion | **₹9.20 Cr (11.59%)** | **₹1.00 Cr+** comes from >15% discounts on inelastic core SKUs |
| Stockout Lost Sales | **₹1.71 Cr (₹88.94L margin)** | Flagships (**₹76.4L**) and E-Commerce (**₹76.4L**) absorb 89.3% of the loss |
| Portfolio OTIF | **72.29%** | Two vendors (`VND-04` at 40.9%, `VND-05` at 48.7%) cause **99.8%** of stockouts |
| Turnover / GMROI | **6.34x / 7.28** | 40 inter-store Stock Transport Order (STO) lanes hold a **₹44.38L** margin pool |
| Return Rate | **5.86%** | E-Commerce returns average **11.9%** vs. ~3.5% in physical stores |

Under the default simulator settings (80% cap on inelastic staple markdowns, 65% shift from >30% clearance to early Week-8 markdowns, 75% dynamic safety stock adoption, and 70% slow-tail liquidation), projected gross margin rises by **+₹1.89 Cr (+99 bps, 53.30% to 54.29%)** and frees **₹11.51 Lakhs** in working capital.

---

## Project Structure

```text
ApexRetail/
├── dashboard/
│   ├── index.html                  # 5-tab BI cockpit (works offline via file://)
│   ├── styles.css
│   ├── app.js                      # Cube cross-filtering, SVG charts, What-If simulator
│   └── data/analytics_payload.js   # Pre-computed multi-dimensional slice data
├── sql/
│   ├── 01_star_schema_ddl.sql      # Star schema tables, checks, and indexes
│   ├── 02_executive_kpis.sql       # Semi-additive GMROI, sell-through, monthly/channel views
│   ├── 03_abc_xyz_segmentation.sql # Pareto window functions + weekly CV 3x3 matrix
│   ├── 04_markdown_margin_erosion.sql
│   ├── 05_vendor_otif_safety_stock.sql
│   └── 06_store_transfer_rebalancing.sql
├── python/
│   ├── etl_pipeline.py             # Python 3 stdlib CSV-to-SQLite ETL and validator
│   └── demand_markdown_model.py    # Dynamic safety stock and simulation helpers
├── scripts/
│   ├── build_warehouse.rb          # Deterministic retail simulator and SQLite loader
│   └── run_analytics.sh            # Runs the full build and prints table counts
├── tests/
│   └── verify_warehouse.rb         # 14 SQL, accounting, JSON parity, and JS smoke checks
├── docs/
│   ├── CASE_STUDY_CONSULTING_BRIEF.md
│   └── RESUME_AND_INTERVIEW_KIT.md
└── data/
    └── processed/analytics_summary.json
```

---

## Running Locally

### 1. Build the warehouse and run all SQL models
*(Works out of the box on macOS/Linux with `ruby` and `sqlite3`)*
```bash
./scripts/run_analytics.sh
```
This regenerates the raw SAP-style CSV extracts in `data/raw/`, builds `data/retail_dw.db`, executes `sql/01` through `sql/06`, verifies stock invariants, and refreshes `dashboard/data/analytics_payload.js`.

### 2. Open the dashboard
Open `dashboard/index.html` directly in any browser (no backend server or CDN required). It includes:
- **Executive Overview:** Slice filters (Channel, Category, Fiscal Quarter), KPI cards, monthly margin trend, and gross-to-net waterfall.
- **ABC-XYZ Matrix:** Interactive 3x3 Pareto-volatility matrix and a 90-SKU ledger comparing static vs. dynamic safety stock.
- **Markdown & Margin Simulator:** Policy sliders for margin recovery and inelastic leakage tables.
- **Vendor OTIF & Rebalancing:** Supplier scorecard and ranked inter-store STO transfer candidates.
- **SAP Data Model & SQL:** Lineage diagram and query browser.

### 3. Run verification tests
```bash
./tests/verify_warehouse.rb
```
Checks zero foreign-key violations, weekly stock conservation (`opening + receipts - sold == closing`) across all 56,680 rows, sales-to-inventory unit totals, 9/9 ABC-XYZ matrix coverage, JSON-to-SQL cube parity, and JS dashboard execution via JavaScriptCore (`jsc`).

### 4. Python scripts (optional, Python 3.9+ stdlib)
```bash
python3 python/etl_pipeline.py
python3 python/demand_markdown_model.py
```
