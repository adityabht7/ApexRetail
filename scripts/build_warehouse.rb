#!/usr/bin/env ruby
# frozen_string_literal: true

# ==============================================================================
# ApexRetail Insights - Deterministic SAP S/4HANA Retail Data Generator & ETL
# Generates raw ERP-aligned CSV extracts, loads SQLite Star Schema, executes all
# SQL analytical models, validates accounting invariants, and exports BI JSON/JS.
# ==============================================================================

require 'csv'
require 'date'
require 'fileutils'
require 'json'

ROOT_DIR      = File.expand_path('..', __dir__)
RAW_DIR       = File.join(ROOT_DIR, 'data', 'raw')
PROCESSED_DIR = File.join(ROOT_DIR, 'data', 'processed')
DB_PATH       = File.join(ROOT_DIR, 'data', 'retail_dw.db')
SQL_DIR       = File.join(ROOT_DIR, 'sql')
DASH_DATA_DIR = File.join(ROOT_DIR, 'dashboard', 'data')

FileUtils.mkdir_p(RAW_DIR)
FileUtils.mkdir_p(PROCESSED_DIR)
FileUtils.mkdir_p(DASH_DATA_DIR)

RNG = Random.new(20261127)

# Deterministic Gaussian helper (Box-Muller)
def rand_normal(mean, sd)
  u1 = [RNG.rand, 1e-9].max
  u2 = RNG.rand
  z = Math.sqrt(-2.0 * Math.log(u1)) * Math.cos(2.0 * Math::PI * u2)
  mean + z * sd
end

def clamp(val, min_v, max_v)
  [[val, min_v].max, max_v].min
end

# ------------------------------------------------------------------------------
# 1. Build Dimensions
# ------------------------------------------------------------------------------

# 1a. dim_date: FY 2025-26 (2025-04-01 to 2026-03-31 -> 365 days, 52 retail weeks)
fy_start = Date.new(2025, 4, 1)
fy_end   = Date.new(2026, 3, 31)

dim_dates = []
(fy_start..fy_end).each do |d|
  day_idx = (d - fy_start).to_i
  week_num = clamp((day_idx / 7) + 1, 1, 52)
  week_start = fy_start + ((week_num - 1) * 7)
  case d.month
  when 4, 5, 6
    fq = 'Q1-SS'
    season = 'Spring/Summer'
  when 7, 8, 9
    fq = 'Q2-MON'
    season = 'Monsoon'
  when 10, 11, 12
    fq = 'Q3-FEST'
    season = 'Festive/AW'
  else
    fq = 'Q4-EOSS'
    season = 'Winter/EOSS'
  end
  is_promo = (23..25).include?(week_num) || (29..33).include?(week_num) || (41..46).include?(week_num) ? 1 : 0
  dim_dates << {
    date_key: d.strftime('%Y%m%d').to_i,
    full_date: d.strftime('%Y-%m-%d'),
    year_num: d.year,
    month_num: d.month,
    month_label: d.strftime('%Y-%m'),
    fiscal_quarter: fq,
    week_num: week_num,
    week_start_date: week_start.strftime('%Y-%m-%d'),
    season_name: season,
    is_promo_peak: is_promo
  }
end

# Week lookup (week_num 1..52 -> end date & representative quarter/date_key)
week_meta = {}
(1..52).each do |w|
  w_dates = dim_dates.select { |r| r[:week_num] == w }
  mid = w_dates[w_dates.length / 2]
  week_meta[w] = {
    week_end_date: w_dates.last[:full_date],
    fiscal_quarter: mid[:fiscal_quarter],
    season_name: mid[:season_name],
    dates: w_dates
  }
end

# 1b. dim_store (SAP T001W)
dim_stores = [
  { store_id: 'STR-01', sap_plant_code: 'IN01', store_name: 'Bengaluru Indiranagar Flagship',     city: 'Bengaluru',          region: 'South', channel_type: 'Flagship',    city_tier: 'Tier-1',  store_sqft: 9500 },
  { store_id: 'STR-02', sap_plant_code: 'IN02', store_name: 'Mumbai Bandra Flagship',             city: 'Mumbai',             region: 'West',  channel_type: 'Flagship',    city_tier: 'Tier-1',  store_sqft: 10200 },
  { store_id: 'STR-03', sap_plant_code: 'IN03', store_name: 'Delhi Connaught Place Flagship',     city: 'New Delhi',          region: 'North', channel_type: 'Flagship',    city_tier: 'Tier-1',  store_sqft: 9800 },
  { store_id: 'STR-04', sap_plant_code: 'IN04', store_name: 'Chennai Express Avenue',             city: 'Chennai',            region: 'South', channel_type: 'Mall Retail', city_tier: 'Tier-1',  store_sqft: 5200 },
  { store_id: 'STR-05', sap_plant_code: 'IN05', store_name: 'Kochi Lulu Mall',                    city: 'Kochi',              region: 'South', channel_type: 'Mall Retail', city_tier: 'Tier-2',  store_sqft: 4600 },
  { store_id: 'STR-06', sap_plant_code: 'IN06', store_name: 'Thiruvananthapuram Mall Travancore', city: 'Thiruvananthapuram', region: 'South', channel_type: 'Mall Retail', city_tier: 'Tier-2',  store_sqft: 4100 },
  { store_id: 'STR-07', sap_plant_code: 'IN07', store_name: 'Pune Phoenix Marketcity',            city: 'Pune',               region: 'West',  channel_type: 'Mall Retail', city_tier: 'Tier-1',  store_sqft: 5400 },
  { store_id: 'STR-08', sap_plant_code: 'IN08', store_name: 'Ahmedabad Palladium Mall',           city: 'Ahmedabad',          region: 'West',  channel_type: 'Mall Retail', city_tier: 'Tier-2',  store_sqft: 4400 },
  { store_id: 'STR-09', sap_plant_code: 'IN09', store_name: 'Gurugram Ambience Mall',             city: 'Gurugram',           region: 'North', channel_type: 'Mall Retail', city_tier: 'Tier-1',  store_sqft: 5600 },
  { store_id: 'STR-10', sap_plant_code: 'IN10', store_name: 'Jaipur World Trade Park',            city: 'Jaipur',             region: 'North', channel_type: 'Mall Retail', city_tier: 'Tier-2',  store_sqft: 4200 },
  { store_id: 'STR-11', sap_plant_code: 'IN11', store_name: 'Bengaluru Hosur Outlet',             city: 'Bengaluru',          region: 'South', channel_type: 'Outlet',      city_tier: 'Tier-2',  store_sqft: 6000 },
  { store_id: 'STR-12', sap_plant_code: 'IN12', store_name: 'Noida GIP Clearance Outlet',         city: 'Noida',              region: 'North', channel_type: 'Outlet',      city_tier: 'Tier-2',  store_sqft: 5800 },
  { store_id: 'STR-13', sap_plant_code: 'IN13', store_name: 'West-South E-Com Fulfillment Hub',   city: 'Bhiwandi',           region: 'West',  channel_type: 'E-Commerce',  city_tier: 'Digital', store_sqft: 24000 },
  { store_id: 'STR-14', sap_plant_code: 'IN14', store_name: 'North-East E-Com Fulfillment Hub',   city: 'Gurugram',           region: 'North', channel_type: 'E-Commerce',  city_tier: 'Digital', store_sqft: 22000 }
]

