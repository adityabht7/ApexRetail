-- ============================================================================
-- 02_executive_kpis.sql
-- Executive KPI Views: Revenue, Realized Margin, Markdown Erosion, GMROI,
-- Sell-Through %, Stockout Loss, and Monthly Margin Waterfall Bridge
-- ============================================================================

DROP VIEW IF EXISTS vw_executive_summary;
DROP VIEW IF EXISTS vw_monthly_performance;
DROP VIEW IF EXISTS vw_category_channel_scorecard;

CREATE VIEW vw_executive_summary AS
WITH sales_agg AS (
    SELECT
        SUM(units_sold)                                         AS gross_units_sold,
        SUM(returned_units)                                     AS total_returned_units,
        SUM(net_units)                                          AS total_net_units,
        ROUND(SUM(gross_mrp_value), 2)                          AS gross_mrp_sales,
        ROUND(SUM(discount_amount), 2)                          AS total_markdown_erosion,
        ROUND(SUM(net_revenue), 2)                              AS total_net_revenue,
        ROUND(SUM(cogs), 2)                                     AS total_cogs,
        ROUND(SUM(return_cost), 2)                              AS total_return_cost,
        ROUND(SUM(gross_margin), 2)                             AS total_gross_margin
    FROM fact_sales
),
inv_agg AS (
    SELECT
        ROUND(AVG(weekly_inv_cost), 2)                          AS avg_inventory_cost,
        SUM(CASE WHEN week_num = 1 THEN weekly_open_units ELSE 0 END) AS week1_opening_units,
        SUM(weekly_receipts)                                    AS total_receipts_units,
        SUM(weekly_sold)                                        AS total_inv_sold_units,
        SUM(weekly_lost_units)                                  AS total_lost_sales_units,
        ROUND(SUM(weekly_lost_rev), 2)                          AS total_lost_sales_revenue,
        ROUND(SUM(weekly_lost_margin), 2)                       AS total_lost_sales_margin,
        ROUND(SUM(weekly_holding_cost), 2)                      AS total_holding_cost
    FROM (
        SELECT
            week_num,
            SUM(opening_stock)                                  AS weekly_open_units,
            SUM(inventory_value_cost)                           AS weekly_inv_cost,
            SUM(receipts_units)                                 AS weekly_receipts,
            SUM(sold_units)                                     AS weekly_sold,
            SUM(lost_sales_units)                               AS weekly_lost_units,
            SUM(lost_sales_revenue)                             AS weekly_lost_rev,
            SUM(lost_sales_margin)                              AS weekly_lost_margin,
            SUM(holding_cost)                                   AS weekly_holding_cost
        FROM fact_inventory_weekly
        GROUP BY week_num
    )
),
po_agg AS (
    SELECT
        COUNT(*)                                                AS total_pos,
        ROUND(100.0 * SUM(is_otif) / NULLIF(COUNT(*), 0), 2)    AS otif_pct,
        ROUND(AVG(delay_days), 2)                               AS avg_po_delay_days
    FROM fact_purchase_orders
)
SELECT
    s.gross_units_sold,
    s.total_returned_units,
    s.total_net_units,
    ROUND(100.0 * s.total_returned_units / NULLIF(s.gross_units_sold, 0), 2)    AS return_rate_pct,
    s.gross_mrp_sales,
    s.total_markdown_erosion,
    ROUND(100.0 * s.total_markdown_erosion / NULLIF(s.gross_mrp_sales, 0), 2)   AS markdown_rate_pct,
    s.total_net_revenue,
    s.total_cogs,
    s.total_return_cost,
    s.total_gross_margin,
    ROUND(100.0 * s.total_gross_margin / NULLIF(s.total_net_revenue, 0), 2)     AS gross_margin_pct,
    i.avg_inventory_cost,
    ROUND(s.total_gross_margin / NULLIF(i.avg_inventory_cost, 0), 2)            AS portfolio_gmroi,
    ROUND(s.total_cogs / NULLIF(i.avg_inventory_cost, 0), 2)                    AS inventory_turnover_x,
    ROUND(100.0 * s.gross_units_sold / NULLIF(i.week1_opening_units + i.total_receipts_units, 0), 2) AS sell_through_pct,
    i.total_lost_sales_units,
    i.total_lost_sales_revenue,
    i.total_lost_sales_margin,
    i.total_holding_cost,
    p.total_pos,
    p.otif_pct,
    p.avg_po_delay_days
