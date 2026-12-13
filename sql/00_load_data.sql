-- Load the raw CSV files into DuckDB tables
CREATE OR REPLACE TABLE transactions AS FROM read_csv('data/raw/transaction_data.csv');
CREATE OR REPLACE TABLE households   AS FROM read_csv('data/raw/hh_demographic.csv');
CREATE OR REPLACE TABLE products     AS FROM read_csv('data/raw/product.csv');
CREATE OR REPLACE TABLE campaigns    AS FROM read_csv('data/raw/campaign_desc.csv');
CREATE OR REPLACE TABLE campaign_households AS FROM read_csv('data/raw/campaign_table.csv');
CREATE OR REPLACE TABLE coupons      AS FROM read_csv('data/raw/coupon.csv');
CREATE OR REPLACE TABLE coupon_redemptions AS FROM read_csv('data/raw/coupon_redempt.csv');
