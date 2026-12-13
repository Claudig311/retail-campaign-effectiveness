-- ============================================================
-- 00_exploration.sql
-- First look at the dunnhumby Complete Journey data
-- ============================================================

-- 1. Row count per table
SELECT 'transactions' AS table_name, COUNT(*) AS n_rows FROM transactions
UNION ALL SELECT 'households', COUNT(*) FROM households
UNION ALL SELECT 'products', COUNT(*) FROM products
UNION ALL SELECT 'campaigns', COUNT(*) FROM campaigns
UNION ALL SELECT 'campaign_households', COUNT(*) FROM campaign_households
UNION ALL SELECT 'coupons', COUNT(*) FROM coupons
UNION ALL SELECT 'coupon_redemptions', COUNT(*) FROM coupon_redemptions;
-- Result: 2,595,732 transactions; 801 households with demographics; 92,353 products;
--         30 campaigns; 7,208 campaign assignments; 124,548 coupons; 2,318 redemptions

-- 2. Columns of the main table
DESCRIBE transactions;

-- 3. Households, baskets, period covered and total sales
SELECT
    COUNT(DISTINCT household_key) AS households,
    COUNT(DISTINCT basket_id)     AS baskets,
    MIN(day)                      AS first_day,
    MAX(day)                      AS last_day,
    ROUND(SUM(sales_value), 0)    AS total_sales
FROM transactions;
-- Result: 2,500 households; 276,484 baskets; days 1–711; $8,057,463 in sales

-- 4. Campaigns by type
SELECT
    description                        AS campaign_type,
    COUNT(*)                           AS n_campaigns,
    ROUND(AVG(end_day - start_day), 0) AS avg_duration_days
FROM campaigns
GROUP BY description
ORDER BY n_campaigns DESC;
-- Result: TypeB 19 campaigns (38 days on average), TypeC 6 (75 days), TypeA 5 (47 days)