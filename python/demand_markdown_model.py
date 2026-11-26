"""ApexRetail Insights - Statistical Inventory & Markdown Optimization Engine.

Implements:
1. ABC-XYZ classification using Pareto revenue share and weekly demand CV.
2. Dynamic Safety Stock & Reorder Point modeling accounting for both demand
   uncertainty and vendor lead-time variance:
       SS = Z * sqrt(AvgLeadTime * Var(D_daily) + Avg(D_daily)^2 * Var(L))
3. Policy What-If Margin Recovery Simulation.
"""

from __future__ import annotations

import math
import sqlite3
from dataclasses import dataclass
from pathlib import Path
from typing import Iterable

ROOT_DIR = Path(__file__).resolve().parent.parent
DEFAULT_DB = ROOT_DIR / "data" / "retail_dw.db"

SERVICE_Z_MAP: dict[str, float] = {
    "A": 2.05,  # ~98.0% cycle service level
    "B": 1.65,  # ~95.0% cycle service level
    "C": 1.28,  # ~90.0% cycle service level
}


@dataclass(frozen=True)
class SafetyStockRecommendation:
    """Comparison of legacy static buffer vs. variance-adjusted safety stock."""

    sku_id: str
    abc_xyz_segment: str
    avg_daily_demand: float
    avg_lead_days: float
    lead_time_stdev: float
    static_safety_stock: int
    dynamic_safety_stock: int
    delta_units: int


def compute_dynamic_safety_stock(
    avg_daily_demand: float,
    stdev_daily_demand: float,
    avg_lead_days: float,
    stdev_lead_days: float,
    abc_class: str,
) -> int:
    """Compute statistical safety stock combining demand and lead-time variance."""
    z_score = SERVICE_Z_MAP.get(abc_class, 1.65)
    combined_variance = (
        avg_lead_days * (stdev_daily_demand ** 2)
        + (avg_daily_demand ** 2) * (stdev_lead_days ** 2)
    )
    return round(z_score * math.sqrt(max(0.0, combined_variance)))


def classify_abc_xyz(cum_revenue_share: float, demand_cv: float) -> str:
    """Map cumulative revenue share and demand CV into the 9-cell matrix."""
    if cum_revenue_share <= 0.80:
        abc = "A"
    elif cum_revenue_share <= 0.95:
        abc = "B"
    else:
        abc = "C"

    if demand_cv <= 0.25:
        xyz = "X"
    elif demand_cv <= 0.52:
        xyz = "Y"
    else:
        xyz = "Z"

    return f"{abc}{xyz}"


def summarize_safety_stock_gaps(db_path: Path = DEFAULT_DB) -> list[SafetyStockRecommendation]:
    """Read SKU demand & vendor lead metrics from SQLite and evaluate SS gaps."""
    query = """
    SELECT
        a.sku_id,
        a.abc_class,
        a.abc_xyz_segment,
        a.avg_weekly_demand / 7.0 AS avg_daily_demand,
        a.stdev_weekly_demand / SQRT(7.0) AS stdev_daily_demand,
        d.avg_lead_days,
        d.stdev_lead_days,
        d.current_static_ss_units
    FROM vw_sku_abc_xyz a
    JOIN vw_dynamic_safety_stock d ON a.sku_id = d.sku_id
    ORDER BY d.annual_lost_revenue DESC
    """
    with sqlite3.connect(db_path) as conn:
        rows = conn.execute(query).fetchall()

    results: list[SafetyStockRecommendation] = []
    for sku_id, abc_cls, seg, avg_d, sd_d, avg_l, sd_l, static_ss in rows:
        dyn_ss = compute_dynamic_safety_stock(avg_d, sd_d, avg_l, sd_l, abc_cls)
        results.append(
            SafetyStockRecommendation(
                sku_id=sku_id,
                abc_xyz_segment=seg,
                avg_daily_demand=round(avg_d, 2),
                avg_lead_days=round(avg_l, 1),
                lead_time_stdev=round(sd_l, 2),
                static_safety_stock=int(static_ss),
                dynamic_safety_stock=dyn_ss,
                delta_units=dyn_ss - int(static_ss),
            )
        )
    return results


def simulate_margin_recovery(
    inelastic_pool: float,
    early_markdown_pool: float,
    ab_stockout_pool: float,
    slow_tail_capital: float,
    *,
    inelastic_cap_adoption: float = 0.80,
    early_markdown_adoption: float = 0.65,
    dynamic_ss_adoption: float = 0.75,
    tail_liquidation_adoption: float = 0.70,
) -> dict[str, float]:
    """Estimate annual gross margin recovery and freed working capital."""
    inelastic_gain = inelastic_pool * inelastic_cap_adoption
    early_md_gain = early_markdown_pool * early_markdown_adoption * 0.55
    stockout_gain = ab_stockout_pool * dynamic_ss_adoption * 0.78
    freed_capital = slow_tail_capital * tail_liquidation_adoption * 0.65
    holding_savings = freed_capital * 0.22
    total_uplift = inelastic_gain + early_md_gain + stockout_gain + holding_savings

    return {
        "inelastic_margin_gain": round(inelastic_gain, 2),
        "early_markdown_gain": round(early_md_gain, 2),
        "stockout_margin_gain": round(stockout_gain, 2),
        "holding_cost_saved": round(holding_savings, 2),
        "freed_working_capital": round(freed_capital, 2),
        "total_annual_margin_uplift": round(total_uplift, 2),
    }


def _format_inr_lakhs(amount: float) -> str:
    return f"INR {amount / 1e5:,.2f} Lakhs"


def main(top_n: int = 10) -> None:
    recommendations: Iterable[SafetyStockRecommendation] = summarize_safety_stock_gaps()
    print("=== Top Stockout-Exposed SKUs: Static vs. Dynamic Safety Stock ===")
    for rec in list(recommendations)[:top_n]:
        print(
            f"{rec.sku_id} [{rec.abc_xyz_segment}] | "
            f"DailyD={rec.avg_daily_demand:.1f}, Lead={rec.avg_lead_days:.1f}d (+/-{rec.lead_time_stdev:.1f}d) | "
            f"Static={rec.static_safety_stock} -> Dynamic={rec.dynamic_safety_stock} ({rec.delta_units:+d})"
        )


if __name__ == "__main__":
    main()
