# Placement Kit: Resume Bullets, Pitch & Applexus Interview Guide

Tailored specifically for **Applexus Technologies — Consulting, Data Analytics & Development (2027 Batch)**.

---

## 1. Resume Bullet Points (STAR Format, 3 Bullets)

**Project Title:** **ApexRetail — Retail Margin, Inventory & Vendor OTIF Analytics (SAP S/4HANA Schema)**  
**Stack:** `SQL (SQLite)` | `Python` | `SAP S/4HANA Data Modeling` | `JavaScript / HTML / SVG`  
**Link:** `https://github.com/adityabht7/ApexRetail`

- To pinpoint why Q4 clearance sales pushed apparel gross margins down to **41.2%**, built a 7-table SQLite retail warehouse modeled on SAP S/4HANA tables (`MARA`, `VBRK`, `MARD`, `EKPO`) and flagged **₹1.00 Cr+** in avoidable discounts on price-inelastic core SKUs across **53,755** sales records.
- Addressed **₹1.71 Cr** in Flagship and E-Commerce stockouts by writing SQL ABC-XYZ segmentation and vendor OTIF scorecard views over **5,795 POs**, proving 2 delayed suppliers caused **99.8%** of lost sales and sizing dynamic safety stock buffers alongside **40** inter-store stock transfers (**+₹44.38L** margin pool).
- To give category managers a fast way to test pricing and buffer changes without a BI server, built an offline HTML/JS/SVG dashboard over pre-aggregated cubes and automated **14** SQL/JS invariant checks, modeling **+₹1.89 Cr (+99 bps)** in projected annual margin recovery.

---

## 2. Short Project Summary (For Haveloc / Application Text Boxes)

> **ApexRetail Insights (SAP S/4HANA Retail Margin & Supply Chain Analytics):** Built an end-to-end retail analytics warehouse and interactive executive BI cockpit aligned to SAP S/4HANA retail tables (`MARA`, `VBRK`, `MARD`, `EKPO`). Analyzed 53.7K sales rows, 56.6K weekly inventory snapshots, and 5.8K POs across 14 omnichannel stores to uncover ₹9.20 Cr in markdown leakage and ₹1.71 Cr in stockout revenue loss. Implemented SQL window-function ABC-XYZ segmentation, variance-adjusted dynamic safety stock modeling, supplier OTIF diagnostics (pinpointing 2 vendors causing 99.8% of stockouts), and an interactive What-If margin simulator projecting +₹1.89 Cr (+99 bps) gross margin uplift.

---

## 3. Project Walkthrough Scripts (Interview Rounds)

### 60-Second Elevator Pitch (HR / Screening / Intro)
> *"Knowing Applexus specializes in SAP S/4HANA and BW/4HANA transformations for retail and fashion clients, I built **ApexRetail Insights** — an end-to-end retail analytics and consulting solution. I modeled SAP-aligned master and fact tables across 90 fashion SKUs, 14 omnichannel stores, and 8 vendors over a full fiscal year (~116K records). Using SQLite star-schema modeling and analytical SQL, I uncovered two major profit leaks: first, ₹9.20 Cr in markdown erosion where inelastic core staples were blindly discounted during Q4 sales; and second, ₹1.71 Cr in Flagship and E-Commerce stockouts where 99.8% traced back to just two low-OTIF vendors. I built an interactive browser BI dashboard with a live What-If simulator showing how capping inelastic promos, deploying dynamic safety stock, and rebalancing excess Tier-2 Mall inventory via STOs can recover ₹1.89 Cr in annual gross margin."*

### 3-Minute Structured Walkthrough (Technical + Consulting Panel)
1. **Business Context (20s):** Frame the CFO problem — ₹65.93 Cr net revenue, 53.30% blended margin, yet Q4 margin crashes to 41.21% while Flagships & E-Com lose ₹1.53 Cr to stockouts.
2. **Data Architecture (40s):** Walk through the Star Schema (`dim_date`, `dim_product`/`MARA`, `dim_store`/`T001W`, `dim_vendor`/`LFA1`, `fact_sales`/`VBRK`, `fact_inventory_weekly`/`MARD`, `fact_purchase_orders`/`EKPO`). Emphasize **semi-additive stock measures** (inventory cost is summed across stores/categories, *averaged* across time!) vs. additive flow measures (revenue, units).
3. **Analytical Engines (60s):**
   - **ABC-XYZ Matrix:** Pareto window function (`SUM() OVER`) + Demand Coefficient of Variation (`CV`).
   - **Markdown Elasticity Diagnostics:** Showing Full Price earns ~58.8% GM while Deep EOSS drops to ~31%; flagging `SKU-1073` & `SKU-1001` leaking ₹16L and ₹12.4L.
   - **Dynamic Safety Stock & Vendor OTIF:** $SS = Z \sqrt{\bar{L}\sigma_D^2 + \bar{D}^2\sigma_L^2}$ explaining why static buffers fail when `VND-04` (40.9% OTIF) slips +4.7 days on `AZ` festive items.
   - **STO Rebalancing:** Matching Tier-2 Mall excess (`STR-06` at 30.3 WOC) to `STR-14` E-Com (`0.4` WOC).