FROM sales_agg s
CROSS JOIN inv_agg i
CROSS JOIN po_agg p;

-- Monthly Financial & Margin Waterfall View
CREATE VIEW vw_monthly_performance AS
SELECT
    d.year_num,
    d.month_num,
    d.month_label,
    d.fiscal_quarter,
    d.season_name,
    SUM(f.units_sold)                                           AS gross_units,
    SUM(f.returned_units)                                       AS returned_units,
    ROUND(SUM(f.gross_mrp_value), 2)                            AS gross_mrp_value,
    ROUND(SUM(f.discount_amount), 2)                            AS markdown_erosion,
    ROUND(SUM(f.net_revenue), 2)                                AS net_revenue,
    ROUND(SUM(f.cogs), 2)                                       AS cogs,
    ROUND(SUM(f.return_cost), 2)                                AS return_cost,
    ROUND(SUM(f.gross_margin), 2)                               AS gross_margin,
    ROUND(100.0 * SUM(f.gross_margin) / NULLIF(SUM(f.net_revenue), 0), 2)       AS gross_margin_pct,
    ROUND(100.0 * SUM(f.discount_amount) / NULLIF(SUM(f.gross_mrp_value), 0), 2) AS markdown_rate_pct
FROM fact_sales f
JOIN dim_date d ON f.date_key = d.date_key
GROUP BY d.year_num, d.month_num, d.month_label, d.fiscal_quarter, d.season_name
ORDER BY d.year_num, d.month_num;

-- Category x Channel Performance Scorecard
CREATE VIEW vw_category_channel_scorecard AS
WITH sales_cc AS (
    SELECT
        p.category,
        st.channel_type,
        SUM(f.units_sold)                                       AS units_sold,
        SUM(f.returned_units)                                   AS returned_units,
        ROUND(SUM(f.gross_mrp_value), 2)                        AS gross_mrp_value,
        ROUND(SUM(f.discount_amount), 2)                        AS markdown_erosion,
        ROUND(SUM(f.net_revenue), 2)                            AS net_revenue,
        ROUND(SUM(f.cogs), 2)                                   AS cogs,
        ROUND(SUM(f.gross_margin), 2)                           AS gross_margin
    FROM fact_sales f
    JOIN dim_product p ON f.sku_id = p.sku_id
    JOIN dim_store st  ON f.store_id = st.store_id
    GROUP BY p.category, st.channel_type
),
inv_cc AS (
    SELECT
        category,
        channel_type,
        ROUND(AVG(w_inv), 2)                                    AS avg_inventory_cost,
        ROUND(SUM(w_lost_rev), 2)                               AS lost_sales_revenue
    FROM (
        SELECT
            i.week_num,
            p.category,
            st.channel_type,
            SUM(i.inventory_value_cost)                         AS w_inv,
            SUM(i.lost_sales_revenue)                           AS w_lost_rev
        FROM fact_inventory_weekly i
        JOIN dim_product p ON i.sku_id = p.sku_id
        JOIN dim_store st  ON i.store_id = st.store_id
        GROUP BY i.week_num, p.category, st.channel_type
    ) t
    GROUP BY category, channel_type
)
SELECT
    s.category,
    s.channel_type,
    s.units_sold,
    s.returned_units,
    ROUND(100.0 * s.returned_units / NULLIF(s.units_sold, 0), 2)                AS return_rate_pct,
    s.net_revenue,
    s.markdown_erosion,
    ROUND(100.0 * s.markdown_erosion / NULLIF(s.gross_mrp_value, 0), 2)         AS markdown_rate_pct,
    s.gross_margin,
    ROUND(100.0 * s.gross_margin / NULLIF(s.net_revenue, 0), 2)                 AS gross_margin_pct,
    ROUND(s.gross_margin / NULLIF(ic.avg_inventory_cost, 0), 2)                 AS gmroi,
    ROUND(ic.lost_sales_revenue, 2)                                             AS lost_sales_revenue
FROM sales_cc s
JOIN inv_cc ic ON s.category = ic.category AND s.channel_type = ic.channel_type
ORDER BY s.net_revenue DESC;
