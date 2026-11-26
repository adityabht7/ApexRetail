-- ============================================================================
-- ApexRetail Insights: SAP S/4HANA & BW/4HANA-Aligned Star Schema DDL
-- Target Engine: SQLite 3.x (compatible with ANSI SQL / DuckDB / PostgreSQL)
-- ============================================================================

PRAGMA foreign_keys = ON;

DROP TABLE IF EXISTS fact_purchase_orders;
DROP TABLE IF EXISTS fact_inventory_weekly;
DROP TABLE IF EXISTS fact_sales;
DROP TABLE IF EXISTS dim_vendor;
DROP TABLE IF EXISTS dim_store;
DROP TABLE IF EXISTS dim_product;
DROP TABLE IF EXISTS dim_date;

-- 1. Time Dimension (SAP BW 0CALDAY / Fiscal Period Mapping)
CREATE TABLE dim_date (
    date_key        INTEGER PRIMARY KEY,
    full_date       TEXT NOT NULL UNIQUE,
    year_num        INTEGER NOT NULL,
    month_num       INTEGER NOT NULL,
    month_label     TEXT NOT NULL,
    fiscal_quarter  TEXT NOT NULL CHECK (fiscal_quarter IN ('Q1-SS', 'Q2-MON', 'Q3-FEST', 'Q4-EOSS')),
    week_num        INTEGER NOT NULL CHECK (week_num BETWEEN 1 AND 53),
    week_start_date TEXT NOT NULL,
    season_name     TEXT NOT NULL,
    is_promo_peak   INTEGER NOT NULL CHECK (is_promo_peak IN (0, 1))
);

-- 2. Article / Product Dimension (SAP MARA / MAKT Material Master)
CREATE TABLE dim_product (
    sku_id                  TEXT PRIMARY KEY,
    sap_material_no         TEXT NOT NULL UNIQUE,
    sku_name                TEXT NOT NULL,
    category                TEXT NOT NULL,
    sub_category            TEXT NOT NULL,
    seasonality_profile     TEXT NOT NULL CHECK (
        seasonality_profile IN ('Core-Evergreen', 'Seasonal-Festive', 'Seasonal-Summer', 'Trend-Fast')
    ),
    price_elasticity_band   TEXT NOT NULL CHECK (
        price_elasticity_band IN ('Inelastic', 'Moderate', 'Elastic')
    ),
    unit_cost               REAL NOT NULL CHECK (unit_cost > 0),
    mrp_price               REAL NOT NULL CHECK (mrp_price > unit_cost),
    target_margin_pct       REAL NOT NULL,
    primary_vendor_id       TEXT NOT NULL
);

-- 3. Store / Site Dimension (SAP T001W Plant & Distribution Channel Master)
CREATE TABLE dim_store (
    store_id        TEXT PRIMARY KEY,
    sap_plant_code  TEXT NOT NULL UNIQUE,
    store_name      TEXT NOT NULL,
    city            TEXT NOT NULL,
    region          TEXT NOT NULL,
    channel_type    TEXT NOT NULL CHECK (
        channel_type IN ('Flagship', 'Mall Retail', 'Outlet', 'E-Commerce')
    ),
    city_tier       TEXT NOT NULL CHECK (city_tier IN ('Tier-1', 'Tier-2', 'Digital')),
    store_sqft      INTEGER NOT NULL CHECK (store_sqft > 0)
);

-- 4. Vendor Dimension (SAP LFA1 Supplier Master)
CREATE TABLE dim_vendor (
    vendor_id               TEXT PRIMARY KEY,
    sap_lifnr               TEXT NOT NULL UNIQUE,
    vendor_name             TEXT NOT NULL,
    vendor_city             TEXT NOT NULL,
    specialty_category      TEXT NOT NULL,
    contracted_lead_days    INTEGER NOT NULL CHECK (contracted_lead_days > 0),
    reliability_tier        TEXT NOT NULL CHECK (
        reliability_tier IN ('Strategic-A', 'Standard-B', 'At-Risk-C')
    )
);