# 1c. dim_vendor (SAP LFA1)
dim_vendors = [
  { vendor_id: 'VND-01', sap_lifnr: '0000100001', vendor_name: 'Arvind Textile Mills',       vendor_city: 'Ahmedabad', specialty_category: 'Denim & Casuals',        contracted_lead_days: 10, reliability_tier: 'Strategic-A', ot_prob: 0.96, if_prob: 0.98, delay_mean: 1.5, delay_sd: 1.0 },
  { vendor_id: 'VND-02', sap_lifnr: '0000100002', vendor_name: 'Raymond Apparel Craft',      vendor_city: 'Mumbai',    specialty_category: 'Formal & Workwear',      contracted_lead_days: 12, reliability_tier: 'Strategic-A', ot_prob: 0.94, if_prob: 0.97, delay_mean: 2.0, delay_sd: 1.2 },
  { vendor_id: 'VND-03', sap_lifnr: '0000100003', vendor_name: 'Tiruppur Knitwear Exports',  vendor_city: 'Tiruppur',  specialty_category: 'Athleisure',             contracted_lead_days: 11, reliability_tier: 'Standard-B',  ot_prob: 0.85, if_prob: 0.93, delay_mean: 3.5, delay_sd: 2.0 },
  { vendor_id: 'VND-04', sap_lifnr: '0000100004', vendor_name: 'Surat Heritage Looms',       vendor_city: 'Surat',     specialty_category: 'Ethnic & Festive',       contracted_lead_days: 14, reliability_tier: 'At-Risk-C',   ot_prob: 0.61, if_prob: 0.84, delay_mean: 7.5, delay_sd: 3.2 },
  { vendor_id: 'VND-05', sap_lifnr: '0000100005', vendor_name: 'Agra Footwear Guild',        vendor_city: 'Agra',      specialty_category: 'Footwear & Accessories', contracted_lead_days: 15, reliability_tier: 'At-Risk-C',   ot_prob: 0.64, if_prob: 0.85, delay_mean: 6.8, delay_sd: 3.0 },
  { vendor_id: 'VND-06', sap_lifnr: '0000100006', vendor_name: 'Bengaluru Activewear Co.',   vendor_city: 'Bengaluru', specialty_category: 'Athleisure',             contracted_lead_days: 9,  reliability_tier: 'Strategic-A', ot_prob: 0.96, if_prob: 0.98, delay_mean: 1.5, delay_sd: 1.0 },
  { vendor_id: 'VND-07', sap_lifnr: '0000100007', vendor_name: 'Jaipur Artisan Studio',      vendor_city: 'Jaipur',    specialty_category: 'Ethnic & Festive',       contracted_lead_days: 13, reliability_tier: 'Standard-B',  ot_prob: 0.83, if_prob: 0.92, delay_mean: 4.0, delay_sd: 2.1 },
  { vendor_id: 'VND-08', sap_lifnr: '0000100008', vendor_name: 'Ludhiana Denim & Basics',    vendor_city: 'Ludhiana',  specialty_category: 'Denim & Casuals',        contracted_lead_days: 13, reliability_tier: 'Standard-B',  ot_prob: 0.81, if_prob: 0.91, delay_mean: 4.2, delay_sd: 2.2 }
]
vendor_by_id = dim_vendors.each_with_object({}) { |v, h| h[v[:vendor_id]] = v }

