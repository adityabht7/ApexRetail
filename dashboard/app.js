/* ============================================================================
 * ApexRetail Insights - Interactive BI Cockpit Controller
 * Zero external CDN dependencies: dynamic slice filtering + SVG visualizations
 * ============================================================================ */

(function () {
  const DATA = window.ANALYTICS_DATA;
  if (!DATA) {
    document.body.innerHTML = '<div style="padding:24px;font-family:sans-serif;"><h2>Data payload missing</h2><p>Run <code>./scripts/run_analytics.sh</code> to build <code>dashboard/data/analytics_payload.js</code>.</p></div>';
    return;
  }

  // Formatting utilities (Indian Rupee Cr / Lakhs scale)
  const fmtCrL = (val) => {
    const abs = Math.abs(val || 0);
    const sign = val < 0 ? '-' : '';
    if (abs >= 1e7) return `${sign}₹${(abs / 1e7).toFixed(2)} Cr`;
    if (abs >= 1e5) return `${sign}₹${(abs / 1e5).toFixed(1)} L`;
    return `${sign}₹${Math.round(abs).toLocaleString('en-IN')}`;
  };
  const fmtPct = (v) => `${Number(v || 0).toFixed(1)}%`;
  const fmtNum = (v) => Math.round(v || 0).toLocaleString('en-IN');

  // Global UI state
  const state = {
    channel: 'ALL',
    category: 'ALL',
    quarter: 'ALL',
    selectedAbcCell: null,
    skuSearch: '',
    skuSort: 'net_revenue',
    activeSqlKey: 'abc_xyz'
  };

  // Tooltip controller
  const tooltipEl = document.getElementById('chartTooltip');
  function showTooltip(evt, html) {
    tooltipEl.innerHTML = html;
    tooltipEl.hidden = false;
    const x = Math.min(evt.clientX + 14, window.innerWidth - 270);
    const y = Math.min(evt.clientY + 14, window.innerHeight - 110);
    tooltipEl.style.left = `${x}px`;
    tooltipEl.style.top = `${y}px`;
  }
  function hideTooltip() { tooltipEl.hidden = true; }

  // Header metadata
  document.getElementById('metaFiscal').textContent = DATA.meta.fiscal_year;
  document.getElementById('metaCounts').textContent =
    `${DATA.meta.sku_count} SKUs • ${DATA.meta.store_count} Sites • ${DATA.meta.vendor_count} Vendors`;
  document.getElementById('metaRows').textContent =
    `${(DATA.meta.sales_rows + DATA.meta.inventory_rows + DATA.meta.po_rows).toLocaleString('en-IN')} Fact Records Verified`;

  // Tab switching
  document.querySelectorAll('.tab-btn').forEach((btn) => {
    btn.addEventListener('click', () => {
      document.querySelectorAll('.tab-btn').forEach((b) => b.classList.remove('active'));
      document.querySelectorAll('.tab-panel').forEach((p) => p.classList.remove('active'));
      btn.classList.add('active');
      document.getElementById(`tab-${btn.dataset.tab}`).classList.add('active');
    });
  });

  // Filter bindings
  const filterChannelEl = document.getElementById('filterChannel');
  const filterCategoryEl = document.getElementById('filterCategory');
  const filterQuarterEl = document.getElementById('filterQuarter');

  function updateFiltersAndRender() {
    state.channel = filterChannelEl.value;
    state.category = filterCategoryEl.value;
    state.quarter = filterQuarterEl.value;
    const parts = [];
    if (state.channel !== 'ALL') parts.push(state.channel);
    if (state.category !== 'ALL') parts.push(state.category);
    if (state.quarter !== 'ALL') parts.push(state.quarter);
    document.getElementById('sliceIndicator').textContent =
      parts.length ? `Filtered Slice: ${parts.join(' • ')}` : 'Viewing: Full Omnichannel Portfolio';
    renderOverview();
  }

  [filterChannelEl, filterCategoryEl, filterQuarterEl].forEach((el) =>
    el.addEventListener('change', updateFiltersAndRender)
  );
  document.getElementById('btnResetFilters').addEventListener('click', () => {
    filterChannelEl.value = 'ALL';
    filterCategoryEl.value = 'ALL';
    filterQuarterEl.value = 'ALL';
    updateFiltersAndRender();
  });

  // --------------------------------------------------------------------------
  // TAB 1: EXECUTIVE OVERVIEW (DYNAMICALLY AGGREGATED FROM CUBE)
  // --------------------------------------------------------------------------
  function getFilteredCube() {
    return DATA.cube_monthly_channel_category.filter((row) => {
      if (state.channel !== 'ALL' && row.channel_type !== state.channel) return false;
      if (state.category !== 'ALL' && row.category !== state.category) return false;
      if (state.quarter !== 'ALL' && row.fiscal_quarter !== state.quarter) return false;
      return true;
    });
  }

  function aggregateSlice(rows) {
    const isUnfiltered = state.channel === 'ALL' && state.category === 'ALL' && state.quarter === 'ALL';
    let grossMrp = 0, mdErosion = 0, netRev = 0, cogs = 0, retCost = 0, grossMargin = 0;
    let unitsSold = 0, returnedUnits = 0, lostRev = 0, lostMargin = 0;
    const invByMonth = {};

    rows.forEach((r) => {
      grossMrp += r.gross_mrp_value;
      mdErosion += r.markdown_erosion;
      netRev += r.net_revenue;
      cogs += r.cogs;
      retCost += r.return_cost;
      grossMargin += r.gross_margin;
      unitsSold += r.units_sold;
      returnedUnits += r.returned_units;
      lostRev += r.lost_sales_revenue;
      lostMargin += r.lost_sales_margin;
      invByMonth[r.month_label] = (invByMonth[r.month_label] || 0) + r.month_avg_inv_cost;
    });

    const monthVals = Object.values(invByMonth);
    const avgInvCost = monthVals.length ? monthVals.reduce((a, b) => a + b, 0) / monthVals.length : 0;
    const gmPct = netRev > 0 ? (grossMargin / netRev) * 100 : 0;
    const mdPct = grossMrp > 0 ? (mdErosion / grossMrp) * 100 : 0;
    const retPct = unitsSold > 0 ? (returnedUnits / unitsSold) * 100 : 0;
    const gmroi = isUnfiltered
      ? DATA.executive_summary.portfolio_gmroi
      : avgInvCost > 0
        ? (grossMargin * (12 / Math.max(monthVals.length, 1))) / avgInvCost
        : 0;

    return {
      grossMrp,
      mdErosion,
      netRev,
      cogs,
      retCost,
      grossMargin,
      unitsSold,
      returnedUnits,
      lostRev,
      lostMargin,
      avgInvCost,
      gmPct,
      mdPct,
      retPct,
      gmroi,
      otifPct: DATA.executive_summary.otif_pct,
      isUnfiltered
    };
  }

  function renderOverview() {
    const rows = getFilteredCube();
    const agg = aggregateSlice(rows);

    const kpis = [
      { label: 'Net Revenue', value: fmtCrL(agg.netRev), sub: `${fmtNum(agg.unitsSold)} gross units sold`, cls: '' },
      { label: 'Realized Gross Margin', value: fmtPct(agg.gmPct), sub: `${fmtCrL(agg.grossMargin)} net profit`, cls: 'emerald' },
      { label: 'Markdown Erosion', value: fmtCrL(agg.mdErosion), sub: `${fmtPct(agg.mdPct)} of MRP potential`, cls: 'amber' },
      { label: 'Stockout Lost Revenue', value: fmtCrL(agg.lostRev), sub: `${fmtCrL(agg.lostMargin)} lost margin`, cls: 'rose' },
      { label: 'Annualized GMROI', value: `${agg.gmroi.toFixed(2)}x`, sub: `Return rate: ${fmtPct(agg.retPct)}`, cls: 'indigo' },
      { label: 'Network Vendor OTIF', value: fmtPct(agg.otifPct), sub: `${fmtNum(DATA.executive_summary.total_pos)} POs tracked`, cls: 'amber' }
    ];

    document.getElementById('kpiGrid').innerHTML = kpis.map((k) => `
      <div class="kpi-card ${k.cls}">
        <div class="kpi-label">${k.label}</div>
        <div class="kpi-value">${k.value}</div>
        <div class="kpi-sub">${k.sub}</div>
      </div>
    `).join('');

    renderMonthlyTrendChart(rows);
    renderWaterfallChart(agg);
    renderChannelCategoryBreakdown(rows);
  }

  function renderMonthlyTrendChart(rows) {
    const container = document.getElementById('chartMonthlyTrend');
    const byMonth = {};
    rows.forEach((r) => {
      if (!byMonth[r.month_label]) {
        byMonth[r.month_label] = { month: r.month_label, fq: r.fiscal_quarter, netRev: 0, gm: 0, md: 0 };
      }
      byMonth[r.month_label].netRev += r.net_revenue;
      byMonth[r.month_label].gm += r.gross_margin;
      byMonth[r.month_label].md += r.markdown_erosion;
    });
    const series = Object.values(byMonth).sort((a, b) => a.month.localeCompare(b.month));
    if (!series.length) {
      container.innerHTML = '<p style="padding:20px;color:#64748b;">No records in selected filter slice.</p>';
      return;
    }

    const W = 680, H = 265, padL = 52, padR = 46, padT = 22, padB = 40;
    const plotW = W - padL - padR;
    const plotH = H - padT - padB;
    const maxRev = Math.max(...series.map((s) => s.netRev), 1) * 1.12;
    const gmValues = series.map((s) => (s.netRev > 0 ? (s.gm / s.netRev) * 100 : 0));
    const minGm = Math.max(0, Math.floor(Math.min(...gmValues, 30) / 5) * 5 - 5);
    const maxGm = Math.min(100, Math.ceil(Math.max(...gmValues, 62) / 5) * 5 + 3);

    const barSlot = plotW / series.length;
    const barW = Math.min(34, barSlot * 0.62);

    const gridLines = [0, 0.25, 0.5, 0.75, 1].map((t) => {
      const y = padT + plotH * (1 - t);
      const valL = (maxRev * t) / 1e5;
      return `<line x1="${padL}" y1="${y}" x2="${W - padR}" y2="${y}" stroke="#e2e8f0" stroke-dasharray="3,3" />
              <text x="${padL - 8}" y="${y + 4}" text-anchor="end" font-size="10.5" fill="#64748b">₹${valL.toFixed(0)}L</text>`;
    }).join('');

    const rightTicks = [0, 0.33, 0.66, 1].map((t) => Math.round(minGm + (maxGm - minGm) * t));
    const rightLabels = rightTicks.map((gm) => {
      const y = padT + plotH * (1 - (gm - minGm) / Math.max(maxGm - minGm, 1));
      return `<text x="${W - padR + 6}" y="${y + 4}" font-size="10.5" fill="#059669">${gm}%</text>`;
    }).join('');

    const pts = [];
    const barsHtml = series.map((s, idx) => {
      const cx = padL + idx * barSlot + barSlot / 2;
      const barH = (s.netRev / maxRev) * plotH;
      const y = padT + plotH - barH;
      const gmPct = s.netRev > 0 ? (s.gm / s.netRev) * 100 : 0;
      const gmClamped = Math.max(minGm, Math.min(maxGm, gmPct));
      const gy = padT + plotH * (1 - (gmClamped - minGm) / (maxGm - minGm));
      pts.push({ cx, gy, gmPct, s });

      const barFill = s.fq === 'Q4-EOSS' ? '#60a5fa' : '#2563eb';
      return `<rect class="hover-bar" data-idx="${idx}" x="${cx - barW / 2}" y="${y}" width="${barW}" height="${barH}" rx="3" fill="${barFill}" opacity="0.88" />
              <text x="${cx}" y="${H - 16}" text-anchor="middle" font-size="10.5" fill="#475569">${s.month.slice(2)}</text>`;
    }).join('');

    const linePath = pts.map((p, i) => `${i === 0 ? 'M' : 'L'} ${p.cx.toFixed(1)} ${p.gy.toFixed(1)}`).join(' ');
    const dotsHtml = pts.map((p, idx) =>
      `<circle class="hover-bar" data-idx="${idx}" cx="${p.cx}" cy="${p.gy}" r="4" fill="#059669" stroke="#ffffff" stroke-width="1.5" />`
    ).join('');

    container.innerHTML = `
      <svg viewBox="0 0 ${W} ${H}">
        ${gridLines}
        ${rightLabels}
        ${barsHtml}
        <path d="${linePath}" fill="none" stroke="#059669" stroke-width="2.5" />
        ${dotsHtml}
      </svg>
    `;

    container.querySelectorAll('.hover-bar').forEach((el) => {
      const idx = Number(el.dataset.idx);
      const s = series[idx];
      const gmPct = s.netRev > 0 ? (s.gm / s.netRev) * 100 : 0;
      el.addEventListener('mousemove', (e) => {
        showTooltip(e, `<strong>${s.month} (${s.fq})</strong><br/>Net Revenue: ${fmtCrL(s.netRev)}<br/>Gross Margin: ${gmPct.toFixed(1)}% (${fmtCrL(s.gm)})<br/>Markdowns: ${fmtCrL(s.md)}`);
      });
      el.addEventListener('mouseleave', hideTooltip);
    });
  }

  function renderWaterfallChart(agg) {
    const container = document.getElementById('chartWaterfall');
    const items = [
      { label: 'Gross MRP', val: agg.grossMrp, start: 0, end: agg.grossMrp, color: '#2563eb', note: '100% List Price Potential' },
      { label: 'Markdowns', val: -agg.mdErosion, start: agg.grossMrp - agg.mdErosion, end: agg.grossMrp, color: '#d97706', note: `-${agg.mdPct.toFixed(1)}% erosion` },
      { label: 'Net Sales', val: agg.netRev, start: 0, end: agg.netRev, color: '#3b82f6', note: 'Realized Net Revenue' },
      { label: 'COGS & Ret', val: -(agg.cogs + agg.retCost), start: agg.grossMargin, end: agg.netRev, color: '#ef4444', note: 'Product Cost + Reverse Logistics' },
      { label: 'Net Margin', val: agg.grossMargin, start: 0, end: agg.grossMargin, color: '#059669', note: `${agg.gmPct.toFixed(1)}% Gross Margin` }
    ];

    const W = 500, H = 265, padL = 52, padR = 16, padT = 26, padB = 42;
    const plotW = W - padL - padR;
    const plotH = H - padT - padB;
    const maxV = Math.max(agg.grossMrp, 1) * 1.1;
    const slot = plotW / items.length;
    const barW = slot * 0.56;

    const bars = items.map((it, i) => {
      const x = padL + i * slot + (slot - barW) / 2;
      const yTop = padT + plotH * (1 - it.end / maxV);
      const yBot = padT + plotH * (1 - it.start / maxV);
      const h = Math.max(yBot - yTop, 2);
      return `
        <rect class="wf-bar" data-idx="${i}" x="${x}" y="${yTop}" width="${barW}" height="${h}" rx="4" fill="${it.color}" opacity="0.9" />
        <text x="${x + barW / 2}" y="${yTop - 6}" text-anchor="middle" font-size="10.5" font-weight="700" fill="#0f172a">${fmtCrL(Math.abs(it.val))}</text>
        <text x="${x + barW / 2}" y="${H - 16}" text-anchor="middle" font-size="11" fill="#475569">${it.label}</text>
      `;
    }).join('');

    container.innerHTML = `<svg viewBox="0 0 ${W} ${H}">${bars}</svg>`;
    container.querySelectorAll('.wf-bar').forEach((el) => {
      const it = items[Number(el.dataset.idx)];
      el.addEventListener('mousemove', (e) => {
        showTooltip(e, `<strong>${it.label}</strong><br/>${fmtCrL(it.val)}<br/><span>${it.note}</span>`);
      });
      el.addEventListener('mouseleave', hideTooltip);
    });
  }

  function renderChannelCategoryBreakdown(rows) {
    // Channel horizontal bars
    const chMap = {};
    const catMap = {};
    rows.forEach((r) => {
      if (!chMap[r.channel_type]) chMap[r.channel_type] = { name: r.channel_type, rev: 0, gm: 0, lost: 0 };
      chMap[r.channel_type].rev += r.net_revenue;
      chMap[r.channel_type].gm += r.gross_margin;
      chMap[r.channel_type].lost += r.lost_sales_revenue;

      if (!catMap[r.category]) catMap[r.category] = { name: r.category, rev: 0, mrp: 0, md: 0, gm: 0, lost: 0, units: 0, ret: 0 };
      catMap[r.category].rev += r.net_revenue;
      catMap[r.category].mrp += r.gross_mrp_value;
      catMap[r.category].md += r.markdown_erosion;
      catMap[r.category].gm += r.gross_margin;
      catMap[r.category].lost += r.lost_sales_revenue;
      catMap[r.category].units += r.units_sold;
      catMap[r.category].ret += r.returned_units;
    });

    const channels = Object.values(chMap).sort((a, b) => b.rev - a.rev);
    const maxCh = Math.max(...channels.map((c) => c.rev), 1);
    const W = 460, rowH = 52, padL = 104, padR = 82, H = Math.max(channels.length * rowH + 20, 120);

    const chBars = channels.map((c, i) => {
      const y = 14 + i * rowH;
      const w = (c.rev / maxCh) * (W - padL - padR);
      const gmPct = c.rev > 0 ? (c.gm / c.rev) * 100 : 0;
      return `
        <text x="${padL - 10}" y="${y + 18}" text-anchor="end" font-size="12" font-weight="700" fill="#1e293b">${c.name}</text>
        <rect x="${padL}" y="${y + 4}" width="${w}" height="20" rx="4" fill="#2563eb" opacity="0.88" />
        <text x="${padL + w + 8}" y="${y + 18}" font-size="11.5" font-weight="700" fill="#0f172a">${fmtCrL(c.rev)}</text>
        <text x="${padL}" y="${y + 37}" font-size="10.5" fill="#64748b">Margin: ${gmPct.toFixed(1)}% • Stockout Loss: ${fmtCrL(c.lost)}</text>
      `;
    }).join('');
    document.getElementById('chartChannelBars').innerHTML = `<svg viewBox="0 0 ${W} ${H}">${chBars}</svg>`;

    const cats = Object.values(catMap).sort((a, b) => b.rev - a.rev);
    document.getElementById('tableCategorySummary').innerHTML = `
      <table>
        <thead>
          <tr>
            <th>Category</th>
            <th class="num">Net Rev</th>
            <th class="num">GM %</th>
            <th class="num">MD %</th>
            <th class="num">Ret %</th>
            <th class="num">Stockout Loss</th>
          </tr>
        </thead>
        <tbody>
          ${cats.map((c) => {
            const gmPct = c.rev ? (c.gm / c.rev) * 100 : 0;
            const mdPct = c.mrp ? (c.md / c.mrp) * 100 : 0;
            const retPct = c.units ? (c.ret / c.units) * 100 : 0;
            return `<tr>
              <td><strong>${c.name}</strong></td>
              <td class="num">${fmtCrL(c.rev)}</td>
              <td class="num"><span class="badge ${gmPct >= 53 ? 'badge-good' : 'badge-warn'}">${gmPct.toFixed(1)}%</span></td>
              <td class="num">${mdPct.toFixed(1)}%</td>
              <td class="num">${retPct.toFixed(1)}%</td>
              <td class="num">${fmtCrL(c.lost)}</td>
            </tr>`;
          }).join('')}
        </tbody>
      </table>
    `;
  }

  // --------------------------------------------------------------------------
  // TAB 2: ABC-XYZ SEGMENTATION & SKU TABLE
  // --------------------------------------------------------------------------
  function renderAbcXyzTab() {
    const cellMap = {};
    DATA.abc_xyz_matrix.forEach((m) => { cellMap[m.abc_xyz_segment] = m; });

    const abcRows = ['A', 'B', 'C'];
    const xyzCols = [
      { k: 'X', label: 'X: Stable\n(CV ≤ 0.25)' },
      { k: 'Y', label: 'Y: Moderate\n(0.25–0.52)' },
      { k: 'Z', label: 'Z: Volatile\n(CV > 0.52)' }
    ];

    let html = '<div class="abc-matrix-table">';
    html += '<div class="abc-axis-hdr">Rev \\ Vol</div>';
    xyzCols.forEach((c) => { html += `<div class="abc-axis-hdr">${c.label.replace('\n', '<br/>')}</div>`; });

    const abcDesc = { A: 'A: Top 80% Rev', B: 'B: Next 15% Rev', C: 'C: Tail 5% Rev' };
    abcRows.forEach((a) => {
      html += `<div class="abc-axis-hdr">${abcDesc[a]}</div>`;
      xyzCols.forEach((x) => {
        const seg = `${a}${x.k}`;
        const d = cellMap[seg];
        if (!d) {
          html += `<div class="abc-cell"><strong>${seg}</strong><div class="abc-cell-stats">0 SKUs</div></div>`;
        } else {
          const sel = state.selectedAbcCell === seg ? 'selected' : '';
          html += `
            <button type="button" class="abc-cell seg-${seg} ${sel}" data-seg="${seg}">
              <div class="abc-cell-top"><span>${seg}</span><span>${d.sku_count} SKUs</span></div>
              <div class="abc-cell-stats">
                Rev: ${d.revenue_share_pct}% (${fmtCrL(d.segment_revenue)})<br/>
                GMROI: <strong>${d.segment_gmroi}x</strong> • GM: ${d.avg_margin_pct}%<br/>
                MD: ${fmtCrL(d.markdown_erosion)} • Lost: ${fmtCrL(d.lost_sales_revenue)}
              </div>
            </button>
          `;
        }
      });
    });
    html += '</div>';

    const gridEl = document.getElementById('abcMatrixGrid');
    gridEl.innerHTML = html;

    gridEl.querySelectorAll('.abc-cell[data-seg]').forEach((btn) => {
      btn.addEventListener('click', () => {
        state.selectedAbcCell = state.selectedAbcCell === btn.dataset.seg ? null : btn.dataset.seg;
        renderAbcXyzTab();
      });
    });

    const callout = document.getElementById('abcPlaybookCallout');
    if (state.selectedAbcCell && cellMap[state.selectedAbcCell]) {
      const m = cellMap[state.selectedAbcCell];
      callout.innerHTML = `<strong>${m.abc_xyz_segment} Playbook (${m.sku_count} SKUs • ${m.revenue_share_pct}% Rev):</strong> ${m.consulting_playbook}`;
    } else {
      callout.innerHTML = '<strong>Consulting Playbook:</strong> Click any cell in the 3&times;3 matrix above to view its policy playbook and filter the SKU ledger.';
    }

    // Render Segment Bar Chart
    const segs = DATA.abc_xyz_matrix;
    const W = 520, H = 260, padL = 44, padR = 16, padT = 20, padB = 38;
    const plotW = W - padL - padR, plotH = H - padT - padB;
    const maxRev = Math.max(...segs.map((s) => s.segment_revenue), 1) * 1.1;
    const slot = plotW / segs.length;
    const barW = slot * 0.6;
    const bars = segs.map((s, i) => {
      const x = padL + i * slot + (slot - barW) / 2;
      const h = (s.segment_revenue / maxRev) * plotH;
      const y = padT + plotH - h;
      const col = s.xyz_class === 'X' ? '#059669' : s.xyz_class === 'Y' ? '#2563eb' : '#d97706';
      return `
        <rect class="abc-bar" data-idx="${i}" x="${x}" y="${y}" width="${barW}" height="${h}" rx="3" fill="${col}" opacity="0.88" />
        <text x="${x + barW / 2}" y="${y - 5}" text-anchor="middle" font-size="10" fill="#0f172a">${s.segment_gmroi}x</text>
        <text x="${x + barW / 2}" y="${H - 16}" text-anchor="middle" font-size="11" font-weight="700" fill="#334155">${s.abc_xyz_segment}</text>
      `;
    }).join('');
    const abcSvg = document.getElementById('chartAbcBars');
    abcSvg.innerHTML = `<svg viewBox="0 0 ${W} ${H}">
      <text x="${padL}" y="12" font-size="10.5" fill="#64748b">Bar height = Net Revenue • Label = Segment GMROI</text>
      ${bars}
    </svg>`;
    abcSvg.querySelectorAll('.abc-bar').forEach((el) => {
      const m = segs[Number(el.dataset.idx)];
      el.addEventListener('mousemove', (e) => {
        showTooltip(e, `<strong>${m.abc_xyz_segment} (${m.sku_count} SKUs)</strong><br/>Net Rev: ${fmtCrL(m.segment_revenue)} (${m.revenue_share_pct}%)<br/>GMROI: ${m.segment_gmroi}x<br/>Lost Stockouts: ${fmtCrL(m.lost_sales_revenue)}`);
      });
      el.addEventListener('mouseleave', hideTooltip);
    });

    renderSkuTable();
  }

  function renderSkuTable() {
    const q = state.skuSearch.trim().toLowerCase();
    let rows = DATA.sku_table.filter((s) => {
      if (state.selectedAbcCell && s.abc_xyz_segment !== state.selectedAbcCell) return false;
      if (q) {
        const hay = `${s.sku_id} ${s.sku_name} ${s.category} ${s.abc_xyz_segment}`.toLowerCase();
        if (!hay.includes(q)) return false;
      }
      return true;
    });
    rows = rows.slice().sort((a, b) => (b[state.skuSort] || 0) - (a[state.skuSort] || 0));

    document.getElementById('skuTableSubtitle').textContent =
      `Showing ${rows.length} of ${DATA.sku_table.length} SKUs` +
      (state.selectedAbcCell ? ` in segment ${state.selectedAbcCell}` : '');

    document.getElementById('tableSkuDetails').innerHTML = `
      <table>
        <thead>
          <tr>
            <th>SKU</th>
            <th>Article Name</th>
            <th>Category</th>
            <th>Seg</th>
            <th>Elasticity</th>
            <th class="num">Net Rev</th>
            <th class="num">GM %</th>
            <th class="num">MD Loss</th>
            <th class="num">Stockout Loss</th>
            <th class="num">GMROI</th>
            <th class="num">Static → Dyn SS</th>
          </tr>
        </thead>
        <tbody>
          ${rows.map((r) => {
            const ssDelta = (r.recommended_dynamic_ss_units || 0) - (r.current_static_ss_units || 0);
            const segBadge = r.xyz_class === 'X' ? 'badge-good' : r.xyz_class === 'Y' ? 'badge-info' : 'badge-warn';
            return `<tr>
              <td><code>${r.sku_id}</code></td>
              <td><strong>${r.sku_name}</strong></td>
              <td>${r.category}</td>
              <td><span class="badge ${segBadge}">${r.abc_xyz_segment}</span></td>
              <td>${r.price_elasticity_band}</td>
              <td class="num">${fmtCrL(r.net_revenue)}</td>
              <td class="num">${r.gross_margin_pct.toFixed(1)}%</td>
              <td class="num">${fmtCrL(r.markdown_erosion)}</td>
              <td class="num">${r.total_lost_revenue > 0 ? `<span class="badge badge-bad">${fmtCrL(r.total_lost_revenue)}</span>` : '—'}</td>
              <td class="num">${r.gmroi.toFixed(2)}x</td>
              <td class="num">${r.current_static_ss_units} → <strong>${r.recommended_dynamic_ss_units}</strong> (${ssDelta >= 0 ? '+' : ''}${ssDelta})</td>
            </tr>`;
          }).join('')}
        </tbody>
      </table>
    `;
  }

  document.getElementById('btnClearAbcCell').addEventListener('click', () => {
    state.selectedAbcCell = null;
    renderAbcXyzTab();
  });
  document.getElementById('skuSearchInput').addEventListener('input', (e) => {
    state.skuSearch = e.target.value;
    renderSkuTable();
  });
  document.getElementById('skuSortSelect').addEventListener('change', (e) => {
    state.skuSort = e.target.value;
    renderSkuTable();
  });

  // --------------------------------------------------------------------------
  // TAB 3: WHAT-IF MARKDOWN & SAFETY STOCK SIMULATOR
  // --------------------------------------------------------------------------
  const sliders = {
    inelastic: document.getElementById('sliderInelasticCap'),
    earlyMd: document.getElementById('sliderEarlyMd'),
    dynamicSs: document.getElementById('sliderDynamicSs'),
    tailCap: document.getElementById('sliderTailCap')
  };

  function renderSimulator() {
    const pInel = Number(sliders.inelastic.value) / 100;
    const pEarly = Number(sliders.earlyMd.value) / 100;
    const pSs = Number(sliders.dynamicSs.value) / 100;
    const pTail = Number(sliders.tailCap.value) / 100;

    document.getElementById('valInelasticCap').textContent = `${sliders.inelastic.value}%`;
    document.getElementById('valEarlyMd').textContent = `${sliders.earlyMd.value}%`;
    document.getElementById('valDynamicSs').textContent = `${sliders.dynamicSs.value}%`;
    document.getElementById('valTailCap').textContent = `${sliders.tailCap.value}%`;

    const pools = DATA.simulation_pools;
    const base = DATA.executive_summary;

    const gainInel = pools.recoverable_inelastic_leakage * pInel;
    const gainEarly = pools.early_markdown_margin_pool * pEarly * 0.55;
    const gainStockout = pools.ab_stockout_margin_pool * pSs * 0.78;
    const freedCapital = pools.slow_tail_capital_pool * pTail * 0.65;
    const holdingSaved = freedCapital * 0.22;

    const totalMarginGain = gainInel + gainEarly + gainStockout + holdingSaved;
    const projMargin = base.total_gross_margin + totalMarginGain;
    const projRev = base.total_net_revenue + gainInel + gainEarly + (gainStockout / 0.55);
    const projGmPct = (projMargin / projRev) * 100;
    const bpsLift = (projGmPct - base.gross_margin_pct) * 100;

    document.getElementById('simKpiResults').innerHTML = `
      <div class="sim-kpi-box">
        <span>Projected Annual Margin Uplift</span>
        <strong>+${fmtCrL(totalMarginGain)}</strong>
      </div>
      <div class="sim-kpi-box blue">
        <span>New Gross Margin % (+${Math.round(bpsLift)} bps)</span>
        <strong>${projGmPct.toFixed(2)}%</strong>
      </div>
      <div class="sim-kpi-box">
        <span>Working Capital Freed (CY/CZ)</span>
        <strong>${fmtCrL(freedCapital)}</strong>
      </div>
    `;

    // SVG Bridge Comparison
    const bars = [
      { label: 'Baseline Margin', val: base.total_gross_margin, color: '#64748b' },
      { label: '+Inelastic Cap', val: gainInel, color: '#2563eb' },
      { label: '+Early Markdown', val: gainEarly, color: '#3b82f6' },
      { label: '+Dynamic SS', val: gainStockout, color: '#10b981' },
      { label: 'Target Margin', val: projMargin, color: '#059669' }
    ];
    const W = 560, H = 200, padL = 40, padR = 16, padT = 24, padB = 34;
    const plotW = W - padL - padR, plotH = H - padT - padB;
    const maxV = projMargin * 1.14;
    const slot = plotW / bars.length, bw = slot * 0.54;

    const svgBars = bars.map((b, i) => {
      const x = padL + i * slot + (slot - bw) / 2;
      const h = Math.max((b.val / maxV) * plotH, 4);
      const y = padT + plotH - h;
      return `
        <rect x="${x}" y="${y}" width="${bw}" height="${h}" rx="4" fill="${b.color}" />
        <text x="${x + bw / 2}" y="${y - 6}" text-anchor="middle" font-size="11" font-weight="700" fill="#0f172a">${fmtCrL(b.val)}</text>
        <text x="${x + bw / 2}" y="${H - 12}" text-anchor="middle" font-size="10.5" fill="#475569">${b.label}</text>
      `;
    }).join('');
    document.getElementById('chartSimulatorBridge').innerHTML = `<svg viewBox="0 0 ${W} ${H}">${svgBars}</svg>`;
  }

  Object.values(sliders).forEach((s) => s.addEventListener('input', renderSimulator));

  function renderMarkdownTables() {
    document.getElementById('tableMarkdownTiers').innerHTML = `
      <table>
        <thead>
          <tr>
            <th>Markdown Tier</th>
            <th>Elasticity</th>
            <th class="num">Gross Units</th>
            <th class="num">MD Erosion</th>
            <th class="num">Avg Disc %</th>
            <th class="num">Realized GM %</th>
          </tr>
        </thead>
        <tbody>
          ${DATA.markdown_tiers.map((r) => `
            <tr>
              <td><strong>${r.markdown_tier}</strong></td>
              <td>${r.price_elasticity_band}</td>
              <td class="num">${fmtNum(r.gross_units)}</td>
              <td class="num">${fmtCrL(r.discount_erosion)}</td>
              <td class="num">${r.avg_discount_pct.toFixed(1)}%</td>
              <td class="num"><span class="badge ${r.realized_margin_pct >= 52 ? 'badge-good' : r.realized_margin_pct >= 44 ? 'badge-warn' : 'badge-bad'}">${r.realized_margin_pct.toFixed(1)}%</span></td>
            </tr>
          `).join('')}
        </tbody>
      </table>
    `;

    document.getElementById('tableInelasticLeakage').innerHTML = `
      <table>
        <thead>
          <tr>
            <th>SKU</th>
            <th>Article</th>
            <th>Category</th>
            <th class="num">Over-Disc Units</th>
            <th class="num">Avoidable Leakage</th>
            <th class="num">Realized GM %</th>
          </tr>
        </thead>
        <tbody>
          ${DATA.inelastic_leakage.map((r) => `
            <tr>
              <td><code>${r.sku_id}</code></td>
              <td><strong>${r.sku_name}</strong></td>
              <td>${r.category}</td>
              <td class="num">${fmtNum(r.over_discounted_units)}</td>
              <td class="num"><span class="badge badge-bad">${fmtCrL(r.avoidable_markdown_leakage)}</span></td>
              <td class="num">${r.realized_margin_pct.toFixed(1)}%</td>
            </tr>
          `).join('')}
        </tbody>
      </table>
    `;
  }

  // --------------------------------------------------------------------------
  // TAB 4: VENDOR OTIF & STO REBALANCING
  // --------------------------------------------------------------------------
  function renderSupplyChainTab() {
    const vends = DATA.vendor_scorecard;
    const W = 560, rowH = 38, padL = 175, padR = 90, H = vends.length * rowH + 34;
    const plotW = W - padL - padR;

    const svgRows = vends.map((v, i) => {
      const y = 20 + i * rowH;
      const wOtif = (v.otif_pct / 100) * plotW;
      const col = v.otif_pct >= 88 ? '#059669' : v.otif_pct >= 72 ? '#2563eb' : '#dc2626';
      return `
        <text x="${padL - 8}" y="${y + 15}" text-anchor="end" font-size="11.5" font-weight="600" fill="#1e293b">${v.vendor_name}</text>
        <rect x="${padL}" y="${y + 3}" width="${plotW}" height="16" rx="4" fill="#f1f5f9" />
        <rect class="v-bar" data-idx="${i}" x="${padL}" y="${y + 3}" width="${wOtif}" height="16" rx="4" fill="${col}" />
        <text x="${padL + plotW + 8}" y="${y + 15}" font-size="11" font-weight="700" fill="#0f172a">${v.otif_pct.toFixed(1)}% (${fmtCrL(v.attributable_lost_revenue)})</text>
      `;
    }).join('');
    const vChart = document.getElementById('chartVendorOtif');
    vChart.innerHTML = `<svg viewBox="0 0 ${W} ${H}">
      <text x="${padL}" y="12" font-size="10.5" fill="#64748b">Bar = OTIF % • Label = OTIF % (Attributable Stockout Lost Revenue)</text>
      ${svgRows}
    </svg>`;
    vChart.querySelectorAll('.v-bar').forEach((el) => {
      const v = vends[Number(el.dataset.idx)];
      el.addEventListener('mousemove', (e) => {
        showTooltip(e, `<strong>${v.vendor_name} (${v.vendor_id})</strong><br/>OTIF: ${v.otif_pct}% (On-Time ${v.on_time_pct}% • In-Full ${v.in_full_pct}%)<br/>Avg Delay: +${v.avg_delay_days} days<br/>Lost Revenue: ${fmtCrL(v.attributable_lost_revenue)}`);
      });
      el.addEventListener('mouseleave', hideTooltip);
    });

    document.getElementById('tableVendorScorecard').innerHTML = `
      <table>
        <thead>
          <tr>
            <th>Vendor</th>
            <th>Tier</th>
            <th class="num">POs</th>
            <th class="num">Lead (Contract → Actual)</th>
            <th class="num">OTIF %</th>
            <th class="num">Stockout Loss</th>
          </tr>
        </thead>
        <tbody>
          ${vends.map((v) => `
            <tr>
              <td><strong>${v.vendor_name}</strong><br/><small style="color:#64748b">${v.vendor_city} • SAP ${v.sap_lifnr}</small></td>
              <td><span class="badge ${v.reliability_tier === 'Strategic-A' ? 'badge-good' : v.reliability_tier === 'Standard-B' ? 'badge-info' : 'badge-bad'}">${v.reliability_tier}</span></td>
              <td class="num">${fmtNum(v.total_pos)}</td>
              <td class="num">${v.contracted_lead_days}d → ${v.avg_actual_lead_days}d</td>
              <td class="num"><strong>${v.otif_pct.toFixed(1)}%</strong></td>
              <td class="num">${fmtCrL(v.attributable_lost_revenue)}</td>
            </tr>
          `).join('')}
        </tbody>
      </table>
    `;

    const stos = DATA.sto_rebalancing;
    const totalStoUplift = stos.reduce((s, r) => s + r.estimated_margin_uplift, 0);
    document.getElementById('stoSummaryBadge').textContent =
      `Top ${stos.length} STO Transfers • +${fmtCrL(totalStoUplift)} Margin Uplift`;

    document.getElementById('tableStoRebalancing').innerHTML = `
      <table>
        <thead>
          <tr>
            <th>SKU</th>
            <th>Article</th>
            <th>Donor Store (Excess Cover)</th>
            <th class="num">Donor WOC</th>
            <th>Receiver Store (Stockout Risk)</th>
            <th class="num">Receiver WOC</th>
            <th class="num">Transfer Qty</th>
            <th class="num">Est. Margin Uplift</th>
          </tr>
        </thead>
        <tbody>
          ${stos.map((s) => `
            <tr>
              <td><code>${s.sku_id}</code></td>
              <td><strong>${s.sku_name}</strong></td>
              <td>${s.donor_store_name} <small>(${s.donor_channel})</small></td>
              <td class="num"><span class="badge badge-warn">${s.donor_woc}w</span></td>
              <td>${s.receiver_store_name} <small>(${s.receiver_channel})</small></td>
              <td class="num"><span class="badge badge-bad">${s.receiver_woc}w</span></td>
              <td class="num"><strong>${s.recommended_transfer_units} u</strong></td>
              <td class="num"><span class="badge badge-good">+${fmtCrL(s.estimated_margin_uplift)}</span></td>
            </tr>
          `).join('')}
        </tbody>
      </table>
    `;
  }

  // --------------------------------------------------------------------------
  // TAB 5: SAP ARCHITECTURE & SQL EXPLORER
  // --------------------------------------------------------------------------
  function renderArchitectureTab() {
    document.getElementById('lineageDiagram').innerHTML = `
      <svg viewBox="0 0 980 280">
        <defs>
          <marker id="arrow" markerWidth="8" markerHeight="8" refX="7" refY="3" orient="auto">
            <path d="M0,0 L0,6 L8,3 z" fill="#64748b" />
          </marker>
        </defs>
        <!-- Layer Headers -->
        <text x="115" y="20" text-anchor="middle" font-size="12" font-weight="700" fill="#475569">1. SAP S/4HANA SOURCES</text>
        <text x="415" y="20" text-anchor="middle" font-size="12" font-weight="700" fill="#475569">2. BW/4HANA STAR SCHEMA (SQLite DW)</text>
        <text x="725" y="20" text-anchor="middle" font-size="12" font-weight="700" fill="#475569">3. ANALYTICAL SQL VIEWS</text>
        <text x="910" y="20" text-anchor="middle" font-size="12" font-weight="700" fill="#475569">4. BI ACTION</text>

        <!-- Sources -->
        <rect x="20" y="38" width="190" height="44" rx="7" fill="#eff6ff" stroke="#93c5fd" />
        <text x="115" y="57" text-anchor="middle" font-size="11.5" font-weight="700" fill="#1e3a8a">MARA / T001W / LFA1</text>
        <text x="115" y="73" text-anchor="middle" font-size="10.5" fill="#475569">Article, Plant &amp; Vendor Master</text>

        <rect x="20" y="96" width="190" height="44" rx="7" fill="#eff6ff" stroke="#93c5fd" />
        <text x="115" y="115" text-anchor="middle" font-size="11.5" font-weight="700" fill="#1e3a8a">VBRK / VBRP / POSDM</text>
        <text x="115" y="131" text-anchor="middle" font-size="10.5" fill="#475569">Billing, Discounts &amp; Returns</text>

        <rect x="20" y="154" width="190" height="44" rx="7" fill="#eff6ff" stroke="#93c5fd" />
        <text x="115" y="173" text-anchor="middle" font-size="11.5" font-weight="700" fill="#1e3a8a">MARD / MCHB</text>
        <text x="115" y="189" text-anchor="middle" font-size="10.5" fill="#475569">Weekly Site Stock &amp; Stockouts</text>

        <rect x="20" y="212" width="190" height="44" rx="7" fill="#eff6ff" stroke="#93c5fd" />
        <text x="115" y="231" text-anchor="middle" font-size="11.5" font-weight="700" fill="#1e3a8a">EKKO / EKPO / MSEG</text>
        <text x="115" y="247" text-anchor="middle" font-size="10.5" fill="#475569">Purchase Orders &amp; GRN OTIF</text>

        <!-- Star Schema -->
        <rect x="295" y="38" width="240" height="58" rx="7" fill="#ecfdf5" stroke="#6ee7b7" />
        <text x="415" y="59" text-anchor="middle" font-size="12" font-weight="700" fill="#065f46">Conformed Dimensions</text>
        <text x="415" y="77" text-anchor="middle" font-size="10.5" fill="#334155">dim_date • dim_product • dim_store • dim_vendor</text>

        <rect x="295" y="112" width="240" height="44" rx="7" fill="#f8fafc" stroke="#94a3b8" />
        <text x="415" y="132" text-anchor="middle" font-size="11.5" font-weight="700" fill="#0f172a">fact_sales (${fmtNum(DATA.meta.sales_rows)} rows)</text>
        <text x="415" y="147" text-anchor="middle" font-size="10.5" fill="#475569">Net Rev, Markdown Erosion, Returns, GM</text>

        <rect x="295" y="168" width="240" height="44" rx="7" fill="#f8fafc" stroke="#94a3b8" />
        <text x="415" y="188" text-anchor="middle" font-size="11.5" font-weight="700" fill="#0f172a">fact_inventory_weekly (${fmtNum(DATA.meta.inventory_rows)} rows)</text>
        <text x="415" y="203" text-anchor="middle" font-size="10.5" fill="#475569">Stock Balances, WOC, Lost Sales</text>

        <rect x="295" y="224" width="240" height="40" rx="7" fill="#f8fafc" stroke="#94a3b8" />
        <text x="415" y="242" text-anchor="middle" font-size="11.5" font-weight="700" fill="#0f172a">fact_purchase_orders (${fmtNum(DATA.meta.po_rows)} rows)</text>
        <text x="415" y="256" text-anchor="middle" font-size="10.5" fill="#475569">Lead Time Variance &amp; OTIF Flags</text>

        <!-- Analytical Views -->
        <rect x="610" y="46" width="225" height="42" rx="7" fill="#fffbeb" stroke="#fcd34d" />
        <text x="722" y="65" text-anchor="middle" font-size="11.5" font-weight="700" fill="#92400e">vw_abc_xyz_matrix</text>
        <text x="722" y="80" text-anchor="middle" font-size="10.5" fill="#475569">Pareto Window + CV Volatility</text>

        <rect x="610" y="102" width="225" height="42" rx="7" fill="#fffbeb" stroke="#fcd34d" />
        <text x="722" y="121" text-anchor="middle" font-size="11.5" font-weight="700" fill="#92400e">vw_inelastic_discount_leakage</text>
        <text x="722" y="136" text-anchor="middle" font-size="10.5" fill="#475569">Price Elasticity vs Markdown Band</text>

        <rect x="610" y="158" width="225" height="42" rx="7" fill="#fffbeb" stroke="#fcd34d" />
        <text x="722" y="177" text-anchor="middle" font-size="11.5" font-weight="700" fill="#92400e">vw_dynamic_safety_stock</text>
        <text x="722" y="192" text-anchor="middle" font-size="10.5" fill="#475569">Z * sqrt(L*Var(D) + D^2*Var(L))</text>

        <rect x="610" y="214" width="225" height="42" rx="7" fill="#fffbeb" stroke="#fcd34d" />
        <text x="722" y="233" text-anchor="middle" font-size="11.5" font-weight="700" fill="#92400e">vw_sto_rebalancing_candidates</text>
        <text x="722" y="248" text-anchor="middle" font-size="10.5" fill="#475569">Donor Excess -> Receiver Stockout</text>

        <!-- BI Action -->
        <rect x="860" y="75" width="105" height="146" rx="9" fill="#0f172a" />
        <text x="912" y="118" text-anchor="middle" font-size="12" font-weight="700" fill="#ffffff">Executive</text>
        <text x="912" y="135" text-anchor="middle" font-size="12" font-weight="700" fill="#ffffff">BI Cockpit</text>
        <text x="912" y="160" text-anchor="middle" font-size="10.5" fill="#93c5fd">What-If</text>
        <text x="912" y="175" text-anchor="middle" font-size="10.5" fill="#93c5fd">Simulator</text>
        <text x="912" y="196" text-anchor="middle" font-size="10.5" fill="#6ee7b7">&amp; STO Plan</text>

        <!-- Arrows -->
        <line x1="210" y1="60" x2="290" y2="66" stroke="#64748b" stroke-width="1.5" marker-end="url(#arrow)" />
        <line x1="210" y1="118" x2="290" y2="134" stroke="#64748b" stroke-width="1.5" marker-end="url(#arrow)" />
        <line x1="210" y1="176" x2="290" y2="190" stroke="#64748b" stroke-width="1.5" marker-end="url(#arrow)" />
        <line x1="210" y1="234" x2="290" y2="244" stroke="#64748b" stroke-width="1.5" marker-end="url(#arrow)" />

        <line x1="535" y1="134" x2="605" y2="67" stroke="#64748b" stroke-width="1.5" marker-end="url(#arrow)" />
        <line x1="535" y1="134" x2="605" y2="123" stroke="#64748b" stroke-width="1.5" marker-end="url(#arrow)" />
        <line x1="535" y1="190" x2="605" y2="179" stroke="#64748b" stroke-width="1.5" marker-end="url(#arrow)" />
        <line x1="535" y1="244" x2="605" y2="235" stroke="#64748b" stroke-width="1.5" marker-end="url(#arrow)" />

        <line x1="835" y1="148" x2="856" y2="148" stroke="#64748b" stroke-width="1.5" marker-end="url(#arrow)" />
      </svg>
    `;

    const snippets = {
      abc_xyz: {
        label: '03_abc_xyz_segmentation.sql',
        sql: `-- Pareto Revenue Cumulative Share + Weekly Demand Coefficient of Variation (CV)\nWITH abc_ranked AS (\n    SELECT\n        s.sku_id, s.net_revenue, v.avg_weekly_demand, v.stdev_weekly_demand,\n        ROUND(v.stdev_weekly_demand / NULLIF(v.avg_weekly_demand, 0), 3) AS demand_cv,\n        SUM(s.net_revenue) OVER (ORDER BY s.net_revenue DESC)\n            * 1.0 / NULLIF(SUM(s.net_revenue) OVER (), 0) AS cum_rev_share\n    FROM sku_sales s\n    JOIN sku_volatility v ON s.sku_id = v.sku_id\n)\nSELECT\n    sku_id,\n    CASE WHEN cum_rev_share <= 0.80 THEN 'A' WHEN cum_rev_share <= 0.95 THEN 'B' ELSE 'C' END AS abc_class,\n    CASE WHEN demand_cv <= 0.25 THEN 'X' WHEN demand_cv <= 0.52 THEN 'Y' ELSE 'Z' END AS xyz_class\nFROM abc_ranked;`
      },
      markdown: {
        label: '04_markdown_margin_erosion.sql',
        sql: `-- Detect Core / Price-Inelastic SKUs Hit by Avoidable >15% Blanket Markdowns\nSELECT\n    p.sku_id, p.sku_name, p.category,\n    SUM(CASE WHEN f.discount_pct > 15.0 THEN f.units_sold ELSE 0 END) AS over_discounted_units,\n    ROUND(SUM(CASE WHEN f.discount_pct > 15.0 THEN f.discount_amount ELSE 0 END), 2) AS avoidable_markdown_leakage,\n    ROUND(100.0 * SUM(f.gross_margin) / NULLIF(SUM(f.net_revenue), 0), 2) AS realized_margin_pct\nFROM fact_sales f\nJOIN dim_product p ON f.sku_id = p.sku_id\nWHERE p.price_elasticity_band = 'Inelastic' OR p.seasonality_profile = 'Core-Evergreen'\nGROUP BY p.sku_id\nHAVING avoidable_markdown_leakage > 0\nORDER BY avoidable_markdown_leakage DESC;`
      },
      safety_stock: {
        label: '05_vendor_otif_safety_stock.sql',
        sql: `-- Dynamic Safety Stock Incorporating Both Demand & Supplier Lead-Time Variance\n-- SS = Z_service * SQRT(AvgLeadTime * Var(DailyDemand) + Avg(DailyDemand)^2 * Var(LeadTime))\nSELECT\n    a.sku_id, a.abc_xyz_segment,\n    ROUND(d.current_static_ss_network, 0) AS current_static_ss,\n    ROUND(\n        (CASE a.abc_class WHEN 'A' THEN 2.05 WHEN 'B' THEN 1.65 ELSE 1.28 END)\n        * SQRT(\n            vl.avg_lead_days * (d.stdev_daily_demand * d.stdev_daily_demand)\n            + (d.avg_daily_demand * d.avg_daily_demand) * (vl.stdev_lead_days * vl.stdev_lead_days)\n        ), 0\n    ) AS recommended_dynamic_ss\nFROM vw_sku_abc_xyz a\nJOIN sku_daily_demand d ON a.sku_id = d.sku_id\nJOIN vendor_lead vl     ON a.primary_vendor_id = vl.vendor_id;`
      },
      sto: {
        label: '06_store_transfer_rebalancing.sql',
        sql: `-- Match Overstocked Donor Stores (>= 9 WOC) to Stockout Receiver Stores (<= 4 WOC)\nSELECT\n    d.sku_id, d.store_name AS donor_store, d.weeks_of_cover AS donor_woc,\n    r.store_name AS receiver_store, r.weeks_of_cover AS receiver_woc,\n    CAST(MIN(\n        MAX(0, d.latest_closing_stock - ROUND(d.avg_weekly_demand * 6.0)),\n        MAX(0, ROUND(r.avg_weekly_demand * 4.5) - r.latest_closing_stock)\n    ) AS INTEGER) AS recommended_transfer_units\nFROM donors d\nJOIN receivers r ON d.sku_id = r.sku_id AND d.store_id <> r.store_id\nORDER BY estimated_margin_uplift DESC;`
      }
    };

    const tabBox = document.getElementById('sqlTabButtons');
    tabBox.innerHTML = Object.entries(snippets).map(([k, v]) =>
      `<button type="button" class="sql-tab-btn ${state.activeSqlKey === k ? 'active' : ''}" data-key="${k}">${v.label}</button>`
    ).join('');
    document.getElementById('sqlCodeDisplay').textContent = snippets[state.activeSqlKey].sql;

    tabBox.querySelectorAll('.sql-tab-btn').forEach((btn) => {
      btn.addEventListener('click', () => {
        state.activeSqlKey = btn.dataset.key;
        renderArchitectureTab();
      });
    });
  }

  // Initial render across all tabs
  renderOverview();
  renderAbcXyzTab();
  renderSimulator();
  renderMarkdownTables();
  renderSupplyChainTab();
  renderArchitectureTab();
})();