-- 5. Sales & Margin Fact (SAP VBRK / VBRP & POSDM Billing Line Items)
CREATE TABLE fact_sales (
    sales_id        INTEGER PRIMARY KEY AUTOINCREMENT,
    date_key        INTEGER NOT NULL REFERENCES dim_date(date_key),
    sku_id          TEXT NOT NULL REFERENCES dim_product(sku_id),
    store_id        TEXT NOT NULL REFERENCES dim_store(store_id),
    units_sold      INTEGER NOT NULL CHECK (units_sold >= 0),
    returned_units  INTEGER NOT NULL CHECK (returned_units >= 0 AND returned_units <= units_sold),
    net_units       INTEGER NOT NULL,
    gross_mrp_value REAL NOT NULL,
    discount_amount REAL NOT NULL,
    discount_pct    REAL NOT NULL,
    markdown_tier   TEXT NOT NULL CHECK (
        markdown_tier IN ('Full Price (0%)', 'Light Promo (1-15%)', 'Moderate (16-30%)', 'Deep EOSS (31-55%)')
    ),
    net_revenue     REAL NOT NULL,
    cogs            REAL NOT NULL,
    return_cost     REAL NOT NULL,
    gross_margin    REAL NOT NULL
);

-- 6. Weekly Inventory & Stockout Snapshot Fact (SAP MARD / MCHB)
CREATE TABLE fact_inventory_weekly (
    inv_id                  INTEGER PRIMARY KEY AUTOINCREMENT,
    week_num                INTEGER NOT NULL,
    week_end_date           TEXT NOT NULL,
    fiscal_quarter          TEXT NOT NULL,
    sku_id                  TEXT NOT NULL REFERENCES dim_product(sku_id),
    store_id                TEXT NOT NULL REFERENCES dim_store(store_id),
    opening_stock           INTEGER NOT NULL,
    receipts_units          INTEGER NOT NULL,
    sold_units              INTEGER NOT NULL,
    closing_stock           INTEGER NOT NULL,
    safety_stock_target     INTEGER NOT NULL,
    stockout_days           INTEGER NOT NULL CHECK (stockout_days BETWEEN 0 AND 7),
    lost_sales_units        INTEGER NOT NULL,
    lost_sales_revenue      REAL NOT NULL,
    lost_sales_margin       REAL NOT NULL,
    inventory_value_cost    REAL NOT NULL,
    holding_cost            REAL NOT NULL
);

-- 7. Purchase Order & Goods Receipt Fact (SAP EKKO / EKPO / MSEG)
CREATE TABLE fact_purchase_orders (
    po_id               TEXT PRIMARY KEY,
    order_date          TEXT NOT NULL,
    expected_date       TEXT NOT NULL,
    actual_date         TEXT NOT NULL,
    fiscal_quarter      TEXT NOT NULL,
    vendor_id           TEXT NOT NULL REFERENCES dim_vendor(vendor_id),
    sku_id              TEXT NOT NULL REFERENCES dim_product(sku_id),
    store_id            TEXT NOT NULL REFERENCES dim_store(store_id),
    ordered_qty         INTEGER NOT NULL CHECK (ordered_qty > 0),
    received_qty        INTEGER NOT NULL CHECK (received_qty >= 0),
    unit_po_cost        REAL NOT NULL,
    po_value            REAL NOT NULL,
    actual_lead_days    INTEGER NOT NULL,
    delay_days          INTEGER NOT NULL,
    is_on_time          INTEGER NOT NULL CHECK (is_on_time IN (0, 1)),
    is_in_full          INTEGER NOT NULL CHECK (is_in_full IN (0, 1)),
    is_otif             INTEGER NOT NULL CHECK (is_otif IN (0, 1))
);

-- Analytical Indexes for Star Join Acceleration
CREATE INDEX idx_sales_date      ON fact_sales(date_key);
CREATE INDEX idx_sales_sku       ON fact_sales(sku_id);
CREATE INDEX idx_sales_store     ON fact_sales(store_id);
CREATE INDEX idx_sales_sku_store ON fact_sales(sku_id, store_id);

CREATE INDEX idx_inv_week        ON fact_inventory_weekly(week_num);
CREATE INDEX idx_inv_sku_store   ON fact_inventory_weekly(sku_id, store_id);

CREATE INDEX idx_po_vendor       ON fact_purchase_orders(vendor_id);
CREATE INDEX idx_po_sku          ON fact_purchase_orders(sku_id);