# 1d. dim_product (SAP MARA / MAKT) - 90 Realistic SKUs across 5 Categories
category_templates = {
  'Denim & Casuals' => [
    ['Slim Stretch Indigo Jeans',     'Jeans',     'Core-Evergreen',  'Inelastic', 920,  2499, 'VND-01', 1.65],
    ['Straight Selvedge Denim',       'Jeans',     'Core-Evergreen',  'Inelastic', 1050, 2799, 'VND-01', 1.45],
    ['Tapered Chino Trousers',        'Chinos',    'Core-Evergreen',  'Inelastic', 780,  2199, 'VND-01', 1.40],
    ['Supima Crew Neck Tee',          'Tees',      'Core-Evergreen',  'Inelastic', 340,  999,  'VND-08', 1.80],
    ['Washed Oxford Button-Down',     'Shirts',    'Core-Evergreen',  'Moderate',  690,  1999, 'VND-01', 1.25],
    ['Relaxed Linen Summer Shirt',    'Shirts',    'Seasonal-Summer', 'Moderate',  760,  2299, 'VND-08', 1.05],
    ['Vintage Acid-Wash Denim Jacket','Outerwear', 'Trend-Fast',      'Elastic',   1380, 3999, 'VND-08', 0.65],
    ['Cargo Utility Twill Pants',     'Chinos',    'Trend-Fast',      'Elastic',   890,  2599, 'VND-08', 0.85],
    ['Oversized Drop-Shoulder Tee',   'Tees',      'Trend-Fast',      'Elastic',   410,  1299, 'VND-08', 0.95],
    ['Classic Polo Pique Tee',        'Tees',      'Core-Evergreen',  'Inelastic', 430,  1399, 'VND-01', 1.35],
    ['High-Rise Mom Fit Jeans',       'Jeans',     'Seasonal-Summer', 'Moderate',  960,  2699, 'VND-01', 1.10],
    ['Chambray Resort Camp Shirt',    'Shirts',    'Seasonal-Summer', 'Elastic',   660,  1899, 'VND-08', 0.72],
    ['Distressed Biker Denim',        'Jeans',     'Trend-Fast',      'Elastic',   1150, 3299, 'VND-08', 0.45],
    ['Ribbed Cotton Henley',          'Tees',      'Core-Evergreen',  'Moderate',  450,  1299, 'VND-01', 0.90],
    ['Garment-Dyed Utility Overshirt','Outerwear', 'Trend-Fast',      'Elastic',   1080, 2999, 'VND-08', 0.50],
    ['Cropped Boxy Poplin Shirt',     'Shirts',    'Seasonal-Summer', 'Elastic',   640,  1799, 'VND-08', 0.58],
    ['Essential Black Skinny Jeans',  'Jeans',     'Core-Evergreen',  'Inelastic', 900,  2399, 'VND-01', 1.50],
    ['Patchwork Streetwear Jacket',   'Outerwear', 'Trend-Fast',      'Elastic',   1480, 4299, 'VND-08', 0.30]
  ],
  'Formal & Workwear' => [
    ['Wrinkle-Free Poplin Shirt',     'Formal Shirts', 'Core-Evergreen', 'Inelastic', 740,  2299, 'VND-02', 1.55],
    ['Tailored Wool-Blend Blazer',    'Blazers',       'Seasonal-Festive','Moderate', 2350, 6999, 'VND-02', 0.95],
    ['Slim Pleated Work Trousers',    'Trousers',      'Core-Evergreen', 'Inelastic', 880,  2599, 'VND-02', 1.45],
    ['Satin-Crepe Office Blouse',     'Blouses',       'Core-Evergreen', 'Moderate',  650,  1899, 'VND-02', 1.15],
    ['Structured Midi Sheath Dress',  'Dresses',       'Seasonal-Summer','Moderate',  1120, 3299, 'VND-02', 0.90],
    ['2-Piece Power Suit Set',        'Suits',         'Seasonal-Festive','Moderate', 3100, 8999, 'VND-02', 0.70],
    ['Herringbone Formal Trousers',   'Trousers',      'Core-Evergreen', 'Inelastic', 940,  2799, 'VND-02', 1.25],
    ['Non-Iron Micro-Check Shirt',    'Formal Shirts', 'Core-Evergreen', 'Inelastic', 790,  2399, 'VND-02', 1.30],
    ['Linen Double-Breasted Blazer',  'Blazers',       'Seasonal-Summer','Elastic',   2150, 5999, 'VND-02', 0.55],
    ['Pleated A-Line Work Skirt',     'Dresses',       'Trend-Fast',     'Elastic',   720,  2199, 'VND-02', 0.52],
    ['Mandarin Collar Executive Shirt','Formal Shirts','Core-Evergreen', 'Moderate',  760,  2199, 'VND-02', 1.05],
    ['Stretch Twill Formal Chino',    'Trousers',      'Core-Evergreen', 'Inelastic', 840,  2499, 'VND-02', 1.20],
    ['Velvet Evening Tuxedo Blazer',  'Blazers',       'Seasonal-Festive','Elastic',  2600, 7499, 'VND-02', 0.35],
    ['Pinstripe Waistcoat Vest',      'Suits',         'Trend-Fast',     'Elastic',   890,  2599, 'VND-02', 0.38],
    ['Silk-Touch Tie & Pocket Square','Accessories',   'Core-Evergreen', 'Inelastic', 320,  1199, 'VND-02', 0.85],
    ['Belted Trench Work Coat',       'Blazers',       'Seasonal-Festive','Elastic',  2200, 6499, 'VND-02', 0.44],
    ['Wrap Front Jersey Top',         'Blouses',       'Seasonal-Summer','Moderate',  590,  1699, 'VND-02', 0.78],
    ['Jacquard Formal Nehru Coat',    'Blazers',       'Seasonal-Festive','Elastic',  1850, 5299, 'VND-02', 0.42]
  ],
  'Athleisure' => [
    ['Dry-Fit Performance Tee',       'Active Tops',   'Core-Evergreen', 'Inelastic', 390,  1299, 'VND-06', 1.75],
    ['4-Way Stretch Track Jogger',    'Joggers',       'Core-Evergreen', 'Inelastic', 720,  2199, 'VND-06', 1.65],
    ['Fleece Zip Training Hoodie',    'Hoodies',       'Seasonal-Festive','Moderate', 920,  2799, 'VND-03', 1.25],
    ['Seamless High-Waist Legging',   'Leggings',      'Core-Evergreen', 'Inelastic', 640,  1999, 'VND-06', 1.50],
    ['Mesh Running Shorts',           'Shorts',        'Seasonal-Summer','Moderate',  420,  1399, 'VND-03', 1.20],
    ['Studio Seamless Sports Bra',    'Active Tops',   'Core-Evergreen', 'Inelastic', 460,  1499, 'VND-06', 1.35],
    ['Windbreaker Packable Jacket',   'Outerwear',     'Seasonal-Festive','Elastic',  1150, 3499, 'VND-03', 0.85],
    ['Heavyweight Oversized Hoodie',  'Hoodies',       'Trend-Fast',     'Elastic',   980,  2899, 'VND-03', 0.92],
    ['Compression Half-Sleeve Base',  'Active Tops',   'Core-Evergreen', 'Moderate',  440,  1399, 'VND-06', 1.10],
    ['French Terry Lounge Short',     'Shorts',        'Seasonal-Summer','Moderate',  450,  1499, 'VND-03', 0.98],
    ['Reflective Marathon Singlet',   'Active Tops',   'Seasonal-Summer','Elastic',   380,  1199, 'VND-06', 0.62],
    ['Flared Yoga Studio Pant',       'Leggings',      'Trend-Fast',     'Elastic',   710,  2199, 'VND-06', 0.78],
    ['Quilted Puffer Training Vest',  'Outerwear',     'Seasonal-Festive','Elastic',  1280, 3699, 'VND-03', 0.45],
    ['Ribbed Zip Crop Pullover',      'Hoodies',       'Trend-Fast',     'Elastic',   680,  1999, 'VND-03', 0.60],
    ['Travel Knit Tech Pant',         'Joggers',       'Core-Evergreen', 'Moderate',  820,  2499, 'VND-06', 1.15],
    ['UV-Shield Swim & Surf Rashguard','Active Tops',  'Seasonal-Summer','Elastic',   520,  1599, 'VND-03', 0.34],
    ['Thermal Base Layer Set',        'Active Tops',   'Seasonal-Festive','Elastic',  690,  1999, 'VND-03', 0.48],
    ['Neon Colorblock Wind Track',    'Outerwear',     'Trend-Fast',     'Elastic',   1090, 3199, 'VND-03', 0.32]
  ],
  'Ethnic & Festive' => [
    ['Chanderi Silk Kurta Set',       'Kurta Sets',    'Seasonal-Festive','Moderate', 1350, 3999, 'VND-04', 1.50],
    ['Handblock Cotton Straight Kurta','Kurtas',       'Core-Evergreen',  'Moderate', 620,  1899, 'VND-07', 1.45],
    ['Zari Embroidered Anarkali',     'Festive Sets',  'Seasonal-Festive','Elastic',  1950, 5799, 'VND-04', 1.15],
    ['Banarasi Brocade Dupatta',      'Dupattas',      'Seasonal-Festive','Elastic',  680,  2199, 'VND-04', 0.95],
    ['Linen Festive Nehru Jacket',    'Jackets',       'Seasonal-Festive','Moderate', 1180, 3499, 'VND-07', 1.25],
    ['Kalamkari Printed Kurti',       'Kurtas',        'Seasonal-Summer', 'Moderate', 540,  1599, 'VND-07', 1.30],
    ['Sequined Georgette Saree',      'Sarees',        'Seasonal-Festive','Elastic',  2100, 6299, 'VND-04', 0.92],
    [' Chikankari Pastel Kurta',      'Kurtas',        'Seasonal-Summer', 'Moderate', 780,  2399, 'VND-07', 1.20],
    ['Raw Silk Bandhgala Set',        'Festive Sets',  'Seasonal-Festive','Elastic',  2650, 7999, 'VND-04', 0.68],
    ['Mirrorwork Garba Lehenga',      'Festive Sets',  'Seasonal-Festive','Elastic',  2850, 8499, 'VND-04', 0.55],
    ['Everyday Mulmul Short Kurti',   'Kurtas',        'Core-Evergreen',  'Inelastic',480,  1399, 'VND-07', 1.35],
    ['Dhoti Palazzo Festive Co-ord',  'Kurta Sets',    'Trend-Fast',      'Elastic',  1120, 3299, 'VND-04', 0.64],
    ['Tussar Handloom Saree',         'Sarees',        'Seasonal-Festive','Moderate', 1850, 5499, 'VND-07', 0.75],
    ['Velvet Zardozi Shawl',          'Dupattas',      'Seasonal-Festive','Elastic',  980,  2999, 'VND-04', 0.36],
    ['Indigo Ajrakh Tunic',           'Kurtas',        'Seasonal-Summer', 'Moderate', 590,  1799, 'VND-07', 0.88],
    ['Printed Organza Festive Set',   'Kurta Sets',    'Trend-Fast',      'Elastic',  1420, 4199, 'VND-04', 0.58],
    ['Kanjivaram Art-Silk Saree',     'Sarees',        'Seasonal-Festive','Moderate', 2250, 6699, 'VND-04', 0.82],
    ['Gota Patti Cape Overlay',       'Jackets',       'Trend-Fast',      'Elastic',  940,  2799, 'VND-04', 0.32]
  ],
  'Footwear & Accessories' => [
    ['Core White Court Sneakers',     'Sneakers',      'Core-Evergreen',  'Inelastic', 1080, 3299, 'VND-05', 1.75],
    ['CloudFoam Running Trainers',    'Sneakers',      'Core-Evergreen',  'Inelastic', 1250, 3799, 'VND-05', 1.60],
    ['Full-Grain Leather Loafers',    'Formal Shoes',  'Core-Evergreen',  'Moderate',  1420, 4299, 'VND-05', 1.25],
    ['Embroidered Festive Juttis',    'Ethnic Footwear','Seasonal-Festive','Elastic',  680,  2199, 'VND-05', 1.05],
    ['Suede Chelsea Boots',           'Boots',         'Seasonal-Festive','Elastic',  1680, 4999, 'VND-05', 0.72],
    ['Structured Work Tote Bag',      'Bags',          'Core-Evergreen',  'Inelastic', 950,  2999, 'VND-05', 1.35],
    ['Reversible Leather Dress Belt', 'Accessories',   'Core-Evergreen',  'Inelastic', 360,  1299, 'VND-05', 1.45],
    ['Braided Summer Kolhapuris',     'Ethnic Footwear','Seasonal-Summer','Moderate',  560,  1699, 'VND-05', 0.98],
    ['Chunky Retro Dad Sneakers',     'Sneakers',      'Trend-Fast',      'Elastic',   1350, 3999, 'VND-05', 0.82],
    ['Minimalist Laptop Backpack',    'Bags',          'Core-Evergreen',  'Inelastic', 880,  2699, 'VND-05', 1.40],
    ['Block-Heel Party Sandals',      'Heels',         'Seasonal-Festive','Elastic',   890,  2799, 'VND-05', 0.85],
    ['Canvas Slip-On Espadrilles',    'Casual Shoes',  'Seasonal-Summer', 'Elastic',   520,  1599, 'VND-05', 0.68],
    ['RFID Leather Bifold Wallet',    'Accessories',   'Core-Evergreen',  'Inelastic', 390,  1399, 'VND-05', 1.20],
    ['Metallic Potli Clutch',         'Bags',          'Seasonal-Festive','Elastic',   490,  1699, 'VND-05', 0.54],
    ['Satin Mule Kitten Heels',       'Heels',         'Trend-Fast',      'Elastic',   940,  2899, 'VND-05', 0.45],
    ['Polarized Aviator Sunglasses',  'Accessories',   'Seasonal-Summer', 'Moderate',  440,  1699, 'VND-05', 0.90],
    ['Neoprene Gym Duffel Bag',       'Bags',          'Core-Evergreen',  'Moderate',  760,  2299, 'VND-05', 0.82],
    ['Beaded Statement Sling Bag',    'Bags',          'Trend-Fast',      'Elastic',   620,  1999, 'VND-05', 0.35]
  ]
}

