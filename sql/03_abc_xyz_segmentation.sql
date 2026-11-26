-- ============================================================================
-- 03_abc_xyz_segmentation.sql
-- Dual-Axis ABC (Revenue Contribution) x XYZ (Weekly Demand Volatility CV)
-- Inventory & Merchandising Action Matrix
-- ============================================================================

DROP VIEW IF EXISTS vw_sku_abc_xyz;
DROP VIEW IF EXISTS vw_abc_xyz_matrix;

CREATE VIEW vw_sku_abc_xyz AS
WITH sku_sales AS (
    SELECT
        p.sku_id,
        p.sku_name,
        p.category,
        p.sub_category,
        p.seasonality_profile,
        p.price_elasticity_band,
        p.unit_cost,
        p.mrp_price,
        p.target_margin_pct,
        p.primary_vendor_id,
        SUM(f.units_sold)                                           AS total_units_sold,
        SUM(f.returned_units)                                       AS total_returned_units,
        ROUND(SUM(f.gross_mrp_value), 2)                            AS gross_mrp_value,
        ROUND(SUM(f.discount_amount), 2)                            AS markdown_erosion,
        ROUND(SUM(f.net_revenue), 2)                                AS net_revenue,
        ROUND(SUM(f.cogs), 2)                                       AS cogs,
        ROUND(SUM(f.gross_margin), 2)                               AS gross_margin
    FROM fact_sales f
    JOIN dim_product p ON f.sku_id = p.sku_id
    GROUP BY p.sku_id
),
sku_weekly_demand AS (
    SELECT
        sku_id,
        week_num,
        SUM(sold_units + lost_sales_units)                          AS true_weekly_demand,
        SUM(inventory_value_cost)                                   AS weekly_inv_cost,
        SUM(closing_stock)                                          AS weekly_closing_units,
        SUM(lost_sales_units)                                       AS weekly_lost_units,
        SUM(lost_sales_revenue)                                     AS weekly_lost_rev,
        SUM(lost_sales_margin)                                      AS weekly_lost_margin,
        SUM(stockout_days)                                          AS weekly_stockout_days,
        SUM(holding_cost)                                           AS weekly_holding_cost
    FROM fact_inventory_weekly
    GROUP BY sku_id, week_num
),
sku_volatility AS (
    SELECT
        sku_id,
        COUNT(*)                                                    AS active_weeks,
        ROUND(AVG(true_weekly_demand), 2)                           AS avg_weekly_demand,
        ROUND(SQRT(MAX(0.0,
            AVG(true_weekly_demand * true_weekly_demand)
            - AVG(true_weekly_demand) * AVG(true_weekly_demand)
        )), 2)                                                      AS stdev_weekly_demand,
        ROUND(AVG(weekly_inv_cost), 2)                              AS avg_inventory_cost,
        ROUND(AVG(weekly_closing_units), 1)                         AS avg_closing_units,
        SUM(weekly_lost_units)                                      AS total_lost_units,
        ROUND(SUM(weekly_lost_rev), 2)                              AS total_lost_revenue,
        ROUND(SUM(weekly_lost_margin), 2)                           AS total_lost_margin,
        SUM(weekly_stockout_days)                                   AS total_stockout_days,
        ROUND(SUM(weekly_holding_cost), 2)                          AS total_holding_cost
    FROM sku_weekly_demand
    GROUP BY sku_id
),
abc_ranked AS (
    SELECT
        s.*,
        v.avg_weekly_demand,
        v.stdev_weekly_demand,
        ROUND(v.stdev_weekly_demand / NULLIF(v.avg_weekly_demand, 0), 3) AS demand_cv,
        v.avg_inventory_cost,
        v.avg_closing_units,
        v.total_lost_units,
        v.total_lost_revenue,
        v.total_lost_margin,
        v.total_stockout_days,
        v.total_holding_cost,
        SUM(s.net_revenue) OVER (ORDER BY s.net_revenue DESC)
            * 1.0 / NULLIF(SUM(s.net_revenue) OVER (), 0)           AS cum_rev_share
    FROM sku_sales s
    JOIN sku_volatility v ON s.sku_id = v.sku_id
)
SELECT
    sku_id,
    sku_name,
    category,
    sub_category,
    seasonality_profile,
    price_elasticity_band,
    primary_vendor_id,
    unit_cost,
    mrp_price,
    target_margin_pct,
    total_units_sold,
    total_returned_units,
    ROUND(100.0 * total_returned_units / NULLIF(total_units_sold, 0), 2)         AS return_rate_pct,
    net_revenue,
    markdown_erosion,
    ROUND(100.0 * markdown_erosion / NULLIF(gross_mrp_value, 0), 2)              AS markdown_rate_pct,
    gross_margin,
    ROUND(100.0 * gross_margin / NULLIF(net_revenue, 0), 2)                      AS gross_margin_pct,
    avg_inventory_cost,
    ROUND(gross_margin / NULLIF(avg_inventory_cost, 0), 2)                       AS gmroi,
    ROUND(avg_closing_units / NULLIF(avg_weekly_demand, 0), 1)                   AS weeks_of_cover,
    avg_weekly_demand,
    stdev_weekly_demand,
    demand_cv,
    total_lost_units,
    total_lost_revenue,
    total_lost_margin,
    total_stockout_days,
    total_holding_cost,
    ROUND(100.0 * cum_rev_share, 2)                                              AS cum_rev_share_pct,
    CASE
        WHEN cum_rev_share <= 0.80 THEN 'A'
        WHEN cum_rev_share <= 0.95 THEN 'B'
        ELSE 'C'
    END                                                                          AS abc_class,
    CASE
        WHEN demand_cv <= 0.25 THEN 'X'
        WHEN demand_cv <= 0.52 THEN 'Y'
        ELSE 'Z'
    END                                                                          AS xyz_class,
    (CASE
        WHEN cum_rev_share <= 0.80 THEN 'A'
        WHEN cum_rev_share <= 0.95 THEN 'B'
        ELSE 'C'
    END) || (CASE
        WHEN demand_cv <= 0.25 THEN 'X'
        WHEN demand_cv <= 0.52 THEN 'Y'
        ELSE 'Z'
    END)                                                                         AS abc_xyz_segment
