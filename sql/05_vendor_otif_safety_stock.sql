-- ============================================================================
-- 05_vendor_otif_safety_stock.sql
-- Supplier OTIF Root-Cause Scorecard & Dynamic vs. Static Safety Stock Model
-- Safety Stock Formula: SS = Z * SQRT(AvgLeadTime * Var(D) + Avg(D)^2 * Var(L))
-- ============================================================================

DROP VIEW IF EXISTS vw_vendor_otif_scorecard;
DROP VIEW IF EXISTS vw_dynamic_safety_stock;

CREATE VIEW vw_vendor_otif_scorecard AS
WITH vendor_po AS (
    SELECT
        v.vendor_id,
        v.sap_lifnr,
        v.vendor_name,
        v.vendor_city,
        v.specialty_category,
        v.contracted_lead_days,
        v.reliability_tier,
        COUNT(po.po_id)                                             AS total_pos,
        SUM(po.ordered_qty)                                         AS total_ordered_qty,
        SUM(po.received_qty)                                        AS total_received_qty,
        ROUND(SUM(po.po_value), 2)                                  AS total_po_spend,
        ROUND(AVG(po.actual_lead_days), 1)                          AS avg_actual_lead_days,
        ROUND(SQRT(MAX(0.0,
            AVG(po.actual_lead_days * po.actual_lead_days)
            - AVG(po.actual_lead_days) * AVG(po.actual_lead_days)
        )), 2)                                                      AS stdev_lead_days,
        ROUND(AVG(po.delay_days), 1)                                AS avg_delay_days,
        ROUND(100.0 * SUM(po.is_on_time) / NULLIF(COUNT(po.po_id), 0), 2) AS on_time_pct,
        ROUND(100.0 * SUM(po.is_in_full) / NULLIF(COUNT(po.po_id), 0), 2) AS in_full_pct,
        ROUND(100.0 * SUM(po.is_otif) / NULLIF(COUNT(po.po_id), 0), 2)    AS otif_pct
    FROM dim_vendor v
    JOIN fact_purchase_orders po ON v.vendor_id = po.vendor_id
    GROUP BY v.vendor_id
),
vendor_stockout_impact AS (
    SELECT
        p.primary_vendor_id                                         AS vendor_id,
        SUM(i.stockout_days)                                        AS sku_store_stockout_days,
        SUM(i.lost_sales_units)                                     AS lost_sales_units,
        ROUND(SUM(i.lost_sales_revenue), 2)                         AS attributable_lost_revenue,
        ROUND(SUM(i.lost_sales_margin), 2)                          AS attributable_lost_margin
    FROM fact_inventory_weekly i
    JOIN dim_product p ON i.sku_id = p.sku_id
    GROUP BY p.primary_vendor_id
)
SELECT
    vp.*,
    COALESCE(vs.sku_store_stockout_days, 0)                         AS stockout_days,
    COALESCE(vs.lost_sales_units, 0)                                AS lost_sales_units,
    COALESCE(vs.attributable_lost_revenue, 0.0)                     AS attributable_lost_revenue,
    COALESCE(vs.attributable_lost_margin, 0.0)                      AS attributable_lost_margin
FROM vendor_po vp
LEFT JOIN vendor_stockout_impact vs ON vp.vendor_id = vs.vendor_id
ORDER BY vp.otif_pct ASC, vs.attributable_lost_revenue DESC;

-- Dynamic Safety Stock vs Current Static Target at SKU Level
CREATE VIEW vw_dynamic_safety_stock AS
WITH sku_daily_demand AS (
    SELECT
        sku_id,
        AVG(weekly_demand) / 7.0                                    AS avg_daily_demand,
        SQRT(MAX(0.0,
            AVG(weekly_demand * weekly_demand)
            - AVG(weekly_demand) * AVG(weekly_demand)
        )) / SQRT(7.0)                                              AS stdev_daily_demand,
        AVG(static_ss_total)                                        AS current_static_ss_network,
        SUM(lost_sales_units)                                       AS total_lost_units,
        SUM(lost_sales_revenue)                                     AS total_lost_revenue
    FROM (
        SELECT
            sku_id,
            week_num,
            SUM(sold_units + lost_sales_units)                      AS weekly_demand,
            SUM(safety_stock_target)                                AS static_ss_total,
            SUM(lost_sales_units)                                   AS lost_sales_units,
            SUM(lost_sales_revenue)                                 AS lost_sales_revenue
        FROM fact_inventory_weekly
        GROUP BY sku_id, week_num
    )
    GROUP BY sku_id
),
vendor_lead AS (
    SELECT
        vendor_id,
        AVG(actual_lead_days)                                       AS avg_lead_days,
        SQRT(MAX(0.0,
            AVG(actual_lead_days * actual_lead_days)
            - AVG(actual_lead_days) * AVG(actual_lead_days)
        ))                                                          AS stdev_lead_days
    FROM fact_purchase_orders
    GROUP BY vendor_id
)
SELECT
    a.sku_id,
    a.sku_name,
    a.category,
    a.abc_xyz_segment,
    a.primary_vendor_id,
    ROUND(d.avg_daily_demand, 2)                                    AS avg_daily_demand,
    ROUND(vl.avg_lead_days, 1)                                      AS avg_lead_days,
    ROUND(vl.stdev_lead_days, 2)                                    AS stdev_lead_days,
    ROUND(d.current_static_ss_network, 0)                           AS current_static_ss_units,
    -- Service Level Z: 2.05 (98%) for A-class, 1.65 (95%) for B-class, 1.28 (90%) for C-class
    CASE a.abc_class
        WHEN 'A' THEN 2.05
        WHEN 'B' THEN 1.65
        ELSE 1.28
    END                                                             AS target_z_score,
    ROUND(
        (CASE a.abc_class WHEN 'A' THEN 2.05 WHEN 'B' THEN 1.65 ELSE 1.28 END)
        * SQRT(
            vl.avg_lead_days * (d.stdev_daily_demand * d.stdev_daily_demand)
            + (d.avg_daily_demand * d.avg_daily_demand) * (vl.stdev_lead_days * vl.stdev_lead_days)
        ), 0
    )                                                               AS recommended_dynamic_ss_units,
    ROUND(d.total_lost_revenue, 2)                                  AS annual_lost_revenue
FROM vw_sku_abc_xyz a
JOIN sku_daily_demand d ON a.sku_id = d.sku_id
JOIN vendor_lead vl     ON a.primary_vendor_id = vl.vendor_id
ORDER BY d.total_lost_revenue DESC;
