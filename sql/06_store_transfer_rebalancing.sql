-- ============================================================================
-- 06_store_transfer_rebalancing.sql
-- SAP Retail Intra-Company Stock Transport Order (STO) Recommendations:
-- Match Overstocked Stores (high Weeks of Cover) to Stocked-Out Stores
-- ============================================================================

DROP VIEW IF EXISTS vw_sto_rebalancing_candidates;

CREATE VIEW vw_sto_rebalancing_candidates AS
WITH latest_4w_sku_store AS (
    SELECT
        i.sku_id,
        i.store_id,
        AVG(i.sold_units + i.lost_sales_units)                      AS avg_weekly_demand,
        SUM(i.lost_sales_units)                                     AS recent_lost_units,
        SUM(i.lost_sales_revenue)                                   AS recent_lost_revenue,
        MAX(CASE WHEN i.week_num = (SELECT MAX(week_num) FROM fact_inventory_weekly)
                 THEN i.closing_stock ELSE 0 END)                   AS latest_closing_stock
    FROM fact_inventory_weekly i
    WHERE i.week_num >= (SELECT MAX(week_num) - 7 FROM fact_inventory_weekly)
    GROUP BY i.sku_id, i.store_id
),
enriched AS (
    SELECT
        l.*,
        p.sku_name,
        p.category,
        p.unit_cost,
        p.mrp_price,
        st.store_name,
        st.region,
        st.channel_type,
        ROUND(l.latest_closing_stock / NULLIF(l.avg_weekly_demand, 0.25), 1) AS weeks_of_cover
    FROM latest_4w_sku_store l
    JOIN dim_product p ON l.sku_id = p.sku_id
    JOIN dim_store st  ON l.store_id = st.store_id
),
donors AS (
    SELECT *
    FROM enriched
    WHERE weeks_of_cover >= 9.0 AND latest_closing_stock >= 14
),
receivers AS (
    SELECT *
    FROM enriched
    WHERE (weeks_of_cover <= 4.0 OR recent_lost_units >= 2)
      AND avg_weekly_demand >= 1.5
)
SELECT
    d.sku_id,
    d.sku_name,
    d.category,
    d.store_id                                                      AS donor_store_id,
    d.store_name                                                    AS donor_store_name,
    d.channel_type                                                  AS donor_channel,
    d.region                                                        AS donor_region,
    d.latest_closing_stock                                          AS donor_stock,
    d.weeks_of_cover                                                AS donor_woc,
    r.store_id                                                      AS receiver_store_id,
    r.store_name                                                    AS receiver_store_name,
    r.channel_type                                                  AS receiver_channel,
    r.region                                                        AS receiver_region,
    r.latest_closing_stock                                          AS receiver_stock,
    r.weeks_of_cover                                                AS receiver_woc,
    r.recent_lost_revenue,
    -- Transfer excess above 6 weeks cover up to receiver's 4-week gap
    CAST(MIN(
        MAX(0, d.latest_closing_stock - ROUND(d.avg_weekly_demand * 6.0)),
        MAX(0, ROUND(r.avg_weekly_demand * 4.5) - r.latest_closing_stock)
    ) AS INTEGER)                                                   AS recommended_transfer_units,
    ROUND(
        MIN(
            MAX(0, d.latest_closing_stock - ROUND(d.avg_weekly_demand * 6.0)),
            MAX(0, ROUND(r.avg_weekly_demand * 4.5) - r.latest_closing_stock)
        ) * (d.mrp_price * 0.90 - d.unit_cost), 2
    )                                                               AS estimated_margin_uplift
FROM donors d
JOIN receivers r
  ON d.sku_id = r.sku_id
 AND d.store_id <> r.store_id
WHERE MIN(
        MAX(0, d.latest_closing_stock - ROUND(d.avg_weekly_demand * 6.0)),
        MAX(0, ROUND(r.avg_weekly_demand * 4.5) - r.latest_closing_stock)
      ) >= 6
ORDER BY estimated_margin_uplift DESC
LIMIT 40;