FROM abc_ranked;

-- Aggregated 3x3 ABC-XYZ Strategic Matrix View
CREATE VIEW vw_abc_xyz_matrix AS
SELECT
    abc_class,
    xyz_class,
    abc_xyz_segment,
    COUNT(*)                                                        AS sku_count,
    ROUND(SUM(net_revenue), 2)                                      AS segment_revenue,
    ROUND(100.0 * SUM(net_revenue) / NULLIF((SELECT SUM(net_revenue) FROM vw_sku_abc_xyz), 0), 2) AS revenue_share_pct,
    ROUND(SUM(gross_margin), 2)                                     AS segment_margin,
    ROUND(100.0 * SUM(gross_margin) / NULLIF(SUM(net_revenue), 0), 2) AS avg_margin_pct,
    ROUND(SUM(markdown_erosion), 2)                                 AS markdown_erosion,
    ROUND(SUM(total_lost_revenue), 2)                               AS lost_sales_revenue,
    ROUND(SUM(avg_inventory_cost), 2)                               AS tied_working_capital,
    ROUND(SUM(gross_margin) / NULLIF(SUM(avg_inventory_cost), 0), 2) AS segment_gmroi,
    CASE abc_xyz_segment
        WHEN 'AX' THEN 'Protect full-price margin; automated MRP replenishment & 98% CSL'
        WHEN 'AY' THEN 'Dynamic safety stock buffers; monitor vendor OTIF weekly'
        WHEN 'AZ' THEN 'Postponement / hub-and-spoke DC allocation; avoid blind overstock'
        WHEN 'BX' THEN 'Standard EOQ replenishment; zero unapproved store-wide discounting'
        WHEN 'BY' THEN 'Mid-season sell-through tracking; early 15% markdown at Week 8 if slow'
        WHEN 'BZ' THEN 'Transfer slow Tier-2 stock to Flagship/E-Com before EOSS panic'
        WHEN 'CX' THEN 'Rationalize duplicate SKUs; consolidate to high-velocity stores'
        WHEN 'CY' THEN 'Min-display allocation; liquidate aged tail via Outlet channel'
        WHEN 'CZ' THEN 'Delist / make-to-order candidate; liquidate trapped working capital'
    END                                                             AS consulting_playbook
FROM vw_sku_abc_xyz
GROUP BY abc_class, xyz_class, abc_xyz_segment
ORDER BY abc_class, xyz_class;