dim_products = []
sku_idx = 1001
category_templates.each do |cat, items|
  items.each do |row|
    name, sub_cat, seas, elast, raw_cost, mrp, vnd, pop = row
    # Calibrate realistic retail initial markup (~55-60% IMU -> cost ~40-45% of MRP)
    cost = (mrp * (0.41 + (raw_cost % 5) * 0.01)).round(0)
    target_m = ((mrp - cost) / mrp.to_f * 100.0).round(2)
    dim_products << {
      sku_id: "SKU-#{sku_idx}",
      sap_material_no: format('MAT%07d', sku_idx),
      sku_name: name.strip,
      category: cat,
      sub_category: sub_cat,
      seasonality_profile: seas,
      price_elasticity_band: elast,
      unit_cost: cost.to_f,
      mrp_price: mrp.to_f,
      target_margin_pct: target_m,
      primary_vendor_id: vnd,
      popularity_mult: pop
    }
    sku_idx += 1
  end
end

# ------------------------------------------------------------------------------
# 2. Helper Functions for Realistic Retail Simulation
# ------------------------------------------------------------------------------

def seasonal_factor(profile, week_num)
  case profile
  when 'Core-Evergreen'
    1.0 + 0.08 * Math.sin(2.0 * Math::PI * week_num / 52.0)
  when 'Seasonal-Festive'
    # Strong surge in Q3 (weeks 26..36), soft in Q1/Q2, heavy clearance pressure in Q4
    if (27..35).include?(week_num)
      2.35
    elsif (36..40).include?(week_num)
      1.30
    elsif (41..47).include?(week_num)
      0.85
    else
      0.52
    end
  when 'Seasonal-Summer'
    if (1..14).include?(week_num)
      1.75
    elsif (15..25).include?(week_num)
      1.05
    else
      0.60
    end
  when 'Trend-Fast'
    # Early launch hype weeks 5..12 or 26..33, sharp decay afterward
    if (4..12).include?(week_num) || (26..33).include?(week_num)
      1.55
    else
      0.62
    end
  else
    1.0
  end
end

def store_assortment_active?(store, sku, sku_index)
  case store[:channel_type]
  when 'Flagship'
    true # Flagships carry all 90 SKUs
  when 'E-Commerce'
    (sku_index % 15) != 14 # 84 of 90 SKUs
  when 'Mall Retail'
    if store[:city_tier] == 'Tier-1'
      (sku_index % 9) != 8 # 80 of 90 SKUs
    else
      (sku_index % 4) != 3 # ~67 of 90 SKUs
    end
  when 'Outlet'
    # Outlets focus on Core basics + seasonal liquidation
    sku[:seasonality_profile] != 'Core-Evergreen' || (sku_index % 3).zero?
  else
    true
  end
end

def channel_demand_mult(store)
  case store[:channel_type]
  when 'E-Commerce' then 2.85
  when 'Flagship'   then 1.75
  when 'Mall Retail'
    store[:city_tier] == 'Tier-1' ? 1.15 : 0.78
  when 'Outlet'     then 0.88
  else 1.0
  end
end

