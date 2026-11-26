# Consulting Engagement Brief: Margin Protection & Inventory Optimization on SAP S/4HANA Retail

**Client Profile:** Multi-Channel Indian Fashion & Lifestyle Retailer (14 Sites across Flagship, Mall Retail, Outlet & E-Commerce; 90 Active Articles; 8 Suppliers)  
**Analysis Horizon:** FY 2025–26 (52 Weeks, ₹65.93 Cr Net Revenue)  
**Target Architecture:** SAP S/4HANA Retail (`MARA`, `T001W`, `LFA1`, `VBRK`, `MARD`, `EKPO`) &rarr; SAP BW/4HANA Star Schema &rarr; Executive Decision Cockpit

---

## 1. Situation & Complication

Despite healthy top-line demand (**₹79.39 Cr gross MRP potential** and **53.30% blended gross margin**), the client is experiencing severe profit leakage across two disconnected operational silos:

1. **Uncalibrated Blanket Markdowns:** Store-wide Q2 Mid-Season (Sep) and Q4 End-of-Season Sale (Jan–Feb) promotions apply flat 16%–50% discounts indiscriminately. Gross margin collapses from **56.4% in Q1** to **41.21% in January** (29.88% markdown rate), eroding **₹9.20 Cr** annually.
2. **Stockouts Alongside Regional Overstock:** High-margin **Flagship** and **E-Commerce** channels lose **₹1.53 Cr** combined in unfulfilled demand (out of **₹1.71 Cr** network-wide), even while Tier-2 Mall stores sit on **20–31 weeks of cover** on those exact SKUs.

---

## 2. Analytical Approach

We modeled SAP S/4HANA transactional extracts into a conformed **BW/4HANA-style Star Schema** (`dim_date`, `dim_product`, `dim_store`, `dim_vendor`, `fact_sales`, `fact_inventory_weekly`, `fact_purchase_orders`) and built four core analytical engines:

1. **Dual-Axis ABC-XYZ Segmentation (`vw_abc_xyz_matrix`):** Combined cumulative Pareto revenue share (**A:** top 80%, **B:** next 15%, **C:** tail 5%) with weekly true-demand Coefficient of Variation (**X:** CV &le; 0.25, **Y:** 0.25–0.52, **Z:** CV &gt; 0.52).
2. **Price Elasticity vs. Markdown Tier Attribution (`vw_inelastic_discount_leakage`):** Isolated Core-Evergreen / Price-Inelastic SKUs discounted &gt;15% during store-wide promotional banners.
3. **Supplier OTIF & Variance-Adjusted Safety Stock (`vw_dynamic_safety_stock`):** Replaced static ~1.15-week store rules with statistical safety stock accounting for both demand volatility and vendor lead-time variance:
   $$\text{SS}_{\text{dynamic}} = Z_{\text{service}} \cdot \sqrt{\bar{L} \cdot \sigma_D^2 + \bar{D}^2 \cdot \sigma_L^2}$$
   using $Z = 2.05$ (98% CSL) for A-class, $1.65$ (95%) for B-class, and $1.28$ (90%) for C-class articles.
4. **Intra-Company Stock Transport Order (STO) Matching (`vw_sto_rebalancing_candidates`):** Paired donor stores holding &ge;9 weeks of cover with stockout-risk receivers holding &le;4 weeks of cover.

---

## 3. Key Quantified Findings

### Finding 1 — ₹1.00 Cr+ Margin Giveaway on Inelastic Core Staples
- Price-inelastic staples (*Core White Court Sneakers* `SKU-1073`: **₹16.01L** leakage; *Slim Stretch Indigo Jeans* `SKU-1001`: **₹12.38L**; *Wrinkle-Free Poplin Shirt* `SKU-1019`: **₹9.74L**) received deep/moderate promotional discounts despite minimal incremental volume lift.
- Across all **Inelastic** items, **₹1.33 Cr** was eroded in Moderate (16–30%) and Deep EOSS (31–55%) tiers where realized margin dropped from **58.74% to 33.69%**.

