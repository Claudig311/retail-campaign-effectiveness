-- 1. Missing values in key columns of transactions
SELECT
    COUNT(*)                       AS total_rows,
    COUNT(*) - COUNT(household_key) AS null_household,
    COUNT(*) - COUNT(basket_id)     AS null_basket,
    COUNT(*) - COUNT(product_id)    AS null_product,
    COUNT(*) - COUNT(sales_value)   AS null_sales
FROM transactions;

-- 2. Zero or negative sales and quantities
SELECT
    SUM(CASE WHEN sales_value < 0  THEN 1 ELSE 0 END) AS negative_sales,
    SUM(CASE WHEN sales_value = 0  THEN 1 ELSE 0 END) AS zero_sales,
    SUM(CASE WHEN quantity = 0     THEN 1 ELSE 0 END) AS zero_quantity,
    SUM(CASE WHEN retail_disc > 0  THEN 1 ELSE 0 END) AS positive_discounts,
    MIN(sales_value) AS min_sales,
    MAX(sales_value) AS max_sales
FROM transactions;

-- 3. Exact duplicate rows
SELECT
    COUNT(*) AS total_rows,
    (SELECT COUNT(*) FROM (SELECT DISTINCT * FROM transactions)) AS distinct_rows;

-- 4. Transactions whose product is missing from the products table
SELECT COUNT(*) AS orphan_transactions
FROM transactions t
LEFT JOIN products p ON t.product_id = p.product_id
WHERE p.product_id IS NULL;

-- 5. Campaign households with no transactions
SELECT COUNT(DISTINCT c.household_key) AS households_without_purchases
FROM campaign_households c
LEFT JOIN (SELECT DISTINCT household_key FROM transactions) t
       ON c.household_key = t.household_key
WHERE t.household_key IS NULL;

-- 6. Coupon redemptions outside the campaign window
SELECT
    COUNT(*) AS total_redemptions,
    SUM(CASE WHEN r.day BETWEEN c.start_day AND c.end_day THEN 1 ELSE 0 END) AS inside_window,
    SUM(CASE WHEN r.day NOT BETWEEN c.start_day AND c.end_day THEN 1 ELSE 0 END) AS outside_window
FROM coupon_redemptions r
JOIN campaigns c ON r.campaign = c.campaign;

-- 7. Number of campaigns received per household
SELECT n_campaigns, COUNT(*) AS households
FROM (
    SELECT household_key, COUNT(DISTINCT campaign) AS n_campaigns
    FROM campaign_households
    GROUP BY household_key
)
GROUP BY n_campaigns
ORDER BY n_campaigns;

-- 8. Coverage: demographics and campaigns over all households
SELECT
    COUNT(DISTINCT t.household_key) AS all_households,
    COUNT(DISTINCT h.household_key) AS with_demographics,
    COUNT(DISTINCT c.household_key) AS with_campaigns
FROM (SELECT DISTINCT household_key FROM transactions) t
LEFT JOIN households h          ON t.household_key = h.household_key
LEFT JOIN campaign_households c ON t.household_key = c.household_key;