def determine_discount_pct(sku, store, week_num, opening_stock, avg_weekly_base)
  woc = opening_stock / [avg_weekly_base, 0.5].max
  ch  = store[:channel_type]

  # Outlets run baseline markdowns year-round
  return clamp((28 + RNG.rand(18)).to_f, 25.0, 48.0) if ch == 'Outlet'

  # Problem 1A: Blanket store-wide promo on Inelastic / Core SKUs in Q2 Mid-Season & Q4 EOSS
  if (23..25).include?(week_num) || (41..46).include?(week_num)
    if sku[:price_elasticity_band] == 'Inelastic'
      # Store-wide flat promo banner traps inelastic core items at 18-25% discount
      return (18 + RNG.rand(8)).to_f if RNG.rand < 0.72
      return (8 + RNG.rand(6)).to_f
    end
  end

  # Problem 1B: Late-Season Overstock Panic Deep EOSS Markdown (especially Tier-2 Malls & Seasonal/Trend)
  if week_num >= 40 && sku[:seasonality_profile] != 'Core-Evergreen'
    return (35 + RNG.rand(16)).to_f if woc >= 7.5 || (41..46).include?(week_num)
    return (20 + RNG.rand(10)).to_f
  end

  # Q3 Festive Promo Peak: moderate planned promos (10-20%)
  if (29..33).include?(week_num)
    return (10 + RNG.rand(11)).to_f if RNG.rand < 0.65
    return 0.0
  end

  # Mid-Season Q2 clearance for slow movers
  if (22..26).include?(week_num) && woc > 9.0
    return (20 + RNG.rand(12)).to_f
  end

  # Occasional light promo in E-Com or regular weeks
  if ch == 'E-Commerce' && RNG.rand < 0.35
    return (5 + RNG.rand(10)).to_f
  end

  RNG.rand < 0.12 ? (5 + RNG.rand(6)).to_f : 0.0
end

def markdown_tier_label(disc_pct)
  if disc_pct <= 0.01
    'Full Price (0%)'
  elsif disc_pct <= 15.0
    'Light Promo (1-15%)'
  elsif disc_pct <= 30.0
    'Moderate (16-30%)'
  else
    'Deep EOSS (31-55%)'
  end
end

def elasticity_lift(elasticity_band, disc_pct)
  return 1.0 if disc_pct <= 0.0

  d = disc_pct / 100.0
  case elasticity_band
  when 'Inelastic'
    1.0 + 0.25 * d # Very low lift -> discounting erodes margin!
  when 'Moderate'
    1.0 + 0.95 * d
  when 'Elastic'
    1.0 + 1.75 * d
  else
    1.0
  end
end

# ------------------------------------------------------------------------------
# 3. Run 52-Week Physical Retail & Supply Chain Simulation
# ------------------------------------------------------------------------------

fact_sales     = []
fact_inventory = []
fact_pos       = []
po_counter     = 10001

