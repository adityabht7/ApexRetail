-- ============================================================================
-- 04_markdown_margin_erosion.sql
-- Markdown Tier ROI, Inelastic Over-Discounting Leakage, & Early-Markdown
-- Recovery Potential Analysis
-- ============================================================================

DROP VIEW IF EXISTS vw_markdown_tier_performance;
DROP VIEW IF EXISTS vw_inelastic_discount_leakage;

CREATE VIEW vw_markdown_tier_performance AS
SELECT
    f.markdown_tier,
    p.price_elasticity_band,
    COUNT(*)                                                        AS line_transactions,
    SUM(f.units_sold)                                               AS gross_units,
    ROUND(SUM(f.gross_mrp_value), 2)                                AS gross_mrp_value,
    ROUND(SUM(f.discount_amount), 2)                                AS discount_erosion,
    ROUND(SUM(f.net_revenue), 2)                                    AS net_revenue,
    ROUND(SUM(f.cogs), 2)                                           AS cogs,
    ROUND(SUM(f.gross_margin), 2)                                   AS realized_margin,
    ROUND(100.0 * SUM(f.discount_amount) / NULLIF(SUM(f.gross_mrp_value), 0), 2) AS avg_discount_pct,
    ROUND(100.0 * SUM(f.gross_margin) / NULLIF(SUM(f.net_revenue), 0), 2)        AS realized_margin_pct
FROM fact_sales f
JOIN dim_product p ON f.sku_id = p.sku_id
GROUP BY f.markdown_tier, p.price_elasticity_band
ORDER BY
    CASE f.markdown_tier
        WHEN 'Full Price (0%)'      THEN 1
        WHEN 'Light Promo (1-15%)'  THEN 2
        WHEN 'Moderate (16-30%)'    THEN 3
        ELSE 4
    END,
    p.price_elasticity_band;

-- Identify Core / Inelastic SKUs Receiving Avoidable Deep or Moderate Markdowns
CREATE VIEW vw_inelastic_discount_leakage AS
SELECT
    p.sku_id,
    p.sku_name,
    p.category,
    p.seasonality_profile,
    p.price_elasticity_band,
    SUM(CASE WHEN f.discount_pct > 15.0 THEN f.units_sold ELSE 0 END)            AS over_discounted_units,
    ROUND(SUM(CASE WHEN f.discount_pct > 15.0 THEN f.discount_amount ELSE 0 END), 2) AS avoidable_markdown_leakage,
    ROUND(SUM(f.discount_amount), 2)                                             AS total_markdown_erosion,
    ROUND(SUM(f.net_revenue), 2)                                                 AS net_revenue,
    ROUND(100.0 * SUM(f.gross_margin) / NULLIF(SUM(f.net_revenue), 0), 2)        AS realized_margin_pct,
    p.target_margin_pct
FROM fact_sales f
JOIN dim_product p ON f.sku_id = p.sku_id
WHERE p.price_elasticity_band = 'Inelastic'
   OR p.seasonality_profile = 'Core-Evergreen'
GROUP BY p.sku_id
HAVING avoidable_markdown_leakage > 0
ORDER BY avoidable_markdown_leakage DESC;