4. **Live Demo & Impact (40s):** Open `dashboard/index.html`, toggle filters, click `AZ` in the ABC-XYZ grid, and adjust the What-If simulator sliders to show executive decision support.

---

## 4. Applexus-Specific Interview & GD Preparation

### A. Likely Technical & Analytical Questions (With Crisp Answers)

1. **Q: How did you calculate ABC-XYZ classification in SQL without `STDDEV()` in SQLite?**
   - *A:* SQLite lacks a native `STDDEV()` aggregate, so I computed weekly true demand (`sold_units + lost_sales_units` — crucial so stockouts don't artificially understate demand!) and used the algebraic variance identity $\sigma = \sqrt{\max(0, E[X^2] - E[X]^2)}$ in a CTE, combined with `SUM(net_revenue) OVER (ORDER BY net_revenue DESC)` for cumulative Pareto share.

2. **Q: Why did you add `lost_sales_units` when computing average demand and CV?**
   - *A:* That's **unconstrained demand estimation**. If a store stocks out on Friday, recorded POS sales drop to zero even though customer demand still existed. Measuring only POS sales creates a "death spiral" where safety stock keeps shrinking on stockout-prone SKUs!

3. **Q: Explain GMROI and why it matters more than Gross Margin % alone.**
   - *A:* $\text{GMROI} = \frac{\text{Annual Gross Margin}}{\text{Average Inventory Cost}}$. A category with 55% margin that sits on shelves for 10 months ties up cash (`AZ` at 4.91 GMROI, `CZ` at 4.71 GMROI), whereas `AX` core staples turn rapidly at **10.03 GMROI**, generating twice the cash return per rupee invested in inventory.

4. **Q: Why is `avg_inventory_cost` semi-additive in your BI cube?**
   - *A:* You can sum closing stock value across stores or categories at a point in time, *but you cannot sum January + February + March inventory snapshots* — that would triple-count the same balance sheet asset! In `cube_monthly_channel_category` and `dashboard/app.js`, inventory cost is summed across non-time dimensions and averaged across distinct selected months.

5. **Q: How does this project map to a real SAP S/4HANA / BW/4HANA engagement at Applexus?**
   - *A:* In SAP S/4HANA Retail, article master lives in `MARA/MAKT`, sites in `T001W`, vendors in `LFA1`, billing/POS in `VBRK/VBRP` or SAP CAR POSDM, stock in `MARD/MCHB`, and POs/GRNs in `EKKO/EKPO/MSEG`. In BW/4HANA, these stage into ADSOs and a star-schema CompositeProvider (`dim_*` master data attributes + `fact_*` InfoProviders) feeding SAP Analytics Cloud (SAC) or Fiori KPIs. Our SQL views mirror those exact analytical transformation layers.

6. **Q: Notice your STO view lists multiple donor stores for `STR-14` (`SKU-1057`). Wouldn't executing all rows over-ship to `STR-14`?**
   - *A:* Great catch! The SQL view identifies *all eligible pairwise donor-receiver lanes* ranked by margin uplift. Before generating SAP `ME21N` Stock Transport Orders in production, an allocation solver (greedy cumulative cap per `receiver_store_id`) caps total inbound transfers at `STR-14`'s exact 4.5-week target gap (`69` units) — a great optimization extension!

7. **Q: Why does E-Commerce have 11.9% returns and how does that change channel profitability?**
   - *A:* Apparel/footwear fit uncertainty drives online returns. Even though E-Com headline gross margin looks healthy (53.7%), each return incurs ₹145 in reverse logistics/inspection costs (`return_cost`), plus trapped transit inventory — making size-fit guidance and exchange-first workflows high-ROI digital initiatives.

8. **Q: What automated checks ensure your numbers are trustworthy?**
   - *A:* `tests/verify_warehouse.rb` runs 14 assertions on every build: zero foreign-key violations (`PRAGMA foreign_key_check`), row-by-row inventory conservation (`opening + receipts - sold == closing` across all 56,680 snapshots), exact reconciliation between `fact_sales` and `fact_inventory_weekly` (292,041 units), JSON-to-SQL cube parity, and a JS engine smoke test of `app.js`.

### B. Group Discussion (GD) & Consulting Case Tips
Applexus evaluates **communication, structured logical thinking, and consulting poise** across GD + 3 office rounds:
- **In GD:** Don't interrupt or repeat others. Step in early or mid-way with a **3-pillar structure** (e.g., *"Let's look at this across People/Adoption, Process/Governance, and Technology/Data ROI"*), synthesize two teammates' points by name, and anchor arguments with concrete business metrics (margin, customer experience, risk).
- **In Consulting Case Questions** (e.g., *"A retail client wants to move to SAP S/4HANA or reduce inventory costs — how do you approach it?"*):
  1. **Clarify objective & KPIs** (Margin % vs. Working Capital vs. Service Level).
  2. **Segment first** (Never treat all SKUs equally — use ABC-XYZ!).
  3. **Separate controllable vs. external root causes** (Internal promo discipline vs. vendor OTIF delays).
  4. **Propose a phased roadmap** (Quick wins in 30 days -> process/planning changes -> automation).