dim_products.each_with_index do |sku, s_idx|
  vendor = vendor_by_id[sku[:primary_vendor_id]]

  dim_stores.each do |store|
    next unless store_assortment_active?(store, sku, s_idx)

    base_weekly = (sku[:popularity_mult] ** 1.45) * channel_demand_mult(store) * 3.4
    # Static naive safety stock (~1.15 weeks cover -> vulnerable to vendor OTIF delays on Flagship/E-Com)
    static_ss = (base_weekly * 1.15).round
    static_ss = [static_ss, 4].max

    # Initial opening stock at Week 1 (~14-18 weeks cover -> realistic ~6x-7x turnover & ~85-89% sell-through)
    overbuy_bias = (store[:city_tier] == 'Tier-2' && store[:channel_type] == 'Mall Retail' && sku[:seasonality_profile] != 'Core-Evergreen') ? 1.85 : 1.15
    stock_on_hand = (base_weekly * 14.5 * overbuy_bias).round

    # Pending PO arrivals mapped by arrival_week_num => qty
    pending_arrivals = Hash.new(0)

    (1..52).each do |w|
      w_info = week_meta[w]
      opening_stock = stock_on_hand
      receipts = pending_arrivals[w]

      available_stock = opening_stock + receipts

      # Determine pricing/markdown & true demand
      disc_pct = determine_discount_pct(sku, store, w, available_stock, base_weekly)
      s_factor = seasonal_factor(sku[:seasonality_profile], w)
      e_lift   = elasticity_lift(sku[:price_elasticity_band], disc_pct)

      cv_noise = case sku[:seasonality_profile]
                 when 'Core-Evergreen'   then rand_normal(1.0, 0.16)
                 when 'Seasonal-Summer'  then rand_normal(1.0, 0.34)
                 when 'Seasonal-Festive' then rand_normal(1.0, 0.44)
                 else                         rand_normal(1.0, 0.55)
                 end
      cv_noise = clamp(cv_noise, 0.15, 2.6)

      expected_demand = base_weekly * s_factor * e_lift * cv_noise
      true_demand = [expected_demand.round, 0].max

      sold_units = [available_stock, true_demand].min
      lost_units = [true_demand - available_stock, 0].max
      closing_stock = available_stock - sold_units

      # Stockout days calculation (proportional if stock depleted mid-week)
      stockout_days = if lost_units.zero?
                        0
                      elsif available_stock.zero?
                        7
                      else
                        clamp(((lost_units.to_f / [true_demand, 1].max) * 7.0).ceil, 1, 7)
                      end

      # Financial math
      disc_factor = 1.0 - (disc_pct / 100.0)
      realized_unit_price = sku[:mrp_price] * disc_factor

      # Return rate higher on E-Commerce + Footwear/Ethnic
      base_ret_rate = case store[:channel_type]
                      when 'E-Commerce' then 0.115
                      when 'Flagship'   then 0.032
                      when 'Mall Retail' then 0.036
                      else 0.018
                      end
      cat_ret_adj = %w[Footwear\ &\ Accessories Ethnic\ &\ Festive].include?(sku[:category]) ? 1.32 : 0.85
      ret_prob = clamp(base_ret_rate * cat_ret_adj, 0.01, 0.22)

      returned_units = 0
      if sold_units > 0
        # Deterministic binomial draw
        sold_units.times { returned_units += 1 if RNG.rand < ret_prob }
      end
      net_units = sold_units - returned_units

      gross_mrp_val  = (sold_units * sku[:mrp_price]).round(2)
      disc_amt       = (sold_units * sku[:mrp_price] * (disc_pct / 100.0)).round(2)
      net_rev        = (net_units * realized_unit_price).round(2)
      cogs_val       = (net_units * sku[:unit_cost]).round(2)
      reverse_cost   = store[:channel_type] == 'E-Commerce' ? 145.0 : 45.0
      return_cost    = (returned_units * reverse_cost).round(2)
      gross_margin   = (net_rev - cogs_val - return_cost).round(2)

      lost_sales_rev    = (lost_units * realized_unit_price).round(2)
      lost_sales_margin = (lost_units * (realized_unit_price - sku[:unit_cost])).round(2)

      avg_inv_units = (opening_stock + closing_stock) / 2.0
      inv_val_cost  = (closing_stock * sku[:unit_cost]).round(2)
      # Annualized ~22% holding cost -> ~0.42% per week on avg inventory cost
      holding_cost  = (avg_inv_units * sku[:unit_cost] * 0.0042).round(2)

      fact_inventory << {
        week_num: w,
        week_end_date: w_info[:week_end_date],
        fiscal_quarter: w_info[:fiscal_quarter],
        sku_id: sku[:sku_id],
        store_id: store[:store_id],
        opening_stock: opening_stock,
        receipts_units: receipts,
        sold_units: sold_units,
        closing_stock: closing_stock,
        safety_stock_target: static_ss,
        stockout_days: stockout_days,
        lost_sales_units: lost_units,
        lost_sales_revenue: lost_sales_rev,
        lost_sales_margin: lost_sales_margin,
        inventory_value_cost: inv_val_cost,
        holding_cost: holding_cost
      }

      # Emit POS sales rows split across 1-3 active days in the week if sold_units > 0
      if sold_units > 0
        w_days = w_info[:dates]
        txn_day = w_days[RNG.rand(w_days.length)]
        fact_sales << {
          date_key: txn_day[:date_key],
          sku_id: sku[:sku_id],
          store_id: store[:store_id],
          units_sold: sold_units,
          returned_units: returned_units,
          net_units: net_units,
          gross_mrp_value: gross_mrp_val,
          discount_amount: disc_amt,
          discount_pct: disc_pct.round(2),
          markdown_tier: markdown_tier_label(disc_pct),
          net_revenue: net_rev,
          cogs: cogs_val,
          return_cost: return_cost,
          gross_margin: gross_margin
        }
      end

      # Replenishment / PO Trigger: realistic cycle stock + lead-time ROP
      inbound_pipeline = (1..5).sum { |offset| pending_arrivals[w + offset] }
      future_seas = seasonal_factor(sku[:seasonality_profile], [w + 2, 52].min)
      # Flagships & E-Com use an under-buffered ROP on At-Risk/Standard vendors during peaks
      rop_mult = if vendor[:reliability_tier] == 'At-Risk-C' && %w[Flagship E-Commerce].include?(store[:channel_type])
                   0.55
                 elsif vendor[:reliability_tier] == 'At-Risk-C'
                   0.82
                 else
                   1.30
                 end
      reorder_point = (base_weekly * future_seas * (vendor[:contracted_lead_days] / 7.0 + 1.2) * rop_mult + static_ss).round

      if w <= 49 && (closing_stock + inbound_pipeline) <= reorder_point
        target_cover_weeks = if store[:city_tier] == 'Tier-2' && sku[:seasonality_profile] != 'Core-Evergreen' && (18..36).include?(w)
                               17.5
                             elsif vendor[:reliability_tier] == 'At-Risk-C' && %w[Flagship E-Commerce].include?(store[:channel_type])
                               5.2
                             elsif store[:channel_type] == 'Flagship' || store[:channel_type] == 'E-Commerce'
                               9.8
                             else
                               12.8
                             end
        order_qty = [(base_weekly * target_cover_weeks * future_seas - closing_stock - inbound_pipeline).round, 12].max
        order_qty = (order_qty * overbuy_bias).round if (18..34).include?(w)

        order_date = Date.parse(w_info[:week_end_date])
        expected_date = order_date + vendor[:contracted_lead_days]

        # Vendor OTIF simulation (worse for At-Risk-C during peak Q3 festive!)
        peak_stress = (26..36).include?(w) && vendor[:reliability_tier] == 'At-Risk-C' ? 0.22 : 0.0
        on_time = RNG.rand < (vendor[:ot_prob] - peak_stress) ? 1 : 0
        delay_days = if on_time == 1
                       0
                     else
                       [rand_normal(vendor[:delay_mean] + (peak_stress > 0 ? 6.0 : 0.5), vendor[:delay_sd]).round, 1].max
                     end
        actual_lead_days = vendor[:contracted_lead_days] + delay_days
        actual_date = order_date + actual_lead_days

        in_full = RNG.rand < vendor[:if_prob] ? 1 : 0
        received_qty = in_full == 1 ? order_qty : (order_qty * clamp(rand_normal(0.78, 0.08), 0.55, 0.94)).round
        received_qty = [received_qty, 1].max
        otif = (on_time == 1 && in_full == 1) ? 1 : 0

        arrival_week = w + (actual_lead_days / 7.0).ceil
        pending_arrivals[arrival_week] += received_qty if arrival_week <= 52

        fact_pos << {
          po_id: "PO-#{po_counter}",
          order_date: order_date.strftime('%Y-%m-%d'),
          expected_date: expected_date.strftime('%Y-%m-%d'),
          actual_date: actual_date.strftime('%Y-%m-%d'),
          fiscal_quarter: w_info[:fiscal_quarter],
          vendor_id: vendor[:vendor_id],
          sku_id: sku[:sku_id],
          store_id: store[:store_id],
          ordered_qty: order_qty,
          received_qty: received_qty,
          unit_po_cost: sku[:unit_cost],
          po_value: (received_qty * sku[:unit_cost]).round(2),
          actual_lead_days: actual_lead_days,
          delay_days: delay_days,
          is_on_time: on_time,
          is_in_full: in_full,
          is_otif: otif
        }
        po_counter += 1
      end

      stock_on_hand = closing_stock
    end
  end
end

puts "Generated: #{dim_dates.size} dates, #{dim_products.size} SKUs, #{dim_stores.size} stores, #{dim_vendors.size} vendors"
puts "Facts: #{fact_sales.size} sales rows, #{fact_inventory.size} inventory snapshots, #{fact_pos.size} POs"

# ------------------------------------------------------------------------------
# 4. Write Raw SAP-Style CSV Extracts
# ------------------------------------------------------------------------------

def write_csv(path, headers, rows)
  CSV.open(path, 'w') do |csv|
    csv << headers
    rows.each { |r| csv << headers.map { |h| r[h.to_sym] } }
  end
end

write_csv(File.join(RAW_DIR, 'dim_date.csv'),
          %w[date_key full_date year_num month_num month_label fiscal_quarter week_num week_start_date season_name is_promo_peak],
          dim_dates)
write_csv(File.join(RAW_DIR, 'mara_products.csv'),
          %w[sku_id sap_material_no sku_name category sub_category seasonality_profile price_elasticity_band unit_cost mrp_price target_margin_pct primary_vendor_id],
          dim_products)
write_csv(File.join(RAW_DIR, 't001w_stores.csv'),
          %w[store_id sap_plant_code store_name city region channel_type city_tier store_sqft],
          dim_stores)
write_csv(File.join(RAW_DIR, 'lfa1_vendors.csv'),
          %w[vendor_id sap_lifnr vendor_name vendor_city specialty_category contracted_lead_days reliability_tier],
          dim_vendors)
write_csv(File.join(RAW_DIR, 'vbrk_pos_sales.csv'),
          %w[date_key sku_id store_id units_sold returned_units net_units gross_mrp_value discount_amount discount_pct markdown_tier net_revenue cogs return_cost gross_margin],
          fact_sales)
write_csv(File.join(RAW_DIR, 'mard_inventory_weekly.csv'),
          %w[week_num week_end_date fiscal_quarter sku_id store_id opening_stock receipts_units sold_units closing_stock safety_stock_target stockout_days lost_sales_units lost_sales_revenue lost_sales_margin inventory_value_cost holding_cost],
          fact_inventory)
