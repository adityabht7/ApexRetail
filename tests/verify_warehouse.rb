#!/usr/bin/env ruby
# frozen_string_literal: true

# ==============================================================================
# Automated Verification Suite:
#   1. SQLite Foreign Key & Accounting Invariants
#   2. Analytical View Completeness & Sanity Bounds
#   3. Cross-Check Dashboard Payload JSON vs. Live SQLite Views
#   4. JavaScript Dashboard Execution Smoke Test via macOS JavaScriptCore (jsc)
# ==============================================================================

require 'json'

ROOT_DIR = File.expand_path('..', __dir__)
DB_PATH  = File.join(ROOT_DIR, 'data', 'retail_dw.db')
JSON_PATH = File.join(ROOT_DIR, 'data', 'processed', 'analytics_summary.json')
DASH_DATA_JS = File.join(ROOT_DIR, 'dashboard', 'data', 'analytics_payload.js')
DASH_APP_JS  = File.join(ROOT_DIR, 'dashboard', 'app.js')

def assert_true(cond, msg)
  raise "ASSERTION FAILED: #{msg}" unless cond
  puts "[PASS] #{msg}"
end

def sql_json(sql)
  raw = `sqlite3 -json #{DB_PATH} "#{sql.gsub('"', '\"')}"`
  raise "SQL error: #{sql}" unless $?.success?
  raw.strip.empty? ? [] : JSON.parse(raw)
end

# 1. Foreign Key & Row Accounting Invariants
fk_rows = sql_json('PRAGMA foreign_key_check;')
assert_true(fk_rows.empty?, 'Zero foreign key violations across star schema')

inv_inv = sql_json(<<~SQL).first
  SELECT
    SUM(CASE WHEN opening_stock + receipts_units - sold_units <> closing_stock THEN 1 ELSE 0 END) AS bad_stock,
    SUM(sold_units) AS inv_sold,
    (SELECT SUM(units_sold) FROM fact_sales) AS sales_sold
  FROM fact_inventory_weekly;
SQL
assert_true(inv_inv['bad_stock'] == 0, 'Every weekly inventory snapshot satisfies opening + receipts - sold == closing')
assert_true(inv_inv['inv_sold'] == inv_inv['sales_sold'], 'fact_inventory_weekly sold_units equals fact_sales units_sold')

# 2. Analytical Views Sanity & Coverage
exec_kpi = sql_json('SELECT * FROM vw_executive_summary;').first
assert_true(exec_kpi['gross_margin_pct'] > 45.0 && exec_kpi['gross_margin_pct'] < 65.0,
            "Gross Margin % in realistic apparel range (#{exec_kpi['gross_margin_pct']}%)")
assert_true(exec_kpi['sell_through_pct'] > 70.0 && exec_kpi['sell_through_pct'] <= 100.0,
            "Sell-Through % strictly bounded (0..100]: #{exec_kpi['sell_through_pct']}%")
assert_true(exec_kpi['inventory_turnover_x'] > 4.0 && exec_kpi['inventory_turnover_x'] < 10.0,
            "Inventory Turnover realistic: #{exec_kpi['inventory_turnover_x']}x")

matrix = sql_json('SELECT * FROM vw_abc_xyz_matrix;')
assert_true(matrix.size == 9, "All 9 ABC-XYZ matrix segments populated (#{matrix.size}/9)")

total_abc_skus = matrix.sum { |r| r['sku_count'] }
assert_true(total_abc_skus == 90, "ABC-XYZ matrix covers all 90 SKUs (#{total_abc_skus})")

vendors = sql_json('SELECT * FROM vw_vendor_otif_scorecard;')
assert_true(vendors.size == 8 && vendors.all? { |v| v['otif_pct'].between?(0, 100) },
            'All 8 vendors scored with valid OTIF %')

stos = sql_json('SELECT * FROM vw_sto_rebalancing_candidates;')
assert_true(stos.size >= 20 && stos.all? { |s| s['recommended_transfer_units'] > 0 && s['estimated_margin_uplift'] > 0 },
            "STO rebalancing identifies #{stos.size} positive-uplift transfers")

# 3. JSON Payload Parity Check
payload = JSON.parse(File.read(JSON_PATH))
assert_true((payload['executive_summary']['total_net_revenue'] - exec_kpi['total_net_revenue']).abs < 0.01,
            'Exported JSON net revenue matches SQLite vw_executive_summary identically')

cube_rev = payload['cube_monthly_channel_category'].sum { |r| r['net_revenue'] }
assert_true((cube_rev - exec_kpi['total_net_revenue']).abs < 1.0,
            'Dashboard multi-dimensional cube sum reconciles to exact total_net_revenue')

# 4. Dashboard JS Execution Smoke Test via JavaScriptCore (jsc)
jsc_path = '/System/Library/Frameworks/JavaScriptCore.framework/Versions/Current/Helpers/jsc'
assert_true(File.exist?(jsc_path), 'JavaScriptCore (jsc) runtime available')

harness_code = <<~JS
  var window = { innerWidth: 1400, innerHeight: 900 };
  var fakeNodes = {};
  function makeNode(id) {
    if (!fakeNodes[id]) {
      fakeNodes[id] = {
        id: id, textContent: '', innerHTML: '', value: id.indexOf('filter') === 0 ? 'ALL' : '80',
        hidden: true, style: {}, dataset: {}, classList: { add: function(){}, remove: function(){} },
        addEventListener: function(){}, querySelectorAll: function(){ return []; }
      };
    }
    return fakeNodes[id];
  }
  var document = {
    body: makeNode('body'),
    getElementById: function(id) { return makeNode(id); },
    querySelectorAll: function() { return []; }
  };
JS

harness_file = File.join(ROOT_DIR, 'data', 'processed', '_jsc_test_harness.js')
File.write(harness_file, harness_code + "\n" + File.read(DASH_DATA_JS) + "\n" + File.read(DASH_APP_JS))
jsc_out = `#{jsc_path} #{harness_file} 2>&1`
jsc_ok = $?.success?
File.delete(harness_file) if File.exist?(harness_file)
assert_true(jsc_ok, "Dashboard app.js + analytics_payload.js execute cleanly in JS engine#{jsc_ok ? '' : ': ' + jsc_out}")

puts "\nALL VERIFICATION TESTS PASSED."
