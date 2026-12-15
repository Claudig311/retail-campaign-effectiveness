-- 1. One row per household: spend, frequency and basket metrics
CREATE OR REPLACE TABLE household_summary AS
SELECT
    household_key,
    SUM(sales_value)                         AS total_sales,
    COUNT(DISTINCT basket_id)                AS n_baskets,
    SUM(sales_value) / COUNT(DISTINCT basket_id) AS avg_basket,
    MIN(day)                                 AS first_day,
    MAX(day)                                 AS last_day,
    -SUM(retail_disc + coupon_disc + coupon_match_disc) AS total_discounts
FROM transactions
GROUP BY household_key;

-- Check: 2,500 rows and total sales equal to the transactions table ($8,057,463)
SELECT COUNT(*) AS households, ROUND(SUM(total_sales), 0) AS total_sales
FROM household_summary;

-- 2. Distribution of household spend (2 years)
SELECT
    ROUND(AVG(total_sales), 0)                AS mean_sales,
    ROUND(MEDIAN(total_sales), 0)             AS median_sales,
    ROUND(QUANTILE_CONT(total_sales, 0.25), 0) AS p25_sales,
    ROUND(QUANTILE_CONT(total_sales, 0.75), 0) AS p75_sales,
    ROUND(AVG(n_baskets), 0)                  AS mean_baskets,
    ROUND(MEDIAN(avg_basket), 1)              AS median_basket_value
FROM household_summary;

-- 3. Share of total sales by spend quintile (Pareto check)
SELECT
    quintile,
    COUNT(*)                                         AS households,
    ROUND(SUM(total_sales), 0)                       AS sales,
    ROUND(100.0 * SUM(total_sales) / (SELECT SUM(total_sales) FROM household_summary), 1) AS pct_of_sales
FROM (
    SELECT *, NTILE(5) OVER (ORDER BY total_sales DESC) AS quintile
    FROM household_summary
)
GROUP BY quintile
ORDER BY quintile;

-- 4. Sales by department (top 10)
SELECT
    p.department,
    ROUND(SUM(t.sales_value), 0) AS sales,
    ROUND(100.0 * SUM(t.sales_value) / (SELECT SUM(sales_value) FROM transactions), 1) AS pct_of_sales,
    COUNT(DISTINCT t.household_key) AS households_buying
FROM transactions t
JOIN products p ON t.product_id = p.product_id
GROUP BY p.department
ORDER BY sales DESC
LIMIT 10;

-- 5. Targeted vs never-targeted households
SELECT
    CASE WHEN c.household_key IS NULL THEN 'Never targeted' ELSE 'Targeted' END AS group_name,
    COUNT(*)                         AS households,
    ROUND(AVG(h.total_sales), 0)     AS avg_sales,
    ROUND(MEDIAN(h.total_sales), 0)  AS median_sales,
    ROUND(AVG(h.n_baskets), 0)       AS avg_baskets,
    ROUND(AVG(h.avg_basket), 1)      AS avg_basket_value
FROM household_summary h
LEFT JOIN (SELECT DISTINCT household_key FROM campaign_households) c
       ON h.household_key = c.household_key
GROUP BY group_name;

-- 6. Spend by income band (801 households with demographics)
SELECT
    d.income_desc,
    COUNT(*)                        AS households,
    ROUND(MEDIAN(h.total_sales), 0) AS median_sales
FROM household_summary h
JOIN households d ON h.household_key = d.household_key
GROUP BY d.income_desc
ORDER BY median_sales DESC;