write_csv(File.join(RAW_DIR, 'ekpo_purchase_orders.csv'),
          %w[po_id order_date expected_date actual_date fiscal_quarter vendor_id sku_id store_id ordered_qty received_qty unit_po_cost po_value actual_lead_days delay_days is_on_time is_in_full is_otif],
          fact_pos)

# ------------------------------------------------------------------------------
# 5. Load SQLite Star Schema (Fast Bulk SQL Import) & Run Analytical SQL Models
# ------------------------------------------------------------------------------

def sql_str(val)
  "'#{val.to_s.gsub("'", "''")}'"
end

FileUtils.rm_f(DB_PATH)
system('sqlite3', DB_PATH, ".read #{File.join(SQL_DIR, '01_star_schema_ddl.sql')}") || raise('DDL failed')

load_sql_path = File.join(PROCESSED_DIR, '_bulk_load.sql')
File.open(load_sql_path, 'w') do |f|
  f.puts 'PRAGMA synchronous = OFF;'
  f.puts 'PRAGMA journal_mode = MEMORY;'
  f.puts 'BEGIN TRANSACTION;'

  dim_dates.each do |r|
    f.puts "INSERT INTO dim_date VALUES (#{r[:date_key]},#{sql_str(r[:full_date])},#{r[:year_num]},#{r[:month_num]},#{sql_str(r[:month_label])},#{sql_str(r[:fiscal_quarter])},#{r[:week_num]},#{sql_str(r[:week_start_date])},#{sql_str(r[:season_name])},#{r[:is_promo_peak]});"
  end
  dim_products.each do |r|
    f.puts "INSERT INTO dim_product VALUES (#{sql_str(r[:sku_id])},#{sql_str(r[:sap_material_no])},#{sql_str(r[:sku_name])},#{sql_str(r[:category])},#{sql_str(r[:sub_category])},#{sql_str(r[:seasonality_profile])},#{sql_str(r[:price_elasticity_band])},#{r[:unit_cost]},#{r[:mrp_price]},#{r[:target_margin_pct]},#{sql_str(r[:primary_vendor_id])});"
  end
  dim_stores.each do |r|
    f.puts "INSERT INTO dim_store VALUES (#{sql_str(r[:store_id])},#{sql_str(r[:sap_plant_code])},#{sql_str(r[:store_name])},#{sql_str(r[:city])},#{sql_str(r[:region])},#{sql_str(r[:channel_type])},#{sql_str(r[:city_tier])},#{r[:store_sqft]});"
  end
  dim_vendors.each do |r|
    f.puts "INSERT INTO dim_vendor VALUES (#{sql_str(r[:vendor_id])},#{sql_str(r[:sap_lifnr])},#{sql_str(r[:vendor_name])},#{sql_str(r[:vendor_city])},#{sql_str(r[:specialty_category])},#{r[:contracted_lead_days]},#{sql_str(r[:reliability_tier])});"
  end
  fact_sales.each do |r|
    f.puts "INSERT INTO fact_sales (date_key,sku_id,store_id,units_sold,returned_units,net_units,gross_mrp_value,discount_amount,discount_pct,markdown_tier,net_revenue,cogs,return_cost,gross_margin) VALUES (#{r[:date_key]},#{sql_str(r[:sku_id])},#{sql_str(r[:store_id])},#{r[:units_sold]},#{r[:returned_units]},#{r[:net_units]},#{r[:gross_mrp_value]},#{r[:discount_amount]},#{r[:discount_pct]},#{sql_str(r[:markdown_tier])},#{r[:net_revenue]},#{r[:cogs]},#{r[:return_cost]},#{r[:gross_margin]});"
  end
  fact_inventory.each do |r|
    f.puts "INSERT INTO fact_inventory_weekly (week_num,week_end_date,fiscal_quarter,sku_id,store_id,opening_stock,receipts_units,sold_units,closing_stock,safety_stock_target,stockout_days,lost_sales_units,lost_sales_revenue,lost_sales_margin,inventory_value_cost,holding_cost) VALUES (#{r[:week_num]},#{sql_str(r[:week_end_date])},#{sql_str(r[:fiscal_quarter])},#{sql_str(r[:sku_id])},#{sql_str(r[:store_id])},#{r[:opening_stock]},#{r[:receipts_units]},#{r[:sold_units]},#{r[:closing_stock]},#{r[:safety_stock_target]},#{r[:stockout_days]},#{r[:lost_sales_units]},#{r[:lost_sales_revenue]},#{r[:lost_sales_margin]},#{r[:inventory_value_cost]},#{r[:holding_cost]});"
  end
  fact_pos.each do |r|
    f.puts "INSERT INTO fact_purchase_orders VALUES (#{sql_str(r[:po_id])},#{sql_str(r[:order_date])},#{sql_str(r[:expected_date])},#{sql_str(r[:actual_date])},#{sql_str(r[:fiscal_quarter])},#{sql_str(r[:vendor_id])},#{sql_str(r[:sku_id])},#{sql_str(r[:store_id])},#{r[:ordered_qty]},#{r[:received_qty]},#{r[:unit_po_cost]},#{r[:po_value]},#{r[:actual_lead_days]},#{r[:delay_days]},#{r[:is_on_time]},#{r[:is_in_full]},#{r[:is_otif]});"
  end

  f.puts 'COMMIT;'
end

system("sqlite3 #{DB_PATH} < #{load_sql_path}") || raise('Bulk load failed')
FileUtils.rm_f(load_sql_path)

%w[
  02_executive_kpis.sql
  03_abc_xyz_segmentation.sql
  04_markdown_margin_erosion.sql
  05_vendor_otif_safety_stock.sql
  06_store_transfer_rebalancing.sql
].each do |sql_file|
  system('sqlite3', DB_PATH, ".read #{File.join(SQL_DIR, sql_file)}") || raise("SQL failed: #{sql_file}")
end

# ------------------------------------------------------------------------------
# 6. Helper to Query SQLite as JSON & Validate Invariants
# ------------------------------------------------------------------------------

def query_json(sql)
  out = `sqlite3 -json #{DB_PATH} "#{sql.gsub('"', '\"')}"`
  raise "SQL query failed: #{sql}" unless $?.success?
  out.strip.empty? ? [] : JSON.parse(out)
end

inv_check = query_json(<<~SQL).first
  SELECT
    SUM(CASE WHEN opening_stock + receipts_units - sold_units <> closing_stock THEN 1 ELSE 0 END) AS bad_stock_rows,
    SUM(sold_units) AS inv_sold_total,
    (SELECT SUM(units_sold) FROM fact_sales) AS sales_units_total
  FROM fact_inventory_weekly;
SQL

raise "Inventory accounting mismatch: #{inv_check}" if inv_check['bad_stock_rows'] != 0 || inv_check['inv_sold_total'] != inv_check['sales_units_total']
puts "Verified invariants: bad_stock_rows=#{inv_check['bad_stock_rows']}, total_units=#{inv_check['sales_units_total']}"

# ------------------------------------------------------------------------------
# 7. Extract Cubes & Analytical Results for Interactive BI Dashboard
# ------------------------------------------------------------------------------

exec_summary = query_json('SELECT * FROM vw_executive_summary;').first