### Finding 2 — 99.8% of Stockouts Trace to Two At-Risk Vendors
- Supplier scorecard across **5,795 POs** (network OTIF **72.29%**) revealed a stark Pareto split:
  - **Surat Heritage Looms (`VND-04`):** **40.86% OTIF**, +4.7 days avg delay &rarr; **₹94.4 Lakhs** attributable lost sales.
  - **Agra Footwear Guild (`VND-05`):** **48.73% OTIF**, +3.9 days avg delay &rarr; **₹76.2 Lakhs** attributable lost sales.
  - Meanwhile, Strategic-A suppliers (`VND-01`, `VND-02`, `VND-06`) achieved **92.7%–92.9% OTIF** with virtually zero stockout loss.
- Because static safety stock ignored lead-time standard deviation, high-margin **AZ** festive articles like *Sequined Georgette Saree* (`SKU-1061`, static 74 vs. dynamic 203 units) and *Zari Embroidered Anarkali* (`SKU-1057`, static 94 vs. dynamic 270 units) stocked out repeatedly during peak weeks.

### Finding 3 — Immediate Cross-Channel Rebalancing Opportunity
- **40 STO transfer candidates** were identified, led by `SKU-1057` (*Zari Embroidered Anarkali*), where Tier-2 Mall locations (`STR-06` Thiruvananthapuram at **30.3 WOC**, `STR-05` Kochi at **26.4 WOC**, `STR-10` Jaipur at **31.4 WOC**) hold excess stock while `STR-14` (North-East E-Com Hub) sits at **0.4 WOC**. Executing non-overlapping STO allocations across the top 40 lanes captures up to **₹44.38 Lakhs** in margin pool (subject to single-receiver demand gap caps).

### Finding 4 — E-Commerce Returns & Tail Capital Drag
- **E-Commerce** posts an **11.9% return rate** (3.3x higher than physical stores) with ₹145/unit reverse logistics drag, concentrated in Footwear & Ethnic Festive.
- **16 `CY`/`CZ` tail SKUs** tie up **₹25.29 Lakhs** in average inventory cost at depressed **4.71–6.74 GMROI** (vs. **10.03 GMROI** in `AX`).

---

## 4. Recommended SAP S/4HANA Implementation Roadmap

| Phase | Timeline | Initiative & SAP Module Lever | Expected Financial Impact |
|---|---|---|---|
| **Phase 1: Quick Wins** | Weeks 1–4 | **Promo Exclusion Rules (`VK11`/`KONP`):** Whitelist `AX`/`BX` Inelastic Core SKUs from blanket >15% discounts.<br>**Inter-Store STOs (`ME21N`):** Execute top regional rebalancing transfers from Tier-2 Malls to Flagship/E-Com hubs. | **+₹80L – ₹1.05 Cr** margin protection;<br>**+₹15L – ₹25L** rapid STO margin recovery |
| **Phase 2: Planning & Sourcing** | Weeks 5–10 | **Dynamic Safety Stock (`MD04`/MRP):** Deploy ABC-XYZ differentiated service levels ($Z = 2.05$ on A-class) factoring vendor $\sigma_L$.<br>**Vendor SLA Governance (`ME2M`):** Dual-source `VND-04` festive volume toward `VND-07` & enforce Q3 pre-build buffers. | **+₹50L – ₹65L** stockout margin recovery;<br>Network OTIF lifted from **72.3% &rarr; 85%+** |
| **Phase 3: Markdown & Assortment** | Weeks 11–16 | **Week-8 Early Markdown Trigger:** Auto-flag `BY`/`BZ`/`AZ` seasonal SKUs with >10 WOC for targeted 18% markdowns prior to Q4 panic EOSS.<br>**Tail Rationalization:** Consolidate `CZ` SKUs to E-Com/Outlets & add E-Com fit guides to curb 11.9% returns. | **+₹55L – ₹70L** EOSS margin preservation;<br>**₹11L–₹16L** working capital freed |