# Multi-dimensional slice cube: (month_label, year_num, month_num, fiscal_quarter, season_name, channel_type, category)
cube_slice = query_json(<<~SQL)
  WITH s_cube AS (
      SELECT
          d.year_num,
          d.month_num,
          d.month_label,
          d.fiscal_quarter,
          d.season_name,
          st.channel_type,
          p.category,
          SUM(f.units_sold)               AS units_sold,
          SUM(f.returned_units)           AS returned_units,
          ROUND(SUM(f.gross_mrp_value),2) AS gross_mrp_value,
          ROUND(SUM(f.discount_amount),2) AS markdown_erosion,
          ROUND(SUM(f.net_revenue),2)     AS net_revenue,
          ROUND(SUM(f.cogs),2)            AS cogs,
          ROUND(SUM(f.return_cost),2)     AS return_cost,
          ROUND(SUM(f.gross_margin),2)    AS gross_margin
      FROM fact_sales f
      JOIN dim_date d    ON f.date_key = d.date_key
      JOIN dim_store st  ON f.store_id = st.store_id
      JOIN dim_product p ON f.sku_id = p.sku_id
      GROUP BY d.year_num, d.month_num, d.month_label, d.fiscal_quarter, d.season_name, st.channel_type, p.category
  ),
  -- Map weekly inventory to month_label x channel_type x category
  -- Stock metric (avg_inv_cost) is averaged across weeks in each month; flow metrics are summed.
  inv_m AS (
      SELECT
          month_label,
          channel_type,
          category,
          ROUND(AVG(w_inv), 2)          AS month_avg_inv_cost,
          ROUND(SUM(w_lost_rev), 2)     AS lost_sales_revenue,
          ROUND(SUM(w_lost_margin), 2)  AS lost_sales_margin,
          SUM(w_lost_units)             AS lost_sales_units,
          SUM(w_receipts)               AS receipts_units
      FROM (
          SELECT
              substr(i.week_end_date, 1, 7) AS month_label,
              i.week_num,
              st.channel_type,
              p.category,
              SUM(i.inventory_value_cost)   AS w_inv,
              SUM(i.lost_sales_revenue)     AS w_lost_rev,
              SUM(i.lost_sales_margin)      AS w_lost_margin,
              SUM(i.lost_sales_units)       AS w_lost_units,
              SUM(i.receipts_units)         AS w_receipts
          FROM fact_inventory_weekly i
          JOIN dim_store st  ON i.store_id = st.store_id
          JOIN dim_product p ON i.sku_id = p.sku_id
          GROUP BY substr(i.week_end_date, 1, 7), i.week_num, st.channel_type, p.category
      )
      GROUP BY month_label, channel_type, category
  )
  SELECT
      s.*,
      ROUND(COALESCE(im.month_avg_inv_cost, 0), 2)  AS month_avg_inv_cost,
      ROUND(COALESCE(im.lost_sales_revenue, 0), 2)  AS lost_sales_revenue,
      ROUND(COALESCE(im.lost_sales_margin, 0), 2)   AS lost_sales_margin,
      COALESCE(im.lost_sales_units, 0)              AS lost_sales_units,
      COALESCE(im.receipts_units, 0)                AS receipts_units
  FROM s_cube s
  LEFT JOIN inv_m im
    ON s.month_label = im.month_label
   AND s.channel_type = im.channel_type
   AND s.category = im.category
  ORDER BY s.year_num, s.month_num, s.channel_type, s.category;
SQL

abc_xyz_matrix   = query_json('SELECT * FROM vw_abc_xyz_matrix;')
sku_abc_xyz      = query_json(<<~SQL)
  SELECT
      a.*,
      d.current_static_ss_units,
      d.recommended_dynamic_ss_units
  FROM vw_sku_abc_xyz a
  LEFT JOIN vw_dynamic_safety_stock d ON a.sku_id = d.sku_id
  ORDER BY a.net_revenue DESC;
SQL
markdown_tiers   = query_json('SELECT * FROM vw_markdown_tier_performance;')
inelastic_leaks  = query_json('SELECT * FROM vw_inelastic_discount_leakage LIMIT 25;')
vendor_scorecard = query_json('SELECT * FROM vw_vendor_otif_scorecard;')
sto_candidates   = query_json('SELECT * FROM vw_sto_rebalancing_candidates LIMIT 25;')

# Simulation baseline figures for the What-If Consulting Simulator
sim_stats = query_json(<<~SQL).first
  SELECT
      ROUND(SUM(CASE WHEN p.price_elasticity_band = 'Inelastic' AND f.discount_pct > 15.0
                     THEN f.discount_amount * 0.72 ELSE 0 END), 2) AS recoverable_inelastic_leakage,
      ROUND(SUM(CASE WHEN f.markdown_tier = 'Deep EOSS (31-55%)' AND p.seasonality_profile <> 'Core-Evergreen'
                     THEN f.gross_mrp_value * 0.14 ELSE 0 END), 2) AS early_markdown_margin_pool,
      ROUND((SELECT SUM(lost_sales_margin) FROM fact_inventory_weekly i
             JOIN vw_sku_abc_xyz a ON i.sku_id = a.sku_id
             WHERE a.abc_class IN ('A', 'B')), 2)                 AS ab_stockout_margin_pool,
      ROUND((SELECT SUM(avg_inventory_cost) FROM vw_sku_abc_xyz WHERE abc_xyz_segment IN ('CZ', 'CY')), 2) AS slow_tail_capital_pool
  FROM fact_sales f
  JOIN dim_product p ON f.sku_id = p.sku_id;
SQL

payload = {
  generated_at: Time.now.strftime('%Y-%m-%d %H:%M:%S'),
  meta: {
    project_name: 'ApexRetail Insights',
    fiscal_year: 'FY 2025-26 (Apr 2025 - Mar 2026)',
    sku_count: dim_products.size,
    store_count: dim_stores.size,
    vendor_count: dim_vendors.size,
    sales_rows: fact_sales.size,
    inventory_rows: fact_inventory.size,
    po_rows: fact_pos.size
  },
  executive_summary: exec_summary,
  simulation_pools: sim_stats,
  cube_monthly_channel_category: cube_slice,
  abc_xyz_matrix: abc_xyz_matrix,
  sku_table: sku_abc_xyz,
  markdown_tiers: markdown_tiers,
  inelastic_leakage: inelastic_leaks,
  vendor_scorecard: vendor_scorecard,
  sto_rebalancing: sto_candidates
}

summary_json_path = File.join(PROCESSED_DIR, 'analytics_summary.json')
File.write(summary_json_path, JSON.pretty_generate(payload))

dash_js_path = File.join(DASH_DATA_DIR, 'analytics_payload.js')
File.write(dash_js_path, "// Auto-generated by scripts/build_warehouse.rb\nwindow.ANALYTICS_DATA = #{JSON.generate(payload)};\n")

puts "Wrote #{summary_json_path} and #{dash_js_path}"
puts "Executive Summary:"
puts JSON.pretty_generate(exec_summary)
puts "Simulation Pools:"
puts JSON.pretty_generate(sim_stats)